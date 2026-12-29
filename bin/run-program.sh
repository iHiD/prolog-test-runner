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
    printf '@launched\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\n' >&9
fi

# program/trace_lines.pl rewrites each goal of main.pl as it loads, so that
# the goal sends its line and the variables it binds to the caller.
# program/report_errors.pl sends main.pl's errors to the caller as data.
# program/stdout_per_line.pl rewrites each goal of main.pl that prints, so that
# the text goes to the caller with the goal's line.
# The trace is loaded first, so that its rewrite holds the others.
program_dir="$(cd "$(dirname "$0")/../program" && pwd)"

cd "${1}"
exec swipl -g main -t halt "${program_dir}/trace_lines.pl" "${program_dir}/report_errors.pl" \
    "${program_dir}/stdout_per_line.pl" main.pl
