# #56 Native Mac Metal Qualification Evidence

**GO for the macOS `arm64` Metal lane of `#56`; cross-OS Windows (`#14`), Linux (`#15`), and live VoiceOver/TCC remain explicitly `BLOCKED`.**

## 1. Real Mac Metal vs Portable Replay vs Blocked Lanes

| Lane | Gate Script | Execution Substrate | Key Observed Evidence | Status |
|---|---|---|---|---|
| **Portable Replay (`FakeShell`)** | `scripts/framework-exam.sh <pin>` | Deterministic CPU `FakeShell`, 5 portable patches | `100,000` records, peak `13` rows / `15` hits / `55` quads / `37` runs, `27` synthetic presents, `30.38 MiB` RSS, `60` idle ticks (`0` presents) | **PASS** (portable only; non-GPU/non-display) |
| **Native macOS Metal (`arm64`)** | `scripts/framework-exam-native.sh <pin>` | Real `NSWindow` + Metal `#27` `MTLDrawable` receipts, CoreText, `NSPasteboard`, `a11y_mac.m` `NSAccessibility`, `ResourcePool` / `Window.adopt`, 8 staged patches | Cold start `245.45 ms` (`<= 1000 ms`), input-to-visible `p50=24.73 ms` / `p95=58.29 ms` (`<= 100 ms`), peak `12` rows / `70` nodes / `19` quads / `33` runs, `110.53 MiB` RSS (`<= 512 MiB`), `216.00 MiB` phys footprint, `22.09 MiB` Metal UMA dirty (`0` leaked leases), `7/7` strictly monotonic `presented_ns > 0`, `NSACCESSIBILITY_EXAM_OK`, all 8 negative controls rejected, `60` idle ticks (`0` submits/encodes) | **PASS (Mac Metal lane)** |
| **macOS VoiceOver / TCC Live** | `exam_a11y_client` inside `framework-exam-native.sh` | macOS TCC & VoiceOver daemon | `VOICEOVER_TCC ax_trusted=0 voiceover_running=0` (no unauthorized TCC/VoiceOver daemon changes) | **`BLOCKED`** |
| **Windows D3D12 / UIA / NVDA (`#14`)** | — | External Windows `x64` + D3D12 host | No physical Windows host available | **`BLOCKED`** |
| **Linux Vulkan Wayland/X11 / AT-SPI / Orca (`#15`)** | — | External Linux Wayland/X11 + Vulkan host | No physical Linux host available | **`BLOCKED`** |

## 2. Verified Functional Coverage (`fixtures/framework-exam/native_main.blood.txt`)

- **Anonymous Diagnostics Board (`exam_before`, `exam_portals`, `exam_records`)**: Single `vein_ui_engine.Tree` combining responsive `board-width` (`<500` vs `>=500`) sidebar/compact branch, `GridPlan` (`100`, `1fr`, `2fr` cards -> `100/260/520` pt), `150x80` clipped scroller, `100,000`-record variable-height `KeyedList` (`280x160`, `40` overscan), and 3-level anchored portal stack (`menu` -> modal `modal` -> `nested` choices).
- **Negative Controls**:
  - Unconfirmed `#27` receipt (`NotPresented` geometry, `Unconfirmed` routing, blocked `KeyedList.complete_request`).
  - Foreign window `Submission`, `.Dropped` receipt preserving prior `presented_stamp()`, and stale `Stamp` (`StaleEpoch`) rejection.
  - Cyclic named width constraint (`exam_before(true, 0)`) rejected atomically with `KeyError.Invalid` without mutating `Tree.revision()`, `prepared_stamp()`, `presented_stamp()`, or live controls.
  - Retired responsive branch `Pick` rejected, stale `edit_field` revision rejected, modal occlusion (`Occluded`) enforced, and stale semantic action (`Stale`) rejected.
- **Native Text / IME / Accessibility / Recovery**:
  - `MacCoreTextSystem` live text metrics + IME `apply_preedit` + `Escape` preedit-before-modal cancel + `NSPasteboard` clipboard write/read + `presented_ime_cursor_rect()` / `check_text_coherence()` / `set_ime_cursor()`.
  - `a11y_mac.m` `NSAccessibilityElement` verification (`Alert`, `TextEntry`, `Range` slider `0..10` increment, `ListBox`/`Option`, dynamic removal invalidation) + `EV_A11Y_ACTION` + `a11y_announce`.
  - Palette-only `Theme.Light` + `Contrast.High` update (`0` layout/probe work), `Direction.Rtl` + `1.25x` backing scale (`1125px` mirrored card edges) + `1.5x` font scale anchor preservation, hidden suspend (`0` submits) / resume, `Window.detach` + `Window.adopt` recovery, and `ResourcePool` zero-leak lease retirement.

## 3. Reproducibility & Pinned Provenance

- **Toolchain Pin**: Blood `v0.0.22` (`blood-0.0.22-macos-arm64.tar.gz` SHA-256 `c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4`, source commit `0d07ddcf89721ce27cff19f8a346029fc0f28937`, `pkg/ui` tree `7111e3714d6d4dee768ee731dde412490493e1c9`).
- **Host**: Apple Silicon `arm64`, `macOS 26.5.2 (25F84)`, Xcode Apple `clang 21.0.0`.
- **Staged Patches (8)**: `flow`, `anchors`, `planned-grid`, `composite`, `environment` (+ `wheel-residual`), `mac-receipts`, `mac-input`, `mac-a11y`.
- **Commands**:
  ```bash
  scripts/framework-exam.sh <path-to-Blood-v0.0.22>
  scripts/framework-exam-native.sh <path-to-Blood-v0.0.22>
  ```
- **Guard**: `fixtures/framework-exam/exam_tests.blood` and `scripts/framework-exam.sh` remain untouched; `engine/*.blood` remains 100% portable without `Window`/`vein_host_mac` references.
