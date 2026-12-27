// MobileVLCKit brings along a clock_gettime of its own, made for iPhones from before iOS 10, and gives it out
// to the whole app. It only knows the time of day: asked for any other clock it writes nothing, and whoever
// asked goes on with whatever happened to be in memory. FFmpeg measures every wait and time-out that way, so
// waiting for a busy provider could take no time at all, or for ever.
//
// A function of the app itself comes before those of any library, so everything we link uses this one.
#include <stdint.h>
#include <time.h>

int clock_gettime(clockid_t which, struct timespec *t) {
    uint64_t n = clock_gettime_nsec_np(which);
    if (!n) return -1;
    t->tv_sec = (time_t)(n / 1000000000);
    t->tv_nsec = (long)(n % 1000000000);
    return 0;
}
