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

def copts_make_variable_words(compiler, flags_path, header_path):
    """The words `$(AUTOCONF_COPTS)` expands to.

    Args:
        compiler: The C++ toolchain's `compiler`.
        flags_path: The response file's exec path, or None without `copts`.
        header_path: The defines header's exec path, or None without `defines`.

    Returns:
        A list of compiler arguments.
    """
    words = []
    if flags_path and compiler not in _NO_RESPONSE_FILE:
        words.append("@" + flags_path)
    if header_path:
        if compiler in _CL_DRIVERS:
            words.append("/FI" + header_path)
        else:
            words.extend(["-include", header_path])
    return words
