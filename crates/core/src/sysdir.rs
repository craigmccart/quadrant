//! Full paths to the Windows programs Quadrant starts.
//!
//! A program started by bare name is looked for in the folder Quadrant.exe
//! sits in before anywhere else. Quadrant is portable and often runs
//! elevated, so a file planted beside it could run with administrator rights.
//! Every helper program is therefore started by its full path in the real
//! System or Windows folder. Those folders come from the Windows API, never
//! from environment variables such as `%SystemRoot%` or `%windir%`, which any
//! program can set.

use std::ffi::OsString;
use std::os::windows::ffi::OsStringExt;
use std::os::windows::process::CommandExt;
use std::path::{Path, PathBuf};
use std::process::Command;

use windows::Win32::System::SystemInformation::{GetSystemDirectoryW, GetSystemWindowsDirectoryW};

use crate::{Error, Result};

/// `CREATE_NO_WINDOW`: stops a console window flashing up when we run a
/// command-line tool such as `schtasks`.
const CREATE_NO_WINDOW: u32 = 0x0800_0000;

/// Call one of the "get a folder" APIs, growing the buffer if it is too small.
/// Each takes a buffer and returns the length written (without the NUL), or
/// the size needed (with the NUL) when the buffer is too small, or 0 on error.
fn folder_from_api(get: impl Fn(&mut [u16]) -> u32) -> Result<PathBuf> {
    let mut buf = vec![0u16; 260];
    for _ in 0..3 {
        let n = get(&mut buf) as usize;
        if n == 0 {
            break;
        }
        if n < buf.len() {
            buf.truncate(n);
            let path = PathBuf::from(OsString::from_wide(&buf));
            if path.is_absolute() {
                return Ok(path);
            }
            break;
        }
        buf.resize(n, 0);
    }
    Err(Error::msg(
        "Windows did not say where its system folder is.",
    ))
}

/// The real System folder, usually `C:\Windows\System32`.
pub fn system_dir() -> Result<PathBuf> {
    // SAFETY: the slice is a live, writable buffer and Windows is told its
    // exact length, so it cannot write past the end.
    folder_from_api(|buf| unsafe { GetSystemDirectoryW(Some(buf)) })
}

/// The real Windows folder, usually `C:\Windows`. This is the shared one,
/// not the per-user folder `GetWindowsDirectoryW` can return on a terminal
/// server.
pub fn windows_dir() -> Result<PathBuf> {
    // SAFETY: as for `system_dir`: a live buffer with its exact length.
    folder_from_api(|buf| unsafe { GetSystemWindowsDirectoryW(Some(buf)) })
}

/// True for a plain file name such as `schtasks.exe`: not empty, no folder
/// separators, no drive colon, no `..`, nothing a path could hide behind.
pub fn is_plain_name(name: &str) -> bool {
    !name.is_empty()
        && name.trim() == name
        && !name.contains("..")
        && !name
            .chars()
            .any(|c| matches!(c, '\\' | '/' | ':' | '"' | '*' | '?' | '<' | '>' | '|') || c < ' ')
}

/// `base\name`, after checking `name` is a plain file name. Pure: does not
/// look at the disk, so tests can pass any folder.
pub fn join_tool(base: &Path, name: &str) -> Result<PathBuf> {
    if !is_plain_name(name) {
        return Err(Error::refused(format!(
            "{name} is not a plain program name."
        )));
    }
    Ok(base.join(name))
}

/// Full path to a program in the System folder, such as `schtasks.exe`.
pub fn system_tool(name: &str) -> Result<PathBuf> {
    join_tool(&system_dir()?, name)
}

/// Full path to File Explorer, in the Windows folder.
pub fn explorer() -> Result<PathBuf> {
    join_tool(&windows_dir()?, "explorer.exe")
}

/// Full path to Windows PowerShell 5.1, which ships with Windows.
pub fn powershell() -> Result<PathBuf> {
    let dir = system_dir()?.join(r"WindowsPowerShell\v1.0");
    join_tool(&dir, "powershell.exe")
}

/// A `Command` for a program given by full path that will not flash a
/// console window.
pub fn command(program: &Path) -> Command {
    let mut cmd = Command::new(program);
    cmd.creation_flags(CREATE_NO_WINDOW);
    cmd
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn folders_come_from_windows() {
        let sys = system_dir().unwrap();
        let win = windows_dir().unwrap();
        assert!(sys.is_absolute() && sys.is_dir(), "{}", sys.display());
        assert!(win.is_absolute() && win.is_dir(), "{}", win.display());
        assert!(
            sys.starts_with(&win),
            "System folder sits in the Windows folder"
        );
    }

    #[test]
    fn tools_are_full_paths_that_exist() {
        let sys = system_dir().unwrap();
        let win = windows_dir().unwrap();
        for name in ["schtasks.exe", "msiexec.exe"] {
            let p = system_tool(name).unwrap();
            assert!(p.is_absolute());
            assert_eq!(p.parent(), Some(sys.as_path()));
            assert!(p.is_file(), "{} is missing", p.display());
        }
        let e = explorer().unwrap();
        assert_eq!(e.parent(), Some(win.as_path()));
        assert!(e.is_file(), "{} is missing", e.display());
        let ps = powershell().unwrap();
        assert!(ps.starts_with(&sys));
        assert!(ps.is_file(), "{} is missing", ps.display());
    }

    #[test]
    fn refuses_names_that_are_not_plain() {
        let base = Path::new(r"C:\Base");
        for bad in [
            r"..\x.exe",
            r"a\b.exe",
            "a/b.exe",
            "C:x.exe",
            "",
            "..",
            " x.exe",
            "x\".exe",
            "*.exe",
        ] {
            assert!(
                matches!(join_tool(base, bad), Err(Error::Refused(_))),
                "{bad:?} should be refused"
            );
        }
        assert_eq!(
            join_tool(base, "schtasks.exe").unwrap(),
            PathBuf::from(r"C:\Base\schtasks.exe")
        );
    }

    #[test]
    fn joins_against_any_folder() {
        let dir = tempfile::tempdir().unwrap();
        std::fs::write(dir.path().join("tool.exe"), b"").unwrap();
        let p = join_tool(dir.path(), "tool.exe").unwrap();
        assert!(p.starts_with(dir.path()));
        assert!(p.is_file());
    }
}
