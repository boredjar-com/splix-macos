// SPDX-License-Identifier: GPL-2.0-only
// The only thread cache.cpp creates is SpliX's cache controller. These hooks count the
// mutexes it releases and make it pause for a moment after each one, so that whatever it
// does after releasing a lock happens late, every time, instead of rarely.
#include <atomic>
#include <pthread.h>
#include <unistd.h>

static thread_local bool is_controller = false;
static std::atomic<int> controller_unlocks(0);

int test_controller_unlocks() { return controller_unlocks.load(); }

struct Start { void *(*fn)(void *); void *arg; };

static void *trampoline(void *p)
{
    Start s = *(Start *)p;
    delete (Start *)p;
    is_controller = true;
    return s.fn(s.arg);
}

extern "C" int test_pthread_create(pthread_t *t, const pthread_attr_t *a,
    void *(*fn)(void *), void *arg)
{
    return pthread_create(t, a, trampoline, new Start{fn, arg});
}

extern "C" int test_pthread_mutex_unlock(pthread_mutex_t *m)
{
    int r = pthread_mutex_unlock(m);
    if (is_controller) {
        controller_unlocks++;
        usleep(200000);
    }
    return r;
}
