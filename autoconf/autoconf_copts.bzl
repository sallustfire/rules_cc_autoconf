"""# autoconf_copts

Turn check results into compiler flags and defines at build time.

This is the compile-side counterpart of `autoconf_linkopts` and `autoconf_srcs`: where
configure adds a flag to `CFLAGS` only when a test passes (`-fno-strict-aliasing` when the
compiler takes it, `-fvisibility=hidden` when the visibility test passes, `-mavx2` for the
files that need it), `autoconf_copts` adds it only when the check result says so.  A check's
result is an action output, unknown at analysis time, so the flags travel in files that the
compile reads:

- `copts`: a response file of the flags whose condition holds, read as `@file`, with a
  header that holds the same lines as comments, read as a forced include (`-include file`,
  or `/FI` under `clang-cl`), which keeps the flags in each compile's cache key (below).
- `defines`: a header holding the `#define` lines `config.h` would hold for those names,
  read as a forced include (`-include file`, or `/FI` under `msvc-cl` and `clang-cl`).

A `cc_*` target lists the `autoconf_copts` target in `toolchains`, to read the make
variable, and in `deps`, which brings the files into its compile:

```python
load("@rules_cc_autoconf//autoconf:autoconf.bzl", "autoconf")
load("@rules_cc_autoconf//autoconf:autoconf_copts.bzl", "autoconf_copts")
load("@rules_cc_autoconf//autoconf:checks.bzl", "checks")

autoconf(
    name = "autoconf",
    checks = [
        checks.AC_CHECK_C_COMPILER_FLAG("-fno-strict-aliasing"),
    ],
    deps = ["@rules_cc_autoconf//autoconf/macros/AC_SYS_LARGEFILE"],
)

autoconf_copts(
    name = "copts",
    copts = {
        "-fno-strict-aliasing": "HAVE_FLAG__FNO_STRICT_ALIASING",
    },
    defines = ["_FILE_OFFSET_BITS"],
    deps = [":autoconf"],
)

cc_library(
    name = "lib",
    srcs = ["lib.c"],
    copts = ["$(AUTOCONF_COPTS)"],
    toolchains = [":copts"],
    deps = [":copts"],
)
```

The flags and defines apply to the target's own sources, as its `copts` and `local_defines`
do; they do not reach the targets that depend on it.

`cc_library`, `cc_binary` and `cc_test` all take the files the same way, through `deps`, on
every Bazel this ruleset supports (7.4.0 and later).  `additional_compiler_inputs` is not
needed, and does not stand in for `deps`: it brings only this target's default outputs, which
leave out the header that holds the response file's lines, with no module map for clang's
`layering_check` to accept the forced includes from; and Bazel 7's `cc_binary` and `cc_test`
have no such attribute.

Why a change of flags compiles again: after a first build, Bazel keys each compile on the
headers that the compiler's dependency output (the `.d` file, or `/showIncludes`) names, and
drops the others from its action cache entry.  A compiler never names a response file there,
so a compile that read the flags from it alone would stay cached with the old flags after
they change, as after a toolchain update that changes a check's answer.  A compiler does name
a forced include, so the header that holds the response file's lines is what keeps the flags
in the key.

Under `msvc-cl` no flag can be applied: Bazel's MSVC toolchain passes every compile through
its own parameter file, and cl.exe does not read a response file named inside another.  A
flag whose condition holds there stops the build with a message that names it; give MSVC
flags with a `select()` on `@rules_cc//cc/compiler:msvc-cl`.  Flags for GCC and Clang come out
off there anyway when they are gated on `AC_CHECK_C_COMPILER_FLAG`, which reads cl.exe's
D9002 "ignoring unknown option" as the flag not being taken.  `defines` work under every
compiler.
"""

load("@bazel_features//:features.bzl", "bazel_features")
load("@rules_cc//cc:find_cc_toolchain.bzl", "find_cpp_toolchain", "use_cc_toolchain")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/common:cc_info.bzl", "CcInfo")
load(
    "//autoconf/private:autoconf_config.bzl",
    "collect_defaults",
    "collect_deps",
    "collect_transitive_results",
    "merge_defaults",
    "merge_results",
)
load("//autoconf/private:condition_utils.bzl", "extract_condition_vars", "lookup_condition_var")
load("//autoconf/private:copts_utils.bzl", "copts_dialect", "copts_make_variable_words")
load("//autoconf/private:ctx_actions_write.bzl", "write")
load("//autoconf/private:providers.bzl", "CcAutoconfDefaultsInfo", "CcAutoconfInfo")

def _arg_map_copt(value):
    flag, condition = value
    return ["--copt", flag, condition]

def _defines_manifest(value):
    """The resolver's manifest: the requested defines' result files."""
    defines, unquoted = value
    return json.encode_indent({
        "defines": {
            name: {"path": result.path, "unquote": name in unquoted}
            for name, result in defines.items()
        },
        "substs": {},
    }, indent = " " * 4) + "\n"

def _flags_files(ctx, merged, dialect):
    """Run copts_gen over `copts`.

    Returns:
        The response file, and the header that holds its lines (None under msvc-cl, where no
        compile reads the response file).
    """
    flags_file = ctx.actions.declare_file(ctx.label.name + ".copts")

    # A compiler names a forced include in its dependency output (`.d` file, `/showIncludes`)
    # but never a response file, and Bazel keeps only the headers named there in a compile's
    # cache key.  This header holds the response file's lines, so a change of flags is a change
    # of a header the compile is keyed on.
    flags_header = None if dialect == "msvc" else ctx.actions.declare_file(ctx.label.name + ".copts.h")
    args = ctx.actions.args()
    inputs = {}
    for flag, condition in ctx.attr.copts.items():
        for var in extract_condition_vars(condition):
            result = lookup_condition_var(
                var,
                merged.cache,
                merged.define,
                merged.subst,
                "Copt `{}`".format(flag),
                ctx.label,
            )
            if var not in inputs:
                inputs[var] = result
                args.add_all([result], before_each = "--dep", format_each = "{}=%s".format(var))
    args.add_all(ctx.attr.copts.items(), map_each = _arg_map_copt)
    args.add("--dialect", dialect)
    args.add("--output", flags_file)
    if flags_header:
        args.add("--header", flags_header)

    ctx.actions.run(
        toolchain = None,
        executable = ctx.executable._copts_gen,
        arguments = [args],
        inputs = inputs.values(),
        outputs = [flags_file] + ([flags_header] if flags_header else []),
        mnemonic = "CcAutoconfCopts",
        # TODO: https://github.com/periareon/rules_cc_autoconf/issues/148
        execution_requirements = {"supports-path-mapping": ""} if bazel_features.rules.write_action_has_execution_requirements else {},
    )
    return flags_file, flags_header

def _defines_header(ctx, merged):
    """Render the `defines` as config.h renders them; returns the header."""
    defines = {}
    for name in ctx.attr.defines:
        if name not in merged.define:
            fail("autoconf_copts `{}` names the define `{}`, which no check in its deps defines. Defines: {}".format(
                ctx.label,
                name,
                json.encode_indent(sorted(merged.define.keys()), indent = " " * 4),
            ))
        defines[name] = merged.define[name]

    template = ctx.actions.declare_file(ctx.label.name + ".defines.h.in")
    write(
        actions = ctx.actions,
        output = template,
        content = "/* Generated by autoconf_copts: defines from check results. */\n" +
                  "".join(["#undef {}\n".format(name) for name in ctx.attr.defines]),
    )

    manifest = ctx.actions.declare_file(ctx.label.name + ".defines.manifest.json")
    manifest_args = ctx.actions.args()
    manifest_args.set_param_file_format("multiline")
    manifest_args.add_all(
        [(defines, {name: True for name in merged.unquoted_defines})],
        map_each = _defines_manifest,
    )
    write(
        actions = ctx.actions,
        output = manifest,
        content = manifest_args,
    )

    header = ctx.actions.declare_file(ctx.label.name + ".defines.h")
    args = ctx.actions.args()
    args.add("--manifest", manifest)
    args.add("--output", header)
    args.add("--template", template)
    args.add("--mode", "defines")
    ctx.actions.run(
        toolchain = None,
        executable = ctx.executable._resolver,
        arguments = [args],
        inputs = [template, manifest] + defines.values(),
        outputs = [header],
        mnemonic = "CcAutoconfCoptsDefines",
        env = ctx.configuration.default_shell_env,
        # TODO: https://github.com/periareon/rules_cc_autoconf/issues/148
        execution_requirements = {"supports-path-mapping": ""} if bazel_features.rules.write_action_has_execution_requirements else {},
    )
    return header

def _autoconf_copts_impl(ctx):
    deps = collect_deps(ctx.attr.deps)
    dep_infos = deps.to_list()
    dep_results = collect_transitive_results(dep_infos)
    merged = merge_results(dep_results, merge_defaults(collect_defaults(ctx.attr.default_deps, dep_infos).to_list()))

    cc_toolchain = find_cpp_toolchain(ctx)
    compiler = cc_toolchain.compiler
    flags_file, flags_header = _flags_files(ctx, merged, copts_dialect(compiler)) if ctx.attr.copts else (None, None)
    header = _defines_header(ctx, merged) if ctx.attr.defines else None

    files = [f for f in [flags_file, header] if f]
    words = copts_make_variable_words(
        compiler,
        flags_file.path if flags_file else None,
        header.path if header else None,
        flags_header.path if flags_header else None,
    )
    return [
        DefaultInfo(files = depset(files)),
        _cc_info(ctx, cc_toolchain, flags_file, [h for h in [flags_header, header] if h]),
        platform_common.TemplateVariableInfo({ctx.attr.make_variable: " ".join(words)}),
    ]

def _cc_info(ctx, cc_toolchain, flags_file, headers):
    """The files as inputs of the consumer's compile.

    The headers (the one that stands for the response file, and the defines) are public
    headers of this target, compiled the way `cc_library` compiles its `hdrs`, so that they
    have a module map: under clang's `layering_check` a forced include is checked like an
    `#include`, and a header that no module of a direct dep exports stops the compile.  The
    response file is never included, so it only rides along as an input; the compile's cache
    key follows it through the header that holds its lines.  Under msvc-cl the response file
    is not read, but its action still runs, so a flag that cannot be applied stops the build
    rather than being dropped.
    """
    direct = []
    if headers:
        feature_configuration = cc_common.configure_features(
            ctx = ctx,
            cc_toolchain = cc_toolchain,
            requested_features = ctx.features,
            unsupported_features = ctx.disabled_features,
        )
        compilation_context, _ = cc_common.compile(
            name = ctx.label.name,
            actions = ctx.actions,
            feature_configuration = feature_configuration,
            cc_toolchain = cc_toolchain,
            public_hdrs = headers,
        )
        direct.append(CcInfo(compilation_context = compilation_context))
    inputs = []
    if flags_file:
        inputs.append(CcInfo(compilation_context = cc_common.create_compilation_context(
            headers = depset([flags_file]),
        )))
    return cc_common.merge_cc_infos(direct_cc_infos = direct, cc_infos = inputs)

autoconf_copts = rule(
    implementation = _autoconf_copts_impl,
    doc = """\
Turn check results into compiler flags and defines.

Reads results from `autoconf` targets (`deps`), and provides the make variable
`$(AUTOCONF_COPTS)` (see `make_variable`) and a `CcInfo`.  A `cc_*` target lists this target
in `toolchains` and `deps` and puts `"$(AUTOCONF_COPTS)"` in its `copts`:

```python
autoconf_copts(
    name = "copts",
    copts = {
        "-fno-strict-aliasing": "HAVE_FLAG__FNO_STRICT_ALIASING",
        "-fvisibility=hidden": "HAVE_VISIBILITY",
    },
    defines = ["_FILE_OFFSET_BITS"],
    deps = [":autoconf"],
)

cc_library(
    name = "lib",
    srcs = ["lib.c"],
    copts = ["$(AUTOCONF_COPTS)"],
    toolchains = [":copts"],
    deps = [":copts"],
)
```

The variable expands, for `copts`, to `@<response file>` and a forced include of the header
that holds its lines, which keeps the flags in each compile's cache key (neither under
`msvc-cl`, where cl.exe cannot read the response file), and, for `defines`, to a forced
include of a header.  `cc_library`, `cc_binary` and `cc_test` all take the files through
`deps`; `additional_compiler_inputs` does not stand in for it.
""",
    attrs = {
        "copts": attr.string_dict(
            doc = """\
Compiler flag -> the condition under which it applies, in the condition syntax of
`autoconf_srcs`: a result name (true when the check succeeded with a value other than empty
or `0`), `!`, `&&`, `||`, parentheses, and comparisons such as `HAVE_VISIBILITY==1`.  A flag
whose condition holds goes into the response file, in the order given.  Gate a flag on its
own `AC_CHECK_C_COMPILER_FLAG` (`"-fno-strict-aliasing": "HAVE_FLAG__FNO_STRICT_ALIASING"`)
for configure's "add it if the compiler takes it", or on another probe
(`"-fvisibility=hidden": "HAVE_VISIBILITY"`).
""",
        ),
        "default_deps": attr.label_list(
            doc = """\
`autoconf_defaults` targets whose values stand where no result of the name comes through `deps`
(a result overrides a default silently; two defaults of one name must agree).  The defaults the
`deps` carry are read as well.
""",
            providers = [CcAutoconfDefaultsInfo],
        ),
        "defines": attr.string_list(
            doc = """\
Define names whose results become definitions in the compile, as `config.h` would render
them: `#define NAME value` for a result, nothing for a check that failed.  For a value that
must reach every file without a `config.h` include, such as `_FILE_OFFSET_BITS` from
`AC_SYS_LARGEFILE`.  Each name must be a define of a check in `deps`.
""",
        ),
        "deps": attr.label_list(
            doc = "List of `autoconf` targets providing check results.",
            mandatory = True,
            providers = [CcAutoconfInfo],
        ),
        "make_variable": attr.string(
            doc = "The make variable the flags are read through, for a target that uses two `autoconf_copts`.",
            default = "AUTOCONF_COPTS",
        ),
        "_copts_gen": attr.label(
            cfg = "exec",
            executable = True,
            default = Label("//autoconf/private/copts_gen"),
        ),
        "_resolver": attr.label(
            cfg = "exec",
            executable = True,
            default = Label("//autoconf/private/resolver:resolver_bin"),
        ),
    },
    fragments = ["cpp"],
    provides = [CcInfo, platform_common.TemplateVariableInfo],
    toolchains = use_cc_toolchain() + [
        config_common.toolchain_type("@rules_cc_autoconf//autoconf:toolchain_type", mandatory = False),
    ],
)
