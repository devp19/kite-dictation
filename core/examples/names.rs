//! Hears recordings with names in mind. names <speech model file> <list>
//! A line of the list: id, 16 kHz wav file, names with | between them. Prints id, milliseconds, text.

fn main() {
    let a: Vec<String> = std::env::args().collect();
    let mut engine = kite::scribe::Engine::open(a[1].as_ref()).unwrap();
    for line in std::fs::read_to_string(&a[2]).unwrap().lines() {
        let f: Vec<&str> = line.split('\t').collect();
        let wav = std::fs::read(f[1]).unwrap();
        let at = wav.windows(4).position(|w| w == b"data").unwrap() + 8;
        let sound: Vec<f32> = wav[at..].as_chunks::<2>().0.iter().map(|b| i16::from_le_bytes(*b) as f32 / 32768.0).collect();
        let names: Vec<String> = f.get(2).map_or(vec![], |n| n.split('|').filter(|n| !n.is_empty()).map(String::from).collect());
        let start = std::time::Instant::now();
        let text = engine.text(&sound, c"en", &names).unwrap_or_default();
        println!("{}\t{:.1}\t{text}", f[0], start.elapsed().as_secs_f64() * 1000.0);
    }
}
