#!/usr/bin/env bash

# Synopsis:
# Run a student's program once.
# The caller sets INTEROP_CALLS and INTEROP_REPLIES to the paths of two named
# pipes, and the program's library uses them.

# Arguments:
# $1: path to the directory that holds main.pl

# Output:
# The program's own output, error output and exit code.

# Example:
# ./bin/run-program.sh path/to/program/directory/

set -euo pipefail

if [[ -z "${1:-}" ]]; then
  >&2 echo "usage: ./bin/run-program.sh path/to/program/directory/"
  exit 1
fi

# The program inherits this open end of the calls pipe, so a caller that reads
# the pipe until it closes also reads the program's calls.
if [ -n "${INTEROP_CALLS:-}" ]; then
    exec 9> "${INTEROP_CALLS}"
    printf '@launched\tprograms.stdout\tprograms.stdout_per_line\n' >&9
fi

# program/stdout_per_line.pl rewrites each goal of main.pl that prints, so that
# the text goes to the caller with the goal's line.
stdout_per_line="$(cd "$(dirname "$0")/../program" && pwd)/stdout_per_line.pl"

cd "${1}"
exec swipl -g main -t halt "${stdout_per_line}" main.pl
