<div align="center">
<img src="site/icon.png" width="128" alt="Kite, a small white cloud with a face">
<h1>Kite</h1>
<p><b>Hold a key, talk, let go. What you meant is typed where your cursor is, in any app on your Mac.</b></p>
<p><a href="https://github.com/devp19/kite-dictation/releases/latest/download/Kite.dmg"><b>Download for Mac</b></a> · <a href="https://heykite.vercel.app">Website</a> · <a href="#how-it-works">How it works</a> · <a href="CONTRIBUTING.md">Contribute</a></p>
<p>
<a href="https://github.com/devp19/kite-dictation/releases/latest"><img src="https://img.shields.io/github/v/release/devp19/kite-dictation?label=release&color=3673ee" alt="Latest release"></a>
<a href="https://github.com/devp19/kite-dictation/releases"><img src="https://img.shields.io/github/downloads/devp19/kite-dictation/total?label=downloads%20and%20updates&color=3673ee" alt="Downloads and updates"></a>
<img src="https://img.shields.io/badge/macOS_26-Apple_silicon-3673ee" alt="macOS 26, Apple silicon">
<a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-3673ee" alt="MIT licence"></a>
</p>
</div>

https://github.com/user-attachments/assets/74f7b0f0-142b-44c7-b6ca-7cff10ef0891

Kite is a small cloud that lives in your notch. When you hold the key she drops out, shows which app you are in and writes along
as you speak. When you let go she takes out the ums and the restarts and types the rest. Free, open source, no account, and
nothing you say leaves your Mac.

- **Dictate**: hold right ⌘ and talk, for as long as you like.
- **Hands free**: tap the key twice, walk around and think out loud, and tap it once when you are done. You can type and switch apps meanwhile. The text goes where your cursor is at the end.
- **Change your mind**: "Let's meet Thursday, no wait, Friday" becomes "Let's meet Friday."
- **Lists**: "number one, fix the login, number two, write the docs" becomes a numbered list. So do "first, second, third" and "bullet point".
- **Words that sound the same**: she reads the whole sentence, so it is "Hi, Maya" and not "High, Maya".
- **Names come out right**: she knows the names in the windows you can see, listens for them and spells them as they are there. Files and code too: "session manager dot swift" is SessionManager.swift.
- **She learns**: fix a name she typed and she remembers it. The list is in her panel, where you can add your own and take them off.
- **It fits in**: in the middle of a sentence there is no stray capital or full stop, and the spaces are right.
- **Rewrite**: select text, hold the key and say "make this friendlier", "turn this into a list", "translate this to French".
- **Say the punctuation** if you like: "new line", "question mark", "quote … unquote", "scratch that".
- **Esc** drops what you said. Click the cloud in the menu bar for everything else: another key, the live words on or off, your last dictation.

## Install

Needs macOS 26 and Apple silicon.

**In Terminal.** This puts the [latest release](https://github.com/devp19/kite-dictation/releases/latest) in your Applications folder:

```sh
curl -fsSL https://github.com/devp19/kite-dictation/releases/latest/download/install.sh | sh
```

**Or by hand.** Download [Kite.dmg](https://github.com/devp19/kite-dictation/releases/latest/download/Kite.dmg), drag Kite into Applications and
open her there. She is not signed with an Apple developer certificate, so macOS stops a copy from a browser the first time: press Done, then
Open Anyway in System Settings, under Privacy & Security. [The site](https://heykite.vercel.app/#get) shows each click.

When there is a newer version, Kite says so and updates herself from her panel in the menu bar. Your settings and permissions stay.

On first launch she fetches her two models (1 GB for language, then 335 MB for speech, once) and asks for **Microphone** and **Accessibility**. **Screen Recording** is optional and
only helps with names in apps that tell Accessibility nothing.

## Build it yourself

Needs Xcode 26, Rust and CMake.

```sh
./build.sh
open build/Kite.app
```

## How it works

1. **Listen.** Apple's on-device speech recognition shows the words while you talk. A second one, Cohere Transcribe 2.0 nano, listens along and
   writes what is typed. It gets about 40% fewer words wrong. It knows 14 languages; in others, and until it is downloaded, Apple's words are used.
2. **Spell.** She reads the names in the windows you can see, those near the cursor first. The speech model listens to the recording once more
   with these in mind, and a name is only taken if it fits the sound about as well as what was written without it. What is still odd is compared
   with the names by how it is spoken.
3. **Tidy.** Plain code takes out ums, repeats and spoken punctuation, and finds every place where you seem to correct yourself. A small
   language model, LFM3-VL-2B, then picks between the readings the code wrote. It cannot answer you, translate, or make anything up.
4. **Type.** The text is made to fit what is around your cursor and pasted there, and your clipboard is put back.

Rewriting selected text is the one thing the model writes itself.

| Measured on an M5 Pro, recorded speech | |
|---|---|
| From letting go of the key to the text, one sentence | 0.03 to 0.25 s |
| 51 seconds of speech, 188 words | 0.07 s |
| Clean-up cases right (`tests/writing`) | 524 of 539 |
| Rewrites right (`tests/writing`) | 149 of 169 |
| Words heard right, real recordings (`tests/speech`) | 93% (Apple's alone: 89%) |
| Names on screen spelled right, recorded business calls | 283 of 344 (without listening for them: 246) |
| Recordings without a name in them, spoilt by 100 names on screen | 3 of 570 |

It has not been measured on an 8 GB Mac yet. If you have one, please [open an issue](https://github.com/devp19/kite-dictation/issues) with what you see.

## What stays on your Mac

Everything. Kite uses the network for two things: once to fetch the models from Hugging Face, and when she starts and once a day to ask GitHub
which version is the newest. That sends nothing but the request itself, and "Look for updates" in her panel switches it off. macOS may fetch
its own speech files for your language.

She keeps the models in `~/Library/Application Support/Kite`, your settings and the names you taught her, and no recordings, no transcripts and no screen contents.
What is on screen is used for that one dictation. To learn a name she looks at the field she typed into for half a minute; "Learn when I fix a name" in her panel switches that off. She skips password fields and the well-known password managers (the list is in `app/Screen/Context.swift`).

She listens only while you hold the key, or between the two taps and the last one. Hands free, she stops by herself after five minutes without a word.

If something goes wrong, `defaults write io.github.devp19.kite log -bool true` and reopen her: `~/Library/Logs/Kite.log` then says what she heard and typed.

To remove her: `rm -rf /Applications/Kite.app ~/Library/Application\ Support/Kite`

## The code

    app/         the Mac app, Swift and AppKit, no packages
      App/         start, the panel in the menu bar, the key, the bridge to the backend
      Speech/      microphone and speech recognition
      Screen/      names in the windows you see, names you taught her, typing at the cursor
      Overlay/     the cloud, the pill, the live words
      Welcome/     the first launch, permissions, pressable keys and their sounds
      kite.h       everything between Swift and Rust
    core/        the backend, Rust: hearing (transcribe.cpp), spelling, tidying, the model (llama.cpp)
    tests/       one folder per part, each with a run.sh that says what it needs
    tools/       the icon, the disk image, the film, and the overlay by itself
    site/        the home page

[docs/DESIGN.md](docs/DESIGN.md) says why it is built this way. [CONTRIBUTING.md](CONTRIBUTING.md) says how to change it.

## Licence

The code is MIT. The language model, [LFM3-VL-2B](https://huggingface.co/LiquidAI/LFM3-VL-2B-GGUF), is downloaded separately under Liquid AI's
LFM licence, which does not allow commercial use by organisations with 10 million US dollars or more in annual revenue. The speech model,
[Cohere Transcribe 2.0 nano](https://huggingface.co/CohereLabs/cohere-transcribe-2.0-nano), comes under the Apache License 2.0. See [NOTICE](NOTICE).

The music in the film is "Inventing Flight" by Bryan Teoh, from FreePD, in the public domain (CC0).
