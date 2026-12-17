"""copts_test_suite

How `autoconf_copts` hands its files to each compiler, and the names it refuses
at analysis time.  The spelling for cl.exe and clang-cl is tested here, on any
host, since it is chosen at analysis time from the toolchain's `compiler`.
"""

load("@bazel_skylib//lib:unittest.bzl", "analysistest", "asserts", "unittest")
load("//autoconf/private:copts_utils.bzl", "copts_dialect", "copts_make_variable_words")

_FLAGS = "bazel-out/k8-fastbuild/bin/pkg/copts.copts"
_FLAGS_HEADER = "bazel-out/k8-fastbuild/bin/pkg/copts.copts.h"
_HEADER = "bazel-out/k8-fastbuild/bin/pkg/copts.defines.h"

def _gnu_compilers_test_impl(ctx):
    env = unittest.begin(ctx)
    for compiler in ["gcc", "clang", "mingw-gcc"]:
        asserts.equals(env, "gnu", copts_dialect(compiler))
        asserts.equals(
            env,
            ["@" + _FLAGS, "-include", _FLAGS_HEADER, "-include", _HEADER],
            copts_make_variable_words(compiler, _FLAGS, _HEADER, _FLAGS_HEADER),
        )
    return unittest.end(env)

gnu_compilers_test = unittest.make(_gnu_compilers_test_impl)

def _clang_cl_test_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, "windows", copts_dialect("clang-cl"))
    asserts.equals(
        env,
        ["@" + _FLAGS, "/FI" + _FLAGS_HEADER, "/FI" + _HEADER],
        copts_make_variable_words("clang-cl", _FLAGS, _HEADER, _FLAGS_HEADER),
    )
    return unittest.end(env)

clang_cl_test = unittest.make(_clang_cl_test_impl)

# cl.exe reads no response file named inside Bazel's own parameter file: the
# variable never names the flags file, and the defines still arrive by /FI.
def _msvc_test_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(env, "msvc", copts_dialect("msvc-cl"))
    asserts.equals(
        env,
        ["/FI" + _HEADER],
        copts_make_variable_words("msvc-cl", _FLAGS, _HEADER, _FLAGS_HEADER),
    )
    asserts.equals(env, [], copts_make_variable_words("msvc-cl", _FLAGS, None, _FLAGS_HEADER))
    return unittest.end(env)

msvc_test = unittest.make(_msvc_test_impl)

def _only_what_is_given_test_impl(ctx):
    env = unittest.begin(ctx)
    asserts.equals(
        env,
        ["@" + _FLAGS, "-include", _FLAGS_HEADER],
        copts_make_variable_words("gcc", _FLAGS, None, _FLAGS_HEADER),
    )
    asserts.equals(env, ["-include", _HEADER], copts_make_variable_words("gcc", None, _HEADER))
    asserts.equals(env, [], copts_make_variable_words("gcc", None, None))
    return unittest.end(env)

only_what_is_given_test = unittest.make(_only_what_is_given_test_impl)

def _unknown_define_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "names the define `NO_SUCH_DEFINE_ANYWHERE`, which no check in its deps defines")
    return analysistest.end(env)

unknown_define_test = analysistest.make(
    _unknown_define_test_impl,
    expect_failure = True,
)

def _unknown_condition_test_impl(ctx):
    env = analysistest.begin(ctx)
    asserts.expect_failure(env, "Copt `-fno-strict-aliasing` requires `NO_SUCH_RESULT_ANYWHERE` which is not provided by any deps")
    return analysistest.end(env)

unknown_condition_test = analysistest.make(
    _unknown_condition_test_impl,
    expect_failure = True,
)

def copts_test_suite(*, name, unknown_define, unknown_condition, **kwargs):
    """Tests of autoconf_copts's spelling by compiler and its analysis-time errors.

    Args:
        name: Name of the test suite.
        unknown_define: An `autoconf_copts` naming a define no dep defines.
        unknown_condition: An `autoconf_copts` whose condition names no result.
        **kwargs: Additional keyword arguments passed to test_suite.
    """
    gnu_compilers_test(name = name + "_gnu_compilers")
    clang_cl_test(name = name + "_clang_cl")
    msvc_test(name = name + "_msvc")
    only_what_is_given_test(name = name + "_only_what_is_given")
    unknown_define_test(name = name + "_unknown_define", target_under_test = unknown_define)
    unknown_condition_test(name = name + "_unknown_condition", target_under_test = unknown_condition)

    native.test_suite(
        name = name,
        tests = [
            ":" + name + "_gnu_compilers",
            ":" + name + "_clang_cl",
            ":" + name + "_msvc",
            ":" + name + "_only_what_is_given",
            ":" + name + "_unknown_define",
            ":" + name + "_unknown_condition",
        ],
        **kwargs
    )
