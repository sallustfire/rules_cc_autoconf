/* The defines of autoconf_copts come from a forced include: they are there
 * before the first line of the source. */
#ifndef SIZEOF_INT
#error "SIZEOF_INT should come from the autoconf_copts defines"
#endif
#if _FILE_OFFSET_BITS != 64
#error "_FILE_OFFSET_BITS should be 64, from AC_SYS_LARGEFILE"
#endif
#ifdef HAVE_RULES_CC_AUTOCONF_NO_SUCH_HEADER_H
#error "a failed check should define nothing"
#endif

#include <stdio.h>

#include "autoconf/tests/core/copts/config.h"

/* A flag is on in this compile exactly when its check found the compiler
 * takes it. */
#if defined(HAVE_FLAG__FEXCEPTIONS) != defined(__EXCEPTIONS)
#error "-fexceptions should be applied exactly when the compiler takes it"
#endif
#if defined(HAVE_FLAG__MAVX2) != defined(__AVX2__)
#error "-mavx2 should be applied exactly when the compiler takes it"
#endif
#ifdef HAVE_FLAG__FNO_SUCH_OPTION_ANYWHERE
#error "no compiler takes -fno-such-option-anywhere"
#endif

typedef char sizeof_int_matches[SIZEOF_INT == sizeof(int) ? 1 : -1];

int main(void) {
    printf("SIZEOF_INT = %d\n", SIZEOF_INT);
    return 0;
}
