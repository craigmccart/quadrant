//! Opening Windows' own pages and folders. Everything goes through a fixed
//! allowlist: the UI sends an id, never a URI or a command.

use std::path::{Path, PathBuf};

use windows::core::PCWSTR;
use windows::Win32::UI::Shell::ShellExecuteW;
use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;

use crate::elevation::{self, Elevation};
use crate::sysdir;
use crate::util::wide;
use crate::{Error, Result};

/// Ids accepted by `open_known`.
pub const KNOWN_PAGES: &[&str] = &[
    "windows-security",
    "firewall",
    "windows-update",
    "device-encryption",
    "uac",
    "remote-desktop",
    "installed-apps",
    "startup-apps",
    "storage",
    "task-scheduler",
    "startup-folder",
    "recycle-bin",
];

/// What an id opens.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Target {
    /// A URI (`ms-settings:`, `windowsdefender:`, `shell:`). The shell works
    /// out what handles it through the file associations, and those merge
    /// the per-user ones in `HKCU\Software\Classes` over the machine ones,
    /// even in an elevated process. Any program running as the user can
    /// change a per-user association, so URIs are only opened when Quadrant
    /// is not elevated. `name` is how the page is named in the message shown
    /// when it is not opened.
    Uri {
        uri: &'static str,
        name: &'static str,
    },
    /// A program in the real System folder, with an optional file from the
    /// System folder as its one argument. Both are used by full path, never
    /// by bare name, so nothing planted beside Quadrant.exe can stand in for
    /// them, and no association is looked up when started directly.
    Program {
        exe: &'static str,
        arg: Option<&'static str>,
    },
}

/// The fixed target for each id. The caller's string is only a lookup key.
fn target_for(id: &str) -> Option<Target> {
    let uri = |uri, name| Target::Uri { uri, name };
    Some(match id {
        "windows-security" => uri("windowsdefender:", "Windows Security"),
        "firewall" => uri(
            "windowsdefender://network/",
            "Firewall and network protection in Windows Security",
        ),
        "windows-update" => uri("ms-settings:windowsupdate", "Windows Update"),
        "device-encryption" => uri(
            "ms-settings:deviceencryption",
            "Device encryption in Windows Settings",
        ),
        "uac" => Target::Program {
            exe: "UserAccountControlSettings.exe",
            arg: None,
        },
        "remote-desktop" => uri(
            "ms-settings:remotedesktop",
            "Remote Desktop in Windows Settings",
        ),
        "installed-apps" => uri(
            "ms-settings:appsfeatures",
            "Installed apps in Windows Settings",
        ),
        "startup-apps" => uri(
            "ms-settings:startupapps",
            "Startup apps in Windows Settings",
        ),
        "storage" => uri("ms-settings:storagesense", "Storage in Windows Settings"),
        // mmc.exe with the snap-in file as its argument, never the .msc
        // opened by association.
        "task-scheduler" => Target::Program {
            exe: "mmc.exe",
            arg: Some("taskschd.msc"),
        },
        "startup-folder" => uri("shell:startup", "the Startup folder"),
        "recycle-bin" => uri("shell:RecycleBinFolder", "the Recycle Bin"),
        _ => return None,
    })
}

/// How a target will be opened. Decided by `plan`, carried out by `execute`.
#[derive(Debug, Clone, PartialEq, Eq)]
enum Plan {
    /// Through `ShellExecuteW`. Only ever planned when not elevated.
    Shell {
        file: String,
        params: Option<String>,
    },
    /// Started directly by full path with `CreateProcess`: no shell, no
    /// association lookup.
    Direct {
        program: PathBuf,
        args: Vec<PathBuf>,
    },
}

/// The message for a URI that is not opened because Quadrant is, or may
/// be, running as administrator.
fn refusal(name: &str, elevation: Elevation) -> String {
    let why = if elevation == Elevation::Elevated {
        "Quadrant is running as administrator"
    } else {
        "Quadrant could not confirm that it is running without administrator rights"
    };
    format!("{why}, so it does not open Windows pages for you. Open {name} yourself instead.")
}

/// Decide how to open a target. Pure apart from asking Windows where the
/// System folder is, so tests can cover every case without opening anything.
///
/// The rule: an elevated Quadrant, or one that cannot tell, never resolves a
/// per-user association. Programs are started directly; URIs are refused.
fn plan(target: Target, elevation: Elevation) -> Result<Plan> {
    let elevated_or_unknown = elevation.for_security();
    match target {
        Target::Uri { name, .. } if elevated_or_unknown => {
            Err(Error::refused(refusal(name, elevation)))
        }
        Target::Uri { uri, .. } => Ok(Plan::Shell {
            file: uri.to_string(),
            params: None,
        }),
        Target::Program { exe, arg } => {
            let program = sysdir::system_tool(exe)?;
            let args = match arg {
                Some(name) => vec![sysdir::system_tool(name)?],
                None => Vec::new(),
            };
            if elevated_or_unknown {
                Ok(Plan::Direct { program, args })
            } else {
                // Through the shell so a program that wants administrator
                // rights (mmc.exe) can raise the UAC prompt, which only the
                // shell can do. The program is a full path, so no association
                // is involved. System folder paths cannot contain a quote.
                let params = (!args.is_empty()).then(|| {
                    args.iter()
                        .map(|a| format!("\"{}\"", a.display()))
                        .collect::<Vec<_>>()
                        .join(" ")
                });
                Ok(Plan::Shell {
                    file: program.to_string_lossy().into_owned(),
                    params,
                })
            }
        }
    }
}

/// Carry out a plan.
fn execute(plan: Plan) -> Result<()> {
    match plan {
        Plan::Shell { file, params } => {
            let verb = wide("open");
            let file = wide(&file);
            let params = params.map(|p| wide(&p));
            let params_ptr = params
                .as_ref()
                .map_or(PCWSTR::null(), |p| PCWSTR(p.as_ptr()));
            // SAFETY: every string is a NUL-terminated buffer that outlives
            // the call, and a missing parameter string is passed as null.
            let result = unsafe {
                ShellExecuteW(
                    None,
                    PCWSTR(verb.as_ptr()),
                    PCWSTR(file.as_ptr()),
                    params_ptr,
                    PCWSTR::null(),
                    SW_SHOWNORMAL,
                )
            };
            // ShellExecuteW returns a fake HINSTANCE: anything above 32 is success.
            if result.0 as usize > 32 {
                Ok(())
            } else {
                Err(Error::msg("Windows could not open that page."))
            }
        }
        // Command::arg quotes each argument as needed, so a path with spaces
        // stays one argument.
        Plan::Direct { program, args } => sysdir::command(&program)
            .args(&args)
            .spawn()
            .map(|_| ())
            .map_err(|_| Error::msg("Windows could not open that page.")),
    }
}

/// Open a Windows settings page, tool or folder by id. Unknown ids are an
/// `Error::NotFound`. While elevated, or when Windows will not say, pages
/// opened through a URI are refused with `Error::Refused`.
pub fn open_known(id: &str) -> Result<()> {
    let target = target_for(id)
        .ok_or_else(|| Error::not_found("That Windows page is not one Quadrant knows."))?;
    execute(plan(target, elevation::query())?)
}

/// Check a path is safe to hand to File Explorer: absolute, existing, and
/// free of the quote character (which Windows paths cannot contain anyway).
fn validate_reveal_path(path: &Path) -> Result<PathBuf> {
    let text = path.to_string_lossy();
    if !path.is_absolute() || text.contains('"') {
        return Err(Error::not_found(format!(
            "{} is not a full path that exists",
            path.display()
        )));
    }
    if !path.exists() {
        return Err(Error::not_found(format!(
            "{} no longer exists",
            path.display()
        )));
    }
    Ok(path.to_path_buf())
}

/// The single argument for `explorer.exe`: `/select,"<path>"`.
fn select_arg(path: &Path) -> String {
    format!("/select,\"{}\"", path.display())
}

/// Show a file or folder in File Explorer, selected. The path must be
/// absolute and must exist.
pub fn reveal_in_explorer(path: &Path) -> Result<()> {
    let path = validate_reveal_path(path)?;
    // raw_arg passes the argument exactly as built (Explorer wants the quotes
    // after the comma). No shell is involved, and the path cannot contain a
    // quote, so it cannot break out of its argument. Explorer is started by
    // its full path in the real Windows folder, never by bare name.
    use std::os::windows::process::CommandExt;
    sysdir::command(&sysdir::explorer()?)
        .raw_arg(select_arg(&path))
        .spawn()
        .map(|_| ())
        .map_err(|_| Error::msg("Windows could not open File Explorer."))
}

#[cfg(test)]
mod tests {
    use super::*;

    // open_known and reveal_in_explorer are never called for real here: they
    // would open windows on the desktop.

    #[test]
    fn every_known_page_has_a_target() {
        for id in KNOWN_PAGES {
            assert!(target_for(id).is_some(), "{id} has no target");
        }
    }

    /// A full path that sits directly in the real System folder and exists.
    fn assert_in_system_dir(id: &str, path: &Path) {
        let sys = sysdir::system_dir().unwrap();
        assert!(path.is_absolute(), "{id}: {}", path.display());
        assert_eq!(
            path.parent(),
            Some(sys.as_path()),
            "{id}: {}",
            path.display()
        );
        assert!(path.is_file(), "{id}: {} is missing", path.display());
    }

    #[test]
    fn elevated_or_unknown_never_goes_through_the_shell() {
        for elevation in [Elevation::Elevated, Elevation::Unknown] {
            for id in KNOWN_PAGES {
                let target = target_for(id).unwrap();
                match (target, plan(target, elevation)) {
                    (Target::Uri { name, .. }, Err(Error::Refused(msg))) => {
                        assert!(msg.contains(name), "{id}: {msg}");
                    }
                    (Target::Program { .. }, Ok(Plan::Direct { program, args })) => {
                        assert_in_system_dir(id, &program);
                        for arg in &args {
                            assert_in_system_dir(id, arg);
                        }
                    }
                    (_, other) => panic!("{id} while {elevation:?} planned {other:?}"),
                }
            }
        }
    }

    #[test]
    fn programs_are_started_by_full_path_with_fixed_arguments() {
        let sys = sysdir::system_dir().unwrap();
        for elevation in [Elevation::Elevated, Elevation::Unknown] {
            assert_eq!(
                plan(target_for("task-scheduler").unwrap(), elevation).unwrap(),
                Plan::Direct {
                    program: sys.join("mmc.exe"),
                    args: vec![sys.join("taskschd.msc")],
                }
            );
            assert_eq!(
                plan(target_for("uac").unwrap(), elevation).unwrap(),
                Plan::Direct {
                    program: sys.join("UserAccountControlSettings.exe"),
                    args: Vec::new(),
                }
            );
        }
        let msc = sys.join("taskschd.msc");
        assert_eq!(
            plan(
                target_for("task-scheduler").unwrap(),
                Elevation::NotElevated
            )
            .unwrap(),
            Plan::Shell {
                file: sys.join("mmc.exe").to_string_lossy().into_owned(),
                params: Some(format!("\"{}\"", msc.display())),
            }
        );
    }

    #[test]
    fn not_elevated_uses_known_schemes_and_full_paths() {
        for id in KNOWN_PAGES {
            let target = target_for(id).unwrap();
            match (target, plan(target, Elevation::NotElevated).unwrap()) {
                (Target::Uri { uri, .. }, Plan::Shell { file, params }) => {
                    let scheme = uri.split(':').next().unwrap();
                    assert!(
                        matches!(scheme, "ms-settings" | "windowsdefender" | "shell"),
                        "{id} uses an unexpected URI {uri}"
                    );
                    assert_eq!(file, uri);
                    assert_eq!(params, None);
                }
                (Target::Program { arg, .. }, Plan::Shell { file, params }) => {
                    assert_in_system_dir(id, Path::new(&file));
                    assert_eq!(params.is_some(), arg.is_some(), "{id}");
                    if let Some(params) = params {
                        let inner = params
                            .strip_prefix('"')
                            .and_then(|p| p.strip_suffix('"'))
                            .unwrap();
                        assert_in_system_dir(id, Path::new(inner));
                    }
                }
                (_, other) => panic!("{id} planned {other:?}"),
            }
        }
    }

    #[test]
    fn refusal_says_why_in_each_state() {
        let elevated = refusal("Windows Update", Elevation::Elevated);
        assert!(elevated.contains("running as administrator"));
        assert!(elevated.contains("Open Windows Update yourself"));
        let unknown = refusal("the Recycle Bin", Elevation::Unknown);
        assert!(unknown.contains("could not confirm"));
        assert!(unknown.contains("Open the Recycle Bin yourself"));
    }

    #[test]
    fn unknown_ids_are_refused() {
        assert!(target_for("cmd.exe").is_none());
        assert!(target_for("ms-settings:windowsupdate").is_none());
        assert!(target_for("").is_none());
        assert!(target_for("Firewall").is_none());
        assert!(matches!(open_known("not-a-page"), Err(Error::NotFound(_))));
    }

    #[test]
    fn validates_reveal_paths() {
        let dir = tempfile::tempdir().unwrap();
        assert!(validate_reveal_path(dir.path()).is_ok());
        assert!(matches!(
            validate_reveal_path(Path::new(r"relative\thing")),
            Err(Error::NotFound(_))
        ));
        assert!(matches!(
            validate_reveal_path(&dir.path().join("missing.txt")),
            Err(Error::NotFound(_))
        ));
        assert!(validate_reveal_path(Path::new("C:\\a\"b")).is_err());
        assert!(matches!(
            reveal_in_explorer(Path::new("nope")),
            Err(Error::NotFound(_))
        ));
        assert_eq!(
            select_arg(Path::new(r"C:\A B\c.txt")),
            r#"/select,"C:\A B\c.txt""#
        );
    }
}
