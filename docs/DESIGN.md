# Kite design

Hold a key, talk, let go: what you meant is typed where the cursor is. Everything runs on the Mac.

## Shape

    app/   Swift shell: microphone, key, pixels, typing. No decisions about language.
    core/  Rust backend: spelling, tidying, the model. No Apple frameworks.
    app/kite.h is the entire boundary.

Rules: one file per responsibility, no abstraction with a single user, no third-party Swift packages. UI is main-thread only.
Nothing blocks the main thread for more than 2 ms.

## Why it feels instant

    key down     open the mic, warm the model, read the selection and the names on screen
    talking      words appear as they are recognised; every finished sentence is cleaned up already    <- while you are still talking
    key up       only the last sentence is left

## Two pairs of ears

Apple's recogniser shows words while they are being said, and gets one in nine wrong. Cohere Transcribe gets one in fifteen wrong on the
same 770 recordings, and is slower to show anything. So both listen: Apple's words are what you see, Cohere's are what is typed. Kite writes
ahead at every pause, so letting go leaves a fraction of a second of work. Apple's words are typed when the speech model is not there yet,
fails, takes over 6 s, or doesn't know the language (it knows 14). When Apple heard nothing, nothing is typed: out of silence the speech
model makes up a sentence.

Its library brings its own copy of ggml, llama.cpp another. core/build.rs builds it as one object that shows only `speech_*`, so the two never meet.
Both models give their memory back after 10 minutes without use, on Macs with 8 GB after 2.

## Swift

    Keys.swift      the key: onDown, onUp, onCancel (it was a shortcut), onEscape
    Ears.swift      start(onText:, onHeard:, onLevel:), stop() -> String, unsure: words Apple may have misheard
    Scribe.swift    the second pair of ears: the bridge to scribe.rs
    Context.swift   terms(): the names in the front window, through Accessibility, at most 150 ms
    Eyes.swift      reads a window's picture, only when Accessibility says next to nothing
    Hands.swift     selectedText(), insert(text): pastes, and puts the clipboard back
    Stage.swift     mode (idle, listening, writing), level, label, icon, caption(text). Never takes focus
    Presence.swift  the cloud, the pill, the caption. Sprite.swift draws the cloud, Words.swift the live words
    Welcome*.swift  the first launch: a try-out, the permissions one at a time, the key
    Menu.swift      the cloud in the menu bar and where her panel hangs. MenuCard.swift is what is on it
    App.swift       puts them together

## Rust

    terms.rs        fix: spells a misheard word like the name on screen that sounds the same. words.txt says which words are ordinary
    tidy.rs         ums, repeats, spoken punctuation, addresses, "scratch that", one value corrected to another. Needs clear evidence
    mend.rs         finds where they may have started again or corrected themselves and writes out every reading. The model picks one;
                    unless it is sure, the words stay as they were said
    alike.rs        words that sound the same ("High, Maya"). The model says how likely the sentence is with each of them, and another one has
                    to be about 50 times likelier. On 767 recordings of real speech it changed 2 words, and neither for the worse
    list.rs         "number one, …, number two, …" becomes a numbered list. Plain code
    text.rs         edit: is this about the selected text? Changes that need no model
    scribe.rs       turns sound into text: writes ahead at pauses, settles long talk piece by piece. speech.c is all it uses of transcribe.cpp
    model.rs        fetches both models once and checks them
    session.rs      one thread owns the model. Hear reads finished sentences ahead of time, Write does the rest
    engine.rs       llama.cpp. Each prompt is read once and snapshotted; every request starts from there

Why the model picks and does not write: asked to write, a 2B model answered questions, dropped half of a long dictation and made up words.
Picking, it can do none of that, and takes a tenth of the time.

## Look (1440 pt wide)

Motion: `v += (target - v) * (1 - exp(-dt / 0.088))` for every size change. No other easing for sizes.

Kite   124 pt square under the notch, drawn by one ray-marched shader (Sprite.swift) that also makes the
       app icon. A small cloud: five puffs that drift and melt together, white on top and sky blue below. They swell
       with a voice and roll around each other in thought; small dark eyes set wide, tiny mouth, no limbs except a puff that comes out to wave. Keeps her volume: flatter is wider. Stretches up to
       listen, sways while she writes, jiggles whenever her state changes. Looks toward
       the pointer, blinks every 2-6 s.
Start  2.8 s, once per launch: she drops out of the notch, splats, jiggles, opens her eyes, waves, shrinks
       from 250 to 124 pt and shows one line on how to begin. A key cuts it short.
Pill   26 high, white 94%, under the sprite: app icon when there is one, state in 12.5 medium, stop button.
Caption 17 pt medium, tracking -0.17, line 20, centred, 12 under the pill, max width 560. Your words are
       in quotes at 35% opacity; Kite's are not. New words fade in over 120 ms. Legible on any backdrop.
Keys   everything pressable in the welcome is a block with a visible side (Press.swift): down in 40 ms, a springy way up, three sparks,
       and a click made from a few fading waves (Sound.swift). A finished step stays pressed in.
Panel  340 wide, under the menu bar icon, springs out of it. The same sky, blocks and sounds as the welcome; the switches are the home page's.
       It never takes the front from the app they are in, and goes away as soon as the key is held.
Reduce Motion: crossfades only.
