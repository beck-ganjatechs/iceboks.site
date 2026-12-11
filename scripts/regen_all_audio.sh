#!/bin/bash
# Regenerate narration for every post, one slug at a time, resumably.
#
# Kokoro is reached through a port-forward to the Talos cluster that drops out,
# so this waits for the health endpoint before each post and records finished
# slugs in scratch/audio-regen.done. Re-running skips what is already done;
# delete that file to start a fresh full regeneration.
#
# Usage: scripts/regen_all_audio.sh            (log: scratch/audio-regen.log)
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT" || exit 1
PY="${PYTHON:-python3.13}"
KOKORO_URL="${KOKORO_URL:-http://localhost:8880}"
DONE="scratch/audio-regen.done"
MAX_ROUNDS=5
WAIT_LIMIT=$((8 * 3600))   # give up if Kokoro stays down this long (seconds)

mkdir -p scratch
touch "$DONE"

wait_for_kokoro() {
  local waited=0
  until curl -fsS -m 10 -o /dev/null "$KOKORO_URL/health"; do
    if [ "$waited" -ge "$WAIT_LIMIT" ]; then
      echo "$(date '+%F %T') Kokoro still unreachable after ${WAIT_LIMIT}s, giving up"
      return 1
    fi
    [ $((waited % 600)) -eq 0 ] && echo "$(date '+%F %T') waiting for Kokoro at $KOKORO_URL ..."
    sleep 60
    waited=$((waited + 60))
  done
}

slugs=()
for f in posts/*.html; do
  s="$(basename "$f" .html)"
  case "$s" in
    tom-horigachi-interface|liquidbrain-poongram) continue ;;   # no prose / redirect stub
  esac
  slugs+=("$s")
done

for round in $(seq 1 "$MAX_ROUNDS"); do
  pending=0
  for s in "${slugs[@]}"; do
    grep -qxF "$s" "$DONE" && continue
    wait_for_kokoro || exit 1
    echo "$(date '+%F %T') round $round: $s"
    if "$PY" scripts/generate_audio.py "$s" --force; then
      echo "$s" >> "$DONE"
    else
      pending=$((pending + 1))
    fi
  done
  if [ "$pending" -eq 0 ]; then
    echo "$(date '+%F %T') ALL DONE: $(wc -l < "$DONE") posts regenerated"
    exit 0
  fi
  echo "$(date '+%F %T') round $round finished with $pending post(s) still failing"
done
echo "$(date '+%F %T') INCOMPLETE after $MAX_ROUNDS rounds"
exit 1
