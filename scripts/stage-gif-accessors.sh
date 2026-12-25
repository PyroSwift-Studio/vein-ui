#!/bin/bash
# Apply the two additive public accessors only to an isolated staged pin.
set -euo pipefail
[[ $# == 1 ]]
repo=$(cd "$(dirname "$0")/.." && pwd)
gif="$1/pkg/image/gif.blood"
[[ $(shasum -a 256 "$gif" | cut -d ' ' -f1) == "89ae34c2887b7977d6d251bf28b9238beb64e364ba0539f15029283563660bd5" ]]
cat "$repo/patches/blood-v0.0.22-gif-accessors.blood" >> "$gif"
echo "staged GIF accessor patch (original_sha256=89ae34c2887b7977d6d251bf28b9238beb64e364ba0539f15029283563660bd5)"
shasum -a 256 "$repo/patches/blood-v0.0.22-gif-accessors.blood" "$gif"
