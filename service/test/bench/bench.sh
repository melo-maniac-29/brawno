#!/bin/sh
# Builds the Worker, runs it locally and measures what checking a plan costs: `test/bench/bench.sh [runs]`.
set -eu
cd "$(dirname "$0")/../.."
export WRANGLER_SEND_METRICS=false
log=$(mktemp)
node_modules/.bin/wrangler dev --port 18787 --inspector-port 19229 >"$log" 2>&1 &
server=$!
trap 'kill $server 2>/dev/null; wait $server 2>/dev/null; rm -f "$log"' EXIT
tries=0
until curl -s -o /dev/null http://127.0.0.1:18787/read; do
  tries=$((tries + 1))
  [ $tries -lt 600 ] || { cat "$log"; exit 1; }
  sleep 0.5
done
node test/bench/bench.mjs 18787 19229 "${1:-60}"
