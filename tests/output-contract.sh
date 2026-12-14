#!/bin/bash
set -euo pipefail

script=$(cd "$(dirname "$0")/.." && pwd -P)/quartodiff
export REAL_GIT
REAL_GIT=$(command -v git)
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
scratch=$(cd "$scratch" && pwd -P)
mkdir "$scratch/bin" "$scratch/repo with spaces"
bin="$scratch/bin"
export TMPDIR="$scratch/workspaces"
mkdir "$TMPDIR"

cat >"$bin/git" <<'STUB'
#!/bin/bash
if [[ ${1-} == -C ]]; then
    case ${5-} in
        worktree) [[ ${FAIL_STAGE-} != old-checkout ]] || exit 23 ;;
        checkout) [[ ${FAIL_STAGE-} != new-checkout ]] || exit 24 ;;
    esac
fi
exec "$REAL_GIT" "$@"
STUB

cat >"$bin/quarto" <<'STUB'
#!/bin/bash
set -eu
case $2 in
    './paper draft.qmd'|'./final paper.qmd') [[ -f $2 ]] || exit 91 ;;
    *) exit 91 ;;
esac
stem=$(basename "$2" .qmd)
stem=${stem// /-}
if [[ $1 == inspect ]]; then
    [[ $# == 3 ]] || exit 91
    printf '%s\n' '{"formats":{"pdf":{"identifier":{"base-format":"pdf"},"pandoc":{"to":"pdf"},"render":{"output-ext":"pdf"}}}}' >"$3"
    exit 0
fi
[[ $# == 10 && $1 == render && $3 == --to && $4 == pdf && $7 == -M &&
    $8 == keep-tex:true && $9 == -M && ${10} == latex-clean:false ]] || exit 91
case $6 in
    *-old.pdf) stage=old-render; expected=old ;;
    *-new.pdf) stage=new-render; expected=new ;;
    *) exit 92 ;;
esac
[[ $(cat "$2") == "$expected" ]] || exit 93
[[ ${FAIL_STAGE-} != "$stage" ]] || exit 25
[[ ${FAIL_STAGE-} != "$stage-missing-tex" ]] || exit 0
printf '%s\n' "$expected" >"$stem.tex"
printf '%s\n' 'This is pdfTeX, stub' >"$stem.log"
if [[ $expected == new && ${FAIL_STAGE-} != missing-figure ]]; then
    touch 'generated figure.pdf'
fi
STUB

cat >"$bin/latexdiff" <<'STUB'
#!/bin/bash
set -eu
[[ $(cat "$2") == old && $(cat "$3") == new ]] || exit 94
[[ ${FAIL_STAGE-} != latexdiff ]] || exit 26
[[ ${FAIL_STAGE-} != empty-diff ]] || exit 0
printf 'diff TeX\n'
STUB

cat >"$bin/latexmk" <<'STUB'
#!/bin/bash
set -eu
[[ $(cat "${@: -1}") == 'diff TeX' ]] || exit 95
[[ $1 == -norc && $2 == -pdf && $3 == -Werror ]] || exit 95
out_dir=${6#-outdir=}
if [[ ! -f 'generated figure.pdf' ]]; then
    echo 'LaTeX Error: File generated figure.pdf not found.' >&2
    exit 27
fi
case ${FAIL_STAGE-} in
    compile) printf 'partial PDF\n' >"$out_dir/diff.pdf"; exit 28 ;;
    missing-pdf) exit 0 ;;
esac
if [[ -n ${BARRIER-} ]]; then
    touch "$BARRIER/$$"
    for ((attempt = 0; attempt < 240; attempt++)); do
        [[ ! -f "$BARRIER/release" ]] || break
        sleep 0.05
    done
    [[ -f "$BARRIER/release" ]] || exit 97
fi
printf '%s\n' "${PDF_CONTENT:-completed PDF}" >"$out_dir/diff.pdf"
STUB

chmod +x "$bin/"*
export PATH="$bin:$PATH"

cd "$scratch/repo with spaces"
"$REAL_GIT" init -q
"$REAL_GIT" config user.name 'quartodiff test'
"$REAL_GIT" config user.email 'quartodiff@example.invalid'
mkdir 'docs with spaces'
document='docs with spaces/paper draft.qmd'
printf 'old\n' >"$document"
"$REAL_GIT" add -- "$document"
"$REAL_GIT" commit -qm old
printf 'new\n' >"$document"
"$REAL_GIT" commit -qam new
head_before=$("$REAL_GIT" rev-parse HEAD)
printf 'uncommitted edit\n' >"$document"
printf 'owned by caller\n' >diff.tex

assert_clean() {
    [[ ! -e diff.pdf && ! -L diff.pdf && $(cat diff.tex) == 'owned by caller' ]] || false
    [[ $("$REAL_GIT" rev-parse HEAD) == "$head_before" ]] || false
    [[ $(cat "$document") == 'uncommitted edit' ]] || false
    ! compgen -G '.quartodiff.*' >/dev/null &&
        ! compgen -G "$TMPDIR/quartodiff.*" >/dev/null
}

expect_failure() {
    local expected_status=$1 diagnostic=$2 status=0
    shift 2
    "$@" >"$scratch/stdout" 2>"$scratch/stderr" || status=$?
    if [[ $status != "$expected_status" ]] || ! grep -Fq -- "$diagnostic" "$scratch/stderr"; then
        cat "$scratch/stdout" "$scratch/stderr" >&2
        printf 'Expected exit %s with %s, got exit %s\n' "$expected_status" "$diagnostic" "$status" >&2
        exit 1
    fi
}

expect_failure 2 'expected a Quarto document' "$script" "$document"
expect_failure 2 'expected a Quarto document' "$script" "$document" HEAD~1 HEAD extra
expect_failure 2 '--to expects a Quarto format name' "$script" --to
expect_failure 2 '--author expects a name' "$script" --author '' "$document" HEAD~1
expect_failure 2 '--author applies only to Word diffs' "$script" --author Reviewer "$document" HEAD~1
mkdir "$scratch/incomplete-path"
for tool in git quarto latexdiff latexmk; do
    ln -s "$bin/$tool" "$scratch/incomplete-path/$tool"
done
expect_failure 1 "required command 'perl' is missing" \
    env PATH="$scratch/incomplete-path" "$script" "$document" HEAD~1
expect_failure 1 'is missing from commit' "$script" nonexistent.qmd HEAD~1
expect_failure 1 'does not resolve to a commit' "$script" "$document" invalid-ref
expect_failure 1 'is missing from commit' "$script" diff.tex HEAD~1

printf 'pre-existing PDF\n' >diff.pdf
expect_failure 1 'output already exists' "$script" "$document" HEAD~1
[[ $(cat diff.pdf) == 'pre-existing PDF' ]] || false
rm diff.pdf
ln -s absent-target diff.pdf
expect_failure 1 'output already exists' "$script" "$document" HEAD~1
[[ $(readlink diff.pdf) == absent-target ]] || false
rm diff.pdf
printf 'pre-existing Word diff\n' >diff.docx
expect_failure 1 'output already exists' "$script" --to docx "$document" HEAD~1
[[ $(cat diff.docx) == 'pre-existing Word diff' ]] || false
rm diff.docx

for test_case in \
    'old-checkout 23 old-checkout' \
    'new-checkout 24 new-checkout' \
    'old-render 25 old-render' \
    'new-render 25 new-render' \
    'old-render-missing-tex 1 old-render:' \
    'new-render-missing-tex 1 new-render:' \
    'latexdiff 26 latexdiff' \
    'empty-diff 1 latexdiff:' \
    'missing-figure 27 compile' \
    'compile 28 compile' \
    'missing-pdf 1 compile:'; do
    read -r failure status diagnostic <<<"$test_case"
    expect_failure "$status" "$diagnostic" env FAIL_STAGE="$failure" "$script" "$document" HEAD~1
    assert_clean
done

expect_failure 27 'File generated figure.pdf not found' \
    env FAIL_STAGE=missing-figure "$script" --keep-workspace "$document" HEAD~1
workspace=("$TMPDIR"/quartodiff.*)
[[ ${#workspace[@]} == 1 && -s "${workspace[0]}/build/diff.tex" && -s "${workspace[0]}/compile.log" ]] || false
grep -Fq -- "kept workspace at ${workspace[0]}" "$scratch/stderr"
rm -r -- "${workspace[0]}"
assert_clean

GIT_DIR="$PWD/.git" GIT_WORK_TREE="$PWD" "$script" "$PWD/$document" HEAD~1
[[ $(cat diff.pdf) == 'completed PDF' ]] || false
rm diff.pdf
assert_clean

wait_for_compilers() {
    local barrier=$1 count=$2
    local attempt
    local -a ready
    for ((attempt = 0; attempt < 200; attempt++)); do
        ready=("$barrier"/[0-9]*)
        if [[ ${#ready[@]} == "$count" && -e ${ready[0]} ]]; then
            return
        fi
        sleep 0.05
    done
    printf 'Timed out waiting for %s compiler(s)\n' "$count" >&2
    return 1
}

mkdir "$scratch/interrupt"
BARRIER="$scratch/interrupt" "$script" "$document" HEAD~1 >"$scratch/interrupted" 2>&1 &
pid=$!
wait_for_compilers "$scratch/interrupt" 1
kill -TERM "$pid"
status=0
wait "$pid" || status=$?
[[ $status == 143 ]] || false
grep -Fq 'interrupted during compile' "$scratch/interrupted"
assert_clean

mkdir "$scratch/concurrent"
for run in first second; do
    BARRIER="$scratch/concurrent" PDF_CONTENT="$run" "$script" "$document" HEAD~1 >"$scratch/$run" 2>&1 &
    if [[ $run == first ]]; then first=$!; else second=$!; fi
done
wait_for_compilers "$scratch/concurrent" 2
touch "$scratch/concurrent/release"
first_status=0 second_status=0
wait "$first" || first_status=$?
wait "$second" || second_status=$?
case "$first_status:$second_status" in
    0:1) winner=first; grep -Fq 'publish: cannot create' "$scratch/second" ;;
    1:0) winner=second; grep -Fq 'publish: cannot create' "$scratch/first" ;;
    *) printf 'Unexpected concurrent exit codes %s and %s\n' "$first_status" "$second_status" >&2; exit 1 ;;
esac
[[ $(cat diff.pdf) == "$winner" ]] || false
rm diff.pdf
assert_clean

# A renamed and moved document needs its OLD path. When Git detects the
# rename (here, across the commit that only moved it), preflight suggests it.
renamed='moved/final paper.qmd'
mkdir moved
"$REAL_GIT" mv -- "$document" "$renamed"
"$REAL_GIT" commit -qm rename
expect_failure 1 "renamed from '$document', so rerun with --old-path docs\\ with\\ spaces/paper\\ draft.qmd" \
    "$script" "$renamed" HEAD~1
expect_failure 1 "--old-path 'nonexistent.qmd' is missing from commit" \
    "$script" --old-path nonexistent.qmd "$renamed" HEAD~2
expect_failure 2 "--old-path may only be specified once" \
    "$script" --old-path "$document" --old-path "$document" "$renamed" HEAD~2
(cd moved && "$script" --old-path "../$document" "final paper.qmd" HEAD~2)
[[ $(cat "moved/diff.pdf") == 'completed PDF' ]] || false
rm moved/diff.pdf
! compgen -G "$TMPDIR/quartodiff.*" >/dev/null
echo 'Output contract passed'
