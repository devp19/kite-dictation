//! Scores core/src/terms.rs. Usage: check cases.tsv [tune|held|fresh|all] [-v] [speed] [prose=file]
#[path = "../../core/src/terms.rs"]
mod terms;

use std::time::Instant;

fn main() {
    let a: Vec<String> = std::env::args().skip(1).collect();
    let text = std::fs::read_to_string(&a[0]).unwrap();
    let cases: Vec<Vec<&str>> = text.lines().map(|l| l.split('\t').collect()).collect();
    let (half, loud) = (a.get(1).map_or("all", |s| s), a.iter().any(|s| s == "-v"));
    let mut all: Vec<&str> = cases.iter().map(|c| c[2]).collect();
    all.sort();
    all.dedup();
    // Everyday sentences, one a line, none of which means a term: how often is one spoilt?
    if let Some(prose) = a.iter().find_map(|s| s.strip_prefix("prose=")) {
        let text = std::fs::read_to_string(prose).unwrap();
        let lines: Vec<&str> = text.lines().collect();
        let spoilt: usize = std::thread::scope(|s| {
            let jobs: Vec<_> = lines.chunks(lines.len() / 12 + 1).map(|part| {
                let all = &all;
                s.spawn(move || part.iter().filter(|l| {
                    let got = terms::fix(l, all, &[]);
                    if got != **l && loud { println!("{l}\n    {got}") }
                    got != **l
                }).count())
            }).collect();
            jobs.into_iter().map(|j| j.join().unwrap()).sum()
        });
        let words = text.split_whitespace().count();
        return println!("{spoilt} of {} sentences spoilt, {words} words, {} terms on screen", text.lines().count(), all.len());
    }
    if a.iter().any(|s| s == "speed") {
        let line = cases.iter().map(|c| c[3]).flat_map(str::split_whitespace).take(300).collect::<Vec<_>>().join(" ");
        let screen: Vec<&str> = all.iter().cycle().copied().take(300).collect();
        for n in 0..5 {
            let start = Instant::now();
            let got = terms::fix(&line, &screen, &[]);
            println!("run {n}: 300 words, 300 terms: {:.2} ms, {} bytes", start.elapsed().as_secs_f64() * 1000.0, got.len());
        }
        return;
    }
    terms::fix("warm", &["warm"], &[]);
    for full in [false, true] {
        for doubts in [true, false] {
            let (mut hit, mut wrong, mut missed, mut calm, mut spoilt, mut slowest) = (0, 0, 0, 0, 0, 0.0f64);
            for (i, c) in cases.iter().enumerate().filter(|(_, c)| half == "all" || c[1] == half) {
                // The term among 40 others, or among all there are.
                let screen: Vec<&str> = if full { all.clone() } else { (0..40).map(|k| all[(i * 31 + k * 7) % all.len()]).chain([c[2]]).collect() };
                let unsure: Vec<&str> = if doubts { c[5].split_whitespace().collect() } else { vec![] };
                let start = Instant::now();
                let got = terms::fix(c[3], &screen, &unsure);
                slowest = slowest.max(start.elapsed().as_secs_f64() * 1000.0);
                let ok = got == c[4];
                if c[0] == "+" {
                    if ok { hit += 1 } else if got == c[3] { missed += 1 } else { wrong += 1 }
                } else if ok { calm += 1 } else { spoilt += 1 }
                if loud && !ok && full && doubts { println!("{} {}\t{}\t-> {}\t[{}]", c[0], c[2], c[3], got, c[5]) }
            }
            println!("{half}, {} terms, doubts {doubts}: said {} hit {hit} missed {missed} wrong {wrong}; not said {} spoilt {spoilt}; slowest {slowest:.2} ms",
                if full { all.len() } else { 41 }, hit + missed + wrong, calm + spoilt);
        }
    }
}
