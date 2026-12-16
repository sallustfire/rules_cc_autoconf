"""An analysis test of a check action's environment, under a toolchain that sets PATH."""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts")
load("@rules_cc//cc:action_names.bzl", "ACTION_NAMES")
load("@rules_cc//cc:cc_toolchain_config_lib.bzl", "env_entry", "env_set", "feature", "tool_path")
load("@rules_cc//cc/common:cc_common.bzl", "cc_common")
load("@rules_cc//cc/toolchains:cc_toolchain_config_info.bzl", "CcToolchainConfigInfo")

# What the toolchain sets, as rules_cc's MinGW-w64 GCC toolchain's `gcc_env` sets
# `PATH=c:/msys64/mingw64/bin` for its compile and link actions.
TOOLCHAIN_PATH = "/check_env_test/toolchain/bin"
TOOLCHAIN_VAR = "CHECK_ENV_TEST"

# The default shell environment's PATH, set by `--action_env` on the target under test.
DEFAULT_PATH = "/check_env_test/default/bin"

_ACTIONS = [
    ACTION_NAMES.c_compile,
    ACTION_NAMES.cpp_compile,
    ACTION_NAMES.cpp_link_executable,
]

def _path_env_cc_toolchain_config_impl(ctx):
    return cc_common.create_cc_toolchain_config_info(
        ctx = ctx,
        toolchain_identifier = "check_env_test",
        compiler = "gcc",
        host_system_name = "check_env_test",
        target_system_name = "check_env_test",
        target_cpu = "check_env_test",
        target_libc = "check_env_test",
        abi_version = "check_env_test",
        abi_libc_version = "check_env_test",
        tool_paths = [
            tool_path(name = name, path = "/check_env_test/toolchain/bin/" + name)
            for name in ["ar", "cpp", "gcc", "gcov", "ld", "nm", "objdump", "strip"]
        ],
        features = [
            feature(
                name = "toolchain_env",
                enabled = True,
                env_sets = [env_set(
                    actions = _ACTIONS,
                    env_entries = [
                        env_entry(key = "PATH", value = TOOLCHAIN_PATH),
                        env_entry(key = TOOLCHAIN_VAR, value = "toolchain"),
                    ],
                )],
            ),
        ],
    )

path_env_cc_toolchain_config = rule(
    doc = "A C toolchain config that only sets PATH and one more variable for compiles and links.",
    implementation = _path_env_cc_toolchain_config_impl,
    provides = [CcToolchainConfigInfo],
)

def _check_env_action_test_impl(ctx):
    env = analysistest.begin(ctx)
    checks = [
        action
        for action in analysistest.target_actions(env)
        if action.mnemonic == "CcAutoconfCheck"
    ]
    asserts.true(env, len(checks) > 0, "expected CcAutoconfCheck actions")

    expected_path = TOOLCHAIN_PATH + ctx.configuration.host_path_separator + DEFAULT_PATH

    for action in checks:
        asserts.equals(env, expected_path, action.env.get("PATH"), "PATH of " + str(action))
        asserts.equals(env, "toolchain", action.env.get(TOOLCHAIN_VAR), TOOLCHAIN_VAR + " of " + str(action))
    return analysistest.end(env)

check_env_action_test = analysistest.make(
    _check_env_action_test_impl,
    config_settings = {
        # A default PATH, and the toolchain's variable, on every Bazel release: without
        # `--incompatible_strict_action_env` (the default before Bazel 9) and off Windows,
        # PATH is inherited from the client and is not in `default_shell_env`.
        "//command_line_option:action_env": [
            "PATH=" + DEFAULT_PATH,
            TOOLCHAIN_VAR + "=action_env",
        ],
        "//command_line_option:extra_toolchains": [
            str(Label("//autoconf/tests/core/check_env:cc_toolchain")),
        ],
        "//command_line_option:platforms": [
            str(Label("//autoconf/tests/core/check_env:platform")),
        ],
    },
)
