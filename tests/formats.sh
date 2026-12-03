#!/bin/bash

# Requires the render toolchain with LuaLaTeX, XeLaTeX, BibTeX, Biber,
# TeX Gyre Termes, pdftotext, and R with knitr and rmarkdown.
set -Eeuo pipefail
trap 'printf "Format test failed at line %s.\n" "$LINENO" >&2' ERR

source_repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
script="$source_repo/quartodiff"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
fixture=$(cd -- "$fixture" && pwd -P)
mkdir "$fixture/workspaces" "$fixture/project" "$fixture/elsevier"
export TMPDIR="$fixture/workspaces"

init_repo() {
    cd -- "$1"
    git init -q
    git config user.name "Format Test"
    git config user.email "format-test@example.invalid"
    git config commit.gpgsign false
}

run_diff() {
    "$script" --keep-workspace "$@" > "$fixture/run.log" 2>&1 ||
        { cat "$fixture/run.log"; return 1; }
    pdftotext diff.pdf "$fixture/pdf.txt"
    workspace=$(sed -n 's/^quartodiff: kept workspace at //p' "$fixture/run.log")
}

expect_format_failure() {
    local message=$1
    shift
    if "$script" "$@" > "$fixture/run.log" 2>&1; then
        printf 'Expected format selection to fail.\n' >&2
        return 1
    fi
    grep -Fq -- "$message" "$fixture/run.log" || { cat "$fixture/run.log"; return 1; }
    [[ ! -e diff.pdf ]] || false
}

init_repo "$fixture/project"
mkdir -p docs refs _extensions/other
cat > _extensions/other/_extension.yml <<'EOF'
title: Other PDF
version: 1.0.0
contributes:
  formats:
    pdf:
      documentclass: article
EOF
cat > _quarto.yml <<'EOF'
project:
  output-dir: _output
format:
  html: default
  pdf:
    pdf-engine: lualatex
    cite-method: natbib
    number-sections: true
  other-pdf:
    pdf-engine: xelatex
    cite-method: biblatex
    number-sections: true
bibliography: refs/books.bib
EOF
cat > refs/books.bib <<'EOF'
@book{reader,
  author = {Reader, Alice},
  year = {2024},
  title = {Bibliography Fixture},
  publisher = {Example Press}
}
EOF
document='docs/paper draft.qmd'
cat > "$document" <<'EOF'
---
title: Format test
mainfont: texgyretermes-regular.otf
latex-auto-install: false
---

# Results {#sec-results}

Original prose includes a literal λ.

See @sec-results and @reader.
EOF
git add .
git commit -qm old
sed 's/Original/Updated/' "$document" > updated.qmd
mv updated.qmd "$document"
git commit -qam new

expect_format_failure 'multiple PDF formats (other-pdf, pdf)' "$document" HEAD~1
expect_format_failure "format 'absent-pdf' is unavailable" --to absent-pdf "$document" HEAD~1
expect_format_failure "format 'html' is unsupported" --to html "$document" HEAD~1
run_diff --to pdf "$document" HEAD~1
grep -Fq 'This is LuaHBTeX' "$workspace/build/diff.log"
grep -Fq 'λ' "$fixture/pdf.txt"
grep -Fq 'Section 1' "$fixture/pdf.txt"
grep -Eq 'Reader[[:space:]]+(\([0-9]{4}\)|\[[0-9]{4}\])|\[1\]' "$fixture/pdf.txt" ||
    { cat "$fixture/pdf.txt"; exit 1; }
grep -Fq "This is BibTeX" "$workspace/new/docs/paper-draft.blg"
grep -Fq 'Bibliography Fixture' "$fixture/pdf.txt"
rm diff.pdf

run_diff --to other-pdf "$document" HEAD~1
grep -Fq 'This is XeTeX' "$workspace/build/diff.log"
grep -Fq 'Document Class: article' "$workspace/build/diff.log"
grep -Fq 'λ' "$fixture/pdf.txt"
grep -Fq 'Section 1' "$fixture/pdf.txt"
grep -Fq 'Bibliography Fixture' "$fixture/pdf.txt"
grep -Fq "rule 'biber" "$workspace/compile.log"
rm diff.pdf

awk '/    pdf-engine: lualatex/ { print; print "    pdf-engine-opts: [-shell-escape]"; next } 1' \
    _quarto.yml > changed.yml
mv changed.yml _quarto.yml
git commit -qam 'custom engine options'
expect_format_failure "unsupported setting 'pdf-engine-opts'" --to pdf "$document" HEAD~1

init_repo "$fixture/elsevier"
cp -R "$source_repo/_extensions" .
cp "$source_repo"/quartodiff-demo.qmd "$source_repo"/bibliography.bib "$source_repo"/demo_function.R .
git add .
git commit -qm old
printf '\nThis sentence was added to the Elsevier manuscript.\n' >> quartodiff-demo.qmd
git commit -qam new
run_diff quartodiff-demo.qmd HEAD~1
grep -Fq 'Document Class: elsarticle' "$workspace/build/diff.log"
grep -Fq 'Preprint submitted to Journal Name' "$fixture/pdf.txt"
grep -Fq 'Lorentz transformation and absolute time' "$fixture/pdf.txt"
grep -Fq 'added to the Elsevier manuscript' "$fixture/pdf.txt"

printf '%s\n' 'Format tests passed.'
