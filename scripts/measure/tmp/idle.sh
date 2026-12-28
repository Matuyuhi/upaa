#!/bin/sh
set -eu
which=$1 app=$2 out=$3 results=$4
. scripts/measure/app.sh
launch
wait_window
sleep 12
record idle_cpu_percent "$(cpu_over 60)"
quit
