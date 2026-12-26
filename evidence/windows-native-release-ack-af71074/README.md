# Strict Windows native image release ACK: scoped WARP witness

One headless WARP-only native run of the independently reviewed exact
source. No physical window, actual device removal, deliberately faulted
driver, production activation or repeated test.

| Identity | Exact value |
| --- | --- |
| Tested commit | `af7107419b5b5ecaf56e5cd328c611debaaecc17` |
| Tested tree | `6524fcabf4f018d8f9beed5fc2f5f4b0a11c5326` |
| Parent main | `077ac920e00a32d40aca7a9305af1d9d0ac3b320` |
| Source D3D12 SHA-256 | `c237b237bdd34dd880c99c48c9c14ae83621b3083e678f7a1e5665e8cc07a225` |
| Fixture SHA-256 | `86416a759466a48cf5c55b105d071a11e32cb5e512833ef8d1bf1ef0f24c0950` |
| Fixture object SHA-256 | `d94de88179c57cd05c8e79f803c70439cd8935eea60e387fd42c4cb0ef05246d` |
| Executable SHA-256 | `6a3d2440aca79823d5af47bd17fd55ab3fa7be3f71469aa68a3f96f980f3d174` |
| Executable size | 303616 bytes |
| SDK compile | LLVM Clang 23.1.7, x86_64-pc-windows-msvc, C23, warnings as errors |
| Build | Normal + strict D3D12 and shell objects, triple-macro fixture and pinned text compile/link: exit 0 |
| Native test | 1 run, natural exit 0 in 138 ms, watchdog 60 s |
| Remaining close slots | 0 |

Exact native patch SHA manifests verified (witness 4/4, input authority 6/6).
The fixture confirmed actual WARP adapter identity. It submitted a real
render referencing the claimed image, omitted only the first Signal
locally, let the actual native queue perform a bounded rescue, and held
completion observation. The pending release retained its exact texture,
legacy raw release/replacement was refused, genuine same-fence completion
allowed the exact release, duplicate acknowledgment was harmless, and old
incarnation release after rebinding was refused. No successful completion
or native device removal was fabricated.

Exact allowlisted stdout (four lines, raw Windows receipt SHA-256
`cae035027e6ac10aee8d5bd888228dfb0de14bbf1f70597e337a62c1559b868a`):

```text
NATIVE_RELEASE_PENDING_RETAINS_EXACT_TEXTURE_OK
NATIVE_RELEASE_ACK_EXACT_ONCE_OK
NATIVE_RELEASE_STALE_REBIND_REFUSED_OK
CLOSE_SLOTS_REMAINING=0
```

Stderr was empty (SHA-256
`e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855`).
The exact owned process exited naturally; the watchdog did not terminate
it. No other process or GUI was used, and no driver/device/system settings
changed. Native fixture only; the portable logical ACK tests were separately
eight selected passes, two expected linear clone refusals, and a successful
Windows Blood adapter source check.

**Scoped GO** for the actual typed WARP release ACK cases; **not** full
desktop end-to-end lease admission or release readiness. Production
WinShell routing stays disabled until whole-owner custody, exact pre-Execute
admission and durable retirement/close acknowledgments are integrated.
