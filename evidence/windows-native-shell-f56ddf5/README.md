# Strict WinShell custody: one hidden WARP fixture

Source: `f56ddf56190ce75b06f85e920bb1e8e71872c980`, tree
`aff7993f68b579eb6990048de4c152eb5a82b20f`, parent WinShell source
`0e1b7c978c106c172797e1aa14a44395e34e1af0`. The branch was not a
production host route. Before build, exact patch pre/post manifest hashes
were verified; unchanged source is retained on convergence.

SDK: clang 23.1.7, x86_64-pc-windows-msvc. Both normal and hidden four-macro
D3D12 and shell objects compiled with `-Wall -Wextra -Wshadow -Werror
-Wstrict-prototypes`; exact fixture, pinned text and UIA objects compiled,
link exit 0. Four flags: UI_WIN_TEST, UI_WIN_RETIREMENT_HEADLESS_TEST,
UI_WIN_RETIREMENT_FAULT_TEST, UI_WIN_RETIREMENT_SHELL_TEST.

| Artifact | SHA-256 |
| --- | --- |
| Executable (428,544 bytes) | `2b7593851a54feb5a52e62ee7c41db4d127f8aaa05dec9465fb1d7c38ab672ca` |
| Fixture source | `90ef04d18696b6ed94dd32af631b9cb9edd71141285641d65dc0b657a8f71ae9` |
| Fixture object | `314caf304d3bab818fa95d98ff43ff16281e252ee14ac6b8723be87a57d383bf` |
| Strict D3D12 object | `cd2ad8ef4fdd233c355443a552746b4765f1fbb9e90b2c4c6bb9029a731bb11a` |
| Strict shell object | `8e3c961857f0ac121565a3b19ec864c766a5fd5ee7ed84c5eef83e79c08cc5f0` |
| Pinned text source | `efd2faac5a23bf44d4e5c5feca0bf2d3b5de528aa5b09f6864c0bc9569138722` |

One approved exact hidden owned WARP fixture was launched on Windows,
with the WARP-only process-local selector and 60-second hard retained-child
watchdog. Natural exit 0 after 185 ms, retained child reaped, no retry.
All three allowlisted stdout lines:

```text
HWND_PARTIAL_CUSTODY_OK
DCOMP_PARTIAL_CUSTODY_OK
EXACT_READY_SHELL_CLOSE_ACK_OK
```

Stdout SHA-256 `00ed5affabe959bbb5509f49b64583d8e60d3e581681f9e0a93565c828ca05a7`,
stderr zero bytes, SHA-256
`e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`.

For each partial constructor, the test confirms actual original STA,
marked HWND, WARP, uncertain upload pair, and for the composition lane
actual DComp device/target/visual. It withholds observation after one
omitted first Signal and the real rescue; exact native completion is
re-read after the hold is released. The exact close status only becomes
Retired after actual finalization and close-slot finish. Each case verifies
its own close snapshot returns zero. A third healthy shell closes normally.
The fixture does not measure global close-table occupancy, scanout, display
cadence, or real removed-device/double-Signal failure. No foreground/user
window, user interaction, driver/settings change, or production renderer
activation. Product desktop, #20 physical/soak gate, and logical pre-Execute
admission remain separate NO-GO gates.
