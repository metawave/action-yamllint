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

report() {
    local passed=$1 message=$2
    if [[ $passed == true ]]; then
        echo "ok   $message"
    else
        echo "FAIL $message"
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
        LOGFILE= RUNNER_TEMP="$runner_temp" GITHUB_OUTPUT=/dev/null "$entrypoint" > /dev/null 2>&1)
    actual=$?
    report "$([[ $actual -eq $expected ]] && echo true || echo false)" \
        "workspace glob: file_or_dir='$file_or_dir' RUNNER_TEMP='$runner_temp' -> $actual, expected $expected"
}

expect_log_outside_workspace() {
    local workspace=$1 runner_temp=$2 output reported passed=true
    output=$(mktemp)
    (cd "$workspace" && INPUT_FILE_OR_DIR='*' INPUT_FORMAT=parsable INPUT_STRICT=false \
        LOGFILE= RUNNER_TEMP="$runner_temp" GITHUB_OUTPUT="$output" "$entrypoint" > /dev/null 2>&1)
    reported=$(sed -n 's/^logfile=//p' "$output")
    [[ $reported == "$(realpath "$runner_temp")"/* && -f $reported ]] || passed=false
    [[ -z $(find "$workspace" -maxdepth 1 -newer "$output" -name 'yamllint-??????') ]] || passed=false
    report "$passed" "generated log file is created in RUNNER_TEMP: logfile='$reported'"
    rm -f "$output"
}

expect_log_in_workspace_without_runner_temp() {
    local workspace=$1 passed=true
    (cd "$workspace" && INPUT_FILE_OR_DIR='valid.yaml' INPUT_FORMAT=parsable INPUT_STRICT=false \
        LOGFILE= RUNNER_TEMP=/nonexistent/runner-temp GITHUB_OUTPUT=/dev/null "$entrypoint" > /dev/null 2>&1)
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

if [[ $failures -gt 0 ]]; then
    echo "$failures test(s) failed"
    exit 1
fi
echo "All tests passed"
