#!/usr/bin/env bash
# Check commit messages against CONTRIBUTING.md.
set -euo pipefail

range="${1:-origin/main..HEAD}"
types='feat|fix|docs|refactor|test|chore|build|ci|perf|style'
commits="$(git rev-list --reverse --no-merges "$range")"
failed=0

for commit in $commits; do
  problems="$(git log -1 --format=%B "$commit" | awk -v types="$types" '
    NR == 1 && $0 !~ "^(" types ")(\\([a-z0-9._/-]+\\))?!?: [^ ]" { print "subject is not \"type(scope): summary\"" }
    NR == 1 && length > 72 { print "subject is over 72 characters: " length }
    NR == 1 && /\.$/ { print "subject ends in a full stop" }
    NR == 2 && length > 0 { print "line 2 is not blank" }
    # A line without spaces, such as a long URL, cannot be wrapped.
    NR > 2 && length > 72 && / / { print "line " NR " is over 72 characters: " length }
    tolower($0) ~ /^co-authored-by:/ { print "Co-Authored-By trailer" }
  ')"
  if [[ -n "$problems" ]]; then
    git log -1 --format='%h %s' "$commit"
    awk '{ print "  - " $0 }' <<< "$problems"
    failed=1
  fi
done

if ((failed)); then
  echo "See CONTRIBUTING.md for the commit message rules." >&2
  exit 1
fi
echo "Commit messages OK ($range)"
