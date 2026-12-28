//! Installed programs, and launching their uninstallers.

use std::collections::HashSet;
use std::os::windows::ffi::OsStrExt;
use std::path::{Path, PathBuf};

use winreg::enums::{KEY_READ, KEY_WOW64_64KEY};
use winreg::{RegKey, HKCU, HKLM};

use windows::core::{PCWSTR, PWSTR};
use windows::Win32::Foundation::{CloseHandle, ERROR_CANCELLED, ERROR_ELEVATION_REQUIRED};
use windows::Win32::System::Threading::{
    CreateProcessW, PROCESS_CREATION_FLAGS, PROCESS_INFORMATION, STARTUPINFOW,
};
use windows::Win32::UI::Shell::{
    ShellExecuteExW, SEE_MASK_NOASYNC, SEE_MASK_NOCLOSEPROCESS, SHELLEXECUTEINFOW,
};
use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;

use crate::elevation::Elevation;
use crate::model::{Program, Scope};
use crate::sysdir;
use crate::util::wide;
use crate::{Error, Result};

/// One Uninstall key we read.
struct Source {
    tag: &'static str,
    scope: Scope,
    path: &'static str,
}

const SOURCES: &[Source] = &[
    Source {
        tag: "hklm64",
        scope: Scope::Machine,
        path: r"SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall",
    },
    Source {
        tag: "hklm32",
        scope: Scope::Machine,
        path: r"SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall",
    },
    Source {
        tag: "hkcu",
        scope: Scope::User,
        path: r"Software\Microsoft\Windows\CurrentVersion\Uninstall",
    },
];

fn hive(scope: Scope) -> &'static RegKey {
    match scope {
        Scope::User => HKCU,
        Scope::Machine => HKLM,
    }
}

/// Everything we need from one Uninstall subkey, read once.
#[derive(Debug, Default, Clone)]
struct Entry {
    subkey: String,
    name: String,
    publisher: String,
    version: String,
    estimated_kb: Option<u32>,
    install_date: String,
    install_location: String,
    uninstall_string: String,
    windows_installer: bool,
    system_component: bool,
    has_parent: bool,
    release_type: String,
    no_remove: bool,
}

fn read_entry(key: &RegKey, subkey: &str) -> Entry {
    let s = |n: &str| {
        key.get_value::<String, _>(n)
            .map(|v| v.trim().to_string())
            .unwrap_or_default()
    };
    let d = |n: &str| key.get_value::<u32, _>(n).ok();
    Entry {
        subkey: subkey.to_string(),
        name: s("DisplayName"),
        publisher: s("Publisher"),
        version: s("DisplayVersion"),
        estimated_kb: d("EstimatedSize"),
        install_date: s("InstallDate"),
        install_location: s("InstallLocation"),
        uninstall_string: s("UninstallString"),
        windows_installer: d("WindowsInstaller") == Some(1),
        system_component: d("SystemComponent") == Some(1),
        has_parent: !s("ParentKeyName").is_empty(),
        release_type: s("ReleaseType"),
        no_remove: d("NoRemove") == Some(1),
    }
}

/// The same filter the Windows "Installed apps" page uses, roughly.
fn is_listed(e: &Entry) -> bool {
    if e.name.is_empty() || e.system_component || e.has_parent {
        return false;
    }
    let rt = e.release_type.to_ascii_lowercase();
    !(rt.contains("update") || rt.contains("hotfix") || rt.contains("service pack"))
}

/// "YYYYMMDD" to "YYYY-MM-DD". None if it is anything else.
fn format_install_date(raw: &str) -> Option<String> {
    let raw = raw.trim();
    if raw.len() != 8 || !raw.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let (y, m, d) = (&raw[0..4], &raw[4..6], &raw[6..8]);
    let (mi, di): (u32, u32) = (m.parse().ok()?, d.parse().ok()?);
    if !(1..=12).contains(&mi) || !(1..=31).contains(&di) {
        return None;
    }
    Some(format!("{y}-{m}-{d}"))
}

/// A product code looks like `{8-4-4-4-12 hex}`.
fn is_product_code(s: &str) -> bool {
    let b = s.as_bytes();
    if b.len() != 38 || b[0] != b'{' || b[37] != b'}' {
        return false;
    }
    b[1..37].iter().enumerate().all(|(i, c)| match i {
        8 | 13 | 18 | 23 => *c == b'-',
        _ => c.is_ascii_hexdigit(),
    })
}

/// A program to start, by full path, and the arguments to give it.
#[derive(Debug, Clone, PartialEq, Eq)]
struct Launch {
    program: PathBuf,
    args: String,
}

/// Whether this entry registers an uninstaller at all. Cheap: no disk
/// access. `launch_for` decides later whether it can be started safely.
fn has_uninstaller(e: &Entry) -> bool {
    !e.no_remove
        && ((e.windows_installer && is_product_code(&e.subkey))
            || !e.uninstall_string.trim().is_empty())
}

/// What we would start to uninstall this entry, if anything. Always built
/// from registry data, never from anything the caller sent. `system_dir` is
/// the real System folder (a parameter so tests can use a temp folder).
fn launch_for(e: &Entry, system_dir: &Path) -> Option<Launch> {
    if e.no_remove {
        return None;
    }
    if e.windows_installer && is_product_code(&e.subkey) {
        let program = sysdir::join_tool(system_dir, "msiexec.exe").ok()?;
        return is_regular_file(&program).then(|| Launch {
            program,
            args: format!("/x {}", e.subkey),
        });
    }
    parse_uninstall(&e.uninstall_string, system_dir)
}

/// True if `p` is an existing file (following links), not a folder.
fn is_regular_file(p: &Path) -> bool {
    std::fs::metadata(p).is_ok_and(|m| m.is_file())
}

/// Turn the text naming a program into a full path to an existing file.
/// A bare file name (no folder at all) is looked for only in the System
/// folder: never beside Quadrant.exe, in the current folder or on PATH.
/// A bare name with no extension (old entries such as `RunDll32 ...`) may
/// also match `<name>.exe` there, as Windows would find it. Anything else
/// must be an absolute path, used exactly as written: no `.exe` is added, so
/// `C:\Program` can never become `C:\Program.exe`.
fn resolve_program(text: &str, system_dir: &Path) -> Option<PathBuf> {
    if text.is_empty() || text.contains('"') {
        return None;
    }
    let path = if !text.contains(['\\', '/', ':']) {
        let exact = sysdir::join_tool(system_dir, text).ok()?;
        if is_regular_file(&exact) || Path::new(text).extension().is_some() {
            exact
        } else {
            sysdir::join_tool(system_dir, &format!("{text}.exe")).ok()?
        }
    } else {
        let p = PathBuf::from(text);
        if !p.is_absolute() {
            return None;
        }
        p
    };
    is_regular_file(&path).then_some(path)
}

/// Read a registered uninstall command into a program and its arguments.
///
/// - Quoted first token: the program is the text between the quotes.
/// - Unquoted: try the longest run of words first (the whole string, then
///   without its last word, and so on) and take the first that is an
///   existing file exactly as written (a bare System folder name with no
///   extension may also match `<name>.exe`). Windows tries the shortest first,
///   which is how a planted `C:\Program.exe` can win; longest first stops
///   that.
///
/// None when no safe reading exists: relative paths, missing files,
/// folders, stray quotes.
fn parse_uninstall(cmd: &str, system_dir: &Path) -> Option<Launch> {
    let cmd = cmd.trim();
    if let Some(rest) = cmd.strip_prefix('"') {
        let end = rest.find('"')?;
        return Some(Launch {
            program: resolve_program(&rest[..end], system_dir)?,
            args: rest[end + 1..].trim().to_string(),
        });
    }
    // Every place a word ends: the end of the string, then each space that
    // follows a non-space, longest first.
    let mut ends: Vec<usize> = cmd
        .char_indices()
        .zip(cmd.chars().skip(1))
        .filter(|((_, c), next)| !c.is_whitespace() && next.is_whitespace())
        .map(|((i, c), _)| i + c.len_utf8())
        .collect();
    ends.push(cmd.len());
    ends.into_iter().rev().find_map(|end| {
        let program = resolve_program(&cmd[..end], system_dir)?;
        Some(Launch {
            program,
            args: cmd[end..].trim().to_string(),
        })
    })
}

fn make_id(src: &Source, subkey: &str, entry: &Entry) -> String {
    // Tie confirmation to the reviewed program and uninstaller, including
    // replacements that keep the original registry key.
    let revision = blake3::hash(format!("{entry:?}").as_bytes());
    format!("{}|{}|{}", src.tag, revision, subkey)
}

/// Read every listed entry, with its id and scope, de-duplicated.
fn read_all() -> Vec<(String, Scope, Entry)> {
    let mut out = Vec::new();
    let mut seen = HashSet::new();
    for src in SOURCES {
        let Ok(root) = hive(src.scope).open_subkey_with_flags(src.path, KEY_READ | KEY_WOW64_64KEY)
        else {
            continue;
        };
        for sub in root.enum_keys().filter_map(|k| k.ok()) {
            let Ok(key) = root.open_subkey_with_flags(&sub, KEY_READ) else {
                continue;
            };
            let e = read_entry(&key, &sub);
            if !is_listed(&e) {
                continue;
            }
            if !seen.insert((e.name.to_lowercase(), e.version.to_lowercase())) {
                continue;
            }
            out.push((make_id(src, &sub, &e), src.scope, e));
        }
    }
    out
}

/// Programs registered with Windows as installed, sorted by name. Hides
/// system components, patches and entries with no display name, the same way
/// the Windows "Installed apps" page does.
pub fn list() -> Vec<Program> {
    let mut out: Vec<Program> = read_all()
        .into_iter()
        .map(|(id, scope, e)| Program {
            id,
            can_uninstall: has_uninstaller(&e),
            size_bytes: e
                .estimated_kb
                .filter(|kb| *kb > 0)
                .map(|kb| u64::from(kb) * 1024),
            installed_on: format_install_date(&e.install_date),
            name: e.name,
            publisher: e.publisher,
            version: e.version,
            install_location: e.install_location,
            scope,
        })
        .collect();
    out.sort_by(|a, b| {
        a.name
            .to_lowercase()
            .cmp(&b.name.to_lowercase())
            .then(a.id.cmp(&b.id))
    });
    out
}

/// Whether we may start this entry's uninstaller. A per-user entry lives in
/// HKCU, which any program running as the user can write to. Running that
/// command line from an elevated Quadrant would hand administrator rights to
/// whatever was written there, so it is refused while elevated, and also
/// when Windows will not say whether we are elevated.
fn may_launch(scope: Scope, elevation: Elevation) -> bool {
    !(elevation.for_security() && matches!(scope, Scope::User))
}

/// Why a per-user uninstaller was not started. When Windows will not say
/// whether Quadrant is elevated, the rest of the app shows standard rights,
/// so the message says it could not confirm rather than that it is elevated.
fn per_user_refusal(name: &str, elevation: Elevation) -> String {
    if elevation == Elevation::Unknown {
        format!(
            "Quadrant could not confirm whether it is running as administrator, so it has not started the uninstaller for {name}. Remove it from Installed apps in Windows Settings instead."
        )
    } else {
        format!(
            "{name} was installed for your account only, so its uninstaller should not run with administrator rights. Reopen Quadrant without administrator rights, or remove it from Installed apps in Windows Settings."
        )
    }
}

/// Start the uninstaller the program registered with Windows. Returns as soon
/// as it has started: the uninstaller shows its own window.
///
/// `id` must match an entry in a fresh `list()`, otherwise `Error::NotFound`.
/// The command line comes from the registry, never from the caller.
pub fn uninstall(id: &str) -> Result<()> {
    let (_, scope, entry) = read_all()
        .into_iter()
        .find(|(eid, _, _)| eid == id)
        .ok_or_else(|| {
            Error::not_found("That program changed or disappeared. Refresh the list.")
        })?;
    let elevation = crate::elevation::query();
    if !may_launch(scope, elevation) {
        return Err(Error::refused(per_user_refusal(&entry.name, elevation)));
    }
    if !has_uninstaller(&entry) {
        return Err(Error::refused(format!(
            "{} does not offer an uninstaller.",
            entry.name
        )));
    }
    let launch = launch_for(&entry, &sysdir::system_dir()?).ok_or_else(|| {
        Error::refused(format!(
            "Quadrant could not safely work out which program uninstalls {}. Remove it from Installed apps in Windows Settings.",
            entry.name
        ))
    })?;
    match create_process(&launch) {
        Ok(()) => Ok(()),
        Err(code) if code == ERROR_ELEVATION_REQUIRED.0 => shell_execute(&launch, &entry.name),
        Err(code) => Err(Error::msg(format!(
            "Windows could not start the uninstaller for {} (error {code}).",
            entry.name
        ))),
    }
}

/// NUL-terminated UTF-16 for a path, kept exact (no lossy conversion).
fn wide_path(p: &Path) -> Vec<u16> {
    p.as_os_str()
        .encode_wide()
        .chain(std::iter::once(0))
        .collect()
}

/// The command line for a launch: `"<program>" <args>`, NUL-terminated. The
/// program cannot contain a quote (Windows paths cannot, and
/// `resolve_program` refuses one), so it cannot break out of its quotes.
fn command_line(launch: &Launch) -> Vec<u16> {
    let mut out: Vec<u16> = Vec::new();
    out.push(u16::from(b'"'));
    out.extend(launch.program.as_os_str().encode_wide());
    out.push(u16::from(b'"'));
    if !launch.args.is_empty() {
        out.push(u16::from(b' '));
        out.extend(launch.args.encode_utf16());
    }
    out.push(0);
    out
}

/// Start the program by its full path, so Windows does no searching. Err
/// holds the Win32 error code.
fn create_process(launch: &Launch) -> std::result::Result<(), u32> {
    let app_w = wide_path(&launch.program);
    // CreateProcessW may write into the command line buffer, so it must be a
    // private, mutable, NUL-terminated copy.
    let mut cmd_w = command_line(launch);
    let si = STARTUPINFOW {
        cb: std::mem::size_of::<STARTUPINFOW>() as u32,
        ..Default::default()
    };
    let mut pi = PROCESS_INFORMATION::default();
    // SAFETY: every pointer is to a live local that outlives the call; both
    // strings are NUL-terminated and the command buffer is mutable as the
    // API needs.
    let result = unsafe {
        CreateProcessW(
            PCWSTR(app_w.as_ptr()),
            Some(PWSTR(cmd_w.as_mut_ptr())),
            None,
            None,
            false,
            PROCESS_CREATION_FLAGS(0),
            None,
            PCWSTR::null(),
            &si,
            &mut pi,
        )
    };
    match result {
        Ok(()) => {
            // SAFETY: both handles were just returned by CreateProcessW and are
            // ours to close. We do not wait for the uninstaller.
            unsafe {
                let _ = CloseHandle(pi.hThread);
                let _ = CloseHandle(pi.hProcess);
            }
            Ok(())
        }
        Err(e) => Err((e.code().0 as u32) & 0xFFFF),
    }
}

/// Start through the shell, which shows the UAC prompt the uninstaller asks
/// for. Same full path and arguments as `create_process`.
fn shell_execute(launch: &Launch, name: &str) -> Result<()> {
    let params = &launch.args;
    let file_w = wide_path(&launch.program);
    let params_w = wide(params);
    let verb_w = wide("open");
    let mut info = SHELLEXECUTEINFOW {
        cbSize: std::mem::size_of::<SHELLEXECUTEINFOW>() as u32,
        fMask: SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC,
        lpVerb: PCWSTR(verb_w.as_ptr()),
        lpFile: PCWSTR(file_w.as_ptr()),
        lpParameters: if params.is_empty() {
            PCWSTR::null()
        } else {
            PCWSTR(params_w.as_ptr())
        },
        nShow: SW_SHOWNORMAL.0,
        ..Default::default()
    };
    // SAFETY: cbSize is set, and every string is a NUL-terminated buffer that
    // lives until after the call.
    match unsafe { ShellExecuteExW(&mut info) } {
        Ok(()) => {
            if !info.hProcess.is_invalid() {
                // SAFETY: NOCLOSEPROCESS hands us the handle; we close it once.
                let _ = unsafe { CloseHandle(info.hProcess) };
            }
            Ok(())
        }
        Err(e) if (e.code().0 as u32) & 0xFFFF == ERROR_CANCELLED.0 => Err(Error::Cancelled),
        Err(_) => Err(Error::msg(format!(
            "Windows could not start the uninstaller for {name}."
        ))),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn entry() -> Entry {
        Entry {
            name: "App".into(),
            subkey: "App".into(),
            ..Default::default()
        }
    }

    #[test]
    fn per_user_uninstallers_never_run_elevated() {
        assert!(may_launch(Scope::User, Elevation::NotElevated));
        assert!(may_launch(Scope::Machine, Elevation::NotElevated));
        assert!(may_launch(Scope::Machine, Elevation::Elevated));
        assert!(!may_launch(Scope::User, Elevation::Elevated));
        // If Windows will not say, assume elevated: refuse per-user ones.
        assert!(!may_launch(Scope::User, Elevation::Unknown));
        assert!(may_launch(Scope::Machine, Elevation::Unknown));
    }

    #[test]
    fn per_user_refusal_matches_the_admin_state() {
        let elevated = per_user_refusal("App", Elevation::Elevated);
        assert!(elevated.contains("App was installed for your account only"));
        assert!(elevated.contains("Reopen Quadrant without administrator rights"));
        let unknown = per_user_refusal("App", Elevation::Unknown);
        assert!(unknown.contains("could not confirm whether it is running as administrator"));
        assert!(unknown.contains("has not started the uninstaller for App"));
        assert!(unknown.contains("Installed apps in Windows Settings"));
        assert!(!unknown.contains("Reopen Quadrant"));
    }

    /// A temp folder laid out like a PC: a fake System folder with
    /// msiexec.exe in it, and a program under a folder with a space.
    struct Fake {
        root: tempfile::TempDir,
    }

    impl Fake {
        fn new() -> Self {
            let root = tempfile::tempdir().unwrap();
            let sys = root.path().join("System32");
            std::fs::create_dir_all(&sys).unwrap();
            std::fs::write(sys.join("MsiExec.exe"), b"").unwrap();
            let app = root.path().join("Program Files").join("App");
            std::fs::create_dir_all(&app).unwrap();
            std::fs::write(app.join("unins.exe"), b"").unwrap();
            Fake { root }
        }
        fn sys(&self) -> PathBuf {
            self.root.path().join("System32")
        }
        fn unins(&self) -> PathBuf {
            self.root.path().join(r"Program Files\App\unins.exe")
        }
        fn parse(&self, cmd: &str) -> Option<Launch> {
            parse_uninstall(cmd, &self.sys())
        }
    }

    fn launch(program: PathBuf, args: &str) -> Option<Launch> {
        Some(Launch {
            program,
            args: args.into(),
        })
    }

    #[test]
    fn parses_quoted_paths() {
        let f = Fake::new();
        let u = f.unins();
        assert_eq!(
            f.parse(&format!("\"{}\" /S", u.display())),
            launch(u.clone(), "/S")
        );
        assert_eq!(
            f.parse(&format!("\"{}\"", u.display())),
            launch(u.clone(), "")
        );
        // Quoted but missing, or no closing quote: refused.
        let missing = f.root.path().join(r"Program Files\App\gone.exe");
        assert_eq!(f.parse(&format!("\"{}\" /S", missing.display())), None);
        assert_eq!(f.parse(&format!("\"{} /S", u.display())), None);
    }

    #[test]
    fn unquoted_paths_never_pick_a_planted_shorter_program() {
        let f = Fake::new();
        // The decoy Windows itself would run for an unquoted
        // `<root>\Program Files\...` command line.
        std::fs::write(f.root.path().join("Program.exe"), b"").unwrap();
        let u = f.unins();
        assert_eq!(
            f.parse(&format!("{} /S /x", u.display())),
            launch(u.clone(), "/S /x")
        );
        assert_eq!(f.parse(&u.display().to_string()), launch(u.clone(), ""));
        // When the real program is missing, the decoy is still not chosen,
        // and no `.exe` is added to `<root>\Program` to find it.
        let missing = f.root.path().join(r"Program Files\App\gone.exe");
        assert_eq!(f.parse(&format!("{} /S", missing.display())), None);
        // An absolute path with no extension stays exact: `unins` is not
        // turned into the `unins.exe` that exists, nor `Program` into the
        // decoy `Program.exe`.
        let no_ext = f.root.path().join(r"Program Files\App\unins");
        assert_eq!(f.parse(&format!("{} /S", no_ext.display())), None);
    }

    #[test]
    fn bare_names_without_an_extension_may_be_exe_in_the_system_folder() {
        let f = Fake::new();
        std::fs::write(f.sys().join("rundll32.exe"), b"").unwrap();
        std::fs::write(f.sys().join("thing.dll.exe"), b"").unwrap();
        assert_eq!(
            f.parse("RunDll32 foo.dll,Bar"),
            launch(f.sys().join("RunDll32.exe"), "foo.dll,Bar")
        );
        // Another extension: no `.exe` is added, even if that file exists.
        assert_eq!(f.parse("thing.dll /x"), None);
        // No extension and no such program in the System folder.
        assert_eq!(f.parse("nosuchtool /x"), None);
    }

    #[test]
    fn bare_names_resolve_only_in_the_system_folder() {
        let f = Fake::new();
        let msi = f.sys().join("MsiExec.exe");
        assert_eq!(
            f.parse("MsiExec.exe /I{12345678-ABCD-ef01-2345-6789ABCDEF01}"),
            launch(msi, "/I{12345678-ABCD-ef01-2345-6789ABCDEF01}")
        );
        // Not in the System folder: refused, even though Windows would go
        // looking beside Quadrant.exe, in the current folder and on PATH.
        assert_eq!(f.parse("rundll32.exe x.dll,Uninstall"), None);
        assert_eq!(f.parse("unins.exe /S"), None);
    }

    #[test]
    fn refuses_what_cannot_be_read_safely() {
        let f = Fake::new();
        // Relative paths, with and without a drive.
        assert_eq!(f.parse(r"App\unins.exe /S"), None);
        assert_eq!(f.parse(r"..\System32\MsiExec.exe"), None);
        assert_eq!(f.parse(r"C:unins.exe"), None);
        // A folder is not a program.
        let dir = f.root.path().join(r"Program Files\App");
        assert_eq!(f.parse(&dir.display().to_string()), None);
        assert_eq!(f.parse(&format!("\"{}\" /S", dir.display())), None);
        // Stray quotes in the program part.
        assert_eq!(f.parse(&format!("{}\" /S", f.unins().display())), None);
        assert_eq!(f.parse(""), None);
        assert_eq!(f.parse("\"\" /S"), None);
    }

    #[test]
    fn builds_a_quoted_command_line() {
        let l = Launch {
            program: PathBuf::from(r"C:\Program Files\App\unins.exe"),
            args: "/S".into(),
        };
        let text = String::from_utf16(&command_line(&l)).unwrap();
        assert_eq!(text, "\"C:\\Program Files\\App\\unins.exe\" /S\0");
        let bare = Launch {
            args: String::new(),
            ..l
        };
        let text = String::from_utf16(&command_line(&bare)).unwrap();
        assert_eq!(text, "\"C:\\Program Files\\App\\unins.exe\"\0");
    }

    #[test]
    fn filters_like_installed_apps() {
        assert!(is_listed(&entry()));
        assert!(!is_listed(&Entry {
            name: String::new(),
            ..entry()
        }));
        assert!(!is_listed(&Entry {
            system_component: true,
            ..entry()
        }));
        assert!(!is_listed(&Entry {
            has_parent: true,
            ..entry()
        }));
        assert!(!is_listed(&Entry {
            release_type: "Security Update".into(),
            ..entry()
        }));
        assert!(!is_listed(&Entry {
            release_type: "Hotfix".into(),
            ..entry()
        }));
        assert!(is_listed(&Entry {
            release_type: "Application".into(),
            ..entry()
        }));
    }

    #[test]
    fn formats_dates() {
        assert_eq!(format_install_date("20240131"), Some("2024-01-31".into()));
        assert_eq!(format_install_date("2024-01-31"), None);
        assert_eq!(format_install_date("20241301"), None);
        assert_eq!(format_install_date(""), None);
        assert_eq!(format_install_date("2024013"), None);
    }

    #[test]
    fn chooses_the_uninstall_command() {
        let f = Fake::new();
        // On disk the System folder copy is MsiExec.exe; Windows file names
        // are not case sensitive, so msiexec.exe finds it.
        let code = "{12345678-ABCD-ef01-2345-6789ABCDEF01}";
        let msi = Entry {
            subkey: code.into(),
            windows_installer: true,
            uninstall_string: "MsiExec.exe /I{whatever}".into(),
            ..entry()
        };
        assert!(has_uninstaller(&msi));
        assert_eq!(
            launch_for(&msi, &f.sys()),
            launch(f.sys().join("msiexec.exe"), &format!("/x {code}"))
        );
        // No msiexec.exe in the System folder: refused, not searched for.
        let empty = tempfile::tempdir().unwrap();
        assert_eq!(launch_for(&msi, empty.path()), None);

        let plain = Entry {
            uninstall_string: format!("\"{}\"", f.unins().display()),
            ..entry()
        };
        assert!(has_uninstaller(&plain));
        assert_eq!(launch_for(&plain, &f.sys()), launch(f.unins(), ""));

        let no_remove = Entry {
            no_remove: true,
            ..plain.clone()
        };
        assert!(!has_uninstaller(&no_remove));
        assert_eq!(launch_for(&no_remove, &f.sys()), None);
        assert!(!has_uninstaller(&entry()));
        assert_eq!(launch_for(&entry(), &f.sys()), None);

        // A Windows Installer flag on a key that is not a product code falls
        // back to the registered string rather than inventing a command.
        let odd = Entry {
            windows_installer: true,
            uninstall_string: "MsiExec.exe /X{whatever}".into(),
            ..entry()
        };
        assert_eq!(
            launch_for(&odd, &f.sys()),
            launch(f.sys().join("MsiExec.exe"), "/X{whatever}")
        );

        // Registered but unreadable: still listed as uninstallable (the list
        // stays cheap), but nothing would be started.
        let unsafe_one = Entry {
            uninstall_string: r"App\unins.exe /S".into(),
            ..entry()
        };
        assert!(has_uninstaller(&unsafe_one));
        assert_eq!(launch_for(&unsafe_one, &f.sys()), None);
    }

    #[test]
    fn recognises_product_codes() {
        assert!(is_product_code("{12345678-ABCD-ef01-2345-6789ABCDEF01}"));
        assert!(!is_product_code("12345678-ABCD-ef01-2345-6789ABCDEF01"));
        assert!(!is_product_code("{12345678-ABCD-ef01-2345-6789ABCDEF0G}"));
        assert!(!is_product_code("{1234 & calc}"));
    }

    #[test]
    fn splits_program_from_arguments() {
        // The cases the old split_program covered, now against real files.
        let f = Fake::new();
        let u = f.unins();
        assert_eq!(
            f.parse(&format!("\"{}\" /S", u.display())),
            launch(u.clone(), "/S")
        );
        assert_eq!(
            f.parse(&format!("{} /S /x", u.display())),
            launch(u.clone(), "/S /x")
        );
        assert_eq!(
            f.parse("msiexec.exe /x {A}"),
            launch(f.sys().join("msiexec.exe"), "/x {A}")
        );
        let cmd = f.root.path().join(r"Program Files\App\b.cmd");
        std::fs::write(&cmd, b"").unwrap();
        assert_eq!(f.parse(&cmd.display().to_string()), launch(cmd, ""));
        // Extra spaces between arguments are kept, the gap after the
        // program is not.
        assert_eq!(
            f.parse(&format!("{}   /S  /x ", u.display())),
            launch(u, "/S  /x")
        );
    }

    #[test]
    fn changed_uninstaller_needs_another_review() {
        let source = &SOURCES[0];
        let mut entry = Entry {
            name: "Test".into(),
            uninstall_string: "old.exe".into(),
            ..Default::default()
        };
        let before = make_id(source, "Example", &entry);
        entry.uninstall_string = "new.exe".into();
        assert_ne!(make_id(source, "Example", &entry), before);
    }

    #[test]
    fn real_list_is_sorted() {
        let progs = list();
        for w in progs.windows(2) {
            assert!(w[0].name.to_lowercase() <= w[1].name.to_lowercase());
        }
        eprintln!("PROGRAMS count={}", progs.len());
    }

    #[test]
    fn unknown_id_is_not_found() {
        // Never reaches an uninstaller: the id matches nothing.
        assert!(matches!(
            uninstall("hkcu|no-such-program-xyz"),
            Err(Error::NotFound(_))
        ));
    }
}
