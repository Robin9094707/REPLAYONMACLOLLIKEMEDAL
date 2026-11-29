#!/usr/bin/env bash
set -euo pipefail
runner="$1"
widget=$(printf '%s' '{"source":"return {value: mac.cpuPercent+\" %\", detail: \"live\", progress: 1.7};","mac":{"cpuPercent":28}}' | "$runner")
[[ "$(printf '%s' "$widget" | /usr/bin/plutil -extract value raw -o - -)" == "28 %" ]]
[[ "$(printf '%s' "$widget" | /usr/bin/plutil -extract progress raw -o - -)" == "1" ]]
error=$(printf '%s' '{"source":"throw new Error(\"Widget-Test\");","mac":{}}' | "$runner")
[[ "$(printf '%s' "$error" | /usr/bin/plutil -extract error raw -o - -)" == *"Widget-Test"* ]]
echo "JavaScript widget smoke tests passed"
