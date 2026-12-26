# Vein UI Release Pin, Replay & Rollback Guide (`#21` Multi-Host RC)

This document defines the exact reproducible **Blood `v0.0.22`** toolchain pins, isolated per-platform staging chains, deterministic replay commands, and rollback procedures across **macOS `arm64`**, **Windows `x64`**, **Linux `x64`**, and **Web** (`#21`).

> **Scope & Honesty Notice**:
> - **macOS `arm64` (Apple Silicon, Metal)**: Qualified (`#20` 2h wall-clock soak `PARTIAL_PENDING_2H_SOAK`; VoiceOver/TCC `BLOCKED` in headless runner; 4 onscreen WindowServer gates queued for sequential Gate 1 re-verification).
> - **Windows `x64` D3D12 (`AMD Radeon RX 6900 XT` + WARP, IMM32, COM UIA + live `NVDA`)**: Qualified (`E1`–`E4` PASS in Session 1; `#20` 2h wall-clock soak `PARTIAL_PENDING_2H_SOAK`).
> - **Linux `x64` (`wgpu-native v29.0.1.1` + Mesa `llvmpipe`, isolated `weston`/`Xvfb`/Headless, `fcitx5`/`ibus`/`at-spi2`/`orca`)**: Qualified for `VulkanLavapipe` + isolated compositors (`F1`–`F4` PASS); bare-metal physical **`VulkanHardware` GPU remains `BLOCKED`**, WSLg `wayland-0`/`:0` hangs while Windows Session 1 is `Disc`, and `#20` Linux gate is `NON_HW_LLVMPYPE_PARTIAL` + `PENDING_2H_SOAK`.
> - **Web (`Stack 4` `#91`–`#95`, Chromium WebGPU Apple `metal-3` + Canvas 2D)**: Qualified on `origin/implement/spatial92` (`--vein-tree-full` 117 Wasm shards + spatial planes).
> - **`#42` Video Playback Adapter & Mobile (`#23` iOS / `#24` Android)**: Deferred Post-`#21` Optional.

---

## 1. Frozen Toolchain & Dependency Pins (`Blood v0.0.22`)

Every verification gate validates the following immutable source and archive checksums before building:

| Platform / Artifact | Value / SHA-256 |
|---|---|
| Toolchain Version | `blood 0.0.22 (#609f4152, store vintage #97d9c993)` |
| Pinned Git Source Commit (`HEAD`) | `0d07ddcf89721ce27cff19f8a346029fc0f28937` (`0d07ddc`) |
| Pinned `pkg/ui` Tree Object | `7111e3714d6d4dee768ee731dde412490493e1c9` |
| **macOS `arm64`** Archive (`blood-0.0.22-macos-arm64.tar.gz`) | `c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4` |
| **macOS `arm64`** Binary (`toolchain/blood`) & `sysroot.k2` | `ebe937efe9b4639d2767c8978a81a69ca41f9a3b7ffab14624a953df24d551c4` / `a3a0b3f0030d78f3f2c8b5f44d7ee8c0202586e443aa8e42e998e649ab2a5d48` |
| **Windows `x64`** Archive (`blood-0.0.22-windows-x86_64.zip`) | `52292dd17861f8f33edab7b8f395e52487184c5da01c6e2392d2cb2132cfbff` |
| **Linux `x64`** Archive (`blood-0.0.22-linux-x86_64.tar.gz`) | `f2189452575967f00d754e8a9c67dc6a915f9d8e8110b65514dcf52547e20b7b` |
| **Linux `x64`** Binary (`tc/blood`) & `tc/std-store/sysroot.k2` | `00ef5d447d5caaf6ee633e00cf645aeb4904c7fd9f0e381145721d99067bfc88` / `60311d420d7c5e1d833e429e320a613d3bebb85a00a87cb1d710b74d419211af` |

### Isolated Per-Platform Patch Chains

Upstream Blood `pkg/ui` extensions are **never** applied in place to pinned `Blood-v0.0.22/source`. Each gate stages into a disposable `build/` workspace with `.before.sha256` and `.after.sha256` checks. **NEVER mix `stage-mac-*`, `stage-win-*`, and `stage-linux-*` patches into the same staged workspace.**

#### A. Common Portable Base Chain (All Desktop Hosts)
1. `scripts/stage-constraint-flow.sh` -> `patches/blood-v0.0.22-flow.patch` (`6a1e315087835017c2ae98fe4102bceaaba8aaef5c104f3a48207a5a9cf05dbb`)
2. `scripts/stage-overlay-anchors.sh` -> `patches/blood-v0.0.22-anchors.patch` (`00371ebd6ca824d6a27b8b8b4eca1c9ec906e62e8cb5f2b8d9c238ff209a4540`)
3. `scripts/stage-planned-grid.sh` -> `patches/blood-v0.0.22-planned-grid.patch` (`2f0fb9ca1e10ed69e16ca9331e124ee36c1ae0db2a85ecede29dfb823db77f2f`)
4. `scripts/stage-composite-semantics.sh` -> `patches/blood-v0.0.22-composite.patch` (`f16ce8e1b98c774a44645d247e548a8104a9bab02417fb47c84375cf31a41a51`)
5. `scripts/stage-environment.sh`:
   - `patches/blood-v0.0.22-environment.patch` (`3bcf4c61f057da6f49cf126942d715d3c7ef1b41c0a67574fc243f90d232befd`)
   - `patches/blood-v0.0.22-wheel-residual.patch` (`afd4b4d1708adb573ae8a94715676ad6f85560a0b4730b94a89555ee0f802566`)
6. *(Optional for GIF `#43` asset suites)* `scripts/stage-gif-accessors.sh` -> `patches/blood-v0.0.22-gif-accessors.blood` (`90c735e9ff917f83430b573235f4a195cdc85a003c7376f03dbcec9d427f5346`, appended to `pkg/image/gif.blood` with original SHA-256 `89ae34c2887b7977d6d251bf28b9238beb64e364ba0539f15029283563660bd5`)

#### B. macOS Host Chain (`stage-mac-*`)
Apply strictly after the Portable Base Chain:
7. `scripts/stage-mac-receipts.sh` -> `patches/blood-v0.0.22-mac-receipts.patch` (`417d4bcbe73138a8e1449d7556970a499cb6a7cc2e020235dc9492f3fddf12fc`)
8. `scripts/stage-mac-input.sh` -> `patches/blood-v0.0.22-mac-input.patch` (`42367c10d3125921bea28b092baacd18b1f91b5c1482ae5a923e75f58eba5e4d`)
9. `scripts/stage-mac-a11y.sh` -> `patches/blood-v0.0.22-mac-a11y.patch` (`0e11b4141a59f2705c033a7d4c8731086e01ad26f20c66c1d9116c4d9c380295`)

#### C. Windows Host Chain (`stage-win-*`)
Apply strictly after the Portable Base Chain:
7. `scripts/stage-win-host.sh` -> `patches/blood-v0.0.22-win-host.patch` (`31ceaf803165b8de10fb0bc1fc9f83972b1f535c40639b750f45100a56822cbc`)
8. `scripts/stage-win-uia-ime.sh` -> `patches/blood-v0.0.22-win-uia-ime.patch` (`f17321daa0840308e24d9776eaac49e0dcbb1da572dc9d81d76522b95d37d9d5`)

#### D. Linux Host Chain (`stage-linux-*`)
Apply strictly after the Portable Base Chain:
7. `scripts/stage-linux-host.sh` -> `patches/blood-v0.0.22-linux-host.patch` (`b5b59a5075d15dfd3ebb583a8707fcbd58305cc5a7e31028a345ad4256829161`)
8. `scripts/stage-linux-ime-atspi.sh` -> `patches/blood-v0.0.22-linux-ime-atspi.patch` (`4a86ee0e0a87c85c20b9694078e7753196629e97bfdff7c54137e96da04c140a`)
9. *(Optional `#77` Wayland DPI buffer plan)* `scripts/linux-dpi-plan.sh` -> `patches/blood-v0.0.22-linux-dpi-plan.patch` (`fbb1ba1e24c47b43dfb5a2025b3275ea12c98547357724f4d9c3b2e4a93c55f0`) & `...-native.patch` (`1d448052e7bf053a3874bc1080f73beb7ee87b2f433503f6cdbd39ff4f80ca79`)

---

## 2. Fresh Local Staging & Portability Verification

### A. Common Portability Guard (All Hosts)
`engine/*.blood` must remain 100% host-agnostic:
```bash
! grep -rnE 'ui\.Window|ui\.WindowHost|MacReceiptHost|WinReceiptHost|LinuxHost|vein_host_mac|vein_host_win|vein_host_linux|blood_mac_|blood_ui_win_|blood_linux_' engine/*.blood
```

### B. macOS `arm64` Staging
```bash
cd "<PIN>"
shasum -a 256 -c SHA256SUMS.txt --ignore-missing
test "$(git -C source rev-parse HEAD)" = "0d07ddcf89721ce27cff19f8a346029fc0f28937"
test "$(git -C source rev-parse 0d07ddcf89721ce27cff19f8a346029fc0f28937:pkg/ui)" = "7111e3714d6d4dee768ee731dde412490493e1c9"

cd /path/to/vein-ui
out=$(mktemp -d build/rc-mac.XXXXXX)
mkdir -p "$out/toolchain" "$out/ws"
tar -xzf "<PIN>/blood-0.0.22-macos-arm64.tar.gz" -C "$out/toolchain"
test "$(shasum -a 256 "$out/toolchain/blood" | awk '{print $1}')" = "ebe937efe9b4639d2767c8978a81a69ca41f9a3b7ffab14624a953df24d551c4"
test "$(shasum -a 256 "$out/toolchain/std-store/sysroot.k2" | awk '{print $1}')" = "a3a0b3f0030d78f3f2c8b5f44d7ee8c0202586e443aa8e42e998e649ab2a5d48"

git -C "<PIN>/source" archive 0d07ddcf89721ce27cff19f8a346029fc0f28937 pkg/ui pkg/abi pkg/verify | tar -xf - -C "$out/ws"
for s in constraint-flow overlay-anchors planned-grid composite-semantics environment mac-receipts mac-input mac-a11y; do
    "scripts/stage-${s}.sh" "$out/ws"
done
cp -R engine host_mac "$out/ws/"
```

### C. Windows `x64` & Linux `x64` Staging
- **Windows (`formd-win`)**: Each `scripts\win-*.ps1` verifies `HEAD == 0d07ddcf...`, `pkg/ui == 7111e371...`, extracts `pkg/ui pkg/abi pkg/verify` via `git archive` into a disposable `$Work\build\win-*-<timestamp>\ws`, applies `flow`, `anchors`, `planned-grid`, `composite`, `environment`, `wheel-residual`, `win-host`, `win-uia-ime` with `.before.sha256`/`.after.sha256` verification, and copies `engine` + `host_win`.
- **Linux (`formd-wsl`)**: Each `scripts/linux-*.sh` verifies `blood-0.0.22-linux-x86_64.tar.gz` (`f2189452...`), `tc/blood`, `sysroot.k2`, `HEAD`, and `pkg/ui`, extracts into `build/linux-*.XXXXXX/ws`, applies the 6 portable base patches + `stage-linux-host.sh` + `stage-linux-ime-atspi.sh`, and copies `engine` + `host_linux`.

External consumers must set `BLOOD_NO_VERDICT_CACHE=1` during qualification builds so cached verdicts never mask compiler or patch changes.

---

## 3. Deterministic Replay & Gate Execution

### A. Portable & macOS `arm64` Gates
```bash
# Portable engine & asset regression suite (works on Mac / Linux)
bash scripts/identity.sh "<PIN>"
bash scripts/composite-semantics.sh "<PIN>"
bash scripts/environment.sh "<PIN>"

# Mac native engine spine & rendering (#27, #6/#7/#12, #8/#9/#16, #13, #17, #18, #19, #40/#41/#43, #56)
bash scripts/mac-receipts.sh "<PIN>"
bash scripts/geometry-input.sh "<PIN>"
bash scripts/focus-modal.sh "<PIN>"
bash scripts/text-ime.sh "<PIN>"
bash scripts/pacing-motion.sh "<PIN>"
bash scripts/mac-a11y.sh "<PIN>"
bash scripts/resource-lifetime.sh "<PIN>"
bash scripts/mac-inspector.sh "<PIN>"
bash scripts/render-replay.sh "<PIN>"
bash scripts/text-quality.sh "<PIN>"
bash scripts/render-parity.sh "<PIN>"
bash scripts/framework-exam-native.sh "<PIN>"

# Mac #20 Resource & Latency Gate (100 NSWindow cycles + 15s default soak; pass --soak-seconds 7200 for full 2h soak)
bash scripts/desktop-gate.sh "<PIN>"
bash scripts/desktop-gate.sh "<PIN>" --soak-seconds 7200
```

### B. Windows `x64` D3D12 Gates (`formd-win`, interactive Session 1 for GUI/NVDA)
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\win-host.ps1 -Pin C:\Users\tiany\vein-pin -Work C:\Users\tiany\vein-work-e1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\win-ime-uia.ps1 -Pin C:\Users\tiany\vein-pin -Work C:\Users\tiany\vein-work-e2
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\win-gate.ps1 -Pin C:\Users\tiany\vein-pin -Work C:\Users\tiany\vein-work-e2
# Full 2-hour Windows wall-clock soak:
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\win-gate.ps1 -Pin C:\Users\tiany\vein-pin -Work C:\Users\tiany\vein-work-e2 -SoakSeconds 7200
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\win-rendering.ps1 -Pin C:\Users\tiany\vein-pin -Work C:\Users\tiany\vein-work-e3
powershell -NoProfile -ExecutionPolicy Bypass -File scripts\framework-exam-win.ps1 -Pin C:\Users\tiany\vein-pin -Work C:\Users\tiany\vein-work-e4
```

### C. Linux `x64` (`formd-wsl`, isolated `weston` / `Xvfb` + `llvmpipe`)
```bash
BLOOD_CC=/usr/local/bin/clang-23 BLOOD_TEST_TIMEOUT_MS=240000 bash scripts/linux-host.sh ~/vein-pin
BLOOD_CC=/usr/local/bin/clang-23 BLOOD_TEST_TIMEOUT_MS=240000 bash scripts/linux-ime-atspi.sh ~/vein-pin
BLOOD_CC=/usr/local/bin/clang-23 BLOOD_TEST_TIMEOUT_MS=240000 bash scripts/linux-gate.sh ~/vein-pin
# Full 2-hour Linux wall-clock soak:
BLOOD_CC=/usr/local/bin/clang-23 BLOOD_TEST_TIMEOUT_MS=240000 bash scripts/linux-gate.sh ~/vein-pin --soak-seconds 7200
BLOOD_CC=/usr/local/bin/clang-23 BLOOD_TEST_TIMEOUT_MS=240000 bash scripts/linux-rendering.sh ~/vein-pin
BLOOD_CC=/usr/local/bin/clang-23 BLOOD_TEST_TIMEOUT_MS=240000 bash scripts/framework-exam-linux.sh ~/vein-pin
```

Clean disposable staging artifacts afterward without touching tracked repository files:
```bash
rm -rf build/
```

---

## 4. Exact Rollback Procedure

### A. Rollback Staged Toolchain / Patch Workspace
Because `Blood-v0.0.22/source` is never modified in place, staged patch rollback is immediate and deterministic:
1. Discard the disposable staged workspace and caches (`build/` on Mac/Linux, `C:\Users\tiany\vein-work-e*\build` on Windows):
   ```bash
   rm -rf build/
   ```
2. If reversing a single patch inside an existing staged workspace `$ws`, apply `git apply -R` in exact **LIFO** order of that platform's chain and verify `.before.sha256`:
   ```bash
   cd "$ws"
   # Example (macOS top patch):
   git apply -R /path/to/vein-ui/patches/blood-v0.0.22-mac-a11y.patch
   shasum -a 256 -c /path/to/vein-ui/patches/blood-v0.0.22-mac-a11y.before.sha256
   # Example (Windows top patch):
   git apply -R /path/to/vein-ui/patches/blood-v0.0.22-win-uia-ime.patch
   sha256sum -c /path/to/vein-ui/patches/blood-v0.0.22-win-uia-ime.before.sha256
   # Example (Linux top patch):
   git apply -R /path/to/vein-ui/patches/blood-v0.0.22-linux-ime-atspi.patch
   sha256sum -c /path/to/vein-ui/patches/blood-v0.0.22-linux-ime-atspi.before.sha256
   ```
3. Re-extract a clean toolchain and `std-store` from the pinned archive (`c25990eff...` / `52292dd1...` / `f2189452...`) with `BLOOD_NO_VERDICT_CACHE=1` and fresh `BLOOD_OBJ_CACHE` / `BLOOD_PKG_CACHE` directories.

### B. Rollback Vein Engine / Host Changes in Git
To roll back to a prior verified milestone commit:
```bash
# Option 1: Non-destructive revert commit on a release branch
git revert --no-commit <bad_commit_range>
git commit -m "revert: roll back vein-ui to verified pin"

# Option 2: Reset an unreleased staging branch to prior verified SHA
git reset --hard <prior_verified_sha>
rm -rf build/

# Re-verify portable & host invariants after rollback
bash scripts/identity.sh "<PIN>"
```

### C. Consumer Package Pin Downgrade
1. Restore the consumer's `workspace.blood` / dependency lock to the previous `vein_ui_engine` (`engine/package.blood`) and host (`host_mac/`, `host_win/`, `host_linux/`) commit SHA.
2. Delete the consumer's `BLOOD_OBJ_CACHE`, `BLOOD_PKG_CACHE`, and `--db` query database directories before rebuilding with `BLOOD_NO_VERDICT_CACHE=1`.
3. Re-run `scripts/identity.sh "<PIN>"` and `scripts/render-replay.sh "<PIN>"` (plus the target host's `win-host.ps1` / `linux-host.sh` gate) to confirm deterministic replay equivalence after downgrade.
