# #124 shared CoreText caret/cluster offsets

**Scoped GO** for one mechanically extracted, existing native text algorithm. This is not render parity, input acceptance or product CPU rendering.

After optional native text context patch `e755e76`, move the existing contiguous caret/cluster positioning implementation from Blood's `pkg/ui/mac/metal_mac.m` into `native_text_offsets.h`. It uses the same retained CoreText font context, line construction, UTF8→UTF16 index conversion, direct and packed caret query paths, mixed-direction run boundaries and allocation/cleanup. The Metal entry point becomes a small delegating wrapper. No change to the algorithm, renderer default, normal host staging, WindowHost ABI or Vein Tree authority. No extra dependency.

Reproduce on Mac arm64 with the same pinned Blood source:

```sh
scripts/mac-native-text.sh /path/to/pinned-blood-0.0.22 --field-offsets
```

The optional second patch is hash-checked after the first patch. Three executables share exact fixture inputs: pinned original post-receipt renderer, patched renderer, and standalone CoreText context with no direct Metal link. Neither renderer executable creates a Metal device, queue or window. Strict native compiler check and old/new exact comparisons pass.

- Full **722 lines byte-identical** between original and patched renderer; standalone matches every line after excluding its one context-size marker (10,256 bytes). 356 width/four-metric rows + 356 ordinary caret rows, five long/cluster cases, one explicit 97-run count, five malformed/cap/ordering cases, feature witnesses and success lines.
- Expanded mixed-direction cases: combining marks, emoji ZWJ, Unicode bidi isolates, direct small-stop queries including duplicates, a 640-byte ASCII line exercising the >512 UTF16 stack threshold, and a repeated LTR/Hebrew line measured to contain 97 actual CoreText glyph runs (>32 heap threshold). Some input offsets intentionally lie inside clusters; equality is to the pinned native algorithm, not an independent proof of grapheme segmentation or Unicode conformance.
- Observable OpenType setting: six digit "1" at 36pt measure **97.98046875pt** before `tnum=1`, **132.78515625pt** enabled, and exactly return after clear in all three paths. `kern=0` witness and original `liga=0` sample had no measured width difference and are not claimed as observable features. Feature parse remains in the owning GPU wrapper; standalone supplies the equivalent CoreText feature array.
- Normal text-only command without `--field-offsets` rerun: exact earlier 709-line old/new comparison and 354 standalone metrics still match the historical output hashes. No default staging change.

Exact shared comparable output SHA-256: `7b3c706b9413b7a2b964296affd898fbf53c97bce483849f451d6081c2eab977`; standalone original output SHA-256 `8969b87b05d8b0988785dce17e8b25a8c0a66a9ce13708124621acd3b411272f`. Equivalent comparable native output is not duplicated. See raw numeric `comparable.txt`, successful command `run.txt`, prior lane rerun `prior-lane.txt`. Both native commands exit 0. No actual rasterized text pixels, native event handling, display timing or product behavior measured here.

Next: share line-shaping/baselines/wrapping/ellipsis and validate actual raster pixels and resize alignment. See [integration plan](../cpu-raster-124/integration-plan.md).
