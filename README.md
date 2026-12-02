

# quartodiff

A simple wrapper around git and latexdiff for Quarto Latex documents.

## Installation

Download the `quartodiff` shell script
[here](https://raw.githubusercontent.com/MikeLydeamore/quartodiff/refs/heads/main/quartodiff)
and place it somewhere on your path.

You need Git, Quarto, `latexdiff`, `latexmk`, and a LaTeX distribution
with `pdflatex` on your path. Install any additional dependencies your
document needs to render, such as R and its packages.

## Usage

`quartodiff [--keep-workspace] filename.qmd commit_ref`

The script compares the document at `commit_ref` (for example, `HEAD~1`,
a branch name, or a commit hash) with the document at `HEAD`. The document
must exist at the same path in both commits. Quote paths containing spaces.
Each revision is rendered in a private checkout, leaving your working tree
and Git checkout intact. Uncommitted changes are excluded.

On success the script writes `diff.pdf` in the directory where you invoked
it. If `diff.pdf` already exists, move it somewhere else before running the
script. When two runs target the same directory, the first to publish wins
and the other exits with an error.

If a stage fails, the script reports which stage failed and exits nonzero.
Temporary files are removed on success, failure, or interruption. Pass
`--keep-workspace` to retain the rendered TeX, diff TeX, and logs in the
private directory printed by the script.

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

Run `bash tests/output-contract.sh` to check failure reporting, cleanup,
and concurrent publication. The test uses Git and substitutes for the
rendering tools.
