//! The model: one llama.cpp context with several independent threads of conversation.
//!
//! LFM3 is a hybrid (attention + convolution) model, so its cache cannot be rewound.
//! We never try: prompts are read once and snapshotted, and every request starts from there.

use std::num::NonZeroU32;
use std::path::Path;

use llama_cpp_2::context::LlamaContext;
use llama_cpp_2::context::params::LlamaContextParams;
use llama_cpp_2::context::session::{LlamaStateSeqFlags, SeqState};
use llama_cpp_2::llama_backend::LlamaBackend;
use llama_cpp_2::llama_batch::LlamaBatch;
use llama_cpp_2::model::LlamaModel;
use llama_cpp_2::model::params::LlamaModelParams;
use llama_cpp_2::sampling::LlamaSampler;

pub type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

const CONTEXT: u32 = 8192;
const BATCH: usize = 512;

/// How many tokens after a word help to judge it.
const AFTER: usize = 12;

/// Between a user's words and the reply (thinking switched off), and between the reply and the next turn.
const ANSWER: &str = "<|im_end|>\n<|im_start|>assistant\n<think></think>";
const NEXT: &str = "<|im_end|>\n<|im_start|>user\n";

/// llama.cpp starts to log before a backend exists.
pub fn silence() {
    unsafe extern "C" fn nothing(_: llama_cpp_sys_2::ggml_log_level, _: *const std::ffi::c_char, _: *mut std::ffi::c_void) {}
    // SAFETY: the callback is stateless and lives forever.
    unsafe {
        llama_cpp_sys_2::llama_log_set(Some(nothing), std::ptr::null_mut());
    }
}

pub fn load(backend: &LlamaBackend, path: &Path) -> Result<LlamaModel> {
    let params = LlamaModelParams::default().with_n_gpu_layers(999);
    Ok(LlamaModel::load_from_file(backend, path, &params)?)
}

pub struct Engine<'m> {
    model: &'m LlamaModel,
    ctx: LlamaContext<'m>,
    batch: LlamaBatch<'static>,
}

/// One conversation: its place in the shared cache and the snapshot it restarts from.
pub struct Thread {
    seq: i32,
    pos: i32,
    base: SeqState,
    base_pos: i32,
}

impl<'m> Engine<'m> {
    pub fn new(backend: &LlamaBackend, model: &'m LlamaModel) -> Result<Self> {
        let params =
            LlamaContextParams::default().with_n_ctx(NonZeroU32::new(CONTEXT)).with_n_batch(BATCH as u32).with_n_ubatch(BATCH as u32).with_n_seq_max(3).with_kv_unified(true);
        Ok(Self { model, ctx: model.new_context(backend, params)?, batch: LlamaBatch::new(BATCH, 1) })
    }

    /// `examples` are turns the model believes already happened. Read once, they cost a question nothing.
    pub fn thread(&mut self, seq: i32, system: &str, examples: &[(&str, &str)]) -> Result<Thread> {
        let flags = LlamaStateSeqFlags::empty();
        let mut t = Thread { seq, pos: 0, base: self.ctx.state_seq_get(seq, flags)?, base_pos: 0 };
        self.feed(&mut t, &format!("<|im_start|>system\n{system}<|im_end|>\n<|im_start|>user\n"), true)?;
        for (user, reply) in examples {
            self.feed(&mut t, &format!("{user}{}{reply}{NEXT}", ANSWER), false)?;
        }
        t.base = self.ctx.state_seq_get(seq, flags)?;
        t.base_pos = t.pos;
        Ok(t)
    }

    /// Back to just the system prompt.
    pub fn restart(&mut self, t: &mut Thread) -> Result<()> {
        self.ctx.clear_kv_cache_seq(Some(t.seq as u32), None, None)?;
        self.ctx.state_seq_set(&t.base, t.seq)?;
        t.pos = t.base_pos;
        Ok(())
    }

    pub fn read(&mut self, t: &mut Thread, text: &str) -> Result<()> {
        // User text must never be able to forge control tokens.
        let tokens = self.model.vocab().tokenize(text.as_bytes(), false, false);
        if tokens.len() * 2 > self.room() {
            return Err("That’s too much text at once.".into());
        }
        self.decode(t, &tokens)
    }

    fn feed(&mut self, t: &mut Thread, text: &str, bos: bool) -> Result<()> {
        let tokens = self.model.vocab().tokenize(text.as_bytes(), bos, true);
        self.decode(t, &tokens)
    }

    fn decode(&mut self, t: &mut Thread, tokens: &[llama_cpp_2::token::LlamaToken]) -> Result<()> {
        for part in tokens.chunks(BATCH) {
            self.batch.clear();
            for (i, &token) in part.iter().enumerate() {
                self.batch.add(token, t.pos + i as i32, &[t.seq], i + 1 == part.len())?;
            }
            self.ctx.decode(&mut self.batch)?;
            t.pos += part.len() as i32;
        }
        Ok(())
    }

    /// What is left for one request besides both prompts.
    fn room(&self) -> usize {
        CONTEXT as usize - 2048
    }

    /// Ask `text` and let the model pick one of `options`: it can say nothing else.
    /// Returns which, and the probability it gave that choice over the others.
    pub fn choose(&mut self, t: &mut Thread, text: &str, options: &[String]) -> Result<(usize, f32)> {
        let vocab = self.model.vocab();
        // In one go: every separate read costs the GPU a round trip.
        let mut asked = vocab.tokenize(text.as_bytes(), false, false);
        if asked.len() * 2 > self.room() {
            return Ok((0, 0.0));
        }
        asked.extend(vocab.tokenize(ANSWER.as_bytes(), false, true));
        // Every option ends in a newline, so that none is the beginning of another.
        let words: Vec<_> = options.iter().map(|o| vocab.tokenize(format!("{o}\n").as_bytes(), false, false)).collect();
        self.decode(t, &asked)?;
        let (mut left, mut sure): (Vec<usize>, f32) = ((0..options.len()).collect(), 1.0);
        for at in 0.. {
            let Some(&first) = left.first() else { return Err("nothing to choose from".into()) };
            if left.iter().all(|&i| words[i] == words[first]) {
                return Ok((first, sure));
            }
            let mut next: Vec<_> = left.iter().filter_map(|&i| words[i].get(at).copied()).collect();
            next.sort();
            next.dedup();
            if next.len() > 1 {
                let logits = self.ctx.logits_ith(self.batch.n_tokens() - 1);
                let weight = |w: &llama_cpp_2::token::LlamaToken| logits[w.0 as usize];
                let best = *next.iter().max_by(|a, b| weight(a).total_cmp(&weight(b))).unwrap();
                sure /= next.iter().map(|w| (weight(w) - weight(&best)).exp()).sum::<f32>();
                next = vec![best];
            }
            left.retain(|&i| words[i].get(at) == next.first());
            self.decode(t, &next)?;
        }
        unreachable!()
    }

    /// How much likelier each of these is than the first, as it stands, in natural logarithms. They differ in one place.
    pub fn weigh(&mut self, t: &mut Thread, texts: &[String]) -> Result<Vec<f32>> {
        let words: Vec<_> = texts.iter().map(|o| self.model.vocab().tokenize(format!("Text: {o}").as_bytes(), false, false)).collect();
        let Some(first) = words.first() else { return Ok(vec![]) };
        if words.iter().any(|w| w.len() > BATCH) {
            return Ok(vec![0.0; texts.len()]);
        }
        let same = |back: bool| {
            let at = |w: &[_], i: usize| if back { w.get(w.len().wrapping_sub(i + 1)).copied() } else { w.get(i).copied() };
            (0..first.len()).take_while(|&i| words.iter().all(|w| at(w, i) == at(first, i))).count()
        };
        let (before, after) = (same(false), same(true));
        let mut sums = vec![];
        for w in &words {
            // The words just after the place tell the most.
            let end = (w.len() - after.min(w.len() - before) + after.min(AFTER)).min(w.len());
            self.restart(t)?;
            self.batch.clear();
            for (i, &token) in w[..end].iter().enumerate() {
                self.batch.add(token, t.pos + i as i32, &[t.seq], i + 1 >= before)?;
            }
            self.ctx.decode(&mut self.batch)?;
            let mut sum = 0.0;
            for i in before.max(1)..end {
                let logits = self.ctx.logits_ith(i as i32 - 1);
                let top = logits.iter().copied().fold(f32::MIN, f32::max);
                sum += logits[w[i].0 as usize] - top - logits.iter().map(|l| (l - top).exp()).sum::<f32>().ln();
            }
            sums.push(sum);
        }
        Ok(sums.iter().map(|s| s - sums[0]).collect())
    }

    /// Close the user's turn and return the reply, the likeliest word every time. `None` when it was cut short.
    pub fn reply(&mut self, t: &mut Thread, max: usize, stop: impl Fn() -> bool) -> Result<Option<String>> {
        self.feed(t, ANSWER, false)?;
        let mut sampler = LlamaSampler::greedy();
        let mut bytes = Vec::new();
        for _ in 0..max.min(self.room().saturating_sub((t.pos - t.base_pos) as usize)) {
            let token = sampler.sample(&self.ctx, -1);
            if self.model.vocab().is_eog(token) {
                return Ok(Some(String::from_utf8_lossy(&bytes).trim().to_owned()));
            }
            if stop() {
                break;
            }
            bytes.extend(self.model.vocab().token_to_piece(token, false, None));
            self.decode(t, &[token])?;
        }
        Ok(None)
    }
}
