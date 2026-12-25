# Framework 49 logical replay evidence

Pinned Blood v0.0.22, arm64 Mac, exact release/compiler/sysroot and upstream UI
tree recorded in `pin.txt`. No external network or native window needed.

- Initial typed API fixture refused unbound Node (red).
- Nested editing initially failed to update value/revision (red).
- Invalid leaf children originally admitted (red). The first depth fixture
  using an identical key at every level encountered an actual ancestor hash
  collision before the depth bound, correctly rejected as Duplicate rather than
  Invalid. Distinct names exercise the intended depth bound.
- Fresh `scripts/identity.sh <pin>`: 20/20 positive tests (14 existing + six
  new) and 7/7 individually refused compile negatives (six existing + a
  direct cycle-construction attempt). No test skips. Exact source hashes are
  in `sources.sha256`.

Replay covers logical geometry, FakeShell counters and explicit synthetic
receipt/route operations, not native displayed pixels or real input. No native
presentation, GPU, native IME, platform accessibility, or physical device
qualification claimed by this issue.
