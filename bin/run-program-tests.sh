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
launched=$'@launched\tprograms.stdout\tprograms.executed_lines\tprograms.structured_errors\tprograms.stdout_per_line\n'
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
  "${launched}"$'@line_started\t1\nprogram_started\t0\n@line_started\t4\nmove\t4\n@line_started\t5\ncan_move\t5\n@line_started\t6\nturn_left\t6\n@line_started\t9\n@stdout_written\t9\tfinished\\n\n' "" 0 \
  'ok' 'ok' 'ok\ttrue' 'ok'

check "a false reply takes the other branch" \
  "${launched}"$'@line_started\t1\nprogram_started\t0\n@line_started\t4\nmove\t4\n@line_started\t5\ncan_move\t5\n@line_started\t7\nturn_right\t7\n@line_started\t9\n@stdout_written\t9\tfinished\\n\n' "" 0 \
  'ok' 'ok' 'ok\tfalse' 'ok'

check "an error reply stops the program with exit code 1" \
  "${launched}"$'@line_started\t1\nprogram_started\t0\n@line_started\t4\nmove\t4\n' "" 1 \
  'ok' 'error\tYou walked into a wall'

check "a done reply stops the program with exit code 0" \
  "${launched}"$'@line_started\t1\nprogram_started\t0\n@line_started\t4\nmove\t4\n' "" 0 \
  'ok' 'done'

program_dir="$(realpath program-tests/lines)" check "each goal's line and the variables it binds are sent" \
  "${launched}"$'@line_started\t1\nprogram_started\t0\n@line_started\t11\n@variable_changed\t4\tN\t2\n@line_started\t5\nmove\t5\n@line_started\t6\n@variable_changed\t6\tN1\t1\n@line_started\t7\n@variable_changed\t4\tN\t1\n@line_started\t5\nmove\t5\n@line_started\t6\n@variable_changed\t6\tN1\t0\n@line_started\t7\n@variable_changed\t7\tRest\t0\n@line_started\t8\n@variable_changed\t8\tTaken\t1\n@variable_changed\t7\tRest\t1\n@line_started\t8\n@variable_changed\t8\tTaken\t2\n@variable_changed\t11\tSteps\t2\n@line_started\t12\ncan_move\t12\n@line_started\t14\nturn_right\t14\n@line_started\t16\n@stdout_written\t16\twalked 2\\n\n' "" 0 \
  'ok' 'ok' 'ok' 'ok\tfalse' 'ok'

# The trace stops after 10,000 lines, and the program carries on.
name="the lines stop being sent after 10,000"
work_dir="$(mktemp -d)"
mkfifo "${work_dir}/calls" "${work_dir}/replies"
INTEROP_CALLS="${work_dir}/calls" INTEROP_REPLIES="${work_dir}/replies"   bin/run-program.sh "$(realpath program-tests/line-limit)" > /dev/null 2>&1 &
pid=$!
received=()
exec 3< "${work_dir}/calls" 4> "${work_dir}/replies"
while IFS= read -r line <&3; do
  received+=("${line}")
  [[ "${line}" == @* ]] || printf 'ok
' >&4
done
exec 3<&- 4>&-
wait "${pid}"
started="$(printf '%s
' "${received[@]}" | grep -c '^@line_started')"
ending="${received[*]: -2}"
if [[ "${started}" == 10000 && "${ending}" == $'@lines_stopped	5 move	10' ]]; then
  echo "${name}: passed"
else
  echo "${name}: failed"
  echo "expected 10000 lines, then the stop on line 5 and a move, got ${started} lines, then $(printf '%q' "${ending}")"
  exit_code=1
fi

program_dir="$(realpath program-tests/runtime-error)" check "an error that nothing catches is sent with its place and its stack" \
  "${launched}"$'@line_started\t1\nprogram_started\t0\n@line_started\t9\n@variable_changed\t3\tN\t3\n@line_started\t4\nmove\t4\n@line_started\t5\n@error_raised\truntime\t5\tevaluation_error\tArithmetic: evaluation error: `zero_divisor\'\tfile\tmain.pl\traw\tERROR: [Thread main] -g main: Arithmetic: evaluation error: `zero_divisor\'\\nERROR: [Thread main] In:\\nERROR: [Thread main]   [13] _ is 3/0\\nERROR: [Thread main]   [12] boom(3) at main.pl:3\\nERROR: [Thread main]   [11] main at main.pl:8\n@error_frame_added\t5\tmain.pl\tboom/1\n@error_frame_added\t9\tmain.pl\tmain/0\n' \
  "*Arithmetic: evaluation error*" 2

program_dir="$(realpath program-tests/syntax-error)" check "a syntax error is sent with its place" \
  "${launched}"$'@line_started\t1\nprogram_started\t0\n@error_raised\tsyntax\t5\tsyntax_error\tSyntax error: Operator expected\tfile\tmain.pl\tstart_column\t4\traw\tERROR: [Thread main] main.pl:5:4: Syntax error: Operator expected\n@error_raised\truntime\t\texistence_error\tUnknown procedure: main/1\\n  However, there are definitions for:\\n        main/0 [library(main)]\tfile\tmain.pl\traw\tERROR: [Thread main] -g main: Unknown procedure: main/1\\nERROR: [Thread main]   However, there are definitions for:\\nERROR: [Thread main]         main/0 [library(main)]\\nERROR: [Thread main] \\nERROR: [Thread main] In:\\nERROR: [Thread main]   [14] main([])\n' \
  "*main.pl:5:4: Syntax error: Operator expected*" 2

program_dir="$(realpath program-tests/output)" check "each print is sent with its line in place of the output" \
  "${launched}"$'@line_started\t1\nprogram_started\t0\n@line_started\t7\n@stdout_written\t7\tfirst\\n\n@line_started\t8\n@variable_changed\t3\tWord\thi\n@line_started\t4\n@stdout_written\t4\tsaid hi\\n\n@line_started\t9\nmove\t9\n@line_started\t10\n@stdout_written\t10\tno line end\n@stdout_written\t10\t\\n\n@line_started\t11\n@stdout_written\t11\ttab\\there 2\\n\n@line_started\t12\n' \
  "to the error output" 0

exit ${exit_code}
