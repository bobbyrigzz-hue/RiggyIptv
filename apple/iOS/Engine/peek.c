#include "peek.h"
#ifdef DEBUG
#include <execinfo.h>
#include <pthread.h>
#include <signal.h>
#include <string.h>
#include <unistd.h>
static void *frames[160];
static volatile sig_atomic_t count = -1;
static pthread_t main_thread;
static void on_signal(int s) { count = backtrace(frames, 160); }
void peek_start(void) { main_thread = pthread_self(); signal(SIGUSR2, on_signal); }
int peek(void **out, int max) {
    count = -1;
    if (pthread_kill(main_thread, SIGUSR2)) return 0;
    for (int i = 0; i < 100 && count < 0; i++) usleep(500);
    int n = count < 0 ? 0 : count; if (n > max) n = max;
    memcpy(out, frames, n * sizeof *out);
    return n;
}
#else
void peek_start(void) {}
int peek(void **out, int max) { return 0; }
#endif
