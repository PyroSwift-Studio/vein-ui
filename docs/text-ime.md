# Text Measurement, Editable Values, IME & Clipboard (`#9`)

This document specifies the portable text measurement, grapheme-safe single-line editing, IME composition, candidate rectangle, and native macOS clipboard contract implemented for Milestone A3 (`#9`) over Blood `v0.0.22` (`pkg/ui`).

## Architecture Overview

- **Zero Homegrown Shaping Engine**: Layout, UAX #29 grapheme clusters, UTF-16 offset conversion, RTL/bidi detection, single-line normalization, undo/redo history, and paint marks delegate directly to `pkg/ui` (`ui.doc`, `ui.TextField`, `ui.engine.SimpleFieldBook`, `ui.engine.Shown`, and host CoreText via `ui.Window` / `ui.engine.TextSystem`).
- **Two-Layer Split**:
  1. `engine/text_ime.blood` (`vein_ui_engine`) — 100% WASM-portable engine layer (`ui.Window`, `ui.WindowHost`, `MacReceiptHost`, `vein_host_mac`, `blood_mac_*` are all forbidden and checked by script).
  2. `host_mac/ime_clipboard.blood` (`vein_host_mac`) — macOS-only CoreText + `NSTextInputClient` + `NSPasteboard` bridge layered on `MacSession` and `pkg/ui/mac/shell_mac.m`.

## Audit of `pkg/ui/mac/shell_mac.m`

Inspection of Blood `v0.0.22` `source/pkg/ui/mac/shell_mac.m` confirmed that `UiMetalView` already implements `NSTextInputClient` completely (`isFlipped = YES`, `setMarkedText:`, `unmarkText`, `insertText:`, `firstRectForCharacterRange:`, `selectedRange`, `markedRange`, `hasMarkedText`), alongside `blood_ui_set_ime_cursor`, `blood_ui_ime_preedit`, `blood_ui_ime_commit`, `blood_ui_clipboard_read/write`, `blood_ui_field_offsets`, `blood_ui_measure_text`, and `blood_ui_font_metrics`. No patch to `pkg/ui/mac/shell_mac.m` is needed.

---

## Portable Engine Contract (`engine/text_ime.blood`)

### Grapheme, UTF-16, RTL, and `ui.doc` Helpers

- `grapheme_snap(text: str, at: u64, edge: ui.doc.Edge) -> u64` — snaps UTF-8 byte offsets to UAX #29 grapheme cluster boundaries (`ui.doc.boundary`).
- `grapheme_step(text: str, at: u64, forward: bool) -> u64` — advances or retreats one grapheme cluster without splitting combining marks, ZWJ emoji sequences, or variation selectors.
- `grapheme_count(text: str) -> u64` — zero-heap-allocation cluster count via `str.next_grapheme`.
- `utf16_offset(text: str, byte_offset: u64) -> u32` — converts a grapheme-aligned UTF-8 byte offset to UTF-16 code units (surrogate pairs count as 2) for `NSTextInputClient` / candidate rect reporting.
- `contains_rtl(text: str) -> bool` — detects Hebrew/Arabic/Syriac/Thaana/N'Ko/RLM/RLI RTL runs (`ui.tokens.bidi` codepoint ranges).
- `normalize_single_line(text: str) -> str` — delegates to `ui.field_single_line` (converts line breaks/tabs to single spaces, strips C0/DEL/C1 control codes, preserves ZWJ/VS).
- `doc_apply_grapheme`, `doc_undo`, `doc_redo` — direct wrappers over `ui.doc.Document` / `ui.doc.apply` / `ui.doc.undo` / `ui.doc.redo` guaranteeing non-empty-cluster atomicity across emoji, CJK, and RTL text.

### Preedit-vs-Commit Isolation & Escape Ordering

- `Tree.apply_preedit(expected_stamp, text, cursor_start, cursor_end) -> RoutedInput`
  - Rejects against `expected_stamp` (`.Unconfirmed`, `.StaleEpoch`) using the same confirmed-epoch authority check as `Tree.route_input`.
  - Updates `Scene.eph` marked text (`ui.Input.Preedit` / `ui.Input.PreeditClause`) **without** mutating committed `Tree.value_of(id)` and **without** advancing `Tree.revision()`.
- `Tree.apply_commit(expected_stamp, text, composed) -> RoutedInput`
  - Commits normalized single-line text into `Tree.model` and advances `Tree.revision()`, recording an undoable edit (`composed=true` forces `.Separate` history step via `ui.Input.CommitComposed`).
  - Clears transient preedit state cleanly.
- `Tree.cancel_preedit() -> bool` / `Tree.route_text_key(expected_stamp, key, mods) -> RoutedInput`
  - When active preedit exists, `Escape` cancels preedit **first** (leaving `Tree.value_of(id)` and `Tree.revision()` unchanged, keeping any active modal open). A subsequent `Escape` with no active preedit falls through to normal `Tree.route_input` (collapsing selection or dismissing a dismissible modal overlay).

### Candidate Rect, Selection & Text/Geometry/Hit/Paint Coherence

- `ImeCandidateRect`: `{ active: bool, composing: bool, field: ui.Id, rect: ui.Rect, sel_start_utf16: u32, sel_end_utf16: u32 }`.
  - `Tree.ime_cursor_rect()` / `Tree.presented_ime_cursor_rect()` return `Err(.NotPresented)` before the first `Displayed` receipt and `Err(.NotMounted)` when no field is focused/mounted.
  - During active preedit, `sel_start_utf16`/`sel_end_utf16` remain grounded in the committed text's selection while `rect.x` tracks the preedit caret position (`ui.ImeCursor` / `Shown.ime`).
- `TextSelectionInfo`: UTF-8 byte `[anchor, caret]`, UTF-16 `[utf16_anchor, utf16_caret]`, grapheme count, `rtl: bool`, and preedit byte offsets.
- `Tree.check_text_coherence(id) -> Result<TextCoherenceReport, GeometryError>` verifies across a confirmed `Displayed` frame that:
  - the field's presented geometry is mounted (`PresentedGeometry`),
  - control hit-testing (`Tree.pick_control`) resolves back to `id`,
  - `Shown.paint_marks` includes at least one field/preedit text mark for `id`,
  - preedit paint mark presence (`has_preedit_paint`) matches `Tree.is_composing()` for that field,
  - selection boundaries remain grapheme-aligned.

---

## Native macOS Host Bridge (`host_mac/ime_clipboard.blood`)

- **`MacCoreTextSystem`**: Implements `ui.engine.TextSystem` from live `ui.Window.measure_bytes` and `ui.Window.font_metrics` before `Tree.step_frame`, feeding CoreText widths and font metrics into `ui.engine` without patching `pkg/ui`.
- **Stepping & Candidate Rect Sync**:
  - `MacSession.step_and_present_coretext()` / `step_and_present_coretext_offscreen()` measure spans via CoreText, step `Tree`, and arm `#27` `MacReceiptHost` receipts.
  - `MacSession.sync_ime_cursor()` forwards `Tree.ime_cursor_rect()` to `Window.set_ime_cursor(ui.ImeCursor.at(...))` (`blood_ui_set_ime_cursor` -> `UiMetalView`).
- **CoreText Field Glyph Offsets & Pasteboard**:
  - `MacSession.measure_field_offsets()` computes per-grapheme caret stops via `ui.host_field_offsets` (`CTLineGetOffsetForStringIndex`).
  - `MacSession.clipboard_read/write`, `copy_selection_to_clipboard`, `cut_selection_to_clipboard`, and `paste_from_clipboard` use live `NSPasteboard` (`Window.clipboard_read/write`), never falling back to a stale in-memory cache or erasing an active selection when `clipboard_read()` fails or normalizes to empty. Note: `shell_mac.m`'s `blood_ui_clipboard_read/write` require a non-nil `NSWindow` (`SurfaceMode.Standard { start_hidden: true }` or onscreen; headless surfaces have `window == nil` and return `false` / `.None`).
- **`MacSession.route_ime_host_event`**: Routes native `EV_PREEDIT`, `EV_COMMIT` (with `COMMIT_COMPOSED`), `Escape`, and `Cmd+C/X/V` against `Tree.presented_stamp()`.

---

## Deterministic Fixtures & Gates

- **Fixture Font & Locale**:
  - `scripts/text-ime.sh` verifies host `/System/Library/Fonts/HelveticaNeue.ttc` against `fixtures/text-quality/fonts-macos-25F84.sha256` (`d58989937480279557579d610465193cd275a16a9f06332f11a986aa3682e39a`) and pins `LC_ALL=en_US.UTF-8 LANG=en_US.UTF-8`.
- **Gate Suites (`scripts/text-ime.sh <Blood-v0.0.22>`)**:
  1. Portability check forbidding host/Mac symbols in `engine/*.blood`.
  2. `pkg/ui/doc/doc_tests.blood` (26/26).
  3. `pkg/ui/round21_field_tests.blood` (8/8).
  4. `fixtures/text-ime/text_ime_tests.blood` (grapheme clusters, emoji, CJK, RTL/bidi, UTF-16 offsets, `ui.doc` undo/redo, preedit-vs-commit isolation, Escape cancel ordering, candidate rect tracking, coherence checks, empty/control paste preservation, CoreText measurement, field glyph offsets, and `NSPasteboard` roundtrip).
  5. Compiled Objective-C `NSTextInputClient` AppKit harness (`UiMetalView`: `setMarkedText:`, `firstRectForCharacterRange:`, `unmarkText`, `insertText:`, `NSPasteboard` guard).
  6. Native macOS binary `vein_text_ime.main` (`fixtures/text-ime/native_main.blood`) exercising hidden `Standard` window CoreText layout, `step_and_present_coretext`, `#27` receipt confirmation, `sync_ime_cursor`, `measure_field_offsets`, `EV_PREEDIT` -> Escape cancel -> `EV_PREEDIT` -> `EV_COMMIT`, `undo_field` / `redo_field`, and `NSPasteboard` `Cmd+V` paste.

## Platform Scope & Explicit Blockers

- **macOS (`arm64`)**: Implemented and gated via `scripts/text-ime.sh`.
- **Windows (`#10`) / Linux (`#11`)**: `BLOCKED` (out of scope for `#9`; `host_win` and `host_linux` TSF/IBus/Wayland IME and clipboard backends live in their own platform tickets while sharing the portable `engine/text_ime.blood` contract).
