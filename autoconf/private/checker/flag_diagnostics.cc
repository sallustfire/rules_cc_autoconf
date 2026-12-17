#include "autoconf/private/checker/flag_diagnostics.h"

#include <algorithm>
#include <cctype>

namespace rules_cc_autoconf {

namespace {

// What compilers say of an option they did not apply, lowercased.  `d9002` is
// cl.exe's code for "ignoring unknown option", which stays the same in every
// language cl.exe speaks; "but not for" is GCC's "command-line option
// '-fno-rtti' is valid for C++/ObjC++ but not for C", a warning under which it
// compiles C without the option.
constexpr std::string_view kSkippedPhrases[] = {
    "d9002",    "unknown", "unrecognized",  "unrecognised", "ignored",
    "ignoring", "unused",  "not supported", "unsupported",  "but not for",
};

// Characters that continue an option word: a flag found with one of these on
// either side is part of a longer option (`-mavx` inside `-mavx2`), not the
// flag itself.
bool continues_option_before(char c) {
    const unsigned char u = static_cast<unsigned char>(c);
    return std::isalnum(u) || c == '_' || c == '-' || c == '=' || c == ':' ||
           c == '.' || c == '/';
}

bool continues_option_after(char c) {
    const unsigned char u = static_cast<unsigned char>(c);
    return std::isalnum(u) || c == '_' || c == '-' || c == '=' || c == ':' ||
           c == '.' || c == '+';
}

// GCC and Clang end a warning with the option that controls it, in brackets:
// "unused variable 'x' [-Wunused-variable]".  That tag says the flag was
// applied, so a flag named only there is not reported as skipped.
bool names_flag(std::string_view line, std::string_view flag) {
    if (flag.empty()) return false;
    for (std::size_t pos = line.find(flag); pos != std::string_view::npos;
         pos = line.find(flag, pos + 1)) {
        const std::size_t end = pos + flag.size();
        const bool starts_word =
            pos == 0 ||
            (!continues_option_before(line[pos - 1]) && line[pos - 1] != '[');
        const bool ends_word =
            end == line.size() || !continues_option_after(line[end]);
        if (starts_word && ends_word) return true;
    }
    return false;
}

bool says_skipped(std::string_view line) {
    std::string lowered(line);
    std::transform(lowered.begin(), lowered.end(), lowered.begin(),
                   [](unsigned char c) { return std::tolower(c); });
    for (std::string_view phrase : kSkippedPhrases) {
        if (lowered.find(phrase) != std::string::npos) return true;
    }
    return false;
}

}  // namespace

bool compiler_ignored_flag(std::string_view output,
                           const std::vector<std::string>& flags) {
    std::size_t start = 0;
    while (start <= output.size()) {
        std::size_t end = output.find('\n', start);
        if (end == std::string_view::npos) end = output.size();
        std::string_view line = output.substr(start, end - start);
        if (!line.empty() && line.back() == '\r') line.remove_suffix(1);
        for (const std::string& flag : flags) {
            if (names_flag(line, flag) && says_skipped(line)) return true;
        }
        if (end == output.size()) break;
        start = end + 1;
    }
    return false;
}

}  // namespace rules_cc_autoconf
