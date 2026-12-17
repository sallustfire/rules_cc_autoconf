/**
 * @brief Pick compiler flags by autoconf check results, for autoconf_copts.
 */
#pragma once

#include <map>
#include <optional>
#include <string>
#include <vector>

#include "autoconf/private/checker/check_result.h"

namespace rules_cc_autoconf {

/**
 * @brief How the compiler reads the response file the flags go into.
 */
enum class CoptsDialect {
    /** GCC, Clang and MinGW: libiberty's (and LLVM's GNU) quoting. */
    kGnu,
    /** clang-cl: the Windows command-line quoting LLVM uses in cl mode. */
    kWindows,
    /**
     * cl.exe: no response file at all.  Bazel's MSVC toolchain passes every
     * compile through its own parameter file, and cl.exe does not read a
     * response file named inside another, so no flag can be applied.
     */
    kMsvc,
};

/**
 * @brief Parse a dialect name (`gnu`, `windows` or `msvc`).
 */
std::optional<CoptsDialect> parse_dialect(const std::string& name);

/**
 * @brief One flag and the condition under which it applies.
 */
struct CoptEntry {
    std::string flag{};
    std::string condition{};
};

/**
 * @brief The flags whose condition holds, in the order given, each once.
 *
 * @param entries Flags and their conditions (the condition syntax of
 * autoconf_srcs: names, `!`, `&&`, `||`, parentheses and comparisons).
 * @param results Check results by the names the conditions use.
 * @return The flags to apply.
 * @throws std::runtime_error if a condition cannot be parsed or names a
 * result missing from `results`.
 */
std::vector<std::string> select_copts(
    const std::vector<CoptEntry>& entries,
    const std::map<std::string, CheckResult>& results);

/**
 * @brief One argument as a line of a response file, quoted for `dialect`.
 *
 * An argument with no space, tab, quote or backslash is written as is.
 */
std::string quote_response_file_arg(const std::string& arg,
                                    CoptsDialect dialect);

}  // namespace rules_cc_autoconf
