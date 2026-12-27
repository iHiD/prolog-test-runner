#!/usr/bin/env bash

# Synopsis:
# Test bin/run-program.sh by running the program in program-tests/maze with a
# stand-in for the caller on the other end of the two named pipes.

# Output:
# One line per test, and the differences for each test that fails.

# Example:
# ./bin/run-program-tests.sh

set -uo pipefail

program_dir="$(realpath program-tests/maze)"
# bin/run-program.sh sends this line before the program starts.
launched=$'@launched\tprograms.stdout\tprograms.structured_errors\n'
exit_code=0

# Runs the program in program_dir, answers each call with the next argument
# (or "ok" once they run out), and compares the calls, the output and the exit
# code. The expected output is a pattern, so "*" stands for any text.
function check {
  local name="${1}" expected_calls="${2}" expected_output="${3}" expected_exit_code="${4}"
  shift 4
  local work_dir line calls="" output actual_exit_code
  work_dir="$(mktemp -d)"
  mkfifo "${work_dir}/calls" "${work_dir}/replies"

  INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies" \
    bin/run-program.sh "${program_dir}" > "${work_dir}/output" 2>&1 &
  local pid=$!

  exec 3< "${work_dir}/calls" 4> "${work_dir}/replies"
  while IFS= read -r line <&3; do
    calls+="${line}"$'\n'
    [[ "${line}" == @* ]] && continue
    printf '%b\n' "${1:-ok}" >&4
    shift || true
  done
  exec 3<&- 4>&-

  wait "${pid}"
  actual_exit_code=$?
  output="$(cat "${work_dir}/output")"

  if [[ "${calls}" == "${expected_calls}" && "${output}" == ${expected_output} && "${actual_exit_code}" == "${expected_exit_code}" ]]; then
    echo "${name}: passed"
  else
    echo "${name}: failed"
    echo "calls: expected $(printf '%q' "${expected_calls}"), got $(printf '%q' "${calls}")"
    echo "output: expected $(printf '%q' "${expected_output}"), got $(printf '%q' "${output}")"
    echo "exit code: expected ${expected_exit_code}, got ${actual_exit_code}"
    exit_code=1
  fi
}

check "calls carry their lines and replies reach the program" \
  "${launched}"$'program_started\t0\nmove\t4\ncan_move\t5\nturn_left\t6\n' "finished" 0 \
  'ok' 'ok' 'ok\ttrue' 'ok'

check "a false reply takes the other branch" \
  "${launched}"$'program_started\t0\nmove\t4\ncan_move\t5\nturn_right\t7\n' "finished" 0 \
  'ok' 'ok' 'ok\tfalse' 'ok'

check "an error reply stops the program with exit code 1" \
  "${launched}"$'program_started\t0\nmove\t4\n' "" 1 \
  'ok' 'error\tYou walked into a wall'

check "a done reply stops the program with exit code 0" \
  "${launched}"$'program_started\t0\nmove\t4\n' "" 0 \
  'ok' 'done'

program_dir="$(realpath program-tests/runtime-error)" check "an error that nothing catches is sent with its place and its stack" \
  "${launched}"$'program_started\t0\nmove\t4\n@error_raised\truntime\t5\tevaluation_error\tArithmetic: evaluation error: `zero_divisor\'\tfile\tmain.pl\tstart_column\t5\traw\tERROR: [Thread main] -g main: Arithmetic: evaluation error: `zero_divisor\'\\nERROR: [Thread main] In:\\nERROR: [Thread main]   [13] _ is 3/0\\nERROR: [Thread main]   [12] boom(3) at main.pl:3\\nERROR: [Thread main] \\nERROR: [Thread main] Note: some frames are missing due to last-call optimization.\\nERROR: [Thread main] Re-run your program in debug mode (:- debug.) to get more detail.\n@error_frame_added\t5\tmain.pl\tboom/1\n' \
  "*Arithmetic: evaluation error*" 2

program_dir="$(realpath program-tests/syntax-error)" check "a syntax error is sent with its place" \
  "${launched}"$'program_started\t0\n@error_raised\tsyntax\t5\tsyntax_error\tSyntax error: Operator expected\tfile\tmain.pl\tstart_column\t4\traw\tERROR: [Thread main] main.pl:5:4: Syntax error: Operator expected\n@error_raised\truntime\t\texistence_error\tUnknown procedure: main/1\\n  However, there are definitions for:\\n        main/0 [library(main)]\tfile\tmain.pl\traw\tERROR: [Thread main] -g main: Unknown procedure: main/1\\nERROR: [Thread main]   However, there are definitions for:\\nERROR: [Thread main]         main/0 [library(main)]\\nERROR: [Thread main] \\nERROR: [Thread main] In:\\nERROR: [Thread main]   [14] main([])\n' \
  "*main.pl:5:4: Syntax error: Operator expected*" 2

exit ${exit_code}
