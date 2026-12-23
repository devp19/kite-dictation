// What Kite needs of transcribe.cpp: open a model, turn sound into text, close it.
#include <stdlib.h>

#include "transcribe.h"

typedef struct {
    struct transcribe_model * model;
    struct transcribe_session * session;
} Speech;

static void nothing(transcribe_log_level level, const char * text, void * me) {
    (void) level, (void) text, (void) me;
}

void speech_close(Speech * s) {
    if (!s) return;
    if (s->session) transcribe_session_free(s->session);
    if (s->model) transcribe_model_free(s->model);
    free(s);
}

Speech * speech_open(const char * path) {
    transcribe_log_set(nothing, NULL);
    transcribe_init_backends_default();
    Speech * s = calloc(1, sizeof *s);
    if (transcribe_model_load_file(path, NULL, &s->model) || transcribe_session_init(s->model, NULL, &s->session)) {
        speech_close(s);
        return NULL;
    }
    return s;
}

// 16 kHz mono. NULL when it failed or was cut short; the text lasts until the next call.
const char * speech_text(Speech * s, const float * sound, int count, const char * language) {
    struct transcribe_run_params p;
    transcribe_run_params_init(&p);
    p.language = language;
    return transcribe_run(s->session, sound, count, &p) ? NULL : transcribe_full_text(s->session);
}
