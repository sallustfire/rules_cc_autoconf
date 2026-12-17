// Unit tests for compiler_ignored_flag: whether a compiler's output says that
// it skipped a flag under test.  The outputs are what cl.exe, clang-cl, clang
// and gcc print, so the MSVC and clang-cl cases run on any host.

#include "autoconf/private/checker/flag_diagnostics.h"

#include <iostream>
#include <string>
#include <vector>

using rules_cc_autoconf::compiler_ignored_flag;

static int test_count = 0;
static int pass_count = 0;

#define TEST(name)                          \
    std::cout << "  " << #name << "... ";   \
    test_count++;                           \
    if (test_##name()) {                    \
        std::cout << "PASSED" << std::endl; \
        pass_count++;                       \
    } else {                                \
        std::cout << "FAILED" << std::endl; \
    }

namespace {

bool ignored(const std::string& output, const std::string& flag) {
    return compiler_ignored_flag(output, std::vector<std::string>{flag});
}

// cl.exe warns and exits 0 for an option it does not know.
bool test_msvc_unknown_option() {
    return ignored(
        "conftest.c\n"
        "cl : Command line warning D9002 : ignoring unknown option "
        "'-fno-strict-aliasing'\n",
        "-fno-strict-aliasing");
}

// The code, not the English words, marks it: cl.exe speaks the system's
// language.
bool test_msvc_unknown_option_localized() {
    return ignored(
        "cl : Befehlszeile warning D9002 : Unbekannte Option "
        "\"-mavx2\" wird ignoriert.\r\n",
        "-mavx2");
}

// D9025 is about the toolchain's own flags (`/Wall /W3` from a .bazelrc): an
// option that was applied, then overridden.  It does not say the flag under
// test was skipped.
bool test_msvc_override_is_not_a_skip() {
    return !ignored(
        "cl : Command line warning D9025 : overriding '/Wall' with '/W3'\n"
        "conftest.c\n",
        "/Wall");
}

bool test_clang_cl_unknown_argument() {
    return ignored(
        "clang-cl: warning: unknown argument ignored in clang-cl: "
        "'-fno-strict-aliasing' [-Wunknown-argument]\n",
        "-fno-strict-aliasing");
}

bool test_clang_argument_unused() {
    return ignored(
        "clang: warning: argument unused during compilation: '-mavx2' "
        "[-Wunused-command-line-argument]\n",
        "-mavx2");
}

bool test_clang_unknown_warning_option() {
    return ignored(
        "warning: unknown warning option '-Wno-such-warning'; did you mean "
        "'-Wno-#warnings'? [-Wunknown-warning-option]\n"
        "1 warning generated.\n",
        "-Wno-such-warning");
}

bool test_clang_optimization_flag_not_supported() {
    return ignored(
        "clang: warning: optimization flag '-fno-tree-vectorize' is not "
        "supported [-Wignored-optimization-argument]\n",
        "-fno-tree-vectorize");
}

// GCC quotes with U+2018 and U+2019 under a UTF-8 locale.
bool test_gcc_option_for_another_language() {
    return ignored(
        "cc1: warning: command-line option \xE2\x80\x98-fno-rtti\xE2\x80\x99 "
        "is valid for C++/D/ObjC++ but not for C\n",
        "-fno-rtti");
}

// A line about a longer option does not name a shorter one it starts with.
bool test_longer_option_is_another_flag() {
    return !ignored(
        "cl : Command line warning D9002 : ignoring unknown option "
        "'-mavx2'\n",
        "-mavx");
}

bool test_flag_named_without_a_skip() {
    return !ignored(
        "conftest.c:1:1: warning: '-fvisibility=hidden' seen here\n",
        "-fvisibility=hidden");
}

// A warning that the flag turned on names it in brackets: the flag was applied.
bool test_flag_as_a_warnings_tag() {
    return !ignored(
               "conftest.c:3:9: warning: unused variable 'x' "
               "[-Wunused-variable]\n",
               "-Wunused-variable") &&
           ignored(
               "warning: unknown warning option '-Wno-such-warning' "
               "[-Wunknown-warning-option]\n",
               "-Wno-such-warning");
}

bool test_clean_output() {
    return !ignored("", "-fno-strict-aliasing") &&
           !ignored("conftest.c\n", "-fno-strict-aliasing");
}

bool test_any_of_several_flags() {
    return compiler_ignored_flag(
               "clang: warning: argument unused during compilation: "
               "'-msse4.1'\n",
               std::vector<std::string>{"-mavx2", "-msse4.1"}) &&
           !compiler_ignored_flag(
               "clang: warning: argument unused during compilation: "
               "'-msse4.1'\n",
               std::vector<std::string>{"-mavx2"});
}

// The skip must be on the line that names the flag.
bool test_phrase_on_another_line() {
    return !ignored(
        "cl : Command line warning D9002 : ignoring unknown option '/Zq'\n"
        "conftest.c(1): note: built with '-fno-strict-aliasing'\n",
        "-fno-strict-aliasing");
}

}  // namespace

int main() {
    std::cout << "compiler_ignored_flag tests:" << std::endl;
    TEST(msvc_unknown_option);
    TEST(msvc_unknown_option_localized);
    TEST(msvc_override_is_not_a_skip);
    TEST(clang_cl_unknown_argument);
    TEST(clang_argument_unused);
    TEST(clang_unknown_warning_option);
    TEST(clang_optimization_flag_not_supported);
    TEST(gcc_option_for_another_language);
    TEST(longer_option_is_another_flag);
    TEST(flag_named_without_a_skip);
    TEST(flag_as_a_warnings_tag);
    TEST(clean_output);
    TEST(any_of_several_flags);
    TEST(phrase_on_another_line);
    std::cout << pass_count << "/" << test_count << " passed" << std::endl;
    return pass_count == test_count ? 0 : 1;
}
