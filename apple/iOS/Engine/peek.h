#ifndef PEEK_H
#define PEEK_H
/// For the speed check in debug builds: what the main thread is doing right now.
/// Call peek_start on the main thread, then peek from another one; gives the addresses it's in, innermost first.
void peek_start(void);
int peek(void **out, int max);
/// What every thread is doing, written to the end of a file: on a busy Mac `sample` never comes to an end. (peek_start first.)
void peek_all(const char *path, const char *why);
/// How many threads the app has, and how many megabytes of memory.
int peek_threads(void);
int peek_memory(void);
#endif
