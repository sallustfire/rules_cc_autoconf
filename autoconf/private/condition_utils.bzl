"""Utilities for the condition expressions that name check results.

Shared by autoconf_library.bzl, autoconf_srcs.bzl and autoconf_copts.bzl so
that the Starlark-side dependency graph wiring matches what the C++ condition
evaluator expects.
"""

_COMPARISON_OPS = ["<=", ">=", "!=", "==", "<", ">", "="]

def strip_macro_args(name):
    """Return the bare identifier from a possibly function-like define name.

    `AC_DEFINE("FOO(a, b)", ...)` writes `#define FOO(a, b) ...` in the
    generated header, but the C symbol identity — and what the cache
    variable / duplicate-detection registry key on — is just `FOO`.

    Args:
        name: A define name, optionally including a function-like macro
            argument list (e.g. ``"FOO"`` or ``"FOO(a, b)"``).

    Returns:
        The bare identifier with any ``(...)`` argument list removed.
    """
    paren = name.find("(")
    if paren < 0:
        return name
    return name[:paren].rstrip(" \t")

def _strip_leading_negations(token):
    """Strip all leading '!' characters from a token."""
    for _ in range(len(token)):
        if token.startswith("!"):
            token = token[1:]
        else:
            break
    return token

def extract_condition_vars(expr):
    """Extract all variable names from a condition expression.

    Handles compound expressions with ``||``, ``&&``, ``!``, ``()``, and
    comparison operators (``==``, ``!=``, ``<``, ``>``, ``<=``, ``>=``).

    Args:
        expr: A condition expression string, e.g. ``"HAVE_X==0 || REPLACE_X"``.

    Returns:
        A list of unique variable name strings, in the order they first appear.
    """

    # Tokenize: replace operators and parens with spaces, then split.
    s = expr
    for op in ["||", "&&", "(", ")"]:
        s = s.replace(op, " ")

    # Starlark's split() requires an explicit separator.
    # Collapse consecutive whitespace and split on single space.
    tokens = []
    for part in s.split(" "):
        if part:
            tokens.append(part)

    seen = {}
    result = []
    for token in tokens:
        # Strip leading negation(s)
        token = _strip_leading_negations(token)
        if not token:
            continue

        # Split off comparison operator and RHS
        name = token
        for op in _COMPARISON_OPS:
            idx = token.find(op)
            if idx >= 0:
                name = token[:idx]
                break

        if not name:
            continue

        # Filter out pure numeric values that could appear as standalone tokens
        if name[0].isdigit():
            continue

        if name not in seen:
            seen[name] = True
            result.append(name)

    return result

def lookup_condition_var(var, all_cache, all_define, all_subst, requirer, rule_label):
    """Look up a single variable name across cache/define/subst buckets.

    A name may legitimately appear in more than one bucket (e.g. an
    `AC_DEFINE` followed by an `AC_SUBST` of the same identifier). When the
    matches all refer to the *same underlying result file* the lookup
    succeeds; only genuinely distinct matches trigger the ambiguity error.

    Buckets are not auto-resolved by priority: when an ambiguity occurs the
    user is asked to disambiguate by using the canonical `ac_cv_*` cache
    name (which is unique per check) instead of the shorter define / subst
    name.

    Args:
        var: The name a condition uses.
        all_cache: Cache name -> result `File`.
        all_define: Define name -> result `File`.
        all_subst: Subst name -> result `File`.
        requirer: What names `var`, for messages (e.g. "Source `//pkg:foo.c`").
        rule_label: The label of the rule doing the lookup, for messages.

    Returns:
        The matched result `File`.
    """
    candidates = []
    if var in all_cache:
        candidates.append(("cache", all_cache[var]))
    if var in all_define:
        candidates.append(("define", all_define[var]))
    if var in all_subst:
        candidates.append(("subst", all_subst[var]))

    if not candidates:
        all_available = {
            "cache": sorted(all_cache.keys()),
            "define": sorted(all_define.keys()),
            "subst": sorted(all_subst.keys()),
        }
        fail("{} requires `{}` which is not provided by any deps of `{}`. Available options: {}".format(
            requirer,
            var,
            rule_label,
            json.encode_indent(all_available, indent = " " * 4),
        ))

    distinct_paths = {}
    for bucket, f in candidates:
        distinct_paths[f.path] = (bucket, f)

    if len(distinct_paths) != 1:
        fail(("{} requires `{}` but it resolves to distinct results " +
              "across deps of `{}`.\nMatches: {}\n" +
              "Disambiguate by referencing the canonical `ac_cv_*` cache " +
              "name of the specific check you want, rather than the shorter " +
              "define / subst name.").format(
            requirer,
            var,
            rule_label,
            [(bucket, f.path) for (bucket, f) in candidates],
        ))

    return distinct_paths.values()[0][1]
