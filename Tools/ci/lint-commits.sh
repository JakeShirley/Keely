#!/bin/bash
# Fails if any non-merge commit in the given range isn't a Conventional Commit.
# usage: lint-commits.sh <rev-range>   e.g. origin/main..HEAD
set -euo pipefail
range="${1:?usage: lint-commits.sh <rev-range>}"
pattern='^(feat|fix|perf|refactor|docs|test|build|ci|chore|style|revert)(\([a-z0-9._-]+\))?!?: [^ ].{0,98}$'
status=0
while IFS=$'\t' read -r sha subject; do
  if [[ ! "$subject" =~ $pattern ]]; then
    echo "::error title=Not a Conventional Commit::${sha:0:7} \"$subject\" — use <type>(<scope>): <summary>, e.g. \"fix(keyboard): keep taps between keys\" (see docs/ci.md)"
    status=1
  fi
done < <(git log --no-merges --format='%H%x09%s' "$range")
[[ $status -eq 0 ]] && echo "All commits in $range follow Conventional Commits."
exit $status
