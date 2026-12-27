#ifndef PEEK_H
#define PEEK_H
/// For the speed check in debug builds: what the main thread is doing right now.
/// Call peek_start on the main thread, then peek from another one; gives the addresses it's in, innermost first.
void peek_start(void);
int peek(void **out, int max);
#endif
