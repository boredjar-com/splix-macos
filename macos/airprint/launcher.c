// SPDX-License-Identifier: GPL-2.0-only
//
// splix-airprint-launcher: the program launchd starts for the AirPrint bridge.
//
// It does one thing: it becomes "/bin/bash <its own folder>/splix-airprint-service", with the
// same environment. The service itself is a shell script, and a script cannot carry a code
// signature that macOS shows to the user. This small binary can: built with the project's
// Developer ID, it lets macOS say whose background item this is, where it would otherwise
// list an item from an unidentified developer.
#include <libgen.h>
#include <limits.h>
#include <mach-o/dyld.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

int main(void) {
    char self[PATH_MAX], resolved[PATH_MAX], script[PATH_MAX];
    uint32_t size = sizeof(self);

    // Its own location, not the working folder and not argv[0]: launchd may start it from
    // anywhere, and the script to run is the one installed beside it.
    if (_NSGetExecutablePath(self, &size) != 0 || realpath(self, resolved) == NULL) {
        fprintf(stderr, "splix-airprint-launcher: cannot find my own location\n");
        return 1;
    }
    if (snprintf(script, sizeof(script), "%s/splix-airprint-service", dirname(resolved)) >= (int)sizeof(script)) {
        fprintf(stderr, "splix-airprint-launcher: path too long\n");
        return 1;
    }
    if (access(script, R_OK) != 0) {
        perror(script);
        return 1;
    }
    char *const args[] = {"/bin/bash", script, NULL};
    execv(args[0], args);
    perror("splix-airprint-launcher: /bin/bash");
    return 1;
}
