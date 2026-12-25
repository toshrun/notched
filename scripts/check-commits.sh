#!/bin/sh
# Managed by github.com/iamramtin/scaffold. Do not edit: 'scaffold sync' rewrites unmodified copies and reports local edits as drift.
# Validates every non-merge commit in BASE..HEAD.
#
#   scripts/check-commits.sh BASE [HEAD]
#   scripts/check-commits.sh --self-test
#
# --self-test commits sample messages in a throwaway repository and asserts
# that the checker accepts the valid ones and rejects the others.
#
# Applies the subject format enforced by scripts/git-hooks/commit-msg, then
# rejects AI or tool attribution (scripts/check-attribution.sh), emoji, and phase, sprint or milestone names
# anywhere in the message. Used by CI and by `make check-commits`.

# A hook or wrapper may export these; they would point git at the caller's repository.
# shellcheck disable=SC2046 # the variable names are meant to split
unset $(git rev-parse --local-env-vars)

self_test() {
  src=$(cd "$(dirname "$0")" && pwd) || exit 2
  work=$(mktemp -d) || exit 2
  trap 'rm -rf "$work"' EXIT

  mkdir -p "$work/scripts/git-hooks" || exit 2
  cp "$src/check-commits.sh" "$src/check-attribution.sh" "$work/scripts/" || exit 2
  cp "$src/git-hooks/commit-msg" "$work/scripts/git-hooks/" || exit 2

  cd "$work" || exit 2
  git -C "$work" init -q -b main . || exit 2
  git -C "$work" config user.name "Test" || exit 2
  git -C "$work" config user.email "test@example.com" || exit 2
  git -C "$work" config commit.gpgsign false || exit 2
  git -C "$work" add -A || exit 2
  git -C "$work" -c core.hooksPath=/dev/null commit -q --no-verify -m "chore: Add checker" || exit 2
  base=$(git -C "$work" rev-parse HEAD) || exit 2
  failures=0

  verdict() { # $1=want (pass|fail) $2=name $3=message
    git -C "$work" reset -q --hard "$base" || exit 2
    git -C "$work" -c core.hooksPath=/dev/null commit -q --no-verify --allow-empty -m "$3" || exit 2

    if ./scripts/check-commits.sh "$base" HEAD > /dev/null 2>&1; then got=pass; else got=fail; fi

    if [ "$got" = "$1" ]; then
      printf 'ok    %-20s %s\n' "$2" "$1"
    else
      printf 'FAIL  %-20s want %s, got %s\n' "$2" "$1" "$got" >&2
      failures=$((failures + 1))
    fi
  }

  trailer="Co-Authored-By: Cl""aude <noreply@anthr""opic.com>"

  verdict pass valid-subject "feat: Add a thing"
  verdict fail bad-type "wip: Add a thing"
  verdict fail lowercase-subject "feat: add a thing"
  verdict fail tool-attribution "feat: Add a thing

$trailer"
  verdict fail phase-name "feat: Add the phase two thing"

  exit "$failures"
}

if [ "${1:-}" = "--self-test" ]; then
  self_test
fi

base="${1:-}"
head="${2:-HEAD}"

if [ -z "$base" ]; then
  echo "usage: $0 BASE [HEAD]" >&2
  exit 2
fi

root=$(git -C . rev-parse --show-toplevel) || exit 2
cd "$root" || exit 2

hook="scripts/git-hooks/commit-msg"
attribution="scripts/check-attribution.sh"
failed=0
tmp=$(mktemp) || exit 2
err=$(mktemp) || exit 2
trap 'rm -f "$tmp" "$err"' EXIT

# UTF-8 emoji: 4-byte sequences from U+1F000, and the U+2600-U+27BF symbols.
emoji_4byte=$(printf '\360[\237]')
emoji_symbols=$(printf '\342[\230-\236]')

fail() { # $1=sha $2=reason
  printf 'commit %s: %s\n' "$(printf '%s' "$1" | cut -c1-12)" "$2" >&2
  failed=1
}

for sha in $(git -C "$root" rev-list --no-merges --reverse "$base..$head"); do
  git -C "$root" log -1 --format=%B "$sha" > "$tmp"

  if ! sh "$hook" "$tmp" 2> /dev/null; then
    fail "$sha" "subject '$(head -n1 "$tmp")' does not match the required format"
  fi

  sh "$attribution" < "$tmp" 2> "$err"
  case $? in
    0) ;;
    1) fail "$sha" "carries AI or tool attribution ($(sed 's/^attribution signature: //' "$err" | paste -sd, -))" ;;
    *) fail "$sha" "attribution check could not run" ;;
  esac

  if LC_ALL=C grep -Eq "$emoji_4byte|$emoji_symbols" "$tmp"; then
    fail "$sha" "contains emoji"
  fi

  if grep -Eiq '(^|[^[:alnum:]])(phase|sprint|milestone)s?([^[:alnum:]]|$)' "$tmp"; then
    fail "$sha" "names a phase, sprint or milestone"
  fi
done

exit "$failed"
