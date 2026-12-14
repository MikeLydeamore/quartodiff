#!/bin/bash

# Run with bash tests/snapshots.sh. Requires Quarto, latexdiff, latexmk
# with LuaLaTeX, and pdftotext.
set -Ee
trap 'printf "Snapshot test failed at line %s.\n" "$LINENO" >&2' ERR

script="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)/quartodiff"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
repo="$fixture/repo"
mkdir -p "$repo/docs" "$fixture/snapshots"
export TMPDIR="$fixture/snapshots"
export RENDER_LOG="$fixture/renders"
cd -P -- "$repo"
repo=$(pwd -P)

git init -q -b current
git config user.name "Snapshot Test"
git config user.email "snapshot-test@example.invalid"
git config commit.gpgsign false
printf '%s\n' diff.pdf ignored.txt > .gitignore
cat > _quarto.yml <<'EOF'
project:
  output-dir: _output
  pre-render: ./verify-snapshot.sh
EOF
cat > verify-snapshot.sh <<'EOF'
#!/bin/bash
set -e
test ! -e docs/local.txt
test ! -e docs/ignored.txt
test -z "$(git symbolic-ref -q HEAD)"
git rev-parse HEAD >> "$RENDER_LOG"
EOF
chmod +x verify-snapshot.sh

document="docs/report draft.qmd"
printf '%s\n\n%s\n' "Original prose." '{{< include _shared.qmd >}}' > "$document"
printf '%s\n' "Committed shared text." > docs/_shared.qmd
git add .
git commit -qm old
old_commit=$(git rev-parse HEAD)
git tag -a baseline -m "Baseline"
git branch another-branch

printf '%s\n\n%s\n' "Updated prose." '{{< include _shared.qmd >}}' > "$document"
git commit -qam new
new_commit=$(git rev-parse HEAD)

git switch -q another-branch
printf '%s\n\n%s\n' "Alternate prose." '{{< include _shared.qmd >}}' > "$document"
git commit -qam cross
cross_commit=$(git rev-parse HEAD)
git switch -q current

caller_state() {
    git rev-parse HEAD
    git rev-parse --abbrev-ref HEAD
    cksum < "$(git rev-parse --git-path index)"
    git worktree list --porcelain
    git --no-optional-locks status --porcelain --ignored
    if [[ -f "$repo/$document" ]]; then
        cksum < "$repo/$document"
    fi
}

run_diff() {
    local old=$1 new=$2 deleted=$3 added=$4 before
    shift 4
    before=$(caller_state)
    : > "$RENDER_LOG"
    "$script" --keep-workspace "$@" > "$fixture/output" 2>&1 || { cat "$fixture/output"; exit 1; }
    pdftotext diff.pdf "$fixture/pdf-text"
    grep -Fq -- "$deleted" "$fixture/pdf-text"
    grep -Fq -- "$added" "$fixture/pdf-text"
    grep -Fq -- "Committed shared text." "$fixture/pdf-text"
    [[ $(cat "$RENDER_LOG") == "$old"$'\n'"$new" ]] || false
    # The words must be marked as a deletion and an addition, and the
    # unchanged include must not be marked at all.
    workspace=$(sed -n 's/^quartodiff: kept workspace at //p' "$fixture/output")
    [[ -d $workspace ]] || false
    grep -q "\\\\DIFdel{ *$deleted *}" "$workspace/build/diff.tex"
    grep -q "\\\\DIFadd{ *$added *}" "$workspace/build/diff.tex"
    if grep -q -e "\\\\DIFadd{ *$deleted *}" -e "\\\\DIFdel{ *$added *}" "$workspace/build/diff.tex"; then
        printf 'Changes were marked in the wrong direction.\n' >&2
        exit 1
    fi
    grep "Committed shared text." "$workspace/build/diff.tex" | grep -vq 'DIF'
    rm -rf -- "$workspace"
    rm diff.pdf
    [[ $(caller_state) == "$before" ]] || false
}

run_diff "$old_commit" "$new_commit" "Original" "Updated" "$document" HEAD~1
git switch -q --detach current
run_diff "$old_commit" "$new_commit" "Original" "Updated" "$repo/$document" baseline
git switch -q current

printf '%s\n' "Staged edit." > "$document"
git add "$document"
printf '%s\n' "Unstaged edit." > "$document"
printf '%s\n' "Untracked file." > docs/local.txt
printf '%s\n' "Ignored file." > docs/ignored.txt
run_diff "$old_commit" "$new_commit" "Original" "Updated" "$document" baseline
[[ $(cat docs/local.txt) == "Untracked file." ]] || false
[[ $(cat docs/ignored.txt) == "Ignored file." ]] || false

(
    cd docs
    run_diff "$old_commit" "$cross_commit" "Original" "Alternate" "./report draft.qmd" baseline another-branch
)

expect_invalid() {
    local diagnostic=$1
    shift
    if "$script" "$document" "$@" > "$fixture/output" 2>&1; then
        printf 'Expected revision validation to fail: %s\n' "$*" >&2
        exit 1
    fi
    grep -Fq -- "$diagnostic" "$fixture/output"
}

before=$(caller_state)
: > "$RENDER_LOG"
expect_invalid "'missing-branch' does not resolve to a commit" missing-branch
expect_invalid "'missing-branch' does not resolve to a commit" baseline missing-branch
expect_invalid "'HEAD^{tree}' does not resolve to a commit" "HEAD^{tree}"
if "$script" docs/local.txt baseline > "$fixture/output" 2>&1; then
    printf '%s\n' "Expected an untracked input to be absent from both snapshots." >&2
    exit 1
fi
grep -Fq -- "'docs/local.txt' is missing from commit $old_commit" "$fixture/output"
[[ ! -s "$RENDER_LOG" ]] || false
[[ $(caller_state) == "$before" ]] || false
[[ ! -e diff.pdf ]] || false
[[ -z $(ls -A "$TMPDIR") ]] || false

# Rename and move the document in a commit built without touching the
# caller's index or files. Quarto names each retained TeX after its input.
renamed="chapters/final report.qmd"
renamed_blob=$(printf '%s\n\n%s\n' "Renamed prose." '{{< include ../docs/_shared.qmd >}}' |
    git hash-object -w --stdin)
export GIT_INDEX_FILE="$fixture/rename-index"
git read-tree "$new_commit"
git update-index --force-remove -- "$document"
git update-index --add --cacheinfo "100644,$renamed_blob,$renamed"
rename_commit=$(git commit-tree -p "$new_commit" -m rename "$(git write-tree)")
unset GIT_INDEX_FILE
run_diff "$old_commit" "$rename_commit" "Original" "Renamed" \
    --old-path "$document" "$renamed" baseline "$rename_commit"

mv docs "$fixture/caller-docs"
run_diff "$old_commit" "$cross_commit" "Original" "Alternate" "$document" baseline another-branch

printf '%s\n' "Snapshot tests passed."
