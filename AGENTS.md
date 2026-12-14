# Working on quartodiff

## Product direction

Make quartodiff feel like latexdiff for Quarto: give authors a readable,
trustworthy review document showing changes in the rendered document, not
just in its source. quartodiff's job is to render the right revisions,
account for the files each render depends on, and build the review document.

- PDF diffs keep `latexdiff` as the markup engine.
- Word diffs (`--to docx`) mark changes as Word tracked changes, using the
  Pandoc Lua diff embedded in the CLI. Accepting every change must give the
  new render, and rejecting every change the old one. Changes are attributed
  to `quartodiff` unless `--author` names someone else.
- Keep the CLI a single file: embed helper scripts, as the Perl and Lua
  passes are, instead of shipping them separately.

## Non-negotiables

- Resolve the requested Git revisions before rendering. Render each in an
  isolated checkout without changing the caller's HEAD, index, or files.
- Publish a diff only after a successful build. Never overwrite an existing
  output. Report failures by stage and return a nonzero exit status.
- Prefer an explicit error or limitation to a plausible but misleading diff.
  Isolated checkouts are not a sandbox: Quarto can execute code from either
  revision with the user's permissions.

## Scope

The current CLI compares one `.qmd` in two commits, at the same path or at an
explicit `--old-path` in the old commit, including a document inside a
project, as a PDF or a Word document. That does not imply support for
whole-project output, every PDF or Word format, or every execution mode.
Word diffs compare what Pandoc can read back from the rendered `.docx`;
formatting-only changes and content it cannot read are documented
limitations. Define the expected behaviour before expanding scope, and keep
open design questions and priorities in GitHub issues.

## Pull requests and validation

- Opening pull requests is fine. Do not merge them; leave that to the
  maintainer.
- Match validation to the change. Documentation-only edits do not need the
  render suites. For changes to revision selection, rendering, or publishing,
  use the relevant existing checks and add a regression test when it would
  catch a meaningful failure. Word diff changes need `tests/docx.sh`, which
  checks the accept/reject round trip with `tests/docx-text.pl`.
