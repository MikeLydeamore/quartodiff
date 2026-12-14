

# quartodiff

A simple wrapper around git and latexdiff for Quarto Latex documents. It
can also compare Quarto Word documents and write the changes as Word
tracked changes.

## Installation

Download the `quartodiff` shell script
[here](https://raw.githubusercontent.com/MikeLydeamore/quartodiff/refs/heads/main/quartodiff)
and place it somewhere on your path.

You need Git, Quarto, Perl, `latexdiff`, `latexmk`, and a LaTeX distribution
with the engine your document uses (`pdflatex`, `lualatex`, or `xelatex`).
Install any additional dependencies your document needs, such as R and
its packages, BibTeX for natbib, or Biber for biblatex.

A Word diff needs only Git, Quarto, Perl, and your document's own
dependencies: Quarto's bundled Pandoc does the comparison.

## Usage

`quartodiff [--keep-workspace] [--to FORMAT] [--old-path PATH] [--author NAME] filename.qmd OLD [NEW]`

Use Git revisions such as `HEAD~1`, branch names, tags, or commit hashes.
`NEW` defaults to the commit checked out when you start the command, even
with detached HEAD. The document must exist at the given path in `NEW`. If it had a
different name or folder in `OLD`, pass that path with `--old-path`;
like `filename.qmd`, it is read relative to your current directory. When
the document is missing from `OLD`, quartodiff asks Git whether it was
renamed and suggests the `--old-path` to use; it does not follow renames
by itself. Quote paths containing spaces. Each revision is rendered in a
private checkout; your working tree and index stay intact, and
uncommitted changes are excluded. Only compare revisions you trust:
Quarto can execute their code with your usual permissions.

On success the script writes `diff.pdf`, or `diff.docx` for a
[Word diff](#word-output-with-tracked-changes), in the directory where you
invoked it. If that file already exists, move it somewhere else before
running the script. When two runs target the same directory, the first to publish wins
and the other exits with an error.

If a stage fails, the script reports which stage failed and exits nonzero.
Temporary files are removed on success, failure, or interruption. Pass
`--keep-workspace` to retain the prepared TeX, staged figures, and logs in the
private directory printed by the script.

### PDF format and engine

quartodiff uses the PDF format configured for the document in both
revisions, including settings inherited from a Quarto project. If either
revision lists multiple PDF formats, pass `--to FORMAT` with the exact
format name, such as `--to elsevier-pdf`. Both revisions must support the
selection. If the document provides HTML and has no configured PDF
format, quartodiff uses Quarto's built-in `pdf` format.

Each snapshot is rendered using the selected format and its configured
engine. The final build uses the new revision's engine, template and
bibliography settings. `latexmk` runs bibliography tools as needed and
repeats LaTeX passes to resolve citations and cross-references. The build
fails if citations or cross-references remain unresolved.

Supported formats use Quarto's LaTeX-based `pdf` format, including journal
extensions such as `elsevier-pdf`. Unsupported PDF types such as Typst and
Beamer, and custom build settings such as `pdf-engine-opts` or
`latex-input-paths`, produce a format error. Both snapshots must render
successfully before the diff is built.

### Figures and build resources

Figures referenced by literal `\includegraphics` commands in the
document body are resolved in their own revision. An unchanged figure at
the same path appears once. Replacements and moves appear as a red
crossed-out old figure and a blue-framed new figure. A deletion shows
only the crossed-out figure. Figure identity uses file contents and the
snapshot-relative path, ignoring the creation and modification timestamps
written by base R's PDF device.

Relative, braced `\input` and `\include` files in the document body
are resolved in each snapshot before `latexdiff` expands them. The final
PDF uses the new revision's preamble, bibliography, classes, and styles.
Macro-generated paths, TeX imports, and custom graphics search paths are
outside the figure comparison.

### Word output with tracked changes

Pass `--to docx`, or the name of another Word format your document
configures, to write `diff.docx` instead of a PDF:

`quartodiff --to docx paper.qmd HEAD~1`

Without `--to`, quartodiff always builds a PDF, so a document that only
configures Word formats needs `--to`. Both revisions are rendered with the
selected format and read back with Pandoc's Word reader. The rendered
documents are compared block by block and word by word, and each
difference becomes a Word tracked change attributed to `quartodiff` and
dated with the new commit. Pass `--author NAME` to attribute the changes
to another name, such as `--author "Revision 2"`; Word shows it in the
Review pane and colours changes by author. Every change in one diff has
the same author. Review them in Word's Review pane: accepting
every change gives the text of the new render, and rejecting every change
gives the text of the old one.

- Text is compared as rendered, including the title, subtitle, author,
  footnotes, citations, the bibliography, and cross-reference labels.
- Lists are compared item by item and tables row by row and cell by cell.
  Whole rows that were added or removed are tracked as rows.
- Code and its output are compared line by line.
- A changed equation appears as the old equation deleted and the new one
  inserted.
- Figures are compared by image content. An unchanged figure appears once;
  a changed figure appears as the old image deleted and the new one
  inserted.

The diff takes its styles, page setup, headers, and footers from the new
render. Formatting changes alone, such as a new style, font, column width,
or page layout, are not tracked. Content that Pandoc cannot read back from
a Word file, such as fields like a table of contents, text boxes, and
comments, is not compared and may be missing from `diff.docx`. Code loses
its syntax highlighting.

## Example

`quartodiff quartodiff-demo.qmd 17783d08c1a1aa39daa3dcacfb21de822cf25960`

Here is the git diff for the two commits used to generate the `diff.pdf`
file:

    diff --git a/demo_function.R b/demo_function.R
    index 2cfa7c5..d5095de 100644
    --- a/demo_function.R
    +++ b/demo_function.R
    @@ -1,3 +1,3 @@
     calculate_average <- function(a,b) {
    -  (a+b)/2
    +  (a+b)/2 * 100
     }
    \ No newline at end of file
    diff --git a/quartodiff-demo.qmd b/quartodiff-demo.qmd
    index 8ff23cf..ccb0996 100644
    --- a/quartodiff-demo.qmd
    +++ b/quartodiff-demo.qmd
    @@ -37,7 +37,7 @@ author:
         affilations:
             - ref: some-tech
     abstract: |
    -  This is the abstract. Lorem ipsum dolor sit amet, consectetur adipiscing elit. Vestibulum augue turpis, dictum non malesuada a, volutpat eget velit. Nam placerat turpis purus, eu tristique ex tincidunt et. Mauris sed augue eget turpis ultrices tincidunt. Sed et mo in in the middle leo porta egestas. Aliquam non laoreet velit. Nunc quis ex vitae eros aliquet auctor nec ac libero. Duis laoreet sapien eu mi luctus, in bibendum leo molestie. Sed hendrerit diam diam, ac dapibus nisl volutpat vitae. Aliquam bibendum varius libero, eu efficitur justo rutrum at. Sed at tempus elit. I have added some text.
    +  This is the abstract. Lorem ipsum dolor sit amet, consectetur adipiscing elit. Vestibulum augue turpis, dictum non malesuada a, volutpat eget velit. Nam placerat turpis purus, eu tristique ex tincidunt et. Mauris sed augue eget turpis ultrices tincidunt. Sed et mo in leo porta egestas. Aliquam non laoreet velit. Nunc quis ex vitae eros aliquet auctor nec ac libero. Duis laoreet sapien eu mi luctus, in bibendum leo molestie. Sed hendrerit diam diam, ac dapibus nisl volutpat vitae. Aliquam bibendum varius libero, eu efficitur justo rutrum at. Sed at tempus elit. I have added some text.

The example includes a change in an external R file. Each render uses
the version of that file from its corresponding commit.

## Example output

![](diff.png)

## Tests

Run every suite with `bash tests/run.sh`, or only the fast contract test
with `bash tests/run.sh --contract-only`. GitHub Actions runs the contract
test on Linux and macOS and the full suite on Linux for each pull request.
Each suite builds disposable two-revision Git fixtures in a temporary
directory and leaves your checkout untouched.

- `tests/output-contract.sh` checks argument and revision errors, failure
  reporting by stage, cleanup, interruption, and concurrent publication.
  It substitutes stubs for the rendering tools, so it needs only Bash, Git,
  and Perl.
- `tests/snapshots.sh` checks revision selection, that the caller's HEAD,
  index, and files are unchanged, and that `diff.tex` marks the old text as
  a deletion and the new text as an addition. It needs Quarto, `latexdiff`,
  `latexmk` with pdfLaTeX, and `pdftotext` (Poppler).
- `tests/resources.sh` checks generated and tracked figures, relative TeX
  includes, and that the class, style, and bibliography come from the new
  revision. It also needs R with `knitr` and `rmarkdown`.
- `tests/formats.sh` checks explicit PDF format selection, LuaLaTeX and
  XeLaTeX, citations and cross-references, and the Elsevier example. It also
  needs BibTeX, Biber, TeX Gyre Termes, and R with `knitr` and `rmarkdown`.
- `tests/docx.sh` checks Word diffs: that accepting every tracked change
  gives the new render and rejecting every change gives the old one, and
  that paragraphs, table rows, equations, footnotes, and figures are
  tracked. It reads the Word files with `tests/docx-text.pl` and needs
  Quarto, Perl, and R with `knitr` and `rmarkdown`, but no TeX.
