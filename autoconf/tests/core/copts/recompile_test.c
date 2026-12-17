/* The flags of autoconf_copts reach a compile again after they change.
 *
 * RECOMPILE_FLAGS comes from the response file only; the expected value comes
 * from the test's arguments, which follow the same build setting.  Built once,
 * then again with that setting flipped in the same output base, an object
 * that Bazel kept from the first build still holds the old value. */
#include <stdio.h>
#include <stdlib.h>

#include "autoconf/tests/core/copts/recompile_lib.h"

int main(int argc, char** argv) {
    int expected;
    int failures = 0;

    if (argc != 2) {
        fprintf(stderr, "usage: %s EXPECTED_RECOMPILE_FLAGS\n", argv[0]);
        return 2;
    }
    expected = atoi(argv[1]);
    if (RECOMPILE_FLAGS != expected) {
        fprintf(stderr,
                "the test's own compile has RECOMPILE_FLAGS=%d, but this "
                "build's flags give %d: it was not compiled again after its "
                "flags changed\n",
                RECOMPILE_FLAGS, expected);
        ++failures;
    }
    if (recompile_lib_flags() != expected) {
        fprintf(stderr,
                "the library's compile has RECOMPILE_FLAGS=%d, but this "
                "build's flags give %d: it was not compiled again after its "
                "flags changed\n",
                recompile_lib_flags(), expected);
        ++failures;
    }
    if (failures == 0) {
        printf(
            "RECOMPILE_FLAGS=%d in both compiles, as this build's flags say\n",
            expected);
    }
    return failures == 0 ? 0 : 1;
}
