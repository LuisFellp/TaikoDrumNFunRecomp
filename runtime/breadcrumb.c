// A ring of the last events of the session (files the game opens, buttons pressed, a save mounted, a sound decoder opened), printed with the
// crash and hang reports: when a crash only shows up now and then, the ring says which screen the player was on and what they pressed last.
// Cheap enough to be always on: a counter, a copy of a short line. Threads write at once without a lock; a line that two threads hit at the
// same moment may come out mixed, which is fine for a trail.
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "breadcrumb.h"
#include "platform.h"
#include "rt.h"

#define CRUMBS 512
#define CRUMB_TEXT 150

static struct {
    uint64_t ns;
    char text[CRUMB_TEXT];
} g_ring[CRUMBS];
static volatile uint32_t g_next;
static uint64_t g_start;
static FILE *g_file;  // LARECOMP_CRUMBS=<file>: every event of the session, one line each: "<seconds>\t<event>" (to measure how long a screen or a load took)
static int g_file_tried;

void breadcrumb(const char *fmt, ...) {
    uint64_t now = plat_now_ns();
    if (!g_start) g_start = now;
    if (!g_file_tried) {
        g_file_tried = 1;
        const char *path = getenv("LARECOMP_CRUMBS");
        if (path && *path) g_file = fopen(path, "w");
    }
    uint32_t i = __atomic_fetch_add(&g_next, 1, __ATOMIC_RELAXED) % CRUMBS;
    g_ring[i].ns = now - g_start;
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(g_ring[i].text, CRUMB_TEXT, fmt, ap);
    va_end(ap);
    if (g_file) {
        fprintf(g_file, "%.4f\t%s\n", (double)g_ring[i].ns / 1e9, g_ring[i].text);
        fflush(g_file);
    }
}

void breadcrumb_dump(const char *prefix, int last) {
    uint32_t n = __atomic_load_n(&g_next, __ATOMIC_RELAXED);
    uint32_t count = n < CRUMBS ? n : CRUMBS;
    if (last > 0 && (uint32_t)last < count) count = (uint32_t)last;
    rt_log("%s the last %u events of the session (seconds since the first one):\n", prefix, count);
    for (uint32_t k = 0; k < count; k++) {
        uint32_t i = (n - count + k) % CRUMBS;
        rt_log("%s   t=%8.2f  %s\n", prefix, (double)g_ring[i].ns / 1e9, g_ring[i].text);
    }
}
