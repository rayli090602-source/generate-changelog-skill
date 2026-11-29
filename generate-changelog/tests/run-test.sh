#!/usr/bin/env bash
# Builds a throwaway git repo, runs changelog.sh against it, and asserts
# that each commit lands in the expected CHANGELOG section.
# Also refreshes examples/sample-CHANGELOG.md with the generated output.
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$PROJECT_DIR/generate-changelog/changelog.sh"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
REPO="$WORK/sample-repo"
mkdir -p "$REPO"
cd "$REPO"

git init -q
git config user.email "test@example.com"
git config user.name "Changelog Test"
export GIT_AUTHOR_DATE="2026-11-20T10:00:00" GIT_COMMITTER_DATE="2026-11-20T10:00:00"

commit() { git commit -q --allow-empty -m "$1"; }

commit "chore: initial commit"
commit "feat: add user registration"
git tag v0.1.0

# Post-tag commits — one per categorization path.
commit "feat(auth): add OAuth login"
commit "feat: export reports to CSV"
commit "feat!: change config file format"
commit "fix: prevent crash on empty cart"
commit "fix(api): handle timeout retries"
commit "docs: update README install steps"
commit "refactor: simplify config loader"
commit "perf: speed up search indexing"
commit "remove: drop legacy XML importer"

bash "$SCRIPT" --repo "$REPO" --version 0.2.0 --date 2026-11-29 >/dev/null

CHANGELOG="$REPO/CHANGELOG.md"
[[ -f "$CHANGELOG" ]] || { echo "FAIL: CHANGELOG.md was not created"; exit 1; }

# Print a section's body lines.
section() {
  awk -v sec="### $1" '
    $0 == sec { in_sec = 1; next }
    /^### / && in_sec { in_sec = 0 }
    /^## / && in_sec { in_sec = 0 }
    in_sec { print }
  ' "$CHANGELOG"
}

fail=0
expect_in() { # section, needle
  if section "$1" | grep -qF "$2"; then
    echo "PASS: [$1] contains '$2'"
  else
    echo "FAIL: [$1] should contain '$2'"; fail=1
  fi
}
expect_not_in() { # section, needle
  if section "$1" | grep -qF "$2"; then
    echo "FAIL: [$1] should NOT contain '$2'"; fail=1
  else
    echo "PASS: [$1] excludes '$2'"
  fi
}

expect_in Added   "Add OAuth login (auth)"
expect_in Added   "Export reports to CSV"
expect_in Added   "Change config file format ⚠️ BREAKING"
expect_in Fixed   "Prevent crash on empty cart"
expect_in Fixed   "Handle timeout retries (api)"
expect_in Changed "Update README install steps"
expect_in Changed "Simplify config loader"
expect_in Changed "Speed up search indexing"
expect_in Removed "Drop legacy XML importer"
# Pre-tag commits must not leak into the new section.
expect_not_in Added "Add user registration"
grep -q '^## \[0.2.0\] - 2026-11-29' "$CHANGELOG" \
  && echo "PASS: version heading" || { echo "FAIL: version heading"; fail=1; }

# Re-running the same release must not duplicate the section.
OUT="$(bash "$SCRIPT" --repo "$REPO" --version 0.2.0 --date 2026-11-29)"
[[ "$OUT" == *"already exists"* ]] \
  && echo "PASS: duplicate release is a no-op" || { echo "FAIL: duplicate release: $OUT"; fail=1; }

# After tagging the release, a fresh run finds no new commits.
git tag v0.2.0
OUT="$(bash "$SCRIPT" --repo "$REPO" --version 0.3.0 --date 2026-11-29)"
[[ "$OUT" == *"No commits since v0.2.0"* ]] \
  && echo "PASS: empty range is a no-op" || { echo "FAIL: empty range: $OUT"; fail=1; }

mkdir -p "$PROJECT_DIR/examples"
cp "$CHANGELOG" "$PROJECT_DIR/examples/sample-CHANGELOG.md"
echo
echo "Sample output saved to examples/sample-CHANGELOG.md"
[[ "$fail" -eq 0 ]] && echo "ALL TESTS PASSED" || { echo "TESTS FAILED"; exit 1; }
