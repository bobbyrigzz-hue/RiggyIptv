#include "peek.h"
#ifdef DEBUG
#include <execinfo.h>
#include <fcntl.h>
#include <mach/mach.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
static void *frames[512];
static volatile sig_atomic_t count = -1;
static pthread_t main_thread;
static void on_signal(int s) { count = backtrace(frames, 512); }
void peek_start(void) { main_thread = pthread_self(); signal(SIGUSR2, on_signal); }
int peek(void **out, int max) {
    count = -1;
    if (pthread_kill(main_thread, SIGUSR2)) return 0;
    for (int i = 0; i < 100 && count < 0; i++) usleep(500);
    int n = count < 0 ? 0 : count; if (n > max) n = max;
    memcpy(out, frames, n * sizeof *out);
    return n;
}
static volatile sig_atomic_t told;
static int out_fd = -1;
static void on_ask(int s) { void *f[64]; int n = backtrace(f, 64); backtrace_symbols_fd(f, n, out_fd); told = 1; }
void peek_all(const char *path, const char *why) {
    thread_act_array_t list; mach_msg_type_number_t n = 0;
    if ((out_fd = open(path, O_WRONLY | O_CREAT | O_APPEND, 0644)) < 0) return;
    signal(SIGUSR1, on_ask);
    dprintf(out_fd, "\n=== %s\n", why);
    if (task_threads(mach_task_self(), &list, &n) == KERN_SUCCESS) for (mach_msg_type_number_t i = 0; i < n; i++) {
        pthread_t p = pthread_from_mach_thread_np(list[i]);
        thread_basic_info_data_t b; mach_msg_type_number_t c = THREAD_BASIC_INFO_COUNT;
        int busy = thread_info(list[i], THREAD_BASIC_INFO, (thread_info_t)&b, &c) == KERN_SUCCESS ? b.cpu_usage * 100 / TH_USAGE_SCALE : -1;
        char name[64] = "";
        if (p) pthread_getname_np(p, name, sizeof name);
        dprintf(out_fd, "-- %d %s, %d %%\n", i, p == main_thread ? "main" : name, busy);
        if (!p || p == pthread_self()) continue;
        // Those of the system's own pool can't be asked.
        told = 0;
        if (pthread_kill(p, SIGUSR1)) continue;
        for (int k = 0; k < 300 && !told; k++) usleep(1000);
        if (!told) dprintf(out_fd, "   no answer\n");
    }
    close(out_fd);
}
int peek_threads(void) {
    thread_act_array_t list; mach_msg_type_number_t n = 0;
    if (task_threads(mach_task_self(), &list, &n) != KERN_SUCCESS) return 0;
    for (mach_msg_type_number_t i = 0; i < n; i++) mach_port_deallocate(mach_task_self(), list[i]);
    vm_deallocate(mach_task_self(), (vm_address_t)list, n * sizeof *list);
    return (int)n;
}
int peek_memory(void) {
    task_vm_info_data_t v; mach_msg_type_number_t n = TASK_VM_INFO_COUNT;
    return task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&v, &n) == KERN_SUCCESS ? (int)(v.phys_footprint >> 20) : 0;
}
#else
void peek_all(const char *path, const char *why) {}
int peek_threads(void) { return 0; }
int peek_memory(void) { return 0; }
void peek_start(void) {}
int peek(void **out, int max) { return 0; }
#endif
