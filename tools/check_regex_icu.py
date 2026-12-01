#!/usr/bin/env python3
"""Compiles every Kotlin Regex(...) literal with ICU, the regex engine Android uses.

The JVM accepts some patterns (for example an unescaped '}') that Android rejects at runtime,
so unit tests on the JVM can pass while the app fails on a device. Exits 1 if any pattern fails.
"""
import ctypes, ctypes.util, glob, re, sys

def load_icu():
    for name in [ctypes.util.find_library("icui18n")] + [f"libicui18n.so.{v}" for v in range(80, 60, -1)]:
        if not name:
            continue
        try:
            lib = ctypes.CDLL(name)
        except OSError:
            continue
        for suffix in [""] + [f"_{v}" for v in range(80, 60, -1)]:
            if hasattr(lib, "uregex_open" + suffix):
                return getattr(lib, "uregex_open" + suffix), getattr(lib, "uregex_close" + suffix)
    sys.exit("ICU library not found")

uopen, uclose = load_icu()
uopen.restype = ctypes.c_void_p

def icu_error(pattern):
    data = pattern.encode("utf-16-le")
    err = ctypes.c_int(0)
    handle = uopen(ctypes.create_string_buffer(data), len(data) // 2, 0, ctypes.create_string_buffer(64), ctypes.byref(err))
    if handle:
        uclose(ctypes.c_void_p(handle))
    return err.value

failures = 0
for path in glob.glob(sys.argv[1] + "/**/*.kt", recursive=True):
    source = open(path, encoding="utf-8").read()
    for m in re.finditer(r'Regex\("""(.*?)"""\)|Regex\("((?:[^"\\]|\\.)*)"\)', source):
        pattern = m.group(1) if m.group(1) is not None else bytes(m.group(2), "utf-8").decode("unicode_escape")
        code = icu_error(pattern)
        if code > 0:
            failures += 1
            print(f"::error file={path}::Android (ICU) rejects this regex (error {code}): {pattern}")
print(f"Checked regexes with ICU: {failures} failure(s)")
sys.exit(1 if failures else 0)
