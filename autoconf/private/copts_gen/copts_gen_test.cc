// Unit tests for the flag selection and response-file quoting of copts_gen.

#include "autoconf/private/copts_gen/copts_gen.h"

#include <iostream>
#include <map>
#include <stdexcept>
#include <string>
#include <vector>

using rules_cc_autoconf::CheckResult;
using rules_cc_autoconf::CoptEntry;
using rules_cc_autoconf::CoptsDialect;
using rules_cc_autoconf::parse_dialect;
using rules_cc_autoconf::quote_response_file_arg;
using rules_cc_autoconf::select_copts;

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

// Results as a flag check writes them: "1" when the compiler takes the flag,
// "0" and no success when it does not (cl.exe's D9002 included).
std::map<std::string, CheckResult> flag_results() {
    std::map<std::string, CheckResult> results;
    results.emplace("HAVE_FLAG__FNO_STRICT_ALIASING",
                    CheckResult("HAVE_FLAG__FNO_STRICT_ALIASING", "1", true));
    results.emplace("HAVE_FLAG__MAVX2",
                    CheckResult("HAVE_FLAG__MAVX2", "0", false));
    results.emplace("HAVE_VISIBILITY",
                    CheckResult("HAVE_VISIBILITY", "1", true));
    return results;
}

bool test_flag_taken() {
    const std::vector<std::string> flags = select_copts(
        {{"-fno-strict-aliasing", "HAVE_FLAG__FNO_STRICT_ALIASING"}},
        flag_results());
    return flags == std::vector<std::string>{"-fno-strict-aliasing"};
}

bool test_flag_refused() {
    return select_copts({{"-mavx2", "HAVE_FLAG__MAVX2"}}, flag_results())
        .empty();
}

// A flag gated on another probe than its own flag check, as xz's
// -fvisibility=hidden follows its HAVE_VISIBILITY probe.
bool test_compound_and_value_conditions() {
    const std::vector<std::string> flags =
        select_copts({{"-fvisibility=hidden", "HAVE_VISIBILITY==1"},
                      {"-DNO_AVX2=1", "!HAVE_FLAG__MAVX2"},
                      {"-DBOTH=1", "HAVE_VISIBILITY && HAVE_FLAG__MAVX2"},
                      {"-DEITHER=1", "HAVE_VISIBILITY || HAVE_FLAG__MAVX2"}},
                     flag_results());
    return flags == std::vector<std::string>{"-fvisibility=hidden",
                                             "-DNO_AVX2=1", "-DEITHER=1"};
}

bool test_order_kept_and_repeats_dropped() {
    const std::vector<std::string> flags = select_copts(
        {{"-fvisibility=hidden", "HAVE_VISIBILITY"},
         {"-fno-strict-aliasing", "HAVE_FLAG__FNO_STRICT_ALIASING"},
         {"-fvisibility=hidden", "HAVE_FLAG__FNO_STRICT_ALIASING"}},
        flag_results());
    return flags == std::vector<std::string>{"-fvisibility=hidden",
                                             "-fno-strict-aliasing"};
}

bool test_missing_result_is_an_error() {
    try {
        select_copts({{"-mavx512f", "HAVE_FLAG__MAVX512F"}}, flag_results());
    } catch (const std::runtime_error& e) {
        return std::string(e.what()).find("HAVE_FLAG__MAVX512F") !=
               std::string::npos;
    }
    return false;
}

bool test_dialects() {
    return parse_dialect("gnu") == CoptsDialect::kGnu &&
           parse_dialect("windows") == CoptsDialect::kWindows &&
           parse_dialect("msvc") == CoptsDialect::kMsvc &&
           !parse_dialect("cl").has_value();
}

bool test_plain_flag_unquoted() {
    return quote_response_file_arg("-msse4.1", CoptsDialect::kGnu) ==
               "-msse4.1" &&
           quote_response_file_arg("-msse4.1", CoptsDialect::kWindows) ==
               "-msse4.1";
}

bool test_gnu_quoting() {
    return quote_response_file_arg("-DNAME=\"a b\"", CoptsDialect::kGnu) ==
               "-DNAME=\\\"a\\ b\\\"" &&
           quote_response_file_arg("-I C:\\x", CoptsDialect::kGnu) ==
               "-I\\ C:\\\\x";
}

bool test_windows_quoting() {
    return quote_response_file_arg("-DNAME=\"a b\"", CoptsDialect::kWindows) ==
               "\"-DNAME=\\\"a b\\\"\"" &&
           quote_response_file_arg("-IC:\\dir\\", CoptsDialect::kWindows) ==
               "\"-IC:\\dir\\\\\"";
}

}  // namespace

int main() {
    std::cout << "copts_gen tests:" << std::endl;
    TEST(flag_taken);
    TEST(flag_refused);
    TEST(compound_and_value_conditions);
    TEST(order_kept_and_repeats_dropped);
    TEST(missing_result_is_an_error);
    TEST(dialects);
    TEST(plain_flag_unquoted);
    TEST(gnu_quoting);
    TEST(windows_quoting);
    std::cout << pass_count << "/" << test_count << " passed" << std::endl;
    return pass_count == test_count ? 0 : 1;
}
