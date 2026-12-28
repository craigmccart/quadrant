//! CPU-only, short, greedy classification. No server, model tools or chat log.

use std::num::NonZeroU32;
use std::path::Path;
use std::sync::OnceLock;

use llama_cpp_2::{
    context::params::LlamaContextParams,
    llama_backend::LlamaBackend,
    llama_batch::LlamaBatch,
    model::{params::LlamaModelParams, LlamaModel},
};
use windows::Win32::System::SystemInformation::{GlobalMemoryStatusEx, MEMORYSTATUSEX};

use super::{check, Ctx, Error, Result};

const CONTEXT: usize = 1024;
const BATCH: usize = 64;

pub(super) fn supported() -> bool {
    #[cfg(target_arch = "x86_64")]
    {
        is_x86_feature_detected!("avx2")
            && is_x86_feature_detected!("fma")
            && is_x86_feature_detected!("f16c")
            && is_x86_feature_detected!("bmi2")
    }
    #[cfg(not(target_arch = "x86_64"))]
    {
        false
    }
}

fn has_memory(weights: u64) -> bool {
    let mut stats = MEMORYSTATUSEX {
        dwLength: std::mem::size_of::<MEMORYSTATUSEX>() as u32,
        ..Default::default()
    };
    // SAFETY: Windows receives an initialised buffer of the requested size.
    unsafe { GlobalMemoryStatusEx(&mut stats) }.is_ok()
        && stats.ullAvailPhys > weights + (1024 << 20)
        && stats.ullAvailPageFile > (512 << 20)
}

fn failed<E>(_: E) -> Error {
    Error::msg("The local model could not answer. You can still review the scan.")
}

pub(super) fn predict(path: &Path, bytes: u64, prompt: &str, ctx: &Ctx) -> Result<String> {
    if !supported() || !has_memory(bytes) {
        return Err(Error::msg(
            "The model needs a compatible processor and more free memory.",
        ));
    }
    if prompt.len() > 4096 || prompt.contains("<|") {
        return Err(Error::msg("Try a shorter question in plain text."));
    }
    check(ctx)?;
    ctx.status("Reading the question on this PC");
    static BACKEND: OnceLock<Option<LlamaBackend>> = OnceLock::new();
    let backend = BACKEND
        .get_or_init(|| {
            let mut b = LlamaBackend::init().ok()?;
            b.void_logs();
            Some(b)
        })
        .as_ref()
        .ok_or_else(|| failed(()))?;
    let params = LlamaModelParams::default()
        .with_n_gpu_layers(0)
        .with_use_mmap(true);
    let model = LlamaModel::load_from_file(backend, path, &params).map_err(failed)?;
    check(ctx)?;
    let input = format!("<|im_start|>system\nClassify the question. Output only the name of the single best topic.<|im_end|>\n<|im_start|>user\n{prompt}<|im_end|>\n<|im_start|>assistant\n");
    let vocab = model.vocab();
    let tokens = vocab.tokenize(input.as_bytes(), false, true);
    if tokens.is_empty() || tokens.len() >= CONTEXT {
        return Err(Error::msg("Try a shorter question."));
    }
    let threads = std::thread::available_parallelism().map_or(1, |n| n.get().clamp(1, 4)) as i32;
    let params = LlamaContextParams::default()
        .with_n_ctx(NonZeroU32::new(CONTEXT as u32))
        .with_n_batch(BATCH as u32)
        .with_n_threads(threads)
        .with_n_threads_batch(threads);
    let mut llm = model.new_context(backend, params).map_err(failed)?;
    let mut batch = LlamaBatch::new(BATCH, 1);
    let mut pos = 0;
    for chunk in tokens.chunks(BATCH) {
        check(ctx)?;
        batch.clear();
        for (i, token) in chunk.iter().enumerate() {
            batch
                .add(*token, pos, &[0], i + 1 == chunk.len())
                .map_err(failed)?;
            pos += 1;
        }
        llm.decode(&mut batch).map_err(failed)?;
    }
    check(ctx)?;
    // Only score the 19 labels in assistant.rs. Never decode arbitrary
    // model text. Derive token IDs from the verified model's vocabulary.
    let logits = llm.get_logits();
    let mut best = None;
    let mut score = f32::NEG_INFINITY;
    for (letter, aliases) in (b'A'..=b'S').zip(crate::assistant::LABELS) {
        for name in aliases.split('|') {
            let mut title = name.to_owned();
            title[..1].make_ascii_uppercase();
            for variant in [name, title.as_str()] {
                let tokens = vocab.tokenize(variant.as_bytes(), false, false);
                let id = tokens.first().ok_or_else(|| failed(()))?;
                let value = *logits.get(id.0 as usize).ok_or_else(|| failed(()))?;
                if value.is_finite() && value > score {
                    score = value;
                    best = Some(char::from(letter));
                }
            }
        }
    }
    best.map(|v| v.to_string()).ok_or_else(|| failed(()))
}
