//! Administrator rights: do we have them, and asking for them.

use windows::core::PCWSTR;
use windows::Win32::Foundation::{CloseHandle, GetLastError, ERROR_CANCELLED, HANDLE};
use windows::Win32::Security::{GetTokenInformation, TokenElevation, TOKEN_ELEVATION, TOKEN_QUERY};
use windows::Win32::System::Threading::{GetCurrentProcess, OpenProcessToken};
use windows::Win32::UI::Shell::ShellExecuteW;
use windows::Win32::UI::WindowsAndMessaging::SW_SHOWNORMAL;

use crate::util::wide;
use crate::{Error, Result};

/// Whether this process runs elevated. `Unknown` when Windows would not say:
/// each reader below decides which way that falls.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Elevation {
    Elevated,
    NotElevated,
    Unknown,
}

impl Elevation {
    /// For display only (the overview, the "restart as administrator"
    /// offer). Unknown reads as not elevated: the worst case is offering a
    /// restart that is not needed.
    pub fn for_display(self) -> bool {
        matches!(self, Elevation::Elevated)
    }

    /// For safety decisions. Unknown reads as elevated, so a rule that
    /// refuses something while elevated also refuses it when we cannot tell.
    pub fn for_security(self) -> bool {
        !matches!(self, Elevation::NotElevated)
    }

    /// Map the token's `TokenIsElevated` value, or None if it could not be
    /// read, to a state.
    fn from_token(token_is_elevated: Option<u32>) -> Self {
        match token_is_elevated {
            None => Elevation::Unknown,
            Some(0) => Elevation::NotElevated,
            Some(_) => Elevation::Elevated,
        }
    }
}

/// True when this process is running elevated (as administrator). For
/// display only: if Windows will not say, this returns false. Safety
/// decisions must use `query().for_security()` instead.
pub fn is_elevated() -> bool {
    query().for_display()
}

/// Ask Windows whether this process is elevated.
pub fn query() -> Elevation {
    Elevation::from_token(token_is_elevated())
}

/// The token's `TokenIsElevated` value, or None if it could not be read.
fn token_is_elevated() -> Option<u32> {
    let mut token = HANDLE::default();
    // SAFETY: GetCurrentProcess returns a pseudo handle that needs no closing.
    // OpenProcessToken writes a real handle into `token`, which we close below.
    if unsafe { OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &mut token) }.is_err() {
        return None;
    }
    let mut elevation = TOKEN_ELEVATION::default();
    let mut returned = 0u32;
    // SAFETY: the buffer is a TOKEN_ELEVATION and we pass its exact size, so
    // Windows cannot write past it.
    let ok = unsafe {
        GetTokenInformation(
            token,
            TokenElevation,
            Some(&mut elevation as *mut TOKEN_ELEVATION as *mut _),
            std::mem::size_of::<TOKEN_ELEVATION>() as u32,
            &mut returned,
        )
    }
    .is_ok();
    // SAFETY: `token` came from OpenProcessToken above and is closed once.
    let _ = unsafe { CloseHandle(token) };
    ok.then_some(elevation.TokenIsElevated)
}

/// Start a second copy of this program elevated, through the normal Windows
/// UAC prompt. Returns Ok once the new copy has started: the caller should
/// then exit. `Error::Cancelled` if the user says no to the prompt.
pub fn relaunch_elevated() -> Result<()> {
    let exe = std::env::current_exe()?;
    let exe_w = wide(&exe.to_string_lossy());
    let verb = wide("runas");
    // SAFETY: both strings are NUL-terminated buffers that outlive the call.
    let result = unsafe {
        ShellExecuteW(
            None,
            PCWSTR(verb.as_ptr()),
            PCWSTR(exe_w.as_ptr()),
            PCWSTR::null(),
            PCWSTR::null(),
            SW_SHOWNORMAL,
        )
    };
    // ShellExecuteW returns a fake HINSTANCE: anything above 32 is success.
    if result.0 as usize > 32 {
        return Ok(());
    }
    // SAFETY: reads the calling thread's last error, no pointers involved.
    let err = unsafe { GetLastError() };
    if err == ERROR_CANCELLED {
        return Err(Error::Cancelled);
    }
    Err(Error::msg(format!(
        "Windows could not restart Quadrant as administrator (error {}).",
        err.0
    )))
}

#[cfg(test)]
mod tests {
    use super::Elevation;

    // relaunch_elevated is never called here: it would raise a UAC prompt.
    #[test]
    fn elevation_check_does_not_panic() {
        let _ = super::is_elevated();
        assert_eq!(super::query().for_display(), super::is_elevated());
    }

    #[test]
    fn maps_the_token_and_fails_the_right_way() {
        assert_eq!(Elevation::from_token(None), Elevation::Unknown);
        assert_eq!(Elevation::from_token(Some(0)), Elevation::NotElevated);
        assert_eq!(Elevation::from_token(Some(1)), Elevation::Elevated);

        // Display: unknown reads as not elevated.
        assert!(Elevation::Elevated.for_display());
        assert!(!Elevation::NotElevated.for_display());
        assert!(!Elevation::Unknown.for_display());

        // Safety: unknown reads as elevated.
        assert!(Elevation::Elevated.for_security());
        assert!(!Elevation::NotElevated.for_security());
        assert!(Elevation::Unknown.for_security());
    }
}
