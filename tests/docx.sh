#!/bin/bash

# Requires Quarto, Perl, and R with knitr and rmarkdown. No TeX is needed.
set -Eeuo pipefail
trap 'printf "Word test failed at line %s.\n" "$LINENO" >&2' ERR

source_repo=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
script="$source_repo/quartodiff"
text="$source_repo/tests/docx-text.pl"
fixture=$(mktemp -d)
trap 'rm -rf -- "$fixture"' EXIT
fixture=$(cd -- "$fixture" && pwd -P)
mkdir "$fixture/workspaces" "$fixture/project"
export TMPDIR="$fixture/workspaces"

cd "$fixture/project"
git init -q
git config user.name "Word Test"
git config user.email "word-test@example.invalid"
git config commit.gpgsign false
mkdir docs
cat > _quarto.yml <<'EOF'
project:
  output-dir: _output
format:
  html: default
bibliography: refs.bib
EOF
cat > refs.bib <<'EOF'
@book{reader,
  author = {Reader, Alice},
  year = {2024},
  title = {Bibliography Fixture},
  publisher = {Example Press}
}
EOF
cp "$source_repo/placeholder.png" docs/figure.png
document='docs/paper draft.qmd'
cat > "$document" <<'EOF'
---
title: Word test
subtitle: Working draft
---

## Results {#sec-results}

The quick brown fox jumps over the lazy dog.[^note] See @sec-results,
@fig-static and @reader.

[^note]: The original footnote.

This paragraph is removed in the new revision.

- First item
- Second item

$$
E = mc^2
$$ {#eq-energy}

![A static figure](figure.png){#fig-static width=40%}

| Name | Value |
|------|-------|
| a    | 1     |
| b    | 2     |
| c    | 3     |

```{r}
#| label: fig-plot
#| fig-cap: An unchanged plot
plot(1:10)
```

```{r}
x <- 1 + 1
x
```
EOF
git add .
git commit -qm old

cp "$source_repo/diff.png" docs/figure.png
perl -0pi -e '
    s/Working draft/Final draft/;
    s/quick brown fox/quick red fox/;
    s/The original footnote/The revised footnote/;
    s/This paragraph is removed in the new revision\.\n\n//;
    s/(## Results \{#sec-results\}\n\n)/$1An entirely new opening paragraph.\n\n/;
    s/- Second item\n/- Second item\n- Third item\n/;
    s/mc\^2/mc^3/;
    s/\| b    \| 2     \|\n//;
    s/\| c    \| 3     \|/| c    | 30    |\n| d    | 4     |/;
    s/x <- 1 \+ 1/x <- 2 + 2/;
' "$document"
git commit -qam new

"$script" --keep-workspace --to docx "$document" HEAD~1 > "$fixture/run.log" 2>&1 ||
    { cat "$fixture/run.log"; exit 1; }
workspace=$(sed -n 's/^quartodiff: kept workspace at //p' "$fixture/run.log")
old_render=$(find "$workspace/old" -name 'quartodiff-*-old.docx')
new_render=$(find "$workspace/new" -name 'quartodiff-*-new.docx')
[[ -s diff.docx && -f "$old_render" && -f "$new_render" ]] || false

# Accepting every tracked change gives the new render; rejecting every
# change gives the old one, including paragraphs, rows, notes, and images.
perl "$text" accept "$new_render" > "$fixture/new.txt"
perl "$text" accept "$old_render" > "$fixture/old.txt"
perl "$text" accept diff.docx > "$fixture/accept.txt"
perl "$text" reject diff.docx > "$fixture/reject.txt"
diff -u "$fixture/new.txt" "$fixture/accept.txt"
diff -u "$fixture/old.txt" "$fixture/reject.txt"
! cmp -s "$fixture/old.txt" "$fixture/new.txt"
grep -Fq 'quick red fox' "$fixture/accept.txt"
grep -Fq 'quick brown fox' "$fixture/reject.txt"
grep -Fq 'The revised footnote' "$fixture/accept.txt"
grep -Fq 'E=mc3' "$fixture/accept.txt"
grep -Fq 'E=mc2' "$fixture/reject.txt"
grep -Fq 'Bibliography Fixture' "$fixture/accept.txt"

# The changed figure is replaced; the unchanged plot appears once.
images() { grep -o '\[image [0-9a-f]*\]' "$1" | sort; }
(( $(images "$fixture/accept.txt" | wc -l) == 2 && $(images "$fixture/reject.txt" | wc -l) == 2 ))
(( $(comm -12 <(images "$fixture/accept.txt") <(images "$fixture/reject.txt") | wc -l) == 1 ))

# Revisions carry the tool's name and unique ids; the revision itself is Word's.
perl -MIO::Uncompress::Unzip=unzip -e '
    unzip($ARGV[0] => \my $xml, Name => "word/document.xml") or die;
    my %seen;
    my @ids = $xml =~ /<w:(?:ins|del) w:id="(\d+)" w:author="quartodiff"/g;
    die "too few revisions\n" if @ids < 10;
    $seen{$_}++ and die "duplicate revision id $_\n" for @ids;
    die "paragraph marks are untracked\n" unless $xml =~ /<w:pPr>.*?<w:rPr><w:del /s;
    die "table rows are untracked\n" unless $xml =~ /<w:trPr><w:ins /;
    die "a quartodiff bookmark remains\n" if $xml =~ /w:name="quartodiff-/;
' diff.docx
rm -rf -- diff.docx "$workspace"

# A revision compared with itself has no tracked changes.
"$script" --to docx "$document" HEAD HEAD > "$fixture/run.log" 2>&1 ||
    { cat "$fixture/run.log"; exit 1; }
perl -MIO::Uncompress::Unzip=unzip -e '
    unzip($ARGV[0] => \my $xml, Name => "word/document.xml") or die;
    die "unexpected tracked change\n" if $xml =~ /<w:(?:ins|del) /;
' diff.docx

rm diff.docx

# --author names the reviewer of every tracked change.
"$script" --to docx --author 'Ann & "Bo" <review>' "$document" HEAD~1 > "$fixture/run.log" 2>&1 ||
    { cat "$fixture/run.log"; exit 1; }
perl -MIO::Uncompress::Unzip=unzip -e '
    unzip($ARGV[0] => \my $xml, Name => "word/document.xml") or die;
    my @authors = $xml =~ /<w:(?:ins|del) w:id="\d+" w:author="([^"]*)"/g;
    die "no tracked changes\n" unless @authors;
    $_ eq "Ann &amp; &quot;Bo&quot; &lt;review&gt;" or die "unexpected author $_\n" for @authors;
' diff.docx
rm diff.docx

# The diff never overwrites an existing output.
printf 'existing\n' > diff.docx
if "$script" --to docx "$document" HEAD~1 > "$fixture/run.log" 2>&1; then
    echo 'Expected an existing diff.docx to stop the run.' >&2
    exit 1
fi
grep -Fq 'output already exists' "$fixture/run.log"
[[ $(cat diff.docx) == existing ]] || false
rm diff.docx

# A Word-only document needs --to to choose a Word diff.
perl -0pi -e 's/  html: default/  docx: default/' _quarto.yml
git commit -qam 'Word only'
if "$script" "$document" HEAD~1 > "$fixture/run.log" 2>&1; then
    echo 'Expected a Word-only document to need --to docx.' >&2
    exit 1
fi
grep -Fq 'pass --to docx for a Word diff' "$fixture/run.log" || { cat "$fixture/run.log"; exit 1; }
"$script" --to docx "$document" HEAD~1 > "$fixture/run.log" 2>&1 ||
    { cat "$fixture/run.log"; exit 1; }
[[ -s diff.docx ]] || false
# The caller's checkout is unchanged apart from the published diff.
[[ $(git status --porcelain) == '?? diff.docx' ]] || false

printf '%s\n' 'Word tests passed.'
