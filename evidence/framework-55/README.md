# #55 portable keyed collection gate

Run `scripts/keyed-collection.sh /path/to/pinned-release-and-source`. Fixed Blood
0.0.22 source and archive/stdlib/compiler hashes are recorded in `pin.txt`.
The four existing staged UI patches in this receipt verify before/after against
the same pin. No new upstream patch is introduced.

- 224/224 exact pinned tests, including 13 framework-55 cases: 100k logical
  records, bounded realized rows, stable key and within-row position, filtered
  or reordered records, epoch invalidation, real sticky/list geometry, actual
  ancestor scroll residual, exact displayed request including drop/foreign
  window, cancel and stale action, keyboard header skip, tall header, duplicate
  transactional rejection, composed and nested root declaration ownership.
- 43/43 independent existing image and motion adapter cases on the same
  patched CPU fixture (no native window). Total **267 distinct positives**.
- Identity suite rerun 22/22, plus seven separate expected compile-negative
  refusals, not runtime crashes.
- Two genuine executed red regressions retained: invalid replacement request
  incorrectly left a pending activation; measurement shrink jumped across a
  stable anchor. Both repaired and replayed green. Missing first API red also
  retained as compiler refusal, not counted as executed failure.
- `bench.txt` is the actual local executable FakeShell workload with a fixed
  100k-record model, 64 logical commit/receipt/measure samples, periodic jumps
  within first 10k rows; it records mount/measure counts, projected hit count,
  cumulative allocated bytes (not resident allocation) and measured child
  peak RSS as separate lanes. No invented performance target.

Synthetic host receipt only. Native displayed-route/IME/VoiceOver and physical
Mac/Windows/Linux qualification remain separate under the existing desktop
gates and #56. No user data, network, foreground UI, hosted CI or capture.
