// SPDX-License-Identifier: GPL-2.0-only
// Force-included (-include) only when compiling SpliX's cache.cpp and semaphore.cpp for the
// cache race test: routes their pthread_create and pthread_mutex_unlock calls to hooks.cpp.
// SpliX's sources are not changed.
#include <pthread.h>
#ifdef __cplusplus
extern "C" {
#endif
int test_pthread_create(pthread_t *, const pthread_attr_t *, void *(*)(void *), void *);
int test_pthread_mutex_unlock(pthread_mutex_t *);
#ifdef __cplusplus
}
#endif
#define pthread_create test_pthread_create
#define pthread_mutex_unlock test_pthread_mutex_unlock
