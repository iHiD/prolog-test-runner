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
launched=$'@launched\tprograms.stdout\tprograms.executed_lines\n'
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
  "${launched}"$'@line_started\t1\nprogram_started\t0\n@line_started\t4\nmove\t4\n@line_started\t5\ncan_move\t5\n@line_started\t6\nturn_left\t6\n@line_started\t9\n' "finished" 0 \
  'ok' 'ok' 'ok\ttrue' 'ok'

check "a false reply takes the other branch" \
  "${launched}"$'@line_started\t1\nprogram_started\t0\n@line_started\t4\nmove\t4\n@line_started\t5\ncan_move\t5\n@line_started\t7\nturn_right\t7\n@line_started\t9\n' "finished" 0 \
  'ok' 'ok' 'ok\tfalse' 'ok'

check "an error reply stops the program with exit code 1" \
  "${launched}"$'@line_started\t1\nprogram_started\t0\n@line_started\t4\nmove\t4\n' "" 1 \
  'ok' 'error\tYou walked into a wall'

check "a done reply stops the program with exit code 0" \
  "${launched}"$'@line_started\t1\nprogram_started\t0\n@line_started\t4\nmove\t4\n' "" 0 \
  'ok' 'done'

program_dir="$(realpath program-tests/lines)" check "each goal's line and the variables it binds are sent" \
  "${launched}"$'@line_started\t1\nprogram_started\t0\n@line_started\t11\n@variable_changed\t4\tN\t2\n@line_started\t5\nmove\t5\n@line_started\t6\n@variable_changed\t6\tN1\t1\n@line_started\t7\n@variable_changed\t4\tN\t1\n@line_started\t5\nmove\t5\n@line_started\t6\n@variable_changed\t6\tN1\t0\n@line_started\t7\n@variable_changed\t7\tRest\t0\n@line_started\t8\n@variable_changed\t8\tTaken\t1\n@variable_changed\t7\tRest\t1\n@line_started\t8\n@variable_changed\t8\tTaken\t2\n@variable_changed\t11\tSteps\t2\n@line_started\t12\ncan_move\t12\n@line_started\t14\nturn_right\t14\n@line_started\t16\n' "walked 2" 0 \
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

exit ${exit_code}
