//! Finds the model, downloading and verifying it on first run.

use std::fs;
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio};
use std::time::Duration;

use crate::engine::Result;

const MODEL: &str = "https://huggingface.co/LiquidAI/LFM3-VL-2B-GGUF/resolve/1add221a5ea6c047fcf1eaaf2d247939d7cf8849";

struct File {
    from: &'static str,
    name: &'static str,
    bytes: u64,
    sha256: &'static str,
}

const WEIGHTS: File = File { from: MODEL, name: "LFM3-VL-2B-QAD-Q4_0.gguf", bytes: 1_049_615_648, sha256: "621c455376cb96a20891697deb9975c6fb47dd5ea98ed3ad1f3b7e8f24f0b1e6" };
pub fn fetch(dir: &Path, progress: impl Fn(f64)) -> Result<PathBuf> {
    fs::create_dir_all(dir)?;
    fetch_one(dir, &WEIGHTS, |got| progress(got as f64 / WEIGHTS.bytes as f64))?;
    Ok(dir.join(WEIGHTS.name))
}

/// macOS ships curl and shasum: resumable, proxy-aware downloads for free.
fn fetch_one(dir: &Path, file: &File, progress: impl Fn(u64)) -> Result<()> {
    let done = dir.join(file.name);
    if size(&done) == file.bytes {
        return Ok(());
    }
    let part = dir.join(format!("{}.part", file.name));
    let mut curl = Command::new("/usr/bin/curl")
        .args(["-fsSL", "--retry", "5", "--retry-all-errors", "-C", "-", "-o"])
        .arg(&part)
        .arg(format!("{}/{}", file.from, file.name))
        .stdin(Stdio::null())
        .spawn()?;
    let status = loop {
        progress(size(&part));
        match curl.try_wait()? {
            Some(status) => break status,
            None => std::thread::sleep(Duration::from_millis(200)),
        }
    };
    // A finished .part makes curl fail to resume; the hash decides either way.
    if size(&part) != file.bytes {
        return Err(format!("The model download stopped ({status}). Check the connection; it will resume.").into());
    }
    let sum = Command::new("/usr/bin/shasum").args(["-a", "256"]).arg(&part).output()?;
    if !sum.stdout.starts_with(file.sha256.as_bytes()) {
        fs::remove_file(&part)?;
        return Err("The model download was corrupted. Try again.".into());
    }
    fs::rename(&part, &done)?;
    Ok(())
}

fn size(p: &Path) -> u64 {
    fs::metadata(p).map_or(0, |m| m.len())
}
