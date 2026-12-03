#!/bin/bash

# Requires the render toolchain, R with knitr and rmarkdown, and pdftotext.
set -Eeuo pipefail
trap 'printf "Resource test failed at line %s.\n" "$LINENO" >&2' ERR

script="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)/quartodiff"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
mkdir -p "$fixture/repo/docs/figures" "$fixture/workspaces"
export TMPDIR="$fixture/workspaces"
cd -P -- "$fixture/repo"
git init -q
git config user.name "Resource Test"
git config user.email "resource-test@example.invalid"
git config commit.gpgsign false

cat > _quarto.yml <<'EOF'
project:
  output-dir: _output
EOF
cat > docs/paper.qmd <<'EOF'
---
title: Resource test
latex-auto-install: false
documentclass: fixture
include-in-header:
  text: |
    \usepackage{fixture}
---

```{r}
#| label: fig-results
#| fig-cap: Results
#| echo: false
#| fig-width: 4
#| fig-height: 2.5
source("results.R")
plot(1:5, results, main = result_title)
```

```{r}
#| label: fig-control
#| fig-cap: Control
#| echo: false
#| fig-width: 4
#| fig-height: 2.5
plot(1:5, 1:5, main = "StableControl")
```

```{=latex}
\input{body}
```
EOF

cat > fixture.cls <<'EOF'
\ProvidesClass{fixture}
\LoadClass{article}
\AtBeginDocument{OldClass}
EOF
cat > fixture.sty <<'EOF'
\ProvidesPackage{fixture}
\AtBeginDocument{OldStyle}
EOF
cp "$(kpsewhich plain.bst)" fixture.bst
printf '%s\n' '@book{test, author={Test, Alice}, title={OldBibliography}, publisher={Test}, year={2026}}' > refs.bib

cat > docs/body.tex <<'EOF'
\clearpage
OldInclude

\input{panel}

\cite{test}
\bibliographystyle{fixture}
\bibliography{refs}
EOF
cat > docs/panel.tex <<'EOF'
\includegraphics*[width=0.25\linewidth]{figures/tracked figure.pdf}\par
\includegraphics[width=0.25\linewidth]{figures/moved.pdf}\par
\includegraphics[width=0.25\linewidth]{figures/deleted.pdf}\par
EOF

make_tracked_figure() {
    Rscript --vanilla -e '
        args <- commandArgs(TRUE)
        pdf(args[1], width = 3, height = 1)
        par(mar = rep(0, 4))
        plot.new()
        text(0.5, 0.5, args[2], cex = 2)
        invisible(dev.off())
    ' "$@"
}

printf '%s\n' 'results <- 1:5' 'result_title <- "AscendingPlot"' > docs/results.R
make_tracked_figure 'docs/figures/tracked figure.pdf' OldTracked
make_tracked_figure docs/figures/moved.pdf MovedFigure
make_tracked_figure docs/figures/deleted.pdf DeletedFigure
git add .
git commit -qm old

printf '%s\n' 'results <- 5:1' 'result_title <- "DescendingPlot"' > docs/results.R
make_tracked_figure 'docs/figures/tracked figure.pdf' NewTracked
git mv docs/figures/moved.pdf docs/figures/renamed.pdf
git rm -q docs/figures/deleted.pdf
sed 's/OldInclude/NewInclude/' docs/body.tex > docs/body.new
mv docs/body.new docs/body.tex
sed '/deleted/d; s/moved\.pdf/renamed.pdf/' docs/panel.tex > docs/panel.new
mv docs/panel.new docs/panel.tex
for file in fixture.cls fixture.sty refs.bib; do
    sed 's/{Old/{New/' "$file" > "$file.new"
    mv "$file.new" "$file"
done
git commit -qam new
new_revision=$(git rev-parse HEAD)

"$script" --keep-workspace docs/paper.qmd HEAD~1 > "$fixture/run.log" 2>&1 ||
    { cat "$fixture/run.log"; exit 1; }
pdftotext -raw diff.pdf "$fixture/pdf.txt"
for marker in AscendingPlot DescendingPlot OldTracked NewTracked DeletedFigure \
    OldInclude NewInclude NewClass NewStyle NewBibliography; do
    grep -Fq "$marker" "$fixture/pdf.txt"
done
if grep -Eq 'OldClass|OldStyle|OldBibliography' "$fixture/pdf.txt"; then
    printf '%s\n' 'The PDF included a build resource from the old revision.' >&2
    exit 1
fi
[[ $(grep -cF StableControl "$fixture/pdf.txt") == 1 ]] || false
[[ $(grep -cF MovedFigure "$fixture/pdf.txt") == 2 ]] || false

workspace=$(sed -n 's/^quartodiff: kept workspace at //p' "$fixture/run.log")
figures=("$workspace"/build/*-figures/*.pdf)
[[ ${#figures[@]} == 8 ]] || false
for figure in "${figures[@]}"; do
    pdftotext "$figure" "$fixture/asset.txt"
    if grep -Fq StableControl "$fixture/asset.txt"; then
        # An unchanged figure should be included once, without a change block.
        path=${figure#"$workspace/build/"}
        [[ $(grep -Fc "$path" "$workspace/build/diff.tex") == 1 ]] || false
        grep -F "$path" "$workspace/build/diff.tex" | grep -qv 'DIF'
    fi
done

# The old snapshot must never borrow a missing file from the new snapshot.
rm diff.pdf
git switch -q --detach HEAD~1
git rm -q 'docs/figures/tracked figure.pdf'
git commit -qm 'missing old asset'
if "$script" docs/paper.qmd HEAD "$new_revision" > "$fixture/missing.log" 2>&1; then
    printf '%s\n' 'Expected missing old graphics to fail.' >&2
    exit 1
fi
grep -Fq "figures/tracked figure.pdf" "$fixture/missing.log"
grep -Fq 'old-render failed' "$fixture/missing.log"
[[ ! -e diff.pdf ]] || false

# When the new render has no graphics, the deleted figure must still compile.
printf '%s\n' '![](figures/renamed.pdf)' > docs/last-figure.qmd
git switch -q --detach "$new_revision"
git add docs/last-figure.qmd
git commit -qm 'last figure'
printf '%s\n' 'The figure is gone.' > docs/last-figure.qmd
git rm -q docs/figures/renamed.pdf
git commit -qam 'delete last figure'
"$script" docs/last-figure.qmd HEAD~1 > "$fixture/last.log" 2>&1 ||
    { cat "$fixture/last.log"; exit 1; }
pdftotext diff.pdf "$fixture/last.txt"
grep -Fq 'MovedFigure' "$fixture/last.txt"

printf '%s\n' "Resource tests passed."
