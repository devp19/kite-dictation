<div align="center">
<img src="site/icon.png" width="128" alt="Kite, a small white cloud with a face">
<h1>Kite</h1>
<p><b>Free dictation for your Mac. Hold a key, talk, and clean text appears where your cursor is.</b></p>
<p><a href="https://github.com/devp19/kite-dictation/releases/latest/download/Kite.dmg"><b>Download for Mac</b></a> · <a href="https://heykite.vercel.app">Website</a> · <a href="#install">Install</a> · <a href="#how-it-works">How it works</a></p>
<p>
<a href="https://github.com/devp19/kite-dictation/releases/latest"><img src="https://img.shields.io/github/v/release/devp19/kite-dictation?label=release&color=3673ee" alt="Latest release"></a>
<a href="https://github.com/devp19/kite-dictation/releases"><img src="https://img.shields.io/github/downloads/devp19/kite-dictation/total?label=downloads%20and%20updates&color=3673ee" alt="Downloads and updates"></a>
<img src="https://img.shields.io/badge/macOS_26-Apple_silicon-3673ee" alt="macOS 26, Apple silicon">
<a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-3673ee" alt="MIT licence"></a>
</p>
</div>

https://github.com/user-attachments/assets/74f7b0f0-142b-44c7-b6ca-7cff10ef0891

Kite works in any app. It removes the ums, handles you changing your mind mid-sentence, and spells names the way they appear on your screen. Everything runs on your Mac. There is no account and no subscription.

## Install

You need macOS 26 and a Mac with Apple silicon.

Paste this into Terminal:

```sh
curl -fsSL https://github.com/devp19/kite-dictation/releases/latest/download/install.sh | sh
```

Or download [Kite.dmg](https://github.com/devp19/kite-dictation/releases/latest/download/Kite.dmg) and drag Kite into Applications. macOS blocks it the first time you open it, because Kite has no paid Apple developer certificate. To allow it, go to System Settings → Privacy & Security and click **Open Anyway**. The [website](https://heykite.vercel.app/#get) shows each step.

On first launch, Kite downloads its two speech and language models (about 1.4 GB, once) and asks for Microphone and Accessibility access.

## Use it

| To | Do this |
|---|---|
| Dictate | Hold right ⌘, talk, let go |
| Dictate hands-free | Double-tap right ⌘. Tap once to finish |
| Rewrite something | Select the text, hold right ⌘ and say "make this friendlier" or "translate this to French" |
| Cancel | Press Esc |

You can pick a different key from the cloud icon in the menu bar. Updates show up there too.

A few things you can say:

| You say | Kite types |
|---|---|
| "Um, let's meet Thursday, no wait, Friday" | Let's meet Friday. |
| "Number one, fix the login, number two, write the docs" | 1. Fix the login<br>2. Write the docs |
| "Can you check session manager for bugs?" | Can you check SessionManager for bugs? *(when that name is on your screen)* |

"New line", "question mark" and "scratch that" work as well. If Kite gets a name wrong, correct it by hand and it will remember.

## Privacy

Your voice, your text and what's on your screen never leave your Mac. Kite keeps no recordings or transcripts, only your settings and the names you've taught it.

- **Microphone:** only on while you hold the key or dictate hands-free.
- **Screen:** read while you dictate, to spell names correctly. For half a minute after, Kite also watches the text field it typed in, to learn from your corrections. You can turn that off. Password fields and common password managers are skipped.
- **Internet:** used to download the models, and once a day to check GitHub for a new version. You can turn that check off. macOS may download its own speech files.

## How it works

1. Apple's built-in speech recognition shows your words live as you talk.
2. A more accurate model, [Cohere Transcribe 2.0 nano](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano), writes the text that gets typed. It knows 14 languages. Apple's version covers the rest.
3. Names are checked against the ones on your screen.
4. Regular code removes the filler. Where you seem to have corrected yourself, a small language model, [LFM3-VL-2B](https://huggingface.co/LiquidAI/LFM3-VL-2B-GGUF), picks the version you meant. It only chooses between options, so it can't make things up. It writes text itself only when you ask for a rewrite.

On an M5 Pro, a sentence shows up within a quarter of a second of letting go. In our tests on real recordings, Kite got 93% of words right and Apple's recognition alone got 89%. It hasn't been tested on a Mac with 8 GB of memory yet, so if you have one, [tell us how it goes](https://github.com/devp19/kite-dictation/issues).

All the numbers and design decisions are in [docs/DESIGN.md](docs/DESIGN.md).

## Build from source

You need Xcode 26, Rust and CMake.

```sh
./build.sh
open build/Kite.app
```

The Mac app is Swift (`app/`) and the speech and text engine is Rust (`core/`). See [CONTRIBUTING.md](CONTRIBUTING.md) for the tests and guidelines.

## Troubleshooting

**Something isn't working.** Turn on logging, reopen Kite and try again. The log is saved in `~/Library/Logs/Kite.log`. It includes what you dictated, so check it before you share it.

```sh
defaults write io.github.devp19.kite log -bool true
```

**Uninstall.** Quit Kite, then run:

```sh
rm -rf /Applications/Kite.app ~/Library/Application\ Support/Kite
```

## License

Kite's code is [MIT](LICENSE). The models have their own licenses: Cohere Transcribe is Apache 2.0, and LFM3-VL-2B uses Liquid AI's LFM license, which doesn't allow commercial use by companies with $10 million or more in yearly revenue. Details are in [NOTICE](NOTICE).

Music in the video: "Inventing Flight" by Bryan Teoh (FreePD, CC0).
