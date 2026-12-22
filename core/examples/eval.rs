//! Writes every case in a file, one line each, milliseconds and the escaped text; tests/writing/write.mjs writes the file and scores them.
//! eval <models> <cases.tsv>   Lines: write<TAB>spoken<TAB>selected[<TAB>names|on|screen]

use std::sync::mpsc::channel;

use kite::session::{Event, Session};

fn main() {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let (tx, rx) = channel();
    let session = Session::new(
        a[0].clone().into(),
        std::sync::Arc::new(move |_, e| {
            let _ = match e {
                Event::Ready => tx.send(String::new()),
                Event::Done { text, ms } => tx.send(format!("{ms:.0}\t{text}")),
                Event::Error(e) => tx.send(format!("error {e}")),
                _ => Ok(()),
            };
        }),
    );
    rx.recv().unwrap();
    for line in std::fs::read_to_string(&a[1]).unwrap().lines() {
        let f: Vec<&str> = line.split('\t').collect();
        session.write(f[1], &f[2].replace("\\n", "\n"), &f.get(3).unwrap_or(&"").replace('|', "\n"), "");
        let done = rx.recv().unwrap();
        let (ms, text) = done.split_once('\t').unwrap_or(("0", &done));
        println!("{ms}\t{}", text.replace('\\', "\\\\").replace('"', "\\\"").replace('\n', "\\n").replace('\t', "\\t"));
    }
}
