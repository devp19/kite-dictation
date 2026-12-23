//! Finds the model, downloading and verifying it on first run.

use std::ffi::{c_char, c_int, c_void};
use std::fs::{self, OpenOptions};
use std::io::Read;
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

/// For scribe.rs. Four bits a weight: on 770 recordings as good as eight, at two thirds of the size.
const SPEECH: File = File {
    from: "https://huggingface.co/handy-computer/cohere-transcribe-2.0-nano-gguf/resolve/e964315c3683c5c767418452ccce0819f455ac11",
    name: "cohere-transcribe-2.0-nano-Q4_K_M.gguf",
    bytes: 334_728_224,
    sha256: "96685bb54510d43e6cd7c729d02931a232466721cc4de3cec5d5d4f3438bcf81",
};

/// Give the memory back after this long without use. Reloading takes well under a second, and small Macs need the room.
pub fn idle() -> Duration {
    unsafe extern "C" {
        fn sysctlbyname(name: *const c_char, old: *mut c_void, size: *mut usize, new: *mut c_void, length: usize) -> c_int;
    }
    let (mut bytes, mut size) = (0u64, size_of::<u64>());
    unsafe { sysctlbyname(c"hw.memsize".as_ptr(), (&raw mut bytes).cast(), &mut size, std::ptr::null_mut(), 0) };
    Duration::from_secs(60 * if bytes <= 8 << 30 { 2 } else { 10 })
}

pub fn speech(dir: &Path, stop: impl Fn() -> bool) -> Result<PathBuf> {
    fetch_one(dir, &SPEECH, |_| (), stop)?;
    Ok(dir.join(SPEECH.name))
}

/// `stop` is asked a few times a second: quitting must not wait for a gigabyte.
pub fn fetch(dir: &Path, progress: impl Fn(f64), stop: impl Fn() -> bool) -> Result<PathBuf> {
    fs::create_dir_all(dir)?;
    fetch_one(dir, &WEIGHTS, |got| progress(got as f64 / WEIGHTS.bytes as f64), stop)?;
    Ok(dir.join(WEIGHTS.name))
}

/// macOS ships curl and shasum: proxy-aware downloads for free. curl only hands us the bytes, so it ends when Kite does, and the
/// lock keeps a second Kite, from before a restart, from adding to the same file.
fn fetch_one(dir: &Path, file: &File, progress: impl Fn(u64), stop: impl Fn() -> bool) -> Result<()> {
    let done = dir.join(file.name);
    if size(&done) == file.bytes {
        return Ok(());
    }
    // Until 0.1.6 curl wrote here by itself. After a restart two of them did, and the file grew past its end for good.
    let _ = fs::remove_file(dir.join(format!("{}.part", file.name)));
    let path = dir.join(format!("{}.download", file.name));
    let part = OpenOptions::new().append(true).create(true).open(&path)?;
    let pause = || std::thread::sleep(Duration::from_millis(200));
    while part.try_lock().is_err() {
        if stop() {
            return Err("Stopped.".into());
        }
        progress(size(&path));
        pause();
    }
    if size(&done) == file.bytes {
        return Ok(()); // the other one was quicker
    }
    if size(&path) > file.bytes {
        part.set_len(0)?;
    }
    let mut tries = 0;
    while size(&path) < file.bytes {
        let got = size(&path);
        let mut curl = Command::new("/usr/bin/curl")
            .args(["-fsSL", "--connect-timeout", "20", "--speed-limit", "1", "--speed-time", "30", "-C", &got.to_string()])
            .arg(format!("{}/{}", file.from, file.name))
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .spawn()?;
        let mut bytes = curl.stdout.take().unwrap().take(file.bytes - got);
        std::thread::scope(|s| {
            let copy = s.spawn(|| std::io::copy(&mut bytes, &mut &part));
            while !copy.is_finished() {
                progress(size(&path));
                if stop() {
                    let _ = curl.kill();
                }
                pause();
            }
            copy.join().unwrap()
        })?;
        drop(bytes);
        let status = curl.wait()?;
        progress(size(&path));
        if stop() {
            return Err("Stopped.".into());
        }
        tries = if size(&path) > got { 0 } else { tries + 1 };
        if tries == 5 {
            return Err(format!("The model download stopped ({status}). Check the connection; it will resume.").into());
        }
        if size(&path) < file.bytes {
            pause();
        }
    }
    let sum = Command::new("/usr/bin/shasum").args(["-a", "256"]).arg(&path).output()?;
    if !sum.stdout.starts_with(file.sha256.as_bytes()) {
        part.set_len(0)?;
        return Err("The model download was corrupted. Try again.".into());
    }
    fs::rename(&path, &done)?;
    Ok(())
}

fn size(p: &Path) -> u64 {
    fs::metadata(p).map_or(0, |m| m.len())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{BufRead, BufReader, Write};
    use std::net::TcpListener;
    use std::sync::atomic::{AtomicU64, Ordering::SeqCst};

    const BYTES: usize = 3_000_000;

    /// A small Hugging Face: slow, and it goes on where it is asked to. Returns the file as it should arrive.
    fn serve(name: &str) -> File {
        let data: Vec<u8> = (0..BYTES).map(|i| (i * 7 + i / 251) as u8).collect();
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let from = format!("http://{}", listener.local_addr().unwrap());
        let sum = scratch(&format!("{name}-sum")).join("data");
        fs::write(&sum, &data).unwrap();
        let sum = Command::new("/usr/bin/shasum").args(["-a", "256"]).arg(&sum).output().unwrap();
        std::thread::spawn(move || {
            for mut to in listener.incoming().flatten() {
                let data = data.clone();
                std::thread::spawn(move || {
                    let lines = BufReader::new(to.try_clone().unwrap()).lines().map_while(|l| l.ok()).take_while(|l| !l.is_empty());
                    let start = lines.filter_map(|l| l.strip_prefix("Range: bytes=")?.trim_end_matches('-').parse().ok()).last();
                    let at = start.unwrap_or(0);
                    let head = match start {
                        Some(_) if at >= BYTES => "HTTP/1.1 416 No\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".into(),
                        Some(_) => format!("HTTP/1.1 206 Part\r\nContent-Range: bytes {at}-{}/{BYTES}\r\nContent-Length: {}\r\nConnection: close\r\n\r\n", BYTES - 1, BYTES - at),
                        None => format!("HTTP/1.1 200 OK\r\nContent-Length: {BYTES}\r\nConnection: close\r\n\r\n"),
                    };
                    let _ = to.write_all(head.as_bytes());
                    for piece in data[at.min(BYTES)..].chunks(50_000) {
                        if to.write_all(piece).is_err() {
                            return;
                        }
                        std::thread::sleep(Duration::from_millis(20));
                    }
                });
            }
        });
        let leak = |s: String| -> &'static str { s.leak() };
        File { from: leak(from), name: "model", bytes: BYTES as u64, sha256: leak(String::from_utf8_lossy(&sum.stdout[..64]).into()) }
    }

    fn scratch(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("kite-model-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    /// The Kite from before a restart may still be fetching when the new one starts.
    #[test]
    fn two_at_once_fetch_one_file() {
        let (file, dir, most) = (serve("two"), scratch("two"), AtomicU64::new(0));
        std::thread::scope(|s| {
            for wait in [0, 400] {
                let (file, dir, most) = (&file, &dir, &most);
                s.spawn(move || {
                    std::thread::sleep(Duration::from_millis(wait));
                    fetch_one(dir, file, |got| _ = most.fetch_max(got, SeqCst), || false).unwrap();
                });
            }
        });
        assert!(most.load(SeqCst) <= BYTES as u64, "showed {} %", most.load(SeqCst) * 100 / BYTES as u64);
        assert_eq!(size(&dir.join("model")), BYTES as u64);
    }

    #[test]
    fn a_file_that_grew_too_big_starts_over() {
        let (file, dir) = (serve("big"), scratch("big"));
        for name in ["model.part", "model.download"] {
            fs::write(dir.join(name), vec![1; BYTES * 3 / 2]).unwrap();
        }
        fetch_one(&dir, &file, |got| assert!(got <= BYTES as u64), || false).unwrap();
        assert_eq!(fs::read_dir(&dir).unwrap().count(), 1);
    }

    #[test]
    fn quitting_stops_it_at_once_and_the_next_start_goes_on() {
        let (file, dir, first) = (serve("quit"), scratch("quit"), AtomicU64::new(u64::MAX));
        let began = std::time::Instant::now();
        assert!(fetch_one(&dir, &file, |_| {}, || began.elapsed().as_millis() > 500).is_err());
        assert!(began.elapsed().as_millis() < 1100, "took {:?}", began.elapsed());
        let had = size(&dir.join("model.download"));
        assert!(had > 0 && had < BYTES as u64);
        fetch_one(&dir, &file, |got| _ = first.fetch_min(got, SeqCst), || false).unwrap();
        assert_eq!(first.load(SeqCst), had);
    }

    #[test]
    fn a_wrong_file_is_not_kept() {
        let (file, dir) = (File { sha256: "0000", ..serve("wrong") }, scratch("wrong"));
        assert!(fetch_one(&dir, &file, |_| {}, || false).unwrap_err().to_string().contains("corrupted"));
        assert_eq!(size(&dir.join("model.download")), 0);
    }
}
