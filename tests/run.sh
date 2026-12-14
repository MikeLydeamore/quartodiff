#!/bin/bash

# Run the regression suites. With --contract-only, run just the fast
# shell-level contract test, which needs only Bash, Git, and Perl.
set -euo pipefail

tests=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
suites=(output-contract)
case ${1-} in
    --contract-only) ;;
    '') suites+=(snapshots resources formats docx) ;;
    *) echo "Usage: tests/run.sh [--contract-only]" >&2; exit 2 ;;
esac

for suite in "${suites[@]}"; do
    printf '== %s\n' "$suite"
    bash "$tests/$suite.sh"
done
