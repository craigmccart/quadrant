//! One pinned, optional data file. The engine is compiled into Quadrant.
//! The inference path never makes a network request or executes a tool.

use std::fs::{File, OpenOptions};
use std::io::{self, Read};
use std::os::windows::fs::{MetadataExt, OpenOptionsExt};
use std::path::{Path, PathBuf};
use std::sync::{Mutex, MutexGuard};

use serde::Serialize;
use sha2::{Digest, Sha256};
use windows::Win32::Storage::FileSystem::{
    FILE_FLAG_BACKUP_SEMANTICS, FILE_FLAG_OPEN_NO_RECALL, FILE_FLAG_OPEN_REPARSE_POINT,
    FILE_LIST_DIRECTORY, FILE_SHARE_READ, FILE_SHARE_WRITE,
};

use crate::{elevation, fsops, Ctx, Error, Result};

mod engine;
mod store;
mod transfer;

#[derive(Clone, Copy)]
struct Model {
    name: &'static str,
    repo: &'static str,
    revision: &'static str,
    file: &'static str,
    bytes: u64,
    sha256: &'static str,
}

const SMALL: Model = Model {
    name: "Qwen2.5 0.5B Instruct Q4_K_M",
    repo: "Qwen2.5-0.5B-Instruct-GGUF",
    revision: "9217f5db79a29953eb74d5343926648285ec7e67",
    file: "qwen2.5-0.5b-instruct-q4_k_m.gguf",
    bytes: 491_400_032,
    sha256: "74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db",
};

#[cfg(feature = "local-ai-bench")]
const LARGE: Model = Model {
    name: "Qwen2.5 1.5B Instruct Q4_K_M",
    repo: "Qwen2.5-1.5B-Instruct-GGUF",
    revision: "91cad51170dc346986eccefdc2dd33a9da36ead9",
    file: "qwen2.5-1.5b-instruct-q4_k_m.gguf",
    bytes: 1_117_320_736,
    sha256: "6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e",
};
const SELECTED: Model = SMALL;
static ACTIVE: Mutex<()> = Mutex::new(());

#[derive(Serialize, Debug)]
#[serde(rename_all = "camelCase")]
pub struct ModelStatus {
    pub installed: bool,
    pub available: bool,
    pub model: String,
    pub bytes: u64,
    pub source: String,
    pub free_bytes: Option<u64>,
    pub verified: bool,
}

fn check(ctx: &Ctx) -> Result<()> {
    if ctx.cancelled() {
        return Err(Error::Cancelled);
    }
    Ok(())
}

fn start() -> Result<MutexGuard<'static, ()>> {
    start_with_rights(elevation::query())
}

fn start_with_rights(rights: elevation::Elevation) -> Result<MutexGuard<'static, ()>> {
    if rights.for_security() {
        return Err(Error::refused(
            "Open Quadrant with standard rights to use local AI.",
        ));
    }
    ACTIVE
        .try_lock()
        .map_err(|_| Error::msg("Another local AI request is still running."))
}

/// Resolve the actual per-user known folder, never an environment override.
pub(crate) fn model_dir() -> Result<PathBuf> {
    use windows::Win32::System::Com::CoTaskMemFree;
    use windows::Win32::UI::Shell::{
        FOLDERID_LocalAppData, SHGetKnownFolderPath, KF_FLAG_DONT_VERIFY,
    };
    // SAFETY: The folder ID is static. Windows allocates a NUL-terminated
    // string on success which we copy, then release even on decoding error.
    let path = unsafe {
        let raw = SHGetKnownFolderPath(&FOLDERID_LocalAppData, KF_FLAG_DONT_VERIFY, None)
            .map_err(|_| safe_path())?;
        let value = raw.to_string();
        CoTaskMemFree(Some(raw.0.cast()));
        value
    }
    .map_err(|_| safe_path())?;
    Ok(PathBuf::from(path).join(r"Quadrant\models"))
}

fn safe_path() -> Error {
    Error::refused("The AI model needs a local folder without links.")
}

/// Keep directory handles open without delete sharing while the native
/// library reopens a verified file by name. Refuse links at every level.
fn hold_directories(folder: &Path) -> Result<Vec<File>> {
    let mut handles = Vec::new();
    if !matches!(folder.components().next(), Some(std::path::Component::Prefix(p))
        if matches!(p.kind(), std::path::Prefix::Disk(_) | std::path::Prefix::VerbatimDisk(_)))
        || fsops::path_key(folder).is_none()
    {
        return Err(safe_path());
    }
    let mut ancestors = folder.ancestors().collect::<Vec<_>>().into_iter().rev();
    if !ancestors.next().is_some_and(store::local_drive) {
        return Err(safe_path());
    }
    for dir in ancestors {
        let handle = OpenOptions::new()
            .access_mode(FILE_LIST_DIRECTORY.0)
            .share_mode((FILE_SHARE_READ | FILE_SHARE_WRITE).0)
            .custom_flags(
                (FILE_FLAG_OPEN_REPARSE_POINT
                    | FILE_FLAG_BACKUP_SEMANTICS
                    | FILE_FLAG_OPEN_NO_RECALL)
                    .0,
            )
            .open(dir)?;
        let meta = handle.metadata()?;
        if !meta.is_dir()
            || fsops::is_reparse(meta.file_attributes())
            || fsops::is_cloud_placeholder(meta.file_attributes())
        {
            return Err(safe_path());
        }
        handles.push(handle);
    }
    Ok(handles)
}

fn open_model(path: &Path) -> Result<File> {
    let file = OpenOptions::new()
        .read(true)
        .share_mode(FILE_SHARE_READ.0)
        .custom_flags((FILE_FLAG_OPEN_REPARSE_POINT | FILE_FLAG_OPEN_NO_RECALL).0)
        .open(path)?;
    store::plain_file(&file)?;
    Ok(file)
}

fn verify(file: &mut File, model: Model, ctx: &Ctx) -> Result<bool> {
    if file.metadata()?.len() != model.bytes {
        return Ok(false);
    }
    let mut hasher = Sha256::new();
    let mut buf = vec![0; 256 * 1024];
    loop {
        check(ctx)?;
        let n = file.read(&mut buf)?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(matches_hash(hasher, model))
}

fn matches_hash(hasher: Sha256, model: Model) -> bool {
    let bytes: [u8; 32] = hasher.finalize().into();
    let mut hex = String::with_capacity(64);
    for b in bytes {
        use std::fmt::Write;
        let _ = write!(hex, "{b:02x}");
    }
    hex == model.sha256
}

fn describe(
    model: Model,
    available: bool,
    free_bytes: Option<u64>,
    state: Option<bool>,
) -> ModelStatus {
    ModelStatus {
        installed: state.is_some(),
        available,
        model: model.name.to_owned(),
        bytes: model.bytes,
        source: "Qwen on Hugging Face".into(),
        free_bytes,
        verified: state == Some(true),
    }
}

fn inspect(dir: &Path, model: Model, ctx: &Ctx) -> Result<ModelStatus> {
    let base = dir.parent().and_then(Path::parent).ok_or_else(safe_path)?;
    let _base = hold_directories(base)?;
    let state = match hold_directories(dir) {
        Err(Error::Io(e)) if e.kind() == io::ErrorKind::NotFound => None,
        Err(e) => return Err(e),
        Ok(_dirs) => store::inspect(&dir.join(model.file), model, ctx)?,
    };
    Ok(describe(
        model,
        engine::supported(),
        store::free(base),
        state,
    ))
}

/// Offline. Does not create folders, download files or load native code.
pub fn status() -> Result<ModelStatus> {
    let rights = elevation::query();
    if rights.for_security() {
        return Ok(describe(SELECTED, false, None, None));
    }
    let _guard = start_with_rights(rights)?;
    inspect(&model_dir()?, SELECTED, &Ctx::none())
}

/// Explicit opt-in only. No URL, file name or destination comes from the caller.
pub fn download(ctx: &Ctx) -> Result<ModelStatus> {
    let _guard = start()?;
    if !engine::supported() {
        return Err(Error::msg(
            "The local model needs a compatible x64 processor with AVX2.",
        ));
    }
    let dir = model_dir()?;
    store::install(&dir, SELECTED, ctx, |file| {
        transfer::download(SELECTED, file, ctx)
    })?;
    ctx.status("Checking the saved model");
    inspect(&dir, SELECTED, &Ctx::none())
}

pub fn remove() -> Result<ModelStatus> {
    let _guard = start()?;
    let dir = model_dir()?;
    store::remove(&dir, SELECTED)?;
    inspect(&dir, SELECTED, &Ctx::none())
}

fn run(dir: &Path, model: Model, prompt: &str, ctx: &Ctx) -> Result<String> {
    check(ctx)?;
    let _dirs = hold_directories(dir)?;
    let path = dir.join(model.file);
    let mut file = open_model(&path)?;
    ctx.status("Checking the local model");
    if !verify(&mut file, model, ctx)? {
        return Err(Error::refused(
            "The model did not pass verification. Download it again in Settings.",
        ));
    }
    engine::predict(&path, model.bytes, prompt, ctx)
}

pub fn infer(prompt: &str, ctx: &Ctx) -> Result<String> {
    let _guard = start()?;
    let dir = model_dir()?;
    run(&dir, SELECTED, prompt, ctx)
}

/// Only the offline evaluation tool can use the two test files.
#[cfg(feature = "local-ai-bench")]
pub fn benchmark_infer(model: &str, prompt: &str, ctx: &Ctx) -> Result<String> {
    let _guard = start()?;
    let spec = match model {
        "0.5B" => SMALL,
        "1.5B" => LARGE,
        _ => return Err(Error::refused("Unknown evaluation model.")),
    };
    let dir = Path::new(env!("CARGO_MANIFEST_DIR"))
        .parent()
        .and_then(Path::parent)
        .ok_or_else(safe_path)?
        .join("target/local-ai");
    run(&dir, spec, prompt, ctx)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::fs;
    use std::io::Write;
    use std::sync::atomic::{AtomicBool, Ordering};

    pub(super) const FIXTURE: Model = Model {
        file: "fixture.gguf",
        bytes: 3,
        sha256: "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        ..SELECTED
    };

    #[test]
    fn elevated_or_unknown_rights_cannot_start_an_operation() {
        use elevation::Elevation;
        for rights in [Elevation::Elevated, Elevation::Unknown] {
            assert!(matches!(start_with_rights(rights), Err(Error::Refused(_))));
        }
    }

    #[test]
    fn lifecycle_checks_bytes_and_never_replaces_an_existing_file() {
        let base = tempfile::tempdir().unwrap();
        let dir = base.path().join("Quadrant/models");
        let path = dir.join(FIXTURE.file);
        let ctx = &Ctx::none();
        assert!(!inspect(&dir, FIXTURE, ctx).unwrap().installed);
        assert!(!dir.exists());
        store::install(&dir, FIXTURE, ctx, |file| Ok(file.write_all(b"abc")?)).unwrap();
        assert!(inspect(&dir, FIXTURE, ctx).unwrap().verified);
        store::install(&dir, FIXTURE, ctx, |_| panic!("no second download")).unwrap();
        fs::write(&path, b"bad").unwrap();
        let damaged = inspect(&dir, FIXTURE, ctx).unwrap();
        assert!(damaged.installed && !damaged.verified);
        assert!(store::install(&dir, FIXTURE, ctx, |_| panic!("no overwrite")).is_err());
        assert!(run(&dir, FIXTURE, "never load", ctx).is_err());
        fs::write(dir.join("unrelated"), "keep").unwrap();
        store::remove(&dir, FIXTURE).unwrap();
        assert!(!path.exists());
        assert_eq!(fs::read(dir.join("unrelated")).unwrap(), b"keep");
    }

    #[test]
    fn cancel_and_failure_discard_partial_files() {
        let base = tempfile::tempdir().unwrap();
        let dir = base.path().join("Quadrant/models");
        let flag = AtomicBool::new(false);
        let ctx = Ctx::new(&|_| {}, &flag);
        let result = store::install(&dir, FIXTURE, &ctx, |file| {
            file.write_all(b"ab")?;
            flag.store(true, Ordering::Relaxed);
            Ok(())
        });
        assert!(matches!(result, Err(Error::Cancelled)));
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 0);
        let temp = dir.join("fixture.gguf.part");
        fs::write(&temp, b"interrupted").unwrap();
        assert!(
            store::install(&dir, FIXTURE, &Ctx::none(), |_| Err(Error::msg("offline"))).is_err()
        );
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 0);
    }

    #[test]
    fn no_overwrite_if_a_file_appears_during_download() {
        let base = tempfile::tempdir().unwrap();
        let dir = base.path().join("Quadrant/models");
        let path = dir.join(FIXTURE.file);
        let result = store::install(&dir, FIXTURE, &Ctx::none(), |file| {
            file.write_all(b"abc")?;
            fs::write(&path, b"keep")?;
            Ok(())
        });
        assert!(result.is_err());
        assert_eq!(fs::read(path).unwrap(), b"keep");
        assert_eq!(fs::read_dir(dir).unwrap().count(), 1);
    }

    #[test]
    fn lock_verified_bytes_and_parent_for_the_native_reader() {
        let base = tempfile::tempdir().unwrap();
        let dir = base.path().join("Quadrant/models");
        let path = dir.join(FIXTURE.file);
        fs::create_dir_all(&dir).unwrap();
        fs::write(&path, b"abc").unwrap();
        let _dirs = hold_directories(&dir).unwrap();
        assert!(fs::rename(&dir, base.path().join("other")).is_err());
        let mut file = open_model(&path).unwrap();
        assert!(verify(&mut file, FIXTURE, &Ctx::none()).unwrap());
        assert!(fs::write(&path, b"bad").is_err());
        assert!(fs::remove_file(&path).is_err());
        assert_eq!(fs::read(&path).unwrap(), b"abc");
    }

    #[test]
    fn linked_file_and_remote_path_are_refused() {
        let base = tempfile::tempdir().unwrap();
        let dir = base.path().join("Quadrant/models");
        fs::create_dir_all(&dir).unwrap();
        let original = base.path().join("other");
        fs::write(&original, b"abc").unwrap();
        let dest = dir.join(FIXTURE.file);
        fs::hard_link(&original, &dest).unwrap();
        assert!(inspect(&dir, FIXTURE, &Ctx::none()).is_err());
        assert!(store::remove(&dir, FIXTURE).is_err());
        assert_eq!(fs::read(&original).unwrap(), b"abc");
        assert!(hold_directories(Path::new(r"\\server\share")).is_err());
        fs::remove_file(&dest).unwrap();
        if std::os::windows::fs::symlink_file(&original, &dest).is_ok() {
            assert!(inspect(&dir, FIXTURE, &Ctx::none()).is_err());
            assert!(store::remove(&dir, FIXTURE).is_err());
            assert_eq!(fs::read(&original).unwrap(), b"abc");
        }
        let alias = base.path().join("alias");
        if std::os::windows::fs::symlink_dir(&dir, &alias).is_ok() {
            assert!(hold_directories(&alias).is_err());
            assert!(store::remove(&alias, FIXTURE).is_err());
        }
    }

    #[cfg(feature = "local-ai-bench")]
    #[test]
    #[ignore = "Contacts Hugging Face. Requires explicit approval for the pinned model download."]
    fn real_download_and_removal_in_disposable_workspace() {
        let _guard = start().unwrap();
        let target = Path::new(env!("CARGO_MANIFEST_DIR"))
            .parent()
            .unwrap()
            .parent()
            .unwrap()
            .join("target/local-ai");
        fs::create_dir_all(&target).unwrap();
        let scratch = tempfile::tempdir_in(target).unwrap();
        let dir = scratch.path().join("Quadrant/models");
        let ctx = &Ctx::none();
        let start = std::time::Instant::now();
        store::install(&dir, SELECTED, ctx, |file| {
            transfer::download(SELECTED, file, ctx)
        })
        .unwrap();
        assert!(inspect(&dir, SELECTED, ctx).unwrap().verified);
        println!(
            "Downloaded and verified {} bytes in {:?}",
            SELECTED.bytes,
            start.elapsed()
        );
        let answer = run(
            &dir,
            SELECTED,
            "Topics: memory, activity, startup. What is using RAM?",
            ctx,
        )
        .unwrap();
        assert!(matches!(answer.as_bytes(), [b'A'..=b'S']));
        store::remove(&dir, SELECTED).unwrap();
        assert!(!inspect(&dir, SELECTED, ctx).unwrap().installed);
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 0);
    }
}

#[cfg(all(test, feature = "local-ai-bench"))]
#[test]
#[ignore = "Requires both pinned test models in target/local-ai"]
fn offline_classification() {
    for model in ["0.5B", "1.5B"] {
        let start = std::time::Instant::now();
        let answer = benchmark_infer(
            model,
            "Topics: memory, activity, startup. What is using my RAM?",
            &Ctx::none(),
        )
        .unwrap();
        println!("{model}: {answer} in {:?}", start.elapsed());
        // This checks the engine's output boundary. Conversation-level
        // accuracy is exercised separately by the assistant test corpus.
        assert!(matches!(answer.as_bytes(), [b'A'..=b'S']));
    }
}
