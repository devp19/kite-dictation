//! Builds transcribe.cpp, the engine that listens, into one object that shows nothing but the functions of speech.c.
//! speech.patch adds what names.rs needs: hearing the same sound again with names in mind, and how well a text fits it.
//! It brings its own ggml, of another version than llama.cpp's; two of them side by side would mix up their functions.

use std::path::{Path, PathBuf};
use std::process::Command;

const FROM: &str = "https://github.com/handy-computer/transcribe.cpp";
const REV: &str = "fcdf11ce393741db1bf7a84c9d3b6d74c6684866"; // 0.6.0

fn run(c: &mut Command) {
    let ok = c.status().unwrap_or_else(|e| panic!("{c:?}: {e}")).success();
    assert!(ok, "{c:?} failed");
}

fn main() {
    println!("cargo:rerun-if-changed=build.rs");
    println!("cargo:rerun-if-changed=speech.c");
    println!("cargo:rerun-if-changed=speech.patch");
    let out = PathBuf::from(std::env::var("OUT_DIR").unwrap());
    let (src, made, lib) = (out.join("transcribe"), out.join("made"), out.join("lib"));
    if !src.join("CMakeLists.txt").exists() {
        std::fs::create_dir_all(&src).unwrap();
        let git = || {
            let mut c = Command::new("git");
            c.arg("-C").arg(&src);
            c
        };
        run(git().args(["init", "-q"]));
        run(git().args(["fetch", "-q", "--depth", "1", FROM, REV]));
        run(git().args(["checkout", "-q", "FETCH_HEAD"]));
    }
    let patch = std::path::absolute("speech.patch").unwrap();
    run(Command::new("git").arg("-C").arg(&src).args(["reset", "-q", "--hard"]));
    run(Command::new("git").arg("-C").arg(&src).arg("apply").arg(patch));
    let on = ["TRANSCRIBE_INSTALL", "TRANSCRIBE_METAL", "GGML_METAL_EMBED_LIBRARY"];
    let off = ["TRANSCRIBE_BUILD_TESTS", "TRANSCRIBE_BUILD_EXAMPLES", "TRANSCRIBE_BUILD_TOOLS", "TRANSCRIBE_BUILD_SHARED", "GGML_NATIVE"];
    run(Command::new("cmake")
        .arg("-S")
        .arg(&src)
        .arg("-B")
        .arg(&made)
        .args(["-DCMAKE_BUILD_TYPE=Release", "-DCMAKE_OSX_DEPLOYMENT_TARGET=26.0", "-DCMAKE_OBJC_FLAGS=-DGGMLMetalClass=KiteSpeechMetal"])
        .args(on.map(|o| format!("-D{o}=ON")))
        .args(off.map(|o| format!("-D{o}=OFF"))));
    run(Command::new("cmake").arg("--build").arg(&made).args(["--parallel", &std::env::var("NUM_JOBS").unwrap_or("4".into())]));
    run(Command::new("cmake").arg("--install").arg(&made).arg("--prefix").arg(&out));

    run(Command::new("clang").args(["-O2", "-Wall", "-mmacosx-version-min=26.0", "-c", "speech.c", "-I"]).arg(out.join("include")).arg("-o").arg(out.join("speech.o")));
    let all = |name: &str| lib.join(format!("lib{name}.a"));
    run(Command::new("ld")
        .args(["-r", "-arch", "arm64", "-exported_symbol", "_speech_*", "-o"])
        .arg(out.join("one.o"))
        .arg(out.join("speech.o"))
        .args(["-all_load"])
        .args(["transcribe", "ggml", "ggml-cpu", "ggml-metal", "ggml-base"].map(all)));
    pack(&out);
    println!("cargo:rustc-link-search=native={}", out.display());
    println!("cargo:rustc-link-lib=static=kitespeech");
    println!("cargo:rustc-link-lib=c++");
    for f in ["Accelerate", "Foundation", "Metal", "MetalKit"] {
        println!("cargo:rustc-link-lib=framework={f}");
    }
}

fn pack(out: &Path) {
    let lib = out.join("libkitespeech.a");
    let _ = std::fs::remove_file(&lib);
    run(Command::new("ar").arg("rcs").arg(lib).arg(out.join("one.o")));
}
