# Experimental CPU WinShell staging slice

Apply only the hash-pinned blood-v0.0.22-win-cpu-tracer.patch to a disposable exact Blood pin; this patch is independent of the #122/#126 Windows receipt patches and is not part of production. Explicit process-frozen BLOOD_UI_CPU_TRACER=1 makes the existing WinShell select a CPU UiGpu before DComp/device/queue creation. Ordinary GPU mode is unchanged. Diagnostic retains the WindowHost ABI and existing HWND, but suppresses action ingress, UIA providers, IME payload and clipboard access. This is read-only diagnostic scope, not an interactive product mode. CPU PaintAccepted is an internal typed matching-geometry blit, not Displayed or scanout. GPU fence returns 0 solely because synchronous CPU-owned raster/copy has no GPU work.

Current tested subset: solid rectangles, per-corner rounded/squircle geometry, ordinary border ring, plain regular single-line printable ASCII, straight strokes, rectangular clips and band order. Rounded/solid border numerical 1x/2x tests, partial glyph failure injection, raw reserved-face rejection, central queue/IME/AX read-only tests, existing owned HWND paint and geometry revocation all passed in scoped native tests (evidence/cpu-shell-124-win-v2 and evidence/cpu-shell-124-win-rounded). Advanced text, overflow, ligatures, shadow, gradient, frost and other unsupported packet lanes are atomic refusals. The shader all-zero indexed clip sentinel is implemented for quads; stroke/text all-zero clip behavior is not yet parity-qualified and must not be considered supported in a product. Ordinary real NKTM census showed no clipped chart strokes. General product typography, other graphics lanes and accepted-frame AX/input/IME authority remain separate requirements. No physical display claim, no product default.


## Retained CPU bitmap allocation (scratch-only slice)

The exact CPU renderer previously retained two same-size allocations per
accepted bitmap: linear-premultiplied RGBA working pixels and the encoded
BGRA DIB used for native paint/readback. The former has no downstream
consumer once conversion is complete. Return that allocation immediately
after encoding and before publishing the accepted DIB. Failure cleanup,
dimensions, sequence, painting, readback and final bytes are unchanged;
there is no new rest timer, window transition, or display authority.
With the existing four-byte pixel format, 960×680 at 1x returns 2,611,200
bytes (2.49 MiB), and 1920×1360 at 2x returns 10,444,800 bytes (9.96 MiB)
per retained bitmap. These are exact requested allocation sizes, not
measured RSS, physical footprint, or driver memory reductions.

The existing native text fixture includes the actual staged CPU source
as one translation unit and checks no retained linear scratch pointer,
three repeated exact opaque-red DIBs, atomic refusal retaining the last
DIB and sequence, and resize/recovery. Existing strict text/readback and
refusal checks also verify the retained scratch pointer is null. A
Windows SDK compilation can be restricted to
`pwsh -File scripts/win-cpu-shell.ps1 -CompileOnly` (no executable launch).
Native offscreen fixture execution, actual HWND paint and measured memory
benefit remain separately gated. This change is not #140/#141/#142 completion
or a production CPU default.
