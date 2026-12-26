# Windows #122: visible launch and exact presentation epoch functional GO

Exact final tested source 202ec9a00c4e044e6e4f25c8bf3f17ac8b8557a2, tree e78599f94d2327aca9dbe2c3a672be6b8ca38292. Native SDK strict C syntax passed, pinned Blood WinHost headless tests 3/3, native fixture linked. Final binary SHA256 e6ba4a54c2ce8127b4620e6f4a746cc3555e8ca41857a5569425c829a50b5de0.

The earlier hidden-launch NO-GO was preserved separately. On the unchanged previous binary, an intentional Normal visible launch made its own Blood HWND visible (False to True, not iconic, WS_EX_NOREDIRECTIONBITMAP intact). The native fixture obtained exact presented receipt and both pending/recovered input-authority markers, but exited 39 on its first post-resize confirmation. This establishes that hidden startup is an invalid interactive gate launch, not an argument for fence-derived authority.
Reference: https://learn.microsoft.com/en-us/windows/win32/api/winuser/nf-winuser-showwindow

One visible diagnostic of the previous binary reproduced exit 39:
- Initial serial1 DISJOINT, serial2 previous ID only until bounded timeout, serial3 and serial4 exact IDs.
- After resize serial5 successful Present, submitted ID5, GetFrameStatistics returned 0x887a000b DISJOINT with old ID4 and retired GPU fence. That must be Unknown, not display confirmation.

The fix discards one statistics baseline before the first armed Present of each new native layer. No baseline or fence can authorize a frame. If a layer's actual first post-Present receipt is still Unknown/Drop, fixture retries one fresh frame only after old flight settled and prior displayed input remains refused. Explicit visible native gate startup leaves background interpreter hidden.

Final actual Windows Session1/RDP hardware Radeon RX6900XT native run **exit 0 / WIN_HOST_NATIVE_OK**:
- Initial exact serial1, pending old action rejected, exact new confirmation recovered authority.
- Resized exact serial3, layer generation2; header logical width520 and 1040 backing pixels.
- Input parity exact serial6; resize/DPI and negative stale/foreign/duplicate receipt checks completed.
- Recovery dgen2 to dgen3, increasing exact OS timestamps; allocated/reclaimed leases 4/4, GPU uploads/releases 4/4, warm heap allocations delta0. No fresh-retry marker needed on this successful run.
- The owned process exited normally; no other windows or processes modified.

**Scoped native host functional GO**, not #20 physical scanout, 60Hz CPU, live ledger, or two-hour soak qualification. The old hidden and visible failure logs remain evidence; no fabricated timestamps. No FLIP configuration changes or per-frame DwmFlush.

Build output redacts isolated staging prefix; raw owned stdout/stderr are retained in their original paths and the repository copies normalize line endings only. Original raw SHA256 values:

6219fcb72a8f60e7c185916316c75694f4d4be890c6cf0b9c97747c16332fc0a  visible.stdout.log
a3968affe94bc6edac2cf9b84e123e5c55c3b562b9b8560132e4b478c9eb7cdd  visible.stderr.log
33289cf97cbcdf955b5f30d031d0aaa15a37b8ff269abd800ae9d3a73b1442b2  visible.hwnd.log
0fb5d13ce8b1b4dfa2f4d75f147cfc8069ef5eafc95fdbc575f0de24cb7b9764  visible-diag.stdout.log
c7c4f030c0c2bb33ce342a30a91c08c8e98df5ebfbecc863e02c1be214e4196f  visible-diag.stderr.log
7c53173cd9f7fefe1173963f4aeb0fe6bae8f181243db91d3edbcd143f42e393  epoch-visible.stdout.log
e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855  epoch-visible.stderr.log

Evidence hygiene: the repository build log also redacts the truncated local staging path in the final SHA256 table; the executable digest and all test output are unchanged. The pre-redaction repository build.log SHA256 was `8c0c8c7f0e2c44bcf92ce49ebfd5919b9f72b5d3b79a30f0731ac8888dfedb9d`. Manifest hashes refer to the sanitized repository copies.
