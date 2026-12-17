"""How `autoconf_copts` hands its files to the compiler, by compiler."""

# cl.exe: Bazel's MSVC toolchain passes every compile through its own parameter
# file (`compiler_param_file`), and cl.exe does not read a response file named
# inside another, so no response file can carry flags to it.
_NO_RESPONSE_FILE = ("msvc-cl",)

# Compilers that spell a forced include `/FI<file>`.
_CL_DRIVERS = ("msvc-cl", "clang-cl")

def copts_dialect(compiler):
    """The quoting of the response file `copts_gen` writes for `compiler`.

    Args:
        compiler: The C++ toolchain's `compiler` (e.g. "gcc", "clang", "msvc-cl").

    Returns:
        "msvc" where no response file is read, "windows" for clang-cl, which
        reads one by the Windows command-line rules, and "gnu" otherwise.
    """
    if compiler in _NO_RESPONSE_FILE:
        return "msvc"
    if compiler == "clang-cl":
        return "windows"
    return "gnu"

def _forced_include(compiler, path):
    if compiler in _CL_DRIVERS:
        return ["/FI" + path]
    return ["-include", path]

def copts_make_variable_words(compiler, flags_path, header_path, flags_header_path = None):
    """The words `$(AUTOCONF_COPTS)` expands to.

    The response file comes with a forced include of the header that holds its lines: a
    compiler names a forced include in its dependency output, never a response file, and Bazel
    keys a compile only on the headers named there, so that header is what makes a change of
    flags run the compile again.

    Args:
        compiler: The C++ toolchain's `compiler`.
        flags_path: The response file's exec path, or None without `copts`.
        header_path: The defines header's exec path, or None without `defines`.
        flags_header_path: The exec path of the header that holds the response file's lines,
            or None without `copts`.

    Returns:
        A list of compiler arguments.
    """
    words = []
    if flags_path and compiler not in _NO_RESPONSE_FILE:
        words.append("@" + flags_path)
        if flags_header_path:
            words.extend(_forced_include(compiler, flags_header_path))
    if header_path:
        words.extend(_forced_include(compiler, header_path))
    return words
