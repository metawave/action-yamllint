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

# Copies the fixtures into a fresh workspace and returns its path.
new_workspace() {
    local workspace
    workspace=$(mktemp -d)
    cp -r "$repo_dir/tests/fixtures/." "$workspace/"
    echo "$workspace"
}

# Leaves a log file with findings behind, as an earlier run of the action would.
leave_log_with_findings() {
    printf 'valid.yaml:1:1: [error] syntax error: expected <block end>, but found <scalar>\n' > "$1/yamllint-75jzS4"
}

# Runs the entrypoint without LOGFILE in the given workspace and checks the exit code.
expect_workspace_exit() {
    local expected=$1 workspace=$2 file_or_dir=$3 runner_temp=$4 actual
    (cd "$workspace" && INPUT_FILE_OR_DIR="$file_or_dir" INPUT_FORMAT=parsable INPUT_STRICT=false \
        LOGFILE='' RUNNER_TEMP="$runner_temp" GITHUB_OUTPUT=/dev/null "$entrypoint" > /dev/null 2>&1)
    actual=$?
    report "$([[ $actual -eq $expected ]] && echo true || echo false)" \
        "workspace glob: file_or_dir='$file_or_dir' RUNNER_TEMP='$runner_temp' -> $actual, expected $expected"
}

expect_log_outside_workspace() {
    local workspace=$1 runner_temp=$2 output reported passed=true
    output=$(mktemp)
    (cd "$workspace" && INPUT_FILE_OR_DIR='*' INPUT_FORMAT=parsable INPUT_STRICT=false \
        LOGFILE='' RUNNER_TEMP="$runner_temp" GITHUB_OUTPUT="$output" "$entrypoint" > /dev/null 2>&1)
    reported=$(sed -n 's/^logfile=//p' "$output")
    [[ $reported == "$(realpath "$runner_temp")"/* && -f $reported ]] || passed=false
    [[ -z $(find "$workspace" -maxdepth 1 -newer "$output" -name 'yamllint-??????') ]] || passed=false
    report "$passed" "generated log file is created in RUNNER_TEMP: logfile='$reported'"
    rm -f "$output"
}

expect_log_in_workspace_without_runner_temp() {
    local workspace=$1 passed=true
    (cd "$workspace" && INPUT_FILE_OR_DIR='valid.yaml' INPUT_FORMAT=parsable INPUT_STRICT=false \
        LOGFILE='' RUNNER_TEMP=/nonexistent/runner-temp GITHUB_OUTPUT=/dev/null "$entrypoint" > /dev/null 2>&1)
    compgen -G "$workspace/yamllint-??????" > /dev/null || passed=false
    report "$passed" "generated log file falls back to the workspace when RUNNER_TEMP is unavailable"
}

workspace=$(new_workspace)
expect_workspace_exit $LINT_OK "$workspace" '*'      ""
expect_workspace_exit $LINT_OK "$workspace" '**/*'   ""
leave_log_with_findings "$workspace"
expect_workspace_exit $LINT_OK "$workspace" '*'      ""
expect_workspace_exit $LINT_OK "$workspace" '**/*'   ""
expect_workspace_exit $LINT_OK "$workspace" '. *'    ""
expect_workspace_exit $LINT_OK "$workspace" '.'      ""
expect_workspace_exit $LINT_ERROR "$workspace" 'yamllint-75jzS4' ""
expect_log_in_workspace_without_runner_temp "$workspace"
rm -rf "$workspace"

runner_temp=$(mktemp -d)
workspace=$(new_workspace)
leave_log_with_findings "$workspace"
expect_workspace_exit $LINT_OK "$workspace" '*'      "$runner_temp"
expect_workspace_exit $LINT_OK "$workspace" '**/*'   "$runner_temp"
expect_log_outside_workspace "$workspace" "$runner_temp"
rm -rf "$workspace" "$runner_temp"

workspace=$(new_workspace)
rm "$workspace"/*.yaml "$workspace/nested" -rf
leave_log_with_findings "$workspace"
expect_workspace_exit $LINT_OK "$workspace" '*' ""
rm -rf "$workspace"

workspace=$(new_workspace)
printf -- '---\nbad: [\n' > "$workspace/yamllint-abc123"
expect_workspace_exit $LINT_OK "$workspace" '*' ""
printf -- '---\nbad: [\n' > "$workspace/broken.yaml"
expect_workspace_exit $LINT_ERROR "$workspace" '*' ""
rm -rf "$workspace"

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

# Check remaining inputs: config_file, config_data, no_warnings, and format=github.
check_input_case() {
    local description=$1 expected=$2 must_contain=$3 must_not_contain=$4
    shift 4
    local output logfile actual passed=true
    output=$(mktemp)
    logfile=$(mktemp)
    env LOGFILE="$logfile" GITHUB_OUTPUT="$output" "$@" "$entrypoint" > /dev/null 2>&1
    actual=$?
    [[ $actual -eq $expected ]] || passed=false
    if [[ -n $must_contain ]] && ! grep -qF -- "$must_contain" "$logfile"; then
        passed=false
    fi
    if [[ -n $must_not_contain ]] && grep -qF -- "$must_not_contain" "$logfile"; then
        passed=false
    fi
    report "$passed" "$description -> exit $actual (expected $expected)"
    rm -f "$output" "$logfile"
}

config_dir=$(mktemp -d)
printf -- 'extends: default\nrules:\n  document-start: disable\n' > "$config_dir/custom.yml"

check_input_case "config_file disables document-start" $LINT_OK "" "" \
    INPUT_FILE_OR_DIR="nested/deep/warning.yml" INPUT_FORMAT=parsable INPUT_STRICT=true \
    INPUT_CONFIG_FILE="$config_dir/custom.yml"

check_input_case "config_data (single-line) disables document-start" $LINT_OK "" "" \
    INPUT_FILE_OR_DIR="nested/deep/warning.yml" INPUT_FORMAT=parsable INPUT_STRICT=true \
    INPUT_CONFIG_DATA="{extends: default, rules: {document-start: disable}}"

check_input_case "config_data (multi-line) disables document-start" $LINT_OK "" "" \
    INPUT_FILE_OR_DIR="nested/deep/warning.yml" INPUT_FORMAT=parsable INPUT_STRICT=true \
    INPUT_CONFIG_DATA=$'extends: default\nrules:\n  document-start: disable'

# In yamllint, --no-warnings suppresses warning output while --strict still exits with 2.
check_input_case "no_warnings suppresses warnings (strict=false)" $LINT_OK "" "[warning]" \
    INPUT_FILE_OR_DIR="nested/deep/warning.yml" INPUT_FORMAT=parsable INPUT_STRICT=false \
    INPUT_NO_WARNINGS=true

check_input_case "no_warnings suppresses warnings (strict=true still exits 2)" $LINT_WARNING "" "[warning]" \
    INPUT_FILE_OR_DIR="nested/deep/warning.yml" INPUT_FORMAT=parsable INPUT_STRICT=true \
    INPUT_NO_WARNINGS=true

check_input_case "format=github emits workflow warning annotation" $LINT_OK "::warning " "" \
    INPUT_FILE_OR_DIR="nested/deep/warning.yml" INPUT_FORMAT=github INPUT_STRICT=false

rm -rf "$config_dir"

if [[ $failures -gt 0 ]]; then
    echo "$failures test(s) failed"
    exit 1
fi
echo "All tests passed"
