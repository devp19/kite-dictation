//! A very small network that reads what the model holds of the words around a place, and says whether the one before was given up
//! for the one after. The model knows this better than it can say. Learned from sentences of
//! tatoeba.org and Wikipedia, some with a word put in that was then replaced.

use crate::engine::STATE;

/// Four places are looked at: before the first word, the first, the second, and what follows. Each is boiled down to so many numbers.
const EACH: usize = 16;
const FROM: usize = 4 * EACH;
const IN: usize = FROM + EACH + 4;
const MID: usize = 32;

/// Offsets and scales of the numbers, two layers, then the weights for the states in one byte each.
static WEIGHTS: &[u8] = include_bytes!("judge.bin");
const BYTES: usize = 4 * (FROM * 2 + MID * IN + MID * 2 + 1);

/// What stands between two words.
#[derive(Clone, Copy)]
pub enum Gap {
    None,
    Comma,
    Stop,
}

/// What is left of one state.
pub type Gist = [f32; FROM];

fn weight(i: usize) -> f32 {
    f32::from_le_bytes(WEIGHTS[4 * i..4 * i + 4].try_into().unwrap())
}

pub fn gist(state: &[f32]) -> Gist {
    std::array::from_fn(|i| {
        let row = &WEIGHTS[BYTES + i * STATE..][..STATE];
        weight(FROM + i) * row.iter().zip(state).map(|(&w, s)| f32::from(w as i8) * s).sum::<f32>() - weight(i)
    })
}

/// How sure it is that the `n` words before `at` were given up for the `n` from there on, as a natural logarithm of the odds.
/// `gists`: before the first word, after each, and at the end.
pub fn given_up(gists: &[Gist], n: usize, at: usize, gap: Gap) -> f32 {
    let mut x = [0.0; IN];
    for (k, word) in [at - n, at, at + n, at + n + 1].into_iter().enumerate() {
        x[k * EACH..(k + 1) * EACH].copy_from_slice(&gists[word][k * EACH..(k + 1) * EACH]);
    }
    for i in 0..EACH {
        x[FROM + i] = x[EACH + i] * x[2 * EACH + i];
    }
    x[FROM + EACH + gap as usize] = 1.0;
    x[IN - 1] = if n > 1 { 1.0 } else { 0.0 };
    let (a, b, c) = (FROM * 2, FROM * 2 + MID * IN, FROM * 2 + MID * IN + MID);
    let mid = |m: usize| ((0..IN).map(|i| weight(a + m * IN + i) * x[i]).sum::<f32>() + weight(b + m)).max(0.0);
    (0..MID).map(|m| weight(c + m) * mid(m)).sum::<f32>() + weight(c + MID)
}
