//! The sole remote request in local AI. Download a pinned file from Qwen,
//! never a caller-supplied URL. No prompts, tokens or system details.

use std::io::{Read, Write};
use std::time::Duration;

use sha2::{Digest, Sha256};
use ureq::http::{header, Uri};

use super::{check, matches_hash, Ctx, Error, Model, Result};

pub(super) fn source(model: Model) -> String {
    format!(
        "https://huggingface.co/Qwen/{}/resolve/{}/{}",
        model.repo, model.revision, model.file
    )
}

fn allowed(url: &str) -> bool {
    let Ok(uri) = url.parse::<Uri>() else {
        return false;
    };
    uri.scheme_str() == Some("https")
        && matches!(
            uri.authority().map(|host| host.as_str()),
            Some(
                "huggingface.co"
                    | "us.aws.cdn.hf.co"
                    | "us.gcp.cdn.hf.co"
                    | "cas-bridge.xethub.hf.co"
                    | "cdn-lfs-us-1.hf.co"
                    | "cdn-lfs-eu-1.hf.co"
            )
        )
}

fn interrupted() -> Error {
    Error::msg("The model download stopped. Check your connection and try again.")
}

fn mismatch() -> Error {
    Error::refused("The download did not match the expected model. Nothing was installed.")
}

pub(super) fn download(model: Model, file: &mut impl Write, ctx: &Ctx) -> Result<()> {
    let agent: ureq::Agent = ureq::Agent::config_builder()
        .https_only(true)
        .max_redirects(0)
        .http_status_as_error(false)
        .proxy(None)
        .timeout_resolve(Some(Duration::from_secs(5)))
        .timeout_connect(Some(Duration::from_secs(8)))
        .timeout_per_read(Some(Duration::from_secs(5)))
        .timeout_recv_response(Some(Duration::from_secs(15)))
        .timeout_global(Some(Duration::from_secs(3600)))
        .build()
        .into();
    let mut url = source(model);
    ctx.status("Connecting to Hugging Face");
    for _ in 0..4 {
        check(ctx)?;
        if !allowed(&url) {
            return Err(Error::refused(
                "The model download moved to an unexpected address.",
            ));
        }
        let request = agent
            .get(&url)
            .header(header::ACCEPT_ENCODING, "identity")
            .call();
        check(ctx)?;
        let mut response = request.map_err(|_| interrupted())?;
        match response.status().as_u16() {
            301 | 302 | 303 | 307 | 308 => {
                url = response
                    .headers()
                    .get(header::LOCATION)
                    .and_then(|v| v.to_str().ok())
                    .ok_or_else(interrupted)?
                    .to_owned();
            }
            200 => {
                if let Some(len) = response.headers().get(header::CONTENT_LENGTH) {
                    if len.to_str().ok().and_then(|v| v.parse::<u64>().ok()) != Some(model.bytes) {
                        return Err(mismatch());
                    }
                }
                return copy(response.body_mut().as_reader(), file, model, ctx);
            }
            _ => return Err(interrupted()),
        }
    }
    Err(interrupted())
}

fn copy(mut body: impl Read, file: &mut impl Write, model: Model, ctx: &Ctx) -> Result<()> {
    let mut hash = Sha256::new();
    let mut buf = vec![0; 256 * 1024];
    let mut total = 0u64;
    let mut next = 0;
    loop {
        check(ctx)?;
        let read = body.read(&mut buf).map_err(|_| interrupted());
        check(ctx)?;
        let n = read?;
        if n == 0 {
            break;
        }
        total += n as u64;
        if total > model.bytes {
            return Err(mismatch());
        }
        file.write_all(&buf[..n])?;
        hash.update(&buf[..n]);
        if total >= next {
            next = total + (4 << 20);
            ctx.step(
                "Downloading the local model",
                total as f32 / model.bytes as f32,
            );
        }
    }
    check(ctx)?;
    if total != model.bytes || !matches_hash(hash, model) {
        return Err(mismatch());
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn exact_https_hosts_only() {
        assert!(allowed(&source(super::super::SELECTED)));
        assert!(allowed("https://us.aws.cdn.hf.co/blob?signature=abc"));
        for url in [
            "http://huggingface.co",
            "https://huggingface.co:443/file",
            "https://evil.invalid@huggingface.co/file",
            "https://huggingface.co@127.0.0.1/file",
            "https://huggingface.co.evil.invalid/",
            "https://evil.cdn.hf.co/",
            "https://127.0.0.1/",
            "file:///C:/temp",
            "/unknown",
        ] {
            assert!(!allowed(url), "{url}");
        }
    }

    #[test]
    fn reject_overlong_short_and_wrong_digest() {
        let model = super::super::tests::FIXTURE;
        let mut out = Vec::new();
        copy(&b"abc"[..], &mut out, model, &Ctx::none()).unwrap();
        assert_eq!(out, b"abc");
        for body in [b"ab".as_slice(), b"abcd", b"bad"] {
            assert!(copy(body, &mut Vec::new(), model, &Ctx::none()).is_err());
        }
    }

    #[test]
    fn cancel_at_progress_stops_before_publish() {
        use std::sync::atomic::{AtomicBool, Ordering};
        let flag = AtomicBool::new(false);
        let stop = |_| flag.store(true, Ordering::Relaxed);
        let ctx = Ctx::new(&stop, &flag);
        let model = super::super::tests::FIXTURE;
        let result = copy(&b"abc"[..], &mut Vec::new(), model, &ctx);
        assert!(matches!(result, Err(Error::Cancelled)));
    }
}
