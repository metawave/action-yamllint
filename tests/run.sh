#!/bin/bash
# Runs the entrypoint against tests/fixtures and verifies the exit codes.
# Usage: tests/run.sh [path/to/entrypoint.sh]
set -u

repo_dir=$(cd "$(dirname "$0")/.." && pwd)
entrypoint=${1:-$repo_dir/entrypoint.sh}
failures=0

expect_exit() {
    local expected=$1 file_or_dir=$2 strict=$3 actual
    INPUT_FILE_OR_DIR="$file_or_dir" INPUT_FORMAT=parsable INPUT_STRICT="$strict" \
        LOGFILE=$(mktemp) GITHUB_OUTPUT=/dev/null "$entrypoint" > /dev/null 2>&1
    actual=$?
    if [[ $actual -eq $expected ]]; then
        echo "ok   file_or_dir='$file_or_dir' strict=$strict -> $actual"
    else
        echo "FAIL file_or_dir='$file_or_dir' strict=$strict -> $actual, expected $expected"
        failures=$((failures + 1))
    fi
}

readonly LINT_OK=0 LINT_ERROR=1 LINT_WARNING=2 YAMLLINT_FILE_NOT_FOUND=255

cd "$repo_dir/tests/fixtures" || exit 1

expect_exit $LINT_OK      ""                          false
expect_exit $LINT_WARNING ""                          true
expect_exit $LINT_OK      "valid.yaml second.yaml"    true
expect_exit $LINT_OK      $'valid.yaml\nsecond.yaml'  true
expect_exit $LINT_OK      "*.yaml"                    true
expect_exit $LINT_WARNING "nested/**/*.yml"           true
expect_exit $LINT_OK      "with?space.yaml"           true
expect_exit $LINT_ERROR   "missing/**/*.yaml"         false
expect_exit $YAMLLINT_FILE_NOT_FOUND "missing.yaml"  false

if [[ $failures -gt 0 ]]; then
    echo "$failures test(s) failed"
    exit 1
fi
echo "All tests passed"
