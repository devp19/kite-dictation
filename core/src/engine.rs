//! The model: one llama.cpp context with several independent threads of conversation.
//!
//! LFM3 is a hybrid (attention + convolution) model, so its cache cannot be rewound.
//! We never try: prompts are read once, and every request goes on from a copy, which shares their memory.

use std::num::NonZeroU32;
use std::path::Path;

use llama_cpp_2::context::LlamaContext;
use llama_cpp_2::context::params::{KvCacheType, LlamaContextParams};
use llama_cpp_2::llama_backend::LlamaBackend;
use llama_cpp_2::llama_batch::LlamaBatch;
use llama_cpp_2::model::LlamaModel;
use llama_cpp_2::model::params::LlamaModelParams;
use llama_cpp_2::token::LlamaToken;

pub type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

const CONTEXT: u32 = 7168;
/// What the prompts of all threads take of it at most.
const PROMPTS: usize = 1024;
/// So many threads at most.
const THREADS: i32 = 3;
const BATCH: usize = 512;

/// The layer that `states` reads, and how much it holds of a word.
const LAYER: u32 = 16;
pub const STATE: usize = 2048;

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
    pos: i32, // how far the request is
}

/// One conversation: its place in the shared cache, and how long it is. Requests never write to it.
pub struct Thread {
    seq: i32,
    len: i32,
}

impl<'m> Engine<'m> {
    pub fn new(backend: &LlamaBackend, model: &'m LlamaModel) -> Result<Self> {
        // Half the memory for the cache, and the same scores in tests/writing.
        let params = LlamaContextParams::default()
            .with_n_ctx(NonZeroU32::new(CONTEXT))
            .with_n_batch(BATCH as u32)
            .with_n_ubatch(BATCH as u32)
            .with_n_seq_max(THREADS as u32 + 1)
            .with_kv_unified(true)
            .with_type_k(KvCacheType::Q8_0)
            .with_type_v(KvCacheType::Q8_0);
        let mut ctx = model.new_context(backend, params)?;
        ctx.set_embeddings_layer_inp(LAYER, true);
        Ok(Self { model, ctx, batch: LlamaBatch::new(BATCH, 1), pos: 0 })
    }

    /// `examples` are turns the model believes already happened. Read once, they cost a question nothing.
    pub fn thread(&mut self, seq: i32, system: &str, examples: &[(&str, &str)]) -> Result<Thread> {
        self.ctx.clear_kv_cache_seq(Some(THREADS as u32), None, None)?;
        self.pos = 0;
        // All of it in one go: every separate read costs the GPU a round trip.
        let vocab = self.model.vocab();
        let mut tokens = vocab.tokenize(format!("<|im_start|>system\n{system}<|im_end|>\n<|im_start|>user\n").as_bytes(), true, true);
        tokens.extend(examples.iter().flat_map(|(user, reply)| vocab.tokenize(format!("{user}{ANSWER}{reply}{NEXT}").as_bytes(), false, true)));
        self.decode(&tokens)?;
        self.copy(THREADS, seq)?;
        Ok(Thread { seq, len: self.pos })
    }

    /// A new request to `t`.
    fn restart(&mut self, t: &Thread) -> Result<()> {
        self.pos = t.len;
        self.copy(t.seq, THREADS)
    }

    fn copy(&mut self, from: i32, to: i32) -> Result<()> {
        self.ctx.clear_kv_cache_seq(Some(to as u32), None, None)?;
        Ok(self.ctx.copy_kv_cache_seq(from, to, None, None)?)
    }

    /// What the user says and the start of the reply. Their text must never be able to forge control tokens.
    fn asked(&self, text: &str) -> Option<Vec<LlamaToken>> {
        let vocab = self.model.vocab();
        let mut tokens = vocab.tokenize(text.as_bytes(), false, false);
        if tokens.len() * 2 > self.room() {
            return None;
        }
        tokens.extend(vocab.tokenize(ANSWER.as_bytes(), false, true));
        Some(tokens)
    }

    fn decode(&mut self, tokens: &[LlamaToken]) -> Result<()> {
        for part in tokens.chunks(BATCH) {
            self.batch.clear();
            for (i, &token) in part.iter().enumerate() {
                self.batch.add(token, self.pos + i as i32, &[THREADS], i + 1 == part.len())?;
            }
            self.ctx.decode(&mut self.batch)?;
            self.pos += part.len() as i32;
        }
        Ok(())
    }

    /// What is left for one request besides the prompts.
    fn room(&self) -> usize {
        CONTEXT as usize - PROMPTS
    }

    /// Ask `text` and let the model pick one of `options`: it can say nothing else.
    /// Returns which, and the probability it gave that choice over the others.
    pub fn choose(&mut self, t: &Thread, text: &str, options: &[String]) -> Result<(usize, f32)> {
        let vocab = self.model.vocab();
        let Some(mut unread) = self.asked(text) else { return Ok((0, 0.0)) };
        // Every option ends in a newline, so that none is the beginning of another.
        let words: Vec<_> = options.iter().map(|o| vocab.tokenize(format!("{o}\n").as_bytes(), false, false)).collect();
        self.restart(t)?;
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
                // Only here is there something to pick. What they have in common up to here is read in one go.
                self.decode(&std::mem::take(&mut unread))?;
                let logits = self.ctx.logits_ith(self.batch.n_tokens() - 1);
                let weight = |w: &LlamaToken| logits[w.0 as usize];
                let best = *next.iter().max_by(|a, b| weight(a).total_cmp(&weight(b))).unwrap();
                sure /= next.iter().map(|w| (weight(w) - weight(&best)).exp()).sum::<f32>();
                next = vec![best];
            }
            left.retain(|&i| words[i].get(at) == next.first());
            unread.extend(next);
        }
        unreachable!()
    }

    /// What it says with `token`. None at the end, which is also where it thinks again: it only says the same once more.
    fn piece(&self, token: LlamaToken) -> Option<Vec<u8>> {
        let vocab = self.model.vocab();
        Some(token).filter(|&t| !vocab.is_eog(t)).map(|t| vocab.token_to_piece(t, false, None)).filter(|p| p != b"</think>")
    }

    /// How much likelier each of these is than the first, as it stands, in natural logarithms. They differ in one place.
    pub fn weigh(&mut self, t: &Thread, texts: &[String]) -> Result<Vec<f32>> {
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
                self.batch.add(token, self.pos + i as i32, &[THREADS], i + 1 >= before)?;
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

    /// What the model holds of a sentence in its middle layers: a row before the first word, after each word, and at the end.
    /// Nothing when it is too long.
    pub fn states(&mut self, t: &Thread, words: &[String]) -> Result<Vec<&[f32]>> {
        let vocab = self.model.vocab();
        let mut all = vocab.tokenize(b"Text:", false, false);
        let mut ends = vec![all.len() - 1];
        for w in words.iter().map(|w| format!(" {w}")).chain(["\n".into()]) {
            all.extend(vocab.tokenize(w.as_bytes(), false, false));
            ends.push(all.len() - 1);
        }
        if all.len() > BATCH {
            return Ok(vec![]);
        }
        self.restart(t)?;
        self.decode(&all)?;
        let rows = self.ctx.embeddings_layer_inp(LAYER);
        Ok(ends.iter().map(|e| &rows[e * STATE..(e + 1) * STATE]).collect())
    }

    /// What comes after the token at `at` in the last batch.
    fn likeliest(&self, at: i32) -> LlamaToken {
        let logits = self.ctx.logits_ith(at);
        let mut best = 0;
        for (i, &l) in logits.iter().enumerate() {
            if l > logits[best] {
                best = i;
            }
        }
        LlamaToken(best as i32)
    }

    /// The reply to `text`, the likeliest word every time. `None` when it was cut short.
    pub fn reply(&mut self, t: &Thread, text: &str, max: usize, stop: impl Fn() -> bool) -> Result<Option<String>> {
        let asked = self.asked(text).ok_or("That’s too much text at once.")?;
        self.restart(t)?;
        self.decode(&asked)?;
        let mut bytes = Vec::new();
        for _ in 0..max.min(self.room().saturating_sub((self.pos - t.len) as usize)) {
            let token = self.likeliest(self.batch.n_tokens() - 1);
            let Some(piece) = self.piece(token) else { return Ok(Some(String::from_utf8_lossy(&bytes).trim().to_owned())) };
            if stop() {
                break;
            }
            bytes.extend(piece);
            self.decode(&[token])?;
        }
        Ok(None)
    }
}
