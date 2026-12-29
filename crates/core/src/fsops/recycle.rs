//! Only request moves to the Recycle Bin. The caller keeps the checked file open.
use std::io;
use std::os::windows::ffi::OsStrExt;
use std::path::Path;
use std::sync::{
    atomic::{AtomicBool, Ordering},
    Arc,
};
use windows::Win32::{
    Foundation::{E_ABORT, HANDLE},
    Storage::FileSystem::VOLUME_NAME_GUID,
    System::Com::{
        CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_INPROC_SERVER,
        COINIT_APARTMENTTHREADED,
    },
    UI::Shell::{
        FileOperation, IFileOperation, IFileOperationProgressSink, IFileOperationProgressSink_Impl,
        IShellItem, SHCreateItemFromParsingName, FOFX_EARLYFAILURE, FOFX_RECYCLEONDELETE,
        FOF_NO_CONNECTED_ELEMENTS, FOF_NO_UI, FOF_WANTNUKEWARNING, TSF_DELETE_RECYCLE_IF_POSSIBLE,
    },
};
use windows_core::{implement, Ref, Result, HRESULT, PCWSTR};
use winreg::{enums::KEY_QUERY_VALUE, HKCU};

const UNVERIFIED: &str = "Could not check the Recycle Bin settings for this drive";
const DISABLED: &str = "The Recycle Bin is switched off for this drive";
const TOO_LARGE: &str = "This file is too large for the Recycle Bin on this drive";

fn volume_id(path: &str) -> Option<&str> {
    let (id, _) = path.strip_prefix(r"\\?\Volume")?.split_once('\\')?;
    let guid = id.strip_prefix('{')?.strip_suffix('}')?;
    (guid.len() == 36
        && guid.bytes().enumerate().all(|(i, b)| match i {
            8 | 13 | 18 | 23 => b == b'-',
            _ => b.is_ascii_hexdigit(),
        }))
    .then_some(id)
}

fn setting<T>(result: io::Result<T>) -> std::result::Result<Option<T>, &'static str> {
    match result {
        Ok(value) => Ok(Some(value)),
        Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(_) => Err(UNVERIFIED),
    }
}

fn check_limits(
    bytes: u64,
    disabled: Option<u32>,
    capacity_mb: Option<u32>,
) -> std::result::Result<(), &'static str> {
    if disabled.unwrap_or(0) != 0 || capacity_mb == Some(0) {
        return Err(DISABLED);
    }
    if capacity_mb.is_some_and(|mb| bytes > u64::from(mb) * 1024 * 1024) {
        return Err(TOO_LARGE);
    }
    Ok(())
}

/// Windows can offer permanent deletion for an oversized file before a
/// callback can veto it. Check explicit limits against the open file's own
/// volume. Missing overrides leave Windows defaults in effect. This cannot
/// predict free space or policy changes, so keep the shell checks too.
pub(super) fn check_bin(handle: HANDLE, bytes: u64) -> std::result::Result<(), &'static str> {
    let path = super::handle_path(handle, VOLUME_NAME_GUID).map_err(|_| UNVERIFIED)?;
    let path = path.to_string_lossy();
    let id = volume_id(&path).ok_or(UNVERIFIED)?;
    let key = format!(r"Software\Microsoft\Windows\CurrentVersion\Explorer\BitBucket\Volume\{id}");
    let Some(key) = setting(HKCU.open_subkey_with_flags(key, KEY_QUERY_VALUE))? else {
        return Ok(());
    };
    check_limits(
        bytes,
        setting(key.get_value("NukeOnDelete"))?,
        setting(key.get_value("MaxCapacity"))?,
    )
}

fn permit_recycle(flags: u32) -> Result<()> {
    if flags & TSF_DELETE_RECYCLE_IF_POSSIBLE.0 as u32 == 0 {
        return Err(E_ABORT.into());
    }
    Ok(())
}

struct Apartment;
impl Drop for Apartment {
    fn drop(&mut self) {
        // SAFETY: one matching successful CoInitializeEx on this thread.
        unsafe { CoUninitialize() };
    }
}

pub(super) fn move_to_bin(path: &Path) -> Result<()> {
    let wide: Vec<_> = path.as_os_str().encode_wide().chain([0]).collect();
    // SAFETY: the owned buffer is NUL-terminated and lives through the call.
    // All shell objects are released before the apartment guard on this thread.
    unsafe {
        CoInitializeEx(None, COINIT_APARTMENTTHREADED).ok()?;
        let _apartment = Apartment;
        let op: IFileOperation = CoCreateInstance(&FileOperation, None, CLSCTX_INPROC_SERVER)?;
        op.SetOperationFlags(
            FOFX_RECYCLEONDELETE
                | FOF_NO_UI
                | FOFX_EARLYFAILURE
                | FOF_NO_CONNECTED_ELEMENTS
                | FOF_WANTNUKEWARNING,
        )?;
        let item: IShellItem = SHCreateItemFromParsingName(PCWSTR(wide.as_ptr()), None)?;
        let confirmed = Arc::new(AtomicBool::new(false));
        let sink: IFileOperationProgressSink = RecycleOnly {
            confirmed: confirmed.clone(),
        }
        .into();
        op.DeleteItem(&item, &sink)?;
        op.PerformOperations()?;
        if op.GetAnyOperationsAborted()?.as_bool() || !confirmed.load(Ordering::Acquire) {
            return Err(E_ABORT.into());
        }
        Ok(())
    }
}

#[implement(IFileOperationProgressSink)]
struct RecycleOnly {
    confirmed: Arc<AtomicBool>,
}

// Only delete callbacks are relevant. PreDeleteItem can veto a permanent
// operation. PostDeleteItem must supply the new shell item for a receipt.
#[allow(non_snake_case)]
impl IFileOperationProgressSink_Impl for RecycleOnly_Impl {
    fn StartOperations(&self) -> Result<()> {
        Ok(())
    }
    fn FinishOperations(&self, _hrresult: HRESULT) -> Result<()> {
        Ok(())
    }
    fn PreRenameItem(
        &self,
        _dwflags: u32,
        _psiitem: Ref<IShellItem>,
        _psznewname: &PCWSTR,
    ) -> Result<()> {
        Ok(())
    }
    fn PostRenameItem(
        &self,
        _dwflags: u32,
        _psiitem: Ref<IShellItem>,
        _psznewname: &PCWSTR,
        _hrrename: HRESULT,
        _psinewlycreated: Ref<IShellItem>,
    ) -> Result<()> {
        Ok(())
    }
    fn PreMoveItem(
        &self,
        _dwflags: u32,
        _psiitem: Ref<IShellItem>,
        _psidestinationfolder: Ref<IShellItem>,
        _psznewname: &PCWSTR,
    ) -> Result<()> {
        Ok(())
    }
    fn PostMoveItem(
        &self,
        _dwflags: u32,
        _psiitem: Ref<IShellItem>,
        _psidestinationfolder: Ref<IShellItem>,
        _psznewname: &PCWSTR,
        _hrmove: HRESULT,
        _psinewlycreated: Ref<IShellItem>,
    ) -> Result<()> {
        Ok(())
    }
    fn PreCopyItem(
        &self,
        _dwflags: u32,
        _psiitem: Ref<IShellItem>,
        _psidestinationfolder: Ref<IShellItem>,
        _psznewname: &PCWSTR,
    ) -> Result<()> {
        Ok(())
    }
    fn PostCopyItem(
        &self,
        _dwflags: u32,
        _psiitem: Ref<IShellItem>,
        _psidestinationfolder: Ref<IShellItem>,
        _psznewname: &PCWSTR,
        _hrcopy: HRESULT,
        _psinewlycreated: Ref<IShellItem>,
    ) -> Result<()> {
        Ok(())
    }
    fn PreDeleteItem(&self, dwflags: u32, _psiitem: Ref<IShellItem>) -> Result<()> {
        permit_recycle(dwflags)
    }
    fn PostDeleteItem(
        &self,
        _dwflags: u32,
        _psiitem: Ref<IShellItem>,
        hrdelete: HRESULT,
        psinewlycreated: Ref<IShellItem>,
    ) -> Result<()> {
        hrdelete.ok()?;
        if psinewlycreated.is_null() {
            return Err(E_ABORT.into());
        }
        self.confirmed.store(true, Ordering::Release);
        Ok(())
    }
    fn PreNewItem(
        &self,
        _dwflags: u32,
        _psidestinationfolder: Ref<IShellItem>,
        _psznewname: &PCWSTR,
    ) -> Result<()> {
        Ok(())
    }
    fn PostNewItem(
        &self,
        _dwflags: u32,
        _psidestinationfolder: Ref<IShellItem>,
        _psznewname: &PCWSTR,
        _psztemplatename: &PCWSTR,
        _dwfileattributes: u32,
        _hrnew: HRESULT,
        _psinewitem: Ref<IShellItem>,
    ) -> Result<()> {
        Ok(())
    }
    fn UpdateProgress(&self, _iworktotal: u32, _iworksofar: u32) -> Result<()> {
        Ok(())
    }
    fn ResetTimer(&self) -> Result<()> {
        Ok(())
    }
    fn PauseTimer(&self) -> Result<()> {
        Ok(())
    }
    fn ResumeTimer(&self) -> Result<()> {
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn veto_delete_callbacks_without_the_recycle_flag() {
        let recycle = TSF_DELETE_RECYCLE_IF_POSSIBLE.0 as u32;
        assert!(permit_recycle(0).is_err());
        assert!(permit_recycle(!recycle).is_err());
        assert!(permit_recycle(recycle).is_ok());
        assert!(permit_recycle(recycle | 1).is_ok());
    }

    #[test]
    fn bin_uses_only_the_guid_from_the_resolved_volume() {
        let id = "{41a39d07-b404-4eba-97db-02e9a51bee34}";
        assert_eq!(volume_id(&format!(r"\\?\Volume{id}\data\file")), Some(id));
        assert_eq!(volume_id(&format!(r"\\server\Volume{id}\data")), None);
        assert_eq!(volume_id(r"\\?\Volume{not-a-guid}\data"), None);
        assert_eq!(volume_id(r"C:\data"), None);
    }

    #[test]
    fn bin_limits_refuse_disabled_and_oversized_moves() {
        const MB: u64 = 1024 * 1024;
        assert_eq!(check_limits(200 * MB, Some(1), None), Err(DISABLED));
        assert_eq!(check_limits(0, None, Some(0)), Err(DISABLED));
        assert_eq!(check_limits(55 * MB, Some(0), Some(1)), Err(TOO_LARGE));
        assert_eq!(check_limits(MB + 1, None, Some(1)), Err(TOO_LARGE));
        assert!(check_limits(MB, Some(0), Some(1)).is_ok());
        assert!(check_limits(5_000 * MB, None, Some(6_000)).is_ok());
        assert!(check_limits(MB, None, None).is_ok());
    }

    #[test]
    fn bin_settings_distinguish_absent_and_unreadable_overrides() {
        assert_eq!(setting(Ok(1)), Ok(Some(1)));
        assert_eq!(
            setting::<u32>(Err(io::ErrorKind::NotFound.into())),
            Ok(None)
        );
        for kind in [io::ErrorKind::PermissionDenied, io::ErrorKind::InvalidData] {
            assert_eq!(setting::<u32>(Err(kind.into())), Err(UNVERIFIED));
        }
    }
}
