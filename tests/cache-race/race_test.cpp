// SPDX-License-Identifier: GPL-2.0-only
// Regression test for a race in SpliX's page cache (macos/patches/cache.cpp.patch).
//
// The main thread waits for page 1 while a producer thread registers it, as a compression
// thread does. The cache controller takes the page from its waiting list (its 2nd unlock)
// and puts it in the page table (3rd unlock). Right then the producer posts the "page
// available" semaphore through setNumberOfPages(), as a compression thread does when it
// reaches the end of the document. The main thread wakes, takes page 1 from the table and
// deletes its cache entry, while the controller is paused after that unlock (hooks.cpp).
// Unpatched, the controller reads the deleted entry afterwards, or the main thread follows
// links that were never set; AddressSanitizer stops the program. Patched, it passes.
#include <pthread.h>
#include <stdio.h>
#include <unistd.h>
#include "page.h"
#include "cache.h"

int test_controller_unlocks();

static void *producer(void *)
{
    Page *page = new Page();
    page->setPageNr(1);
    int before = test_controller_unlocks();
    registerPage(page);
    while (test_controller_unlocks() < before + 3)
        usleep(1000);
    setNumberOfPages(1);
    return NULL;
}

int main()
{
    pthread_t t;

    if (!initializeCache())
        return 2;
    if (pthread_create(&t, NULL, producer, NULL))
        return 2;
    Page *page = getNextPage();
    if (!page || page->pageNr() != 1) {
        fprintf(stderr, "race_test: did not get page 1\n");
        return 1;
    }
    delete page;
    pthread_join(t, NULL);
    sleep(1);  // let the controller finish touching the entry before stopping it
    if (!uninitializeCache())
        return 1;
    return 0;
}
