# Changing Kite

Keep it small. One file per responsibility, no abstraction with a single user, no third-party Swift packages, nothing that sends data anywhere.

Before a pull request:

    cargo fmt && cargo clippy --release -p kite-core --all-targets -- -D warnings
    cargo test --release -p kite-core
    ./build.sh

Then the tests of what you touched. None of them uses your microphone, speakers or clipboard.

| You changed | Run |
|---|---|
| Tidying, corrections, rewriting | `tests/writing/run.sh <model folder>` |
| Spelling of names | `tests/spelling/run.sh all` |
| Names checked by ear | `cargo run --release --example names <speech model file> <list>`: writes down recordings with names on screen, see core/examples/names.rs |
| Reading the screen and the cursor, learning | `tests/screen/run.sh` |
| Listening, typing | `tests/platform/run.sh` |
| Moving into Applications, updates | `tests/home/run.sh`, `tests/update/run.sh` |
| The welcome | `tests/welcome/run.sh <folder for pictures>` |
| The panel in the menu bar | `tests/menu/run.sh <folder for pictures>` |
| Anything between key and text | `tests/dictation/run.sh <model folder>` |
| Speech recognition | `MODELS=<model folder> tests/speech/run.sh <recordings>`; without `MODELS` it scores Apple's |
| How she looks and moves | `tests/overlay/run.sh` |
| The key | `tests/keys/run.sh`. It presses the real key: quit Kite and leave the mouse alone |

The model folder is `~/Library/Application Support/Kite/models` once Kite has run.

A wrong clean-up is most useful as a new line in `tests/writing/writing.mjs`: what was heard, and what should have been typed.
