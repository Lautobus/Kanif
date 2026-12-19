"""Writes Resources/python-licenses.txt: the licenses of what Kanif's Python carries inside its
binaries, which no package's own license file covers.

  python3 -I scripts/python-licenses.py <yt-dlp's THIRD_PARTY_LICENSES.txt> <gallery-dl's LICENSE> \
      > Resources/python-licenses.txt

yt-dlp's THIRD_PARTY_LICENSES.txt (in its repository, at the tag of the yt-dlp Kanif carries) lists
the license of every library in its own standalone builds, which use the same CPython libraries and
the same curl_cffi wheel as Kanif. Only the sections of what Kanif carries are kept (COMPONENTS);
the script fails if one is missing. gallery-dl's own license comes from its wheel.
"""
import sys

# What Kanif's Python carries, statically, in python3.14 and its native modules (OpenSSL in
# python3.14; libffi in _ctypes; bzip2, liblzma, zstd, Expat, SQLite, mpdecimal in theirs; zlib
# and libedit are the system's), then curl_cffi's native module (curl-impersonate and the
# libraries it is built with), then the packages.
COMPONENTS = [
    "Python", "OpenSSL 3.0+", "libffi", "bzip2", "liblzma", "zstd", "Expat", "SQLite", "mpdecimal",
    "curl-impersonate", "curl", "BoringSSL", "c-ares", "nghttp2", "ngtcp2", "nghttp3", "brotli",
    "curl_cffi", "cffi", "pycparser", "PyCryptodome", "certifi", "requests", "charset-normalizer",
    "idna", "urllib3", "websockets",
]
RULE = "-" * 80


def sections(text):
    """{name: section text} from yt-dlp's file: a rule, "Name | License", maybe a URL or a note,
    a rule, then the license, until the next section's first rule."""
    lines = text.splitlines()
    starts = []
    for index in range(len(lines) - 1):
        if lines[index] == RULE and " | " in lines[index + 1]:
            starts.append(index)
    found = {}
    for number, start in enumerate(starts):
        end = starts[number + 1] if number + 1 < len(starts) else len(lines)
        name = lines[start + 1].split(" | ")[0].strip()
        found.setdefault(name, "\n".join(lines[start:end]).rstrip() + "\n")
    return found


def main():
    yt_dlp_licenses, gallery_dl_license = sys.argv[1], sys.argv[2]
    found = sections(open(yt_dlp_licenses, encoding="utf-8").read())
    missing = [name for name in COMPONENTS if name not in found]
    if missing:
        sys.exit("Not in yt-dlp's THIRD_PARTY_LICENSES.txt: " + ", ".join(missing))
    out = [
        "THIRD-PARTY LICENSES: Kanif's Python (Contents/Resources/python)",
        "",
        "Kanif carries one Python (CPython, built by the python-build-standalone project) for yt-dlp and",
        "gallery-dl, with the packages they need. Below are the licenses of the software built into it:",
        "CPython and the libraries inside its binaries, curl_cffi and the libraries inside its native",
        "module, and the packages. Each package's own license file is also in its .dist-info folder.",
        "",
    ]
    out += [found[name] for name in COMPONENTS]
    out += [RULE, "gallery-dl | GPL-2.0-only", "URL: https://codeberg.org/mikf/gallery-dl", RULE,
            open(gallery_dl_license, encoding="utf-8").read().rstrip() + "\n"]
    sys.stdout.write("\n".join(out))


main()
