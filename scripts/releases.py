#!/usr/bin/python3 -I
"""Kanif's release notes, one Markdown file per version in releases/ (releases/2.1.0.md), are the
single source of what's new. scripts/release.sh writes at the top of each file the facts of its
.dmg (front matter between two --- lines); this script turns the files into:

  releases.py stamp <notes.md> key=value…   write or update the facts at the top of a file
  releases.py appcast <releases dir> <out>  the list of versions Kanif reads (site/public/appcast.xml)
  releases.py github <notes.md>             the text of the GitHub release, on standard output

Only the standard library: it runs with macOS's own /usr/bin/python3 (3.9).
"""
import sys
from datetime import datetime, timezone
from email.utils import format_datetime
from pathlib import Path
from xml.sax.saxutils import escape, quoteattr

REPOSITORY = "Lautobus/Kanif"
SITE = "https://kanif.tools"


def read(path):
    """(facts, body) of a notes file: facts is the front matter as a dict, body the Markdown."""
    text = Path(path).read_text(encoding="utf-8")
    facts = {}
    if text.startswith("---\n"):
        end = text.find("\n---\n", 4)
        if end < 0:
            sys.exit(f"✗ {path}: the facts at the top have no closing --- line.")
        for line in text[4:end].splitlines():
            key, _, value = line.partition(":")
            if key.strip():
                facts[key.strip()] = value.strip()
        text = text[end + 5:]
    return facts, text.strip() + "\n"


def write(path, facts, body):
    lines = ["---"] + [f"{key}: {value}" for key, value in facts.items()] + ["---", ""]
    Path(path).write_text("\n".join(lines) + body, encoding="utf-8")


def stamp(path, pairs):
    facts, body = read(path)
    for pair in pairs:
        key, sep, value = pair.partition("=")
        if not sep:
            sys.exit(f"✗ Expected key=value, got {pair!r}.")
        facts[key] = value
    write(path, facts, body)


def dmg_name(version):
    return f"Kanif-{version}.dmg"


def download_url(version):
    return f"https://github.com/{REPOSITORY}/releases/download/v{version}/{dmg_name(version)}"


def cdata(text):
    # "]]>" can't appear inside CDATA: close it and open a new one around it.
    return "<![CDATA[" + text.replace("]]>", "]]]]><![CDATA[>") + "]]>"


def appcast(directory, out):
    """Every version released with an update signature, newest first. Sparkle offers the newest
    one that the Mac can run (macOS version, Apple silicon)."""
    releases = []
    for path in Path(directory).glob("*.md"):
        facts, body = read(path)
        if "signature" in facts:
            releases.append((int(facts["build"]), facts, body))
    releases.sort(key=lambda release: release[0], reverse=True)

    items = []
    for _, facts, body in releases:
        version = facts["version"]
        date = datetime.strptime(facts["date"], "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
        items.append(f"""    <item>
      <title>Kanif {escape(version)}</title>
      <pubDate>{format_datetime(date)}</pubDate>
      <sparkle:version>{escape(facts["build"])}</sparkle:version>
      <sparkle:shortVersionString>{escape(version)}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{escape(facts.get("minimumSystemVersion", "14.0"))}</sparkle:minimumSystemVersion>
      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
      <description sparkle:format="markdown">{cdata(body)}</description>
      <enclosure url={quoteattr(download_url(version))} length={quoteattr(facts["size"])} type="application/octet-stream" sparkle:edSignature={quoteattr(facts["signature"])}/>
    </item>""")

    Path(out).parent.mkdir(parents=True, exist_ok=True)
    Path(out).write_text(f"""<?xml version="1.0" encoding="utf-8"?>
<!-- Written by scripts/release.sh from releases/*.md: edit those files, not this one.
     Every installed Kanif reads this address once a day (see DEVELOPMENT.md, "Updates and releases"). -->
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Kanif</title>
    <link>{SITE}</link>
    <description>New versions of Kanif.</description>
    <language>en</language>
{chr(10).join(items)}
  </channel>
</rss>
""", encoding="utf-8")


def github(path):
    facts, body = read(path)
    version = facts["version"]
    dmg = dmg_name(version)
    print(f"""## What's new

{body}
## Install

1. Download **{dmg}** below, open it and drag Kanif onto Applications.
2. Open Kanif. It lives in the menu bar (a small cube with a face, top right of the screen).
3. On the first capture, allow Kanif in System Settings › Privacy & Security › Screen & System Audio Recording.

Requires a Mac with Apple silicon (M1 or later) and macOS 14 or later.

SHA-256 of {dmg}: `{facts["sha256"]}`""")


if __name__ == "__main__":
    command, arguments = (sys.argv[1], sys.argv[2:]) if len(sys.argv) > 1 else ("", [])
    if command == "stamp" and len(arguments) >= 2:
        stamp(arguments[0], arguments[1:])
    elif command == "appcast" and len(arguments) == 2:
        appcast(*arguments)
    elif command == "github" and len(arguments) == 1:
        github(arguments[0])
    else:
        sys.exit(__doc__)
