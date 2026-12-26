# Strict no-image frame admission: one hidden WARP-selected fixture

Exact source `867861cf424ff0adc2bd7a79377fb4211f606107`, tree
`559170f5d12fb8e80d2f99dccfff45b030645bbf`, parent shell candidate
`042325e908c331e8521e3955232b1fce9d72a401` (same tree as merged main
`ca06d84032a00fa31fbe04148b00f45dfb3bf34a`). All changed native before
and after manifest hashes verified.

SDK clang 23.1.7, x86_64-pc-windows-msvc. Normal D3D12/shell and strict
four-macro D3D12/shell, exact fixture, pinned text and UIA objects compiled
under `-Wall -Wextra -Wshadow -Werror -Wstrict-prototypes`, link exit 0.
Four diagnostic flags: UI_WIN_TEST, UI_WIN_RETIREMENT_HEADLESS_TEST,
UI_WIN_RETIREMENT_FAULT_TEST, UI_WIN_RETIREMENT_SHELL_TEST.

| Artifact | SHA-256 |
| --- | --- |
| Executable (437,248 bytes) | `09a7a066025c4167dcf02ae03beb1fd4012e8b1aef2bf96f051a61266c74253a` |
| Fixture source | `17c64888508fb8d813c8127718ee8ad0d76d1353d1b3f97abab05598d2b5e05d` |
| Fixture object | `727e3e1f3b9855ff598cdb28ee9faa606e8fc9e2edba78fa24634dcd279bc8be` |
| Strict D3D12 object | `a6477eb2566c39b05b3ebbb32af55de99455d2d76f41313876674fb30aa0c1dd` |
| Strict shell object | `ad01e0fdeac010334fb1d89fbb232ca7b4bd9d0ca0f63f59431173905f91a83d` |
| Pinned text source | `efd2faac5a23bf44d4e5c5feca0bf2d3b5de528aa5b09f6864c0bc9569138722` |

One approved owned hidden fixture launched with process-local WARP force;
60-second retained-child watchdog. Natural exit 0 after 162 ms, retained
child reaped, no repeat. Allowlisted stdout:

```text
NATIVE_FRAME_PRE_EXECUTE_ADMISSION_EXACT_ACK_OK
```

Stdout one line, SHA-256
`b6f029efcf31d3809179456141b34fcc88f4959b5ad58f541161b4c5a320de51`.
Stderr zero bytes, SHA-256
`e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`.

The actual clear-only offscreen D3D12 render follows exact enforced
reservation/arm, with native serial monotonic; pre-Execute cancellation
and stale token refusal; terminal actual fence evidence stays sticky until
exact ACK. Ordinary close refuses before reserve, while Reserved, after
terminal evidence and after ACK; the private typed close refuses while
the mailbox is occupied and succeeds after exact ACK. The evidence
establishes the C-only private route, not a linked Blood/native logical
bridge. It does not separately report adapter identity (prior exact
WinShell fixture did), pixels presented, images, real device removal,
double failure or physical display/soak. No user-visible window, input,
driver/settings change, default activation or native rerun.
