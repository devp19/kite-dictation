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
Both models give their memory back after 2 minutes without use. They are back in a third of a second, while the first words are said.
What it wrote at the last pause is the draft for the next look at the same recording: the model checks it in one step and only writes what is new.
On 810 recordings that changed no text, and 14 seconds of speech take half as long at the end, with names on screen a third.

## Names

A speech model has never met the people you know, but their names are usually on screen. Three things that did not work: handing the names to
Apple's recogniser changed 0 of 240 transcripts. Putting them in Cohere's prompt made it write next to nothing. Making them likelier while it
writes helps, but on its own also puts names where nobody said one.

So a name is proposed first and then checked by ear. The recording is written down as always. The model then writes it a second time from what it already
heard, leaning towards the names (core/speech.patch adds that to transcribe.cpp); where the two differ, and where a word sounds like a name, there is
a proposal. Each one is put into the text, and the model says how likely the sound is with it. It is taken unless that is clearly worse. This costs
about 30 ms for a sentence. 299 of 398 names became 339 with computer voices, 246 of 344 became 283 on real calls, and on 570 recordings without
a name, 100 names on screen spoil 3, as before.

The names they taught her come first, then the front window from the cursor outwards, then the other windows that can be seen. At most 100 are
listened for: with 500 it finds fewer.

## Measurements

On an M5 Pro, with recorded speech. Not measured on a Mac with 8 GB of memory yet.

| | |
|---|---|
| From letting go of the key to the text, one sentence | 0.03 to 0.25 s |
| 51 seconds of speech, 188 words | 0.07 s |
| Clean-up cases right (`tests/writing`) | 524 of 539 |
| Rewrites right (`tests/writing`) | 149 of 169 |
| Words heard right, real recordings (`tests/speech`) | 93% (Apple's alone: 89%) |
| Names on screen spelled right, recorded business calls | 283 of 344 (without listening for them: 246) |
| Recordings without a name in them, spoilt by 100 names on screen | 3 of 570 |

## Swift

    Keys.swift      the key: onDown, onUp, onCancel (it was a shortcut), onFree (tapped twice: she listens on until one more tap), onEscape.
                    A tap is under 0.3 s, and 0.4 s is left for the second one. Hands free, other keys and shortcuts change nothing
    Ears.swift      start(onText:, onHeard:, onLevel:), stop() -> String, unsure: words Apple may have misheard
    Scribe.swift    the second pair of ears: the bridge to scribe.rs
    Context.swift   terms(): the names in the front window, through Accessibility, at most 150 ms. beside(): those in the other windows they see
    Names.swift     the names they taught her
    Eyes.swift      reads a window's picture, only when Accessibility says next to nothing
    Hands.swift     selectedText(), insert(text): fits it to the cursor, pastes, and puts the clipboard back. corrections(): names they put right
    Stage.swift     mode (idle, listening, writing), level, label, icon, caption(text). Never takes focus
    Presence.swift  the cloud, the pill, the caption. Sprite.swift draws the cloud, Words.swift the live words
    Welcome*.swift  the first launch: a try-out, the permissions one at a time, the key
    Menu.swift      the cloud in the menu bar and where her panel hangs. MenuCard.swift is what is on it, NamesPage.swift its second page
    App.swift       puts them together

## Rust

    terms.rs        fix: spells a misheard word like the name on screen that sounds the same. words.txt says which words are ordinary
    names.rs        which names may have been said and where, and which of them to take
    fit.rs          spaces, capital and full stop as the text around the cursor needs them. Where that is not clear, nothing changes but the space
    learn.rs        a name they put right by hand. Only if it sounds like what stood there: rewording teaches nothing
    tidy.rs         ums, repeats, spoken punctuation, addresses, "scratch that", one value corrected to another. Needs clear evidence
    mend.rs         finds where they may have started again or corrected themselves and writes out every reading. The model picks one;
                    unless it is sure, the words stay as they were said
    alike.rs        words that sound the same ("High, Maya"). The model says how likely the sentence is with each of them, and another one has
                    to be about 50 times likelier. On 767 recordings of real speech it changed 2 words, and neither for the worse
    rivals.rs       a word broken off for another one: "I wanna go outs- inside" is heard as "outside, inside". Finds such pairs; the first goes
                    only if judge.rs is sure and the sentence reads far better with either alone
    judge.rs        a network of 140 KB that reads what the model holds of the words around a pair in its middle layers. Asked in words, or by
                    how likely the sentence is, the model could not tell these from lists and names
    list.rs         "number one, …, number two, …" becomes a numbered list. Plain code
    text.rs         edit: is this about the selected text? Changes that need no model
    scribe.rs       turns sound into text: writes ahead at pauses, settles long talk piece by piece. speech.c is all it uses of transcribe.cpp
    model.rs        fetches both models once and checks them
    session.rs      one thread owns the model. Hear reads finished sentences ahead of time, Write does the rest
    engine.rs       llama.cpp. Each prompt is read once and stays in the cache; every request goes on from a copy that shares it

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
