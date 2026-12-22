#!/bin/bash
# Runs the entrypoint against tests/fixtures and verifies exit codes and the logfile output.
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

report() {
    local passed=$1 message=$2
    if [[ $passed == true ]]; then
        echo "ok   $message"
    else
        echo "FAIL $message"
        failures=$((failures + 1))
    fi
}

# Runs the entrypoint with the given log file (empty means the action creates its own)
# and checks that it exits with the expected code and reports an existing log file as logfile output.
check_logfile_output() {
    local expected=$1 file_or_dir=$2 strict=$3 logfile=$4 workdir=$5
    local output=$workdir/github_output actual reported passed=true
    local rundir=${fixtures_dir:-$repo_dir/tests/fixtures}
    [[ -n $logfile ]] || rundir=$workdir

    (cd "$rundir" && INPUT_FILE_OR_DIR="$file_or_dir" INPUT_FORMAT=parsable INPUT_STRICT="$strict" \
        LOGFILE="$logfile" GITHUB_OUTPUT="$output" "$entrypoint" > /dev/null 2>&1)
    actual=$?

    reported=$(sed -n 's/^logfile=//p' "$output")
    [[ $actual -eq $expected ]] || passed=false
    [[ $(grep -c '^logfile=' "$output") -eq 1 ]] || passed=false
    [[ -n $reported && -f $reported ]] || passed=false
    if [[ -n $logfile && $reported != "$(realpath "$logfile")" ]]; then
        passed=false
    fi

    local kind=given
    [[ -n $logfile ]] || kind=generated
    report "$passed" "logfile output ($kind log): file_or_dir='$file_or_dir' strict=$strict -> exit $actual (expected $expected), logfile='$reported'"
}

expect_logfile_output() {
    local workdir
    workdir=$(mktemp -d)
    check_logfile_output "$1" "$2" "$3" "$workdir/yamllint.log" "$workdir"
    rm -rf "$workdir"
}

expect_generated_logfile_output() {
    local workdir
    workdir=$(mktemp -d)
    cp -r "$fixtures_dir/." "$workdir/"
    check_logfile_output "$1" "$2" "$3" "" "$workdir"
    rm -rf "$workdir"
}

expect_log_contains_findings() {
    local workdir passed=true
    workdir=$(mktemp -d)
    INPUT_FILE_OR_DIR="$1" INPUT_FORMAT=parsable INPUT_STRICT=false \
        LOGFILE="$workdir/yamllint.log" GITHUB_OUTPUT="$workdir/github_output" "$entrypoint" > /dev/null 2>&1
    grep -q 'syntax error' "$workdir/yamllint.log" || passed=false
    report "$passed" "log file of failing run contains the findings: file_or_dir='$1'"
    rm -rf "$workdir"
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

# Verify filenames starting with '-' are treated as paths rather than yamllint flags.
dash_dir=$(mktemp -d)
cp -r "$repo_dir/tests/fixtures/." "$dash_dir/"
printf -- '---\nname: dash\n' > "$dash_dir/-leading-dash.yaml"
cd "$dash_dir" || exit 1
expect_exit $LINT_OK "*.yaml" true
expect_exit $LINT_OK "-leading-dash.yaml" true
expect_exit $YAMLLINT_FILE_NOT_FOUND "-" false
cd "$repo_dir/tests/fixtures" || exit 1
rm -rf "$dash_dir"

# Copy the fixtures and add a file with a syntax error, so failing runs can be tested
# without affecting the checks above.
fixtures_dir=$(mktemp -d)
cp -r "$repo_dir/tests/fixtures/." "$fixtures_dir/"
printf -- '---\nbad: [\n' > "$fixtures_dir/syntax-error.yaml"
trap 'rm -rf "$fixtures_dir"' EXIT
cd "$fixtures_dir" || exit 1

expect_logfile_output $LINT_OK                  "valid.yaml"        false
expect_logfile_output $LINT_ERROR               "syntax-error.yaml" false
expect_logfile_output $LINT_WARNING             "nested/**/*.yml"   true
expect_logfile_output $LINT_OK                  "nested/**/*.yml"   false
expect_logfile_output $YAMLLINT_FILE_NOT_FOUND  "missing.yaml"      false
expect_generated_logfile_output $LINT_OK        "valid.yaml"        false
expect_generated_logfile_output $LINT_ERROR     "syntax-error.yaml" false
expect_generated_logfile_output $LINT_WARNING   "nested/**/*.yml"   true
expect_log_contains_findings "syntax-error.yaml"

if [[ $failures -gt 0 ]]; then
    echo "$failures test(s) failed"
    exit 1
fi
echo "All tests passed"
