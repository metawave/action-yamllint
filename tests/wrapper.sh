#!/bin/bash
# Runs wrapper.sh with a mock docker and verifies the host logfile output, mounts, env and exit code.
set -u

repo_dir=$(cd "$(dirname "$0")/.." && pwd)
failures=0

report() {
    local passed=$1 message=$2
    if [[ $passed == true ]]; then
        echo "ok   $message"
    else
        echo "FAIL $message"
        failures=$((failures + 1))
    fi
}

mock_bin=$(mktemp -d)
cat > "$mock_bin/docker" << 'EOF'
#!/bin/bash
# Records the docker invocation and mimics the container appending to the log file.
printf '%s\n' "$@" > "$MOCK_DOCKER_ARGS"
logfile=""
prev=""
for arg in "$@"; do
    if [[ $prev == -e && $arg == LOGFILE=* ]]; then
        logfile=${arg#LOGFILE=}
    fi
    prev=$arg
done
if [[ -n $logfile ]]; then
    printf 'mock yamllint output\n' >> "$logfile"
fi
exit "${MOCK_DOCKER_EXIT:-0}"
EOF
chmod +x "$mock_bin/docker"

run_wrapper() {
    local docker_exit=$1
    workspace=$(mktemp -d)
    runner_temp=$(mktemp -d)
    output=$(mktemp)
    args_file=$(mktemp)
    cp -r "$repo_dir/tests/fixtures/." "$workspace/"
    PATH="$mock_bin:$PATH" \
        MOCK_DOCKER_ARGS="$args_file" MOCK_DOCKER_EXIT="$docker_exit" \
        GITHUB_WORKSPACE="$workspace" RUNNER_TEMP="$runner_temp" GITHUB_OUTPUT="$output" \
        YAMLLINT_IMAGE="ghcr.io/metawave/action-yamllint:v1.0.1" \
        INPUT_FILE_OR_DIR='valid.yaml' INPUT_CONFIG_FILE='' INPUT_CONFIG_DATA=$'extends: default\nrules: {}' \
        INPUT_FORMAT=parsable INPUT_STRICT=false INPUT_NO_WARNINGS=false \
        bash "$repo_dir/wrapper.sh" > /dev/null 2>&1
    wrapper_exit=$?
}

check_run() {
    local docker_exit=$1 passed=true reported count
    run_wrapper "$docker_exit"
    reported=$(sed -n 's/^logfile=//p' "$output")
    count=$(grep -c '^logfile=' "$output" || true)

    [[ $wrapper_exit -eq $docker_exit ]] || passed=false
    [[ $count -eq 1 ]] || passed=false
    [[ $reported == "$runner_temp"/yamllint-?????? && -f $reported ]] || passed=false
    grep -qx 'mock yamllint output' "$reported" || passed=false
    grep -qxF "${workspace}:${workspace}" "$args_file" || passed=false
    grep -qxF "${runner_temp}:${runner_temp}" "$args_file" || passed=false
    grep -qxF "LOGFILE=${reported}" "$args_file" || passed=false
    grep -qxF "GITHUB_OUTPUT=/dev/null" "$args_file" || passed=false
    grep -qxF "INPUT_FILE_OR_DIR" "$args_file" || passed=false
    grep -qxF "INPUT_CONFIG_DATA" "$args_file" || passed=false
    grep -qxF "ghcr.io/metawave/action-yamllint:v1.0.1" "$args_file" || passed=false
    grep -qxF "${workspace}" "$args_file" || passed=false
    [[ -z $(find "$workspace" -maxdepth 1 -name 'yamllint-??????') ]] || passed=false

    report "$passed" "wrapper: docker exit $docker_exit -> exit $wrapper_exit, logfile='$reported', output lines=$count"
    rm -rf "$workspace" "$runner_temp" "$output" "$args_file"
}

check_run 0
check_run 1
check_run 2

# RUNNER_TEMP missing: fail loudly and do not write a logfile output.
output=$(mktemp)
workspace=$(mktemp -d)
args_file=$(mktemp)
PATH="$mock_bin:$PATH" MOCK_DOCKER_ARGS="$args_file" \
    GITHUB_WORKSPACE="$workspace" RUNNER_TEMP='' GITHUB_OUTPUT="$output" \
    YAMLLINT_IMAGE="ghcr.io/metawave/action-yamllint:v1.0.1" \
    bash "$repo_dir/wrapper.sh" > /dev/null 2>&1
actual=$?
passed=true
[[ $actual -ne 0 ]] || passed=false
[[ ! -s $output ]] || passed=false
report "$passed" "wrapper fails when RUNNER_TEMP is unset -> exit $actual"
rm -rf "$workspace" "$output" "$args_file" "$mock_bin"

if [[ $failures -gt 0 ]]; then
    echo "$failures test(s) failed"
    exit 1
fi
echo "All wrapper tests passed"
