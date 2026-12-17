/**
 * @brief Writes the response file of compiler flags that autoconf check
 * results select, for the autoconf_copts rule.
 *
 * Usage:
 *   copts_gen --dep NAME=path/to/result.json ... \
 *             --copt FLAG CONDITION ... \
 *             --dialect gnu|windows|msvc \
 *             --output flags.txt \
 *             [--header flags.h]
 *
 * Each --copt's FLAG goes into the output, one per line and quoted for the
 * dialect, when its CONDITION holds over the --dep results.  Under the msvc
 * dialect (cl.exe) no flag can be applied, so a flag whose condition holds
 * is an error that names it; the output is then empty.
 *
 * --header also writes the output's lines, as C comments, to a header the
 * compile force-includes: a compiler names that header in its dependency
 * output, never the response file, so the header is what keeps the flags in
 * Bazel's cache key for each compile that reads them.
 */

#include <exception>
#include <fstream>
#include <iostream>
#include <map>
#include <optional>
#include <stdexcept>
#include <string>
#include <vector>

#include "autoconf/private/common/file_util.h"
#include "autoconf/private/copts_gen/copts_gen.h"
#include "tools/json/json.h"

namespace rules_cc_autoconf {
namespace {

struct Args {
    std::map<std::string, std::string> deps{};
    std::vector<CoptEntry> copts{};
    CoptsDialect dialect = CoptsDialect::kGnu;
    std::string output{};
    std::string header{};
};

bool parse_args(int argc, char* argv[], Args* args) {
    bool have_dialect = false;
    for (int i = 1; i < argc; ++i) {
        const std::string arg = argv[i];
        if (arg == "--dep" && i + 1 < argc) {
            const std::string value = argv[++i];
            const std::size_t eq = value.find('=');
            if (eq == std::string::npos || eq == 0 || eq + 1 >= value.size()) {
                std::cerr << "Error: --dep must be NAME=PATH, got: " << value
                          << "\n";
                return false;
            }
            const std::string name = value.substr(0, eq);
            const std::string path = value.substr(eq + 1);
            auto it = args->deps.find(name);
            if (it != args->deps.end() && it->second != path) {
                std::cerr << "Error: two results for '" << name << "'\n";
                return false;
            }
            args->deps[name] = path;
        } else if (arg == "--copt" && i + 2 < argc) {
            CoptEntry entry;
            entry.flag = argv[++i];
            entry.condition = argv[++i];
            args->copts.push_back(entry);
        } else if (arg == "--dialect" && i + 1 < argc) {
            const std::optional<CoptsDialect> dialect =
                parse_dialect(argv[++i]);
            if (!dialect) {
                std::cerr << "Error: unknown --dialect: " << argv[i] << "\n";
                return false;
            }
            args->dialect = *dialect;
            have_dialect = true;
        } else if (arg == "--output" && i + 1 < argc) {
            args->output = argv[++i];
        } else if (arg == "--header" && i + 1 < argc) {
            args->header = argv[++i];
        } else {
            std::cerr << "Error: unknown or incomplete argument: " << arg
                      << "\n";
            return false;
        }
    }
    if (args->output.empty() || !have_dialect) {
        std::cerr << "Error: --output and --dialect are required\n";
        return false;
    }
    return true;
}

// A checker result file: { "success": bool, "value": ..., ... }.
CheckResult load_result(const std::string& name, const std::string& path) {
    std::ifstream file = open_ifstream(path);
    if (!file.is_open()) {
        throw std::runtime_error("cannot open result file " + path);
    }
    nlohmann::json json;
    file >> json;
    std::optional<std::string> value;
    bool success = false;
    if (json.is_object()) {
        auto value_it = json.find("value");
        if (value_it != json.end() && !value_it->is_null()) {
            value = value_it->is_string() ? value_it->get<std::string>()
                                          : value_it->dump();
        }
        auto success_it = json.find("success");
        success = success_it != json.end() && success_it->is_boolean() &&
                  success_it->get<bool>();
    }
    return CheckResult(name, value, success);
}

int run(int argc, char* argv[]) {
    Args args;
    if (!parse_args(argc, argv, &args)) return 1;

    std::vector<std::string> flags;
    try {
        std::map<std::string, CheckResult> results;
        for (const auto& [name, path] : args.deps) {
            results.emplace(name, load_result(name, path));
        }
        flags = select_copts(args.copts, results);
    } catch (const std::exception& e) {
        std::cerr << "Error: " << e.what() << "\n";
        return 1;
    }

    if (args.dialect == CoptsDialect::kMsvc && !flags.empty()) {
        std::cerr
            << "Error: autoconf_copts cannot apply flags under cl.exe: Bazel's "
               "MSVC toolchain passes each compile through its own parameter "
               "file, and cl.exe does not read a response file named inside "
               "another. These flags' conditions hold here:";
        for (const std::string& flag : flags) std::cerr << " " << flag;
        std::cerr << "\nGive MSVC flags with a select() on "
                     "@rules_cc//cc/compiler:msvc-cl instead.\n";
        return 1;
    }

    std::vector<std::string> lines;
    for (const std::string& flag : flags) {
        lines.push_back(quote_response_file_arg(flag, args.dialect));
    }

    // Binary: the same bytes on every host, one flag per LF-ended line.
    std::ofstream out =
        open_ofstream(args.output, std::ios::out | std::ios::binary);
    if (!out.is_open()) {
        std::cerr << "Error: cannot open " << args.output << "\n";
        return 1;
    }
    for (const std::string& line : lines) {
        out << line << "\n";
    }
    if (!out.good()) return 1;

    if (!args.header.empty()) {
        std::ofstream header =
            open_ofstream(args.header, std::ios::out | std::ios::binary);
        if (!header.is_open()) {
            std::cerr << "Error: cannot open " << args.header << "\n";
            return 1;
        }
        header << flags_header(lines);
        if (!header.good()) return 1;
    }
    return 0;
}

}  // namespace
}  // namespace rules_cc_autoconf

int main(int argc, char* argv[]) { return rules_cc_autoconf::run(argc, argv); }
