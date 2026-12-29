//! The model lives in one per-user directory. No file names come from the
//! renderer. A partial file is never loaded, even after an interrupted install.

use std::fs::{self, File, OpenOptions};
use std::io;
use std::os::windows::ffi::OsStrExt;
use std::os::windows::fs::{MetadataExt, OpenOptionsExt};
use std::os::windows::io::AsRawHandle;
use std::path::Path;

use windows::core::PCWSTR;
use windows::Win32::Foundation::{GENERIC_WRITE, HANDLE};
use windows::Win32::Storage::FileSystem::{
    FileDispositionInfo, FileRenameInfo, GetDiskFreeSpaceExW, GetDriveTypeW,
    GetFileInformationByHandle, SetFileInformationByHandle, BY_HANDLE_FILE_INFORMATION, DELETE,
    FILE_DISPOSITION_INFO, FILE_FLAG_OPEN_REPARSE_POINT, FILE_READ_ATTRIBUTES, FILE_RENAME_INFO,
};

use super::{
    check, fsops, hold_directories, open_model, safe_path, verify, Ctx, Error, Model, Result,
};

pub(super) fn local_drive(root: &Path) -> bool {
    let wide = crate::util::wide(&root.to_string_lossy());
    // SAFETY: The drive root is NUL terminated and valid for the call.
    matches!(unsafe { GetDriveTypeW(PCWSTR(wide.as_ptr())) }, 2 | 3) // removable or fixed
}

pub(super) fn free(dir: &Path) -> Option<u64> {
    let mut bytes = 0;
    let wide = crate::util::wide(dir.to_str()?);
    // SAFETY: The NUL-terminated path and writable counter live for this call.
    unsafe { GetDiskFreeSpaceExW(PCWSTR(wide.as_ptr()), Some(&mut bytes), None, None) }
        .ok()
        .map(|_| bytes)
}

fn handle(file: &File) -> HANDLE {
    HANDLE(file.as_raw_handle())
}

pub(super) fn plain_file(file: &File) -> Result<()> {
    let meta = file.metadata()?;
    let attrs = meta.file_attributes();
    let mut raw = BY_HANDLE_FILE_INFORMATION::default();
    // SAFETY: The borrowed file remains open and raw is a writable buffer.
    unsafe { GetFileInformationByHandle(handle(file), &mut raw) }.map_err(|_| safe_path())?;
    if !meta.is_file()
        || raw.nNumberOfLinks != 1
        || fsops::is_reparse(attrs)
        || fsops::is_cloud_placeholder(attrs)
    {
        return Err(safe_path());
    }
    Ok(())
}

pub(super) fn inspect(path: &Path, model: Model, ctx: &Ctx) -> Result<Option<bool>> {
    match open_model(path) {
        Ok(mut file) => verify(&mut file, model, ctx).map(Some),
        Err(Error::Io(e)) if e.kind() == io::ErrorKind::NotFound => Ok(None),
        Err(e) => Err(e),
    }
}

fn erase(file: &File) -> Result<()> {
    let data = FILE_DISPOSITION_INFO { DeleteFile: true };
    // SAFETY: The exact handle we validated has DELETE access. The buffer
    // contains a fully initialised FILE_DISPOSITION_INFO of the stated size.
    unsafe {
        SetFileInformationByHandle(
            handle(file),
            FileDispositionInfo,
            std::ptr::from_ref(&data).cast(),
            std::mem::size_of_val(&data) as u32,
        )
    }
    .map_err(|_| Error::msg("Windows could not remove the local model."))
}

fn remove_file(path: &Path) -> Result<()> {
    let file = match OpenOptions::new()
        .access_mode(DELETE.0 | FILE_READ_ATTRIBUTES.0)
        .share_mode(0)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT.0)
        .open(path)
    {
        Ok(file) => file,
        Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(()),
        Err(e) => return Err(e.into()),
    };
    plain_file(&file)?;
    erase(&file)
}

pub(super) fn remove(dir: &Path, model: Model) -> Result<()> {
    let _dirs = match hold_directories(dir) {
        Err(Error::Io(e)) if e.kind() == io::ErrorKind::NotFound => return Ok(()),
        result => result?,
    };
    remove_file(&dir.join(format!("{}.part", model.file)))?;
    remove_file(&dir.join(model.file))
}

/// Rename by handle, never by two paths. Windows fails the operation if
/// anything has appeared at the destination since the initial check.
fn publish(file: &File, dest: &Path) -> Result<()> {
    let path: Vec<u16> = dest.as_os_str().encode_wide().collect();
    let path_bytes = std::mem::size_of_val(path.as_slice());
    let bytes = std::mem::size_of::<FILE_RENAME_INFO>() + path_bytes;
    let mut storage = vec![0usize; bytes.div_ceil(std::mem::size_of::<usize>())];
    let info = storage.as_mut_ptr().cast::<FILE_RENAME_INFO>();
    // SAFETY: usize storage has pointer alignment, enough for FILE_RENAME_INFO.
    // The allocation includes the entire UTF-16 tail. Zero initialisation
    // leaves RootDirectory null and ReplaceIfExists false.
    unsafe {
        (*info).FileNameLength = path_bytes as u32;
        let name = std::ptr::addr_of_mut!((*info).FileName).cast::<u16>();
        std::ptr::copy_nonoverlapping(path.as_ptr(), name, path.len());
        SetFileInformationByHandle(handle(file), FileRenameInfo, info.cast(), bytes as u32)
    }
    .map_err(|_| Error::msg("Windows could not save the model. Check the folder and try again."))
}

pub(super) fn install(
    dir: &Path,
    model: Model,
    ctx: &Ctx,
    fetch: impl FnOnce(&mut File) -> Result<()>,
) -> Result<()> {
    check(ctx)?;
    // Only create our two folders, after validating each parent.
    let parent = dir.parent().ok_or_else(safe_path)?;
    let _base = hold_directories(parent.parent().ok_or_else(safe_path)?)?;
    let mut guards = Vec::new();
    for folder in [parent, dir] {
        if let Err(e) = fs::create_dir(folder) {
            if e.kind() != io::ErrorKind::AlreadyExists {
                return Err(e.into());
            }
        }
        guards.extend(hold_directories(folder)?);
    }
    let dest = dir.join(model.file);
    match inspect(&dest, model, ctx)? {
        Some(true) => return Ok(()),
        Some(false) => {
            return Err(Error::refused(
                "Remove the damaged model in Settings before downloading again.",
            ))
        }
        None => (),
    }
    let temp = dir.join(format!("{}.part", model.file));
    remove_file(&temp)?;
    if free(dir).is_none_or(|n| n < model.bytes + (64 << 20)) {
        return Err(Error::msg(
            "Check free space on the drive before downloading the model.",
        ));
    }
    let mut file = OpenOptions::new()
        .write(true)
        .access_mode(GENERIC_WRITE.0 | DELETE.0 | FILE_READ_ATTRIBUTES.0)
        .share_mode(0)
        .custom_flags(FILE_FLAG_OPEN_REPARSE_POINT.0)
        .create_new(true)
        .open(&temp)?;
    let result = (|| {
        check(ctx)?;
        fetch(&mut file)?;
        check(ctx)?;
        file.sync_all()?;
        plain_file(&file)?;
        check(ctx)?;
        publish(&file, &dest)
    })();
    if result.is_err() {
        erase(&file)?;
    }
    result
}
