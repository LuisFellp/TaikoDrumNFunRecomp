// The session's trail of events, printed with crash and hang reports (runtime/breadcrumb.c).
#pragma once

void breadcrumb(const char *fmt, ...) __attribute__((format(printf, 1, 2)));
void breadcrumb_dump(const char *prefix, int last);  // the last `last` events (all, if 0), oldest first
