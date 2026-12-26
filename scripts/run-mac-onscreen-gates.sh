#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "Usage: $0 <path-to-blood-v0.0.22-pin>" >&2
  exit 2
fi

PIN="$1"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

# Run macOS onscreen AppKit/WindowServer timing gates serially to avoid
# desktop compositor contention and frame-pacing jitter.
GATES=(
  scripts/tracer.sh
  scripts/mac-receipts.sh
  scripts/geometry-input.sh
  scripts/focus-modal.sh
  scripts/text-ime.sh
  scripts/pacing-motion.sh
  scripts/mac-a11y.sh
  scripts/resource-lifetime.sh
  scripts/mac-inspector.sh
  scripts/desktop-gate.sh
  scripts/framework-exam-native.sh
)

for gate in "${GATES[@]}"; do
  echo "=== [SERIAL MAC ONSCREEN GATE] $gate ==="
  "$gate" "$PIN"
done

echo "ALL_MAC_ONSCREEN_GATES_OK"
