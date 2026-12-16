"""Tests for merge_check_env in autoconf_config.bzl."""

load("@bazel_skylib//lib:unittest.bzl", "asserts", "unittest")
load("//autoconf/private:autoconf_config.bzl", "merge_check_env")

# Bazel's default action `PATH` on Windows under `--incompatible_strict_action_env`
# (the default from Bazel 9), with MSYS2's bash as `BAZEL_SH`.
_DEFAULT_PATH = "C:\\msys64\\usr\\bin;C:\\msys64\\bin;C:\\Windows;C:\\Windows\\System32"

# Bazel's MinGW-w64 GCC toolchain's `gcc_env` (rules_cc's windows_cc_toolchain_config).
_MINGW_BIN = "c:/msys64/mingw64/bin"

def _toolchain_path_first_test_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(
        env,
        {"PATH": _MINGW_BIN + ";" + _DEFAULT_PATH},
        merge_check_env({"PATH": _DEFAULT_PATH}, {"PATH": _MINGW_BIN}, ";"),
    )
    return unittest.end(env)

toolchain_path_first_test = unittest.make(_toolchain_path_first_test_impl)

def _toolchain_wins_test_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(
        env,
        {"FROM_ACTION_ENV": "1", "INCLUDE": "toolchain", "LIB": "toolchain", "PATH": "/t/bin:/usr/bin:/bin"},
        merge_check_env(
            {"FROM_ACTION_ENV": "1", "INCLUDE": "action_env", "PATH": "/usr/bin:/bin"},
            {"INCLUDE": "toolchain", "LIB": "toolchain", "PATH": "/t/bin"},
            ":",
        ),
    )
    return unittest.end(env)

toolchain_wins_test = unittest.make(_toolchain_wins_test_impl)

def _one_side_path_test_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(
        env,
        {"PATH": _DEFAULT_PATH, "TMP": "C:\\t"},
        merge_check_env({"PATH": _DEFAULT_PATH}, {"TMP": "C:\\t"}, ";"),
    )
    asserts.equals(
        env,
        {"PATH": _MINGW_BIN},
        merge_check_env({}, {"PATH": _MINGW_BIN}, ";"),
    )
    asserts.equals(env, {}, merge_check_env({}, {}, ":"))
    return unittest.end(env)

one_side_path_test = unittest.make(_one_side_path_test_impl)

def _inputs_unchanged_test_impl(ctx):
    env = unittest.begin(ctx)
    default = {"PATH": "/usr/bin"}
    toolchain = {"PATH": "/t/bin"}
    merge_check_env(default, toolchain, ":")
    asserts.equals(env, {"PATH": "/usr/bin"}, default)
    asserts.equals(env, {"PATH": "/t/bin"}, toolchain)
    return unittest.end(env)

inputs_unchanged_test = unittest.make(_inputs_unchanged_test_impl)

def check_env_test_suite(name, **kwargs):
    """Test suite for merge_check_env.

    Args:
        name (str): The name of the test suite.
        **kwargs (dict): Additional keyword arguments for the test suite.
    """
    tests = []

    toolchain_path_first_test(name = name + "_toolchain_path_first")
    tests.append(":" + name + "_toolchain_path_first")

    toolchain_wins_test(name = name + "_toolchain_wins")
    tests.append(":" + name + "_toolchain_wins")

    one_side_path_test(name = name + "_one_side_path")
    tests.append(":" + name + "_one_side_path")

    inputs_unchanged_test(name = name + "_inputs_unchanged")
    tests.append(":" + name + "_inputs_unchanged")

    native.test_suite(
        name = name,
        tests = tests,
        **kwargs
    )
