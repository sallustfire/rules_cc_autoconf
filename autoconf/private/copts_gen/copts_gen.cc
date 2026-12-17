#include "autoconf/private/copts_gen/copts_gen.h"

#include <algorithm>
#include <stdexcept>

#include "autoconf/private/checker/condition_evaluator.h"

namespace rules_cc_autoconf {

std::optional<CoptsDialect> parse_dialect(const std::string& name) {
    if (name == "gnu") return CoptsDialect::kGnu;
    if (name == "windows") return CoptsDialect::kWindows;
    if (name == "msvc") return CoptsDialect::kMsvc;
    return std::nullopt;
}

std::vector<std::string> select_copts(
    const std::vector<CoptEntry>& entries,
    const std::map<std::string, CheckResult>& results) {
    std::vector<std::string> flags;
    for (const CoptEntry& entry : entries) {
        for (const std::string& name :
             ConditionEvaluator::extract_variable_names(entry.condition)) {
            if (results.find(name) == results.end()) {
                throw std::runtime_error(
                    "No result for '" + name + "' (in the condition '" +
                    entry.condition + "' of '" + entry.flag + "')");
            }
        }
        if (!ConditionEvaluator(entry.condition).compute(results)) continue;
        if (std::find(flags.begin(), flags.end(), entry.flag) == flags.end()) {
            flags.push_back(entry.flag);
        }
    }
    return flags;
}

namespace {

bool needs_quoting(const std::string& arg) {
    return arg.empty() ||
           arg.find_first_of(" \t\n\r\"'\\") != std::string::npos;
}

// libiberty's buildargv (GCC) and LLVM's GNU tokenizer: a backslash takes
// the next character literally, inside quotes or out.
std::string quote_gnu(const std::string& arg) {
    if (arg.empty()) return "''";
    std::string out;
    for (char c : arg) {
        if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '"' ||
            c == '\'' || c == '\\') {
            out += '\\';
        }
        out += c;
    }
    return out;
}

// The Windows command-line rules LLVM follows in cl mode: double quotes
// group, and backslashes are literal except before a double quote, where
// 2n backslashes stand for n and 2n+1 for n and a quote.
std::string quote_windows(const std::string& arg) {
    std::string out = "\"";
    std::size_t backslashes = 0;
    for (char c : arg) {
        if (c == '\\') {
            ++backslashes;
            continue;
        }
        if (c == '"') {
            out.append(backslashes * 2 + 1, '\\');
        } else {
            out.append(backslashes, '\\');
        }
        backslashes = 0;
        out += c;
    }
    out.append(backslashes * 2, '\\');
    out += '"';
    return out;
}

}  // namespace

std::string quote_response_file_arg(const std::string& arg,
                                    CoptsDialect dialect) {
    if (!needs_quoting(arg)) return arg;
    switch (dialect) {
        case CoptsDialect::kWindows:
            return quote_windows(arg);
        case CoptsDialect::kGnu:
        case CoptsDialect::kMsvc:
            break;
    }
    return quote_gnu(arg);
}

}  // namespace rules_cc_autoconf
