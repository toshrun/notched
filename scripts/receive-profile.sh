#!/bin/sh
# For the maintainer: turns a "Submit a profile" issue into one local branch, profile/ISSUE, ready to open as a pull
# request. Reads the issue with gh, which only reads; puts the attached or linked profile in the form's text; runs
# `notched receive`, which checks the profile, compares it with the published one in use, and writes it with any
# preferred.json entry that keeps the published one in use; embeds the profiles; writes docs/coverage.md; and commits
# on profile/ISSUE, the comparison in the commit's message, which is the pull request's description. The work happens
# in a worktree of its own, .build/receive-profile, so the checkout it is run from is never touched. Changes nothing on
# GitHub: it prints the push and pull request commands instead. A second run gives the same branch.
#
#   scripts/receive-profile.sh ISSUE [BASE]
#
# BASE is the commit the branch starts from, origin/main when omitted. NOTCHED_BIN names a built notched to use instead
# of building one in the worktree; the tests set it. A NOTCHED_BIN with a slash is a path, relative to the folder the
# script is run from; one without is found on PATH. Nothing taken from the issue is run: the profile is text for
# `notched receive`, which refuses a path, a second profile, or more than 1 MiB.
set -eu

repo=toshrun/notched
limit=1048576

die() {
  echo "receive-profile: $*" >&2
  exit 1
}

issue=${1:-}
base=${2:-origin/main}
case $issue in
'' | *[!0-9]*)
  echo "usage: scripts/receive-profile.sh ISSUE [BASE]" >&2
  exit 2
  ;;
esac

root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

gh issue view "$issue" --repo "$repo" --json body --jq .body >"$work/body.txt"
created=$(gh issue view "$issue" --repo "$repo" --json createdAt --jq .createdAt)
grep -q '^### Profile file' "$work/body.txt" || die "issue $issue is not a \"Submit a profile\" form"

# the profile: an attachment, a gist, or, with neither, the text pasted into the form
link=$(grep -Eo 'https://github\.com/user-attachments/files/[0-9]+/[A-Za-z0-9,._-]+|https://gist\.github\.com/[A-Za-z0-9_-]+/[0-9a-f]+' "$work/body.txt" | head -n 1 || true)
case $link in
https://gist.github.com/*)
  gh api "gists/${link##*/}" --jq '.files[].content' | head -c $((limit + 1)) >"$work/profile.txt"
  ;;
https://*)
  curl -fsSL --max-filesize $limit -o "$work/download" "$link" || die "cannot download $link"
  case $link in
  *.zip) unzip -p "$work/download" | head -c $((limit + 1)) >"$work/profile.txt" ;;
  *) head -c $((limit + 1)) "$work/download" >"$work/profile.txt" ;;
  esac
  ;;
esac
if [ -n "$link" ]; then
  # the Profile file section's link is replaced by the profile's text; awk reads the file, it never runs it
  awk -v file="$work/profile.txt" '
    /^### Profile file/ { print; print ""; while ((getline line < file) > 0) print line; print ""; skip = 1; next }
    /^### / { skip = 0 }
    !skip { print }
  ' "$work/body.txt" >"$work/form.txt"
else
  cp "$work/body.txt" "$work/form.txt"
fi

# a worktree of its own, reset to BASE on every run
wt=$root/.build/receive-profile
if [ -e "$wt/.git" ]; then
  git -C "$wt" checkout -q --detach "$base"
  git -C "$wt" reset -q --hard "$base"
  git -C "$wt" clean -fdq
else
  mkdir -p "$root/.build"
  git -C "$root" worktree add -q --detach "$wt" "$base"
fi

build() {
  swift build --package-path "$wt" --product notched >&2
  echo "$(swift build --package-path "$wt" --show-bin-path)/notched"
}
# notched runs after a cd into the worktree, so a relative NOTCHED_BIN is made absolute here; a bare name is found on
# PATH
case ${NOTCHED_BIN:-} in
/*) ;;
*/*) NOTCHED_BIN=$PWD/$NOTCHED_BIN ;;
esac
bin=${NOTCHED_BIN:-$(build)}

# run in the worktree with a folder relative to it, so the text, which becomes the commit's message, names no folder
# of this computer
(cd "$wt" && "$bin" receive - --into Sources/NotchedProfiles/Profiles) <"$work/form.txt" >"$work/received.txt" ||
  die "issue $issue: not received"
id=$(sed -n '1s/^received \([A-Za-z0-9,._-]*\) .*/\1/p' "$work/received.txt")
[ -n "$id" ] || die "issue $issue: receive printed no profile id"

(cd "$wt" && sh scripts/embed-profiles.sh >/dev/null)
# the coverage table counts the profiles compiled into notched, so a notched of this tree writes it
[ -n "${NOTCHED_BIN:-}" ] || bin=$(build)
(cd "$wt" && "$bin" models --markdown --records records >docs/coverage.md)

subject="feat: Add the profile $id (#$issue)"
{
  echo "$subject"
  echo ""
  cat "$work/received.txt"
  echo ""
  echo "Closes #$issue"
} >"$work/message.txt"
git -C "$wt" add -A Sources/NotchedProfiles Sources/NotchedCore/Profile/PreferredData.swift docs/coverage.md
GIT_AUTHOR_DATE=$created GIT_COMMITTER_DATE=$created git -C "$wt" -c commit.gpgsign=false commit -q -F "$work/message.txt"
git -C "$wt" branch -f "profile/$issue" HEAD

cat "$work/received.txt"
echo "branch profile/$issue: $subject"
echo "next: git push -u origin profile/$issue && gh pr create --repo $repo --head profile/$issue --fill"
