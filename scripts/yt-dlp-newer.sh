#!/bin/bash
# Says whether a yt-dlp newer than the one in the latest Kanif release is out, and opens a GitHub
# issue for it (GitHub e-mails it): yt-dlp runs from inside the app, so a site that changes (YouTube…)
# means publishing a Kanif version that carries the new yt-dlp (scripts/release.sh takes the latest).
# Run every day by .github/workflows/yt-dlp.yml. Once a release carries a version, the issues
# about it and older ones are closed.
#   DRY_RUN=1 ./scripts/yt-dlp-newer.sh     says what it would do, opens and closes nothing
set -euo pipefail
cd "$(dirname "$0")/.."
REPO="${REPO:-Lautobus/Kanif}"
DRY_RUN="${DRY_RUN:-0}"

# The yt-dlp of the newest published release: the "ytdlp" fact at the top of its notes.
carried=""
for notes in $(ls releases/*.md | sed 's|releases/||; s|\.md$||' | sort -V -r); do
  facts="$(sed -n '2,/^---$/p' "releases/$notes.md")"
  if grep -q '^signature: ' <<< "$facts" && grep -q '^ytdlp: ' <<< "$facts"; then
    carried="$(sed -n 's/^ytdlp: //p' <<< "$facts")"
    release="$notes"
    break
  fi
done
[[ -n "$carried" ]] || { echo "No published release says which yt-dlp it carries."; exit 0; }

latest="$(gh api repos/yt-dlp/yt-dlp/releases/latest --jq .tag_name)"
echo "Kanif $release carries yt-dlp $carried; the latest yt-dlp is $latest."

# yt-dlp's versions are dates (2026.12.12, maybe 2026.12.12.1): version order is time order.
newer() { [[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -n 1)" == "$1" ]]; }

if newer "$latest" "$carried"; then
  title="yt-dlp $latest is out"
  if [[ -n "$(gh issue list --repo "$REPO" --state all --search "\"$title\" in:title" --json title --jq ".[] | select(.title == \"$title\") | .title")" ]]; then
    echo "An issue already says so."
  elif [[ "$DRY_RUN" == "1" ]]; then
    echo "Would open: $title"
  else
    gh issue create --repo "$REPO" --title "$title" --body "@Lautobus yt-dlp $latest is out, and Kanif $release carries $carried. yt-dlp runs from inside the app: publishing a Kanif version gives it to everyone (scripts/release.sh takes the latest yt-dlp). Worth it when a site stopped working with Kanif, or after a few versions.

Release notes: https://github.com/yt-dlp/yt-dlp/releases/tag/$latest

This issue closes by itself once a published Kanif carries $latest or newer."
  fi
fi

# Issues about a version a published release now carries (or an older one): closed.
gh issue list --repo "$REPO" --state open --search '"is out" in:title' --json number,title \
  --jq '.[] | select(.title | test("^yt-dlp [0-9.]+ is out$")) | "\(.number) \(.title | split(" ")[1])"' |
while read -r number version; do
  if ! newer "$version" "$carried"; then
    if [[ "$DRY_RUN" == "1" ]]; then
      echo "Would close #$number (yt-dlp $version)"
    else
      gh issue close "$number" --repo "$REPO" --comment "Kanif $release carries yt-dlp $carried."
    fi
  fi
done
