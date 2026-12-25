# #54/#55 composed environment + keyed collection gate

Source merge `ad819dc4ba1d4e417fd096a273c7168f26a28d14`, tree
`32236fd825856bad603e5167eb79d9e773840030`. It preserves both feature
histories and staging hashes (the collection adds no upstream patch).
Environment is passed into the existing virtual-list draw path, hidden
logical rectangles remain unavailable, and the shared current-display
check requires the environment to be visible and confirmed. Therefore
measurement and deferred collection actions cannot rely on a pending
environment even if the model revision has not changed.

- **285/285** actual portable positives, including 14 collection and
  12 environment tests plus existing core/layout/memo/a11y/ABI. The new
  cross-fixture confirms an activation request, changes font scale, drops the
  pending frame, hides and shows, rejects request/measure while pending or
  hidden, and dispatches exactly once on confirmed restoration.
- Isolated mutation red: removing only the `environment_ready(t)` conjunct
  in `Tree.display_current` produces a genuine 13/14 result, one executed
  assertion failure in that cross-fixture (not a compile refusal). No
  production guard was removed from the tested merge.
- **43/43** existing image/motion adapter positives in a separate isolated
  workspace with all five UI patches and the GIF accessor patch. Core and
  asset lanes total **328 distinct portable positives**.
- Identity suite independently repeated 22/22, with seven per-file
  compile-negative cases refused with their expected specific diagnostics
  (each exit 2, none counted as executed positive).
- Fixed local FakeShell benchmark: 100,000 records, 64 logical frames, peak
  realized/measured 23 rows, 64 simulated presents. Timings/allocated bytes
  and child peak RSS are recorded separately; no invented target.

Reproduce the core/benchmark with `scripts/keyed-collection.sh <pin>`
and the compile negatives with `scripts/identity.sh <pin>`. The actual
separate asset-replay shell script is retained here; replace its three
absolute paths (`repo`, `pin`, `base`) with the current checkout, pin and
fresh core gate build directory. All archives, compiler/store, staged patch
hashes and exact source manifests verified. Earlier per-feature evidence
remains historical and is not a claim about the combined source.

FakeShell and native-compiled logical fixture evidence only. No native
display, GPU, OS-host overlay, accessibility/IME, physical-device benchmark,
foreground window, hosted CI or network qualification is claimed. The
separate #56 integrated exam and native desktop acceptance remain separate.
