# Upstream WebAssembly preview tracer

This qualifies Blood's upstream `switches.blood` fixture. No Vein Scene is
created by this command, and no browser host or WebGPU parity is promised.

Use the same pinned Apple Silicon Blood release and Git checkout as
`scripts/tracer.sh`. Node 22+, Git, Bash, Clang, wasm-ld and Chrome are
required. No tool is installed and no remote CI is invoked.

```sh
scripts/web-preview.sh /path/to/pin
```

The script uses a fresh, ignored `build/web-preview.*` directory. It verifies
the release archive, compiler, packaged std-store and source commit. The
preview uses source std (`BLOOD_STD_STORE=0`) and stages exact Git trees
for std, verify, abi, ui (including web), and preview. Tool versions,
original build diagnostics, seed manifest, link diagnostics and artifact
hashes remain next to the result. The preview files are read-only after
hashing. No upstream sources are modified.

If the runner cannot bind loopback, use `WEB_PREVIEW_BUILD_ONLY=1` and
then run the printed browser command in an environment with loopback
access. This is explicitly a partial run until the browser command passes.
The browser fixture uses an ephemeral local HTTP port, a distinct fresh
headless Chrome profile, and a private DevTools endpoint. It serves only
the ten preview files and operates only the single new page. Canvas 2D is
the qualified lane; the test requests no GPU, blocks public DNS resolution
and forces no proxy. The browser is closed at exit. Do not use an existing
browser profile or enable outbound forwarding to share the local fixture.

## Toolchain fallback

The stock upstream script is attempted first. On Apple Clang 21.0.0 it
fails because that build cannot emit wasm machine code. With an installed
Rust toolchain, its bundled wasm-ld (LLD 23.1.5 in the recorded run) can
compile LLVM bitcode directly. This is a local split build, not a claim
that the stock command succeeded:

1. Blood's `--emit-ir --cdylib --target wasm32-unknown-unknown` emits
   the pinned preview's standalone IR seed. Require distinct complete
   regular-file membership, expected schema/entry/target/compiler path and the observed split-lane compiler identity,
   exact triples and layouts. The digest in the manifest is
   domain-separated BLAKE3 (context `b2.unit.bytes.v2`), not SHA-256;
   a tiny native helper built with the same pinned compiler/source std
   recomputes it. Independently record and check actual SHA-256 for each
   original shard. Disallow executable IR in the exact metadata shard.
   Run real copied-seed negative controls before linking.
2. The emitted metadata-only shard lacks a datalayout. Copy the exact
   wasm32 layout from the emitted runtime into a separate derived copy,
   only if the expected triple/layout and metadata-only checks pass.
   Record both SHA-256 digests and keep the original. All other shards are
   unmodified.
3. Clang serializes actual LLVM IR to bitcode; wasm-ld performs actual
   Wasm codegen/link using the pinned upstream link policy flags. No
   undefined imports are permitted. The original host and view are
   copied without edits.

This path is a qualification workaround for the installed toolchain,
not a new Blood build system. The fallback rejects any unqualified seed compiler identity; an unexpected stock error or incompatible
IR/toolchain fails the run. A full Clang with WASM backend and matching
wasm-ld can bypass the split build through `WASM_CLANG` and `WASM_LD`.

## Assertions

- Upstream ABI-sync and replay, including normal/reduced-motion,
  stable keyed reorder and action, cancellation, idle, and 2,000 steps
  each without memory growth.
- Independent actual WASM test: zero imports, required export functions,
  ABI 2 and 32-word header, short header and plane canaries, closed
  handle rejection, and explicit memory.grow proving borrowed views
  detach and are refreshed by the upstream loader.
- Real local Chrome: Canvas 2D status and nontransparent canvas pixels;
  same keyed DOM switches move after reorder while identity survives,
  action changes the moved switch, CDP pointer press/release with
  explicit synthetic pointer cancellation does not toggle, and the
  at-rest counter stays unchanged for 350 ms.

The last test is automated headless browser evidence, not human input,
physical scanout, WebGPU, OS accessibility, or a Vein renderer.
See [recorded qualification](../evidence/ticket-64/README.md).
