#!/usr/bin/env bash
# Runs the jobs of .github/workflows/ci.yml with act, in its order, one at a
# time, each in docker in the job's own container with its options; a job
# without a container runs in the image below: bash scripts/ci_local.sh
# [job ...]. Needs act (its version in VERSIONS.md) and docker. act copies
# the working tree, uncommitted changes included, into each job.
# One line per job, its output in a log; exits nonzero if any job fails.
set -uo pipefail
cd "$(dirname "$0")/.."

img=catthehacker/ubuntu:act-latest
wf=.github/workflows/ci.yml
need() { echo "$1"; echo "CI LOCAL FAIL"; exit 1; }
command -v act > /dev/null || need "act not found on PATH: install act 0.2.99 (VERSIONS.md)"
command -v docker > /dev/null || need "docker not found on PATH"
timeout 60 docker info > /dev/null 2>&1 || need "docker is not running or not answering"
# act needs a unix socket, never docker desktop's windows pipe
if [ -z "${DOCKER_HOST:-}" ] && [ ! -S /var/run/docker.sock ]; then
  DOCKER_HOST=$(timeout 60 docker context inspect --format '{{.Endpoints.docker.Host}}' 2> /dev/null)
  export DOCKER_HOST
  case "$DOCKER_HOST" in
    unix://*) ;;
    *) need "no unix docker socket (docker host is '$DOCKER_HOST')" ;;
  esac
fi

all=$(awk '/^jobs:/{j=1;next} j&&/^[^ #]/{j=0} j&&/^  [A-Za-z0-9_-]+:[ \t]*$/{sub(/:.*/,"");sub(/^ +/,"");print}' "$wf")
[ -n "$all" ] || need "no jobs found in $wf"
mapfile -t jobs <<< "$all"
if [ $# -gt 0 ]; then jobs=("$@"); fi
tok=$(gh auth token 2> /dev/null)
logs=$(mktemp -d)
fail=0
for j in "${jobs[@]}"; do
  start=$SECONDS
  if ! grep -qx -- "$j" <<< "$all"; then
    echo "FAIL $j: no such job in $wf"
    fail=1
  elif act push --pull=false -W "$wf" -j "$j" -P "ubuntu-latest=$img" ${tok:+-s GITHUB_TOKEN="$tok"} > "$logs/$j.log" 2>&1; then
    echo "PASS $j ($((SECONDS - start)) s)"
  else
    echo "FAIL $j ($((SECONDS - start)) s), last lines of $logs/$j.log:"
    tail -15 "$logs/$j.log" | sed 's/^/  /'
    fail=1
  fi
done
echo "logs: $logs"
if [ $fail -eq 0 ]; then echo "CI LOCAL PASS"; else echo "CI LOCAL FAIL"; exit 1; fi
