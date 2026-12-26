# Windows CPU retained packet tracer — scoped GO

Actual FORMD Windows RDP diagnostic, 2026-12-26, exact fixture source commit **566aacfc2e446040a4c0407c521900b75a4dc502**, tree 22c4ac7773c614b005ba3f20c9d31e1a09343734; base 43c7825189d410b6c4f193e3812726ea75f405d0. Shared Mac fixture 7e4d95ccb385bb9c28b478a9495df13af01287bd, unchanged node workload (28 quads including blend oracle, 78 text runs, 59 chart strokes). Pinned Blood source 0d07ddcf89721ce27cff19f8a346029fc0f28937/ui tree 7111e3714d6d4dee768ee731dde412490493e1c9. Existing DirectWrite glyph shaping and R8 glyph atlas, not GDI TextOut or separate widget layout. No D3D12 or WARP device creation in this diagnostic code. First strict-Clang build found signed SDK GDI_ERROR comparison; fixture-only correction then full pinned Blood build succeeded.

## Actual witness

- Native process exit 0; no matching owned executable process remains, watchdog not invoked.
- 13 visible owned WM_PAINT blits, including 12 updates at 1 Hz. Bitmap backing 1920x1360, Win32 reported client 960x680, DPI 192. This is a 2x **packet** raster and a native blit, **not** an independently witnessed 1920x1360 physical framebuffer or scanout.
- Native independent oracle accepts linear-premultiplied 50/50 blue/red and alpha red on transparent background, clear pixels, chart at 1x/2x, indexed clip + unsorted base band + overlay ordering, nonzero text ink (66 / 346), distinct frame hashes. Refusal of invalid clip index, overlong text, rounded quad leaves committed buffer/hash/visible count unchanged; Tree remains unconfirmed and cannot grant input authority.
- Measured process-wide cumulative CPU, PSAPI WorkingSetSize and PrivateUsage (private commit, **not** private working set/physical footprint). Quantized CPU time and in-process only, not compositor or RDP costs.

| Interval | Wall s | CPU ms | CPU % one logical core | Paints | RSS end MiB | Private commit end MiB |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| First idle | 6.015567 | 0 | 0 measured | 0 | 36.359 | 35.176 |
| 12 live updates | 12.573987 | 187.5 | 1.491174 | 12 | 36.609 | 35.324 |
| Final idle | 6.012408 | 0 | 0 measured | 0 | 36.609 | 35.324 |

This independently confirms a **true CPU packet path** has low overhead for this fixture. The separate WARP diagnostic at 21.6146% one-core had fewer quads/strokes (25/0–12), roughly equivalent dimensions and 78 text runs, but is not pixel-identical. Not product CPU validation, general media/graphics/text parity, mixed-DPI/physical scanout, accessibility/input/IME, long-run memory or 2h qualification. Keep diagnostic only, preserve existing product mode.

- Executable SHA256 6a7e97e3db6a2ecc57c8897b16988dd8ff3d9e0db5a0a7708f0752bd0720804e.
- Actual staged C SHA256 766692b8b405ac0d7ed85721ffd56b9c49f02a0c26081b05553b18529997a7ac.
- Actual staged Blood fixture SHA256 667012e004b7651d854c1dd4e13cd81423468f644f8b387076edd5c3b4977083.
- Anonymous raw native log SHA256 ba679eb61775bfe09ecdaaf15c546dffe9e12a7cfde6af2cefeecbcd6108c894. Retained verbatim.
