# Windows native strict retirement fault fixture

Scope: one isolated headless WARP fixture run on the exact reviewed candidate.
No production/desktop routing, physical presentation, actual GPU device
removal, or intentional double native Signal failure was tested.

| Identity | Exact value |
| --- | --- |
| Source commit | `024b8e0ec0d88deda0ce5678a222bec59b3fe452` |
| Source tree | `3c88d5f7a0456211a91ffbb42f3c1f65a4a861dc` |
| Parent runtime | `e9c4db6410392f5a0026bd3e826c2c6b4fd116b9` |
| D3D12 staged SHA-256 | `c5fb2e75c75d03633a6aa81a376fd29dc6544790a6449a74fdb79cac145cb89e` |
| Fixture SHA-256 | `f58106f1b2c0bd8e520e462a2945086fddccff95899adfcc5e8c4be791940473` |
| Strict object SHA-256 | `359cab3e3f37821992e7cbe584bbe0d8198d4632a87fa2b4e2f06c6178d5c14d` |
| Executable SHA-256 | `54cc6287fc045f0335a88e11726424c9f6654270018b284afa497bda11d25dae` |
| Executable size | 304128 bytes |
| SDK compiler | LLVM Clang 23.1.7, target x86_64-pc-windows-msvc, C23 |
| Compile/link | exit 0; -Wall -Wextra -Wshadow -Werror -Wstrict-prototypes |
| Native runs | 1; natural exit 0 in 138 ms, watchdog 60 s |
| Remaining close slots | 0 |

The three diagnostic macros were enabled in the test translation unit;
WARP identity was asserted from the actual adapter. The fixture omitted
only the first queue Signal locally, observed a real same-fence rescue,
and withheld completion observation until explicitly released. It did not
inject successful completion, a device-loss HRESULT or a real driver
failure. The deterministic withheld-observation path was not a measurement
of native wait latency.

Exact allowlisted stdout (four lines; source-only transcription with LF
line endings; raw Windows receipt SHA-256
`489076abe6c3af41f94112d8438571e44bf50fa529a46c93e35bacba774bff9b`):

```text
ACTUAL_RENDER_RESCUE_AND_GATED_RESIZE_OK
ACTUAL_READBACK_GATE_NO_CPU_BYTES_OK
ACTUAL_UPLOAD_CLOSE_CUSTODY_PEER_ISOLATION_OK
CLOSE_SLOTS_REMAINING=0
```

Stderr was empty (SHA-256
`e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`).
The exact owned process exited naturally; the watchdog did not terminate
it. No other process was enumerated or modified, no GUI was opened, and
no driver/device/system settings changed. No repeat native run occurred.

This is **GO only for the three actual native strict headless callsite
witnesses**: render reuse gate, withheld readback data, and retained
replacement upload/close ownership including same-device peer isolation.
The five portable owner groups still cover double generic Signal failure,
foreign-owner/old/sentinel completion refusal, pre-reservation and
bounded-close invariants. No native double-failure reclamation or release
qualification is inferred from those groups. Desktop WinShell/DComp
custody, typed native release acknowledgment, logical pre-admission, and
physical/performance gates remain open.
