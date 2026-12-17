#pragma once

#include <string>
#include <string_view>
#include <vector>

namespace rules_cc_autoconf {

/**
 * @brief Whether a compiler's output says that it did not apply one of
 * `flags`, although it may have exited 0.
 *
 * Several compilers skip an option they do not know with a warning rather
 * than an error: cl.exe (`Command line warning D9002 : ignoring unknown
 * option '-fno-strict-aliasing'`), clang-cl (`unknown argument ignored in
 * clang-cl: '-mavx2'`), clang for some options (`unknown warning option
 * '-Wno-foo'`, `argument unused during compilation: '-mavx2'`, `optimization
 * flag '-ffoo' is not supported`).  A compile that exits 0 under such a
 * warning has not shown that the compiler takes the flag.  CMake's
 * `check_compiler_flag` reads the same diagnostics for the same reason.
 *
 * A line counts only when it names one of `flags` as a word of its own (not
 * as part of a longer option: `-mavx` is not named by a line about `-mavx2`)
 * and holds one of the phrases compilers use for an option they skip.  Lines
 * about the toolchain's own flags (`D9025 : overriding '/W3' with '/W4'`) or
 * about the program do not count, nor does a flag named only as the
 * bracketed tag at the end of a warning it turned on (`unused variable 'x'
 * [-Wunused-variable]`).
 *
 * @param output What the compiler wrote to stdout and stderr.
 * @param flags The flags under test.
 * @return true if a line of `output` says that one of `flags` was not
 * applied.
 */
bool compiler_ignored_flag(std::string_view output,
                           const std::vector<std::string>& flags);

}  // namespace rules_cc_autoconf
