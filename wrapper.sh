#!/bin/bash
# Composite wrapper: creates the log file in RUNNER_TEMP on the host, runs the pinned
# container image with the workspace and RUNNER_TEMP mounted at their host paths, and
# reports the host path of the log file as the logfile output.
set -euo pipefail

if [[ -z ${RUNNER_TEMP:-} || ! -d ${RUNNER_TEMP:-} || ! -w ${RUNNER_TEMP:-} ]]; then
    echo "Error: RUNNER_TEMP is not set to a writable directory" >&2
    exit 1
fi

logfile=$(mktemp "${RUNNER_TEMP}/yamllint-XXXXXX")

# The container writes its own logfile output (a container path) to /dev/null,
# so only the host path below ends up in GITHUB_OUTPUT.
exitcode=0
docker run --rm \
    -v "${GITHUB_WORKSPACE}:${GITHUB_WORKSPACE}" \
    -v "${RUNNER_TEMP}:${RUNNER_TEMP}" \
    -w "${GITHUB_WORKSPACE}" \
    -e INPUT_FILE_OR_DIR \
    -e INPUT_CONFIG_FILE \
    -e INPUT_CONFIG_DATA \
    -e INPUT_FORMAT \
    -e INPUT_STRICT \
    -e INPUT_NO_WARNINGS \
    -e LOGFILE="$logfile" \
    -e RUNNER_TEMP \
    -e GITHUB_OUTPUT=/dev/null \
    "$YAMLLINT_IMAGE" || exitcode=$?

echo "logfile=${logfile}" >> "$GITHUB_OUTPUT"

exit "$exitcode"
