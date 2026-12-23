// The whole surface between the Swift shell and the Rust backend.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef struct Kite Kite;

enum {
  KITE_PROGRESS = 0, // value: 0..1 model download
  KITE_READY    = 1, // model loaded and warm
  KITE_DONE     = 2, // text: what to type, value: ms since the request
  KITE_ERROR    = 3, // text: message
};

// Called on the backend's threads. `text` is UTF-8, not NUL-terminated, valid only during the call.
typedef void (*KiteCallback)(void *ctx, uint64_t turn, int32_t kind,
                              const char *text, size_t len, double value);

// Starts the backend; it downloads (first run) and loads the model in the background.
Kite *kite_new(const char *model_dir, KiteCallback cb, void *ctx);
void kite_free(Kite *);

// Key went down: reload the model now if it was released while idle.
void kite_warm(Kite *);

// Everything said so far, as often as it changes: long dictations are cleaned up while they are still spoken.
// `terms`: names on their screen, one a line, to be spelled as they are there. `unsure`: words that were hard to hear, one a line.
void kite_hear(Kite *, const char *spoken, const char *terms, const char *unsure);

// Key went up. Cleans up `spoken`, or, when it starts with her name and something is selected, applies it to `selected`.
// Replies with DONE or ERROR. Returns the turn id.
uint64_t kite_write(Kite *, const char *spoken, const char *selected, const char *terms, const char *unsure);

// Drop what is under way. No more events for earlier turns.
void kite_cancel(Kite *);

// Hears better than macOS, which only shows the words while they talk. Works by itself, next to a Kite.
typedef struct KiteScribe KiteScribe;

// Everything said so far, whenever there was a pause, and at the `end` all of it. NULL when it could not be written down.
// Called on the scribe's thread; `text` is UTF-8, not NUL-terminated, valid only during the call.
typedef void (*KiteHeard)(void *ctx, uint64_t take, const char *text, size_t len, bool end);

// Fetches its model in the background if it has to.
KiteScribe *kite_scribe_new(const char *model_dir, KiteHeard cb, void *ctx);
void kite_scribe_free(KiteScribe *);

// Key went down. `take` comes back with the text. `language` such as "en". False when it cannot help: no model yet, or a language it does not know.
bool kite_scribe_start(KiteScribe *, uint64_t take, const char *language);

// Names that may be said, one a line, the likeliest first: those that sound like what was said are written that way. May come at any time before `finish`.
void kite_scribe_names(KiteScribe *, uint64_t take, const char *names);

// 16 kHz mono, as it comes in. Callable from any thread.
void kite_scribe_sound(KiteScribe *, const float *sound, size_t count);

// Key went up, and all sound is in. Answers with `end`.
void kite_scribe_finish(KiteScribe *);

// Is it an everyday English word? Callable from any thread.
bool kite_ordinary(const char *word);

// These are callable from any thread. What comes back is freed with `kite_text_free`.

// `text` as it has to be typed between `before` and `after`, what is around the cursor: spaces, capital, full stop.
char *kite_fit(const char *text, const char *before, const char *after);

// The names they corrected by hand, one a line. `typed`: what was typed, `now`: what the field holds a little later.
char *kite_learn(const char *typed, const char *now);

void kite_text_free(char *text);
