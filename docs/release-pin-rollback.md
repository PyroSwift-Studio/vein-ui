# Vein UI Release Pin, Replay & Rollback Guide (`#21` Partial Mac RC)

This document defines the exact reproducible toolchain pin, fresh local staging verification, deterministic replay commands, and rollback procedure for the **Partial Mac arm64 RC** (`#21`).

> **Scope Notice**: Only **macOS arm64 (Apple Silicon, Metal)** is qualified on this host. Windows x64 D3D12 (`#3`, `#10`, `#14`) and Linux Wayland/X11 Vulkan (`#4`, `#11`, `#15`) remain `BLOCKED` (no physical hosts), and Web/iOS/Android (`#22`–`#24`) are deferred post-RC optional.

---

## 1. Frozen Toolchain & Dependency Pin (`Blood v0.0.22`)

Every native and portable verification gate validates the following immutable checksums before building:

| Artifact | Value / SHA-256 |
|---|---|
| Toolchain Version | `blood 0.0.22 (#609f4152, store vintage #97d9c993)` |
| Release Archive (`blood-0.0.22-macos-arm64.tar.gz`) | `c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4` |
| `SHA256SUMS.txt` entry verified | `c25990eff1787df0a1be04a66173f5f46c32d0c9c90766ec3b28a70d6f17d5c4  blood-0.0.22-macos-arm64.tar.gz` |
| Compiler Binary (`toolchain/blood`) | `ebe937efe9b4639d2767c8978a81a69ca41f9a3b7ffab14624a953df24d551c4` |
| Standard Store (`std-store/sysroot.k2`) | `a3a0b3f0030d78f3f2c8b5f44d7ee8c0202586e443aa8e42e998e649ab2a5d48` |
| Pinned Git Source Commit (`HEAD`) | `0d07ddcf89721ce27cff19f8a346029fc0f28937` (`0d07ddc`) |
| Pinned `pkg/ui` Tree Object | `7111e3714d6d4dee768ee731dde412490493e1c9` |

### Staged Patch Chain Order & SHA-256 Checksums

Upstream Blood `pkg/ui` extensions are **never** applied in place to the pinned `Blood-v0.0.22/source` checkout. They are staged strictly in order into a disposable `build/<gate>.XXXXXX/ws` directory, with `.before.sha256` and `.after.sha256` verified at every step:

1. `scripts/stage-constraint-flow.sh` -> `patches/blood-v0.0.22-flow.patch` (`6a1e315087835017c2ae98fe4102bceaaba8aaef5c104f3a48207a5a9cf05dbb`)
2. `scripts/stage-overlay-anchors.sh` -> `patches/blood-v0.0.22-anchors.patch` (`00371ebd6ca824d6a27b8b8b4eca1c9ec906e62e8cb5f2b8d9c238ff209a4540`)
3. `scripts/stage-planned-grid.sh` -> `patches/blood-v0.0.22-planned-grid.patch` (`2f0fb9ca1e10ed69e16ca9331e124ee36c1ae0db2a85ecede29dfb823db77f2f`)
4. `scripts/stage-composite-semantics.sh` -> `patches/blood-v0.0.22-composite.patch` (`f16ce8e1b98c774a44645d247e548a8104a9bab02417fb47c84375cf31a41a51`)
5. `scripts/stage-environment.sh`:
   - `patches/blood-v0.0.22-environment.patch` (`3bcf4c61f057da6f49cf126942d715d3c7ef1b41c0a67574fc243f90d232befd`)
   - `patches/blood-v0.0.22-wheel-residual.patch` (`afd4b4d1708adb573ae8a94715676ad6f85560a0b4730b94a89555ee0f802566`)
6. `scripts/stage-mac-receipts.sh` -> `patches/blood-v0.0.22-mac-receipts.patch` (`417d4bcbe73138a8e1449d7556970a499cb6a7cc2e020235dc9492f3fddf12fc`)
7. `scripts/stage-mac-input.sh` -> `patches/blood-v0.0.22-mac-input.patch` (`debe70f13afd40b0320bf520f0c090135a05f20e7421153433532fcd7124b477`)
8. `scripts/stage-mac-a11y.sh` -> `patches/blood-v0.0.22-mac-a11y.patch` (`0e11b4141a59f2705c033a7d4c8731086e01ad26f20c66c1d9116c4d9c380295`) *(required when building Mac accessibility fixtures)*

---

## 2. Fresh Local Install & Staging Verification

Run the following on a clean `arm64` Mac (`macOS >= 26`, Xcode `clang` C23/ObjC ARC) with a verified local Blood `v0.0.22` pin directory `<PIN>`:

```bash
# 1. Verify pin integrity independently
cd "<PIN>"
shasum -a 256 -c SHA256SUMS.txt --ignore-missing
test "$(git -C source rev-parse HEAD)" = "0d07ddcf89721ce27cff19f8a346029fc0f28937"
test "$(git -C source rev-parse 0d07ddcf89721ce27cff19f8a346029fc0f28937:pkg/ui)" = "7111e3714d6d4dee768ee731dde412490493e1c9"

# 2. Verify fresh staged workspace build + portability guard
cd /path/to/vein-ui
! grep -rnE 'ui\.Window|ui\.WindowHost|MacReceiptHost|vein_host_mac|blood_mac_' engine/*.blood

# 3. Extract & stage a fresh isolated workspace in build/
out=$(mktemp -d build/rc-verify.XXXXXX)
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

External consumers importing `vein_ui_engine` (`engine/package.blood`) and `vein_host_mac` (`host_mac/package.blood`) must:
- Keep `engine/*.blood` isolated from any product/component kit (`vein_ui_engine` depends solely on `ui`).
- Set `BLOOD_STD_STORE="$out/toolchain/std-store"` and `BLOOD_NO_VERDICT_CACHE=1` during qualification builds so cached verdicts never mask compiler or patch changes.

---

## 3. Deterministic Replay & Gate Execution

Run the full Mac RC verification sequence from the repository root:

```bash
# Core identity & negative compile-time linearity tests
bash scripts/identity.sh "<PIN>"

# Mac native engine spine (#27, #6/#7/#12, #8/#9/#16, #13, #17, #18)
bash scripts/mac-receipts.sh "<PIN>"
bash scripts/geometry-input.sh "<PIN>"
bash scripts/focus-modal.sh "<PIN>"
bash scripts/text-ime.sh "<PIN>"
bash scripts/pacing-motion.sh "<PIN>"
bash scripts/mac-a11y.sh "<PIN>"
bash scripts/resource-lifetime.sh "<PIN>"
bash scripts/mac-inspector.sh "<PIN>"

# Agent-verifiable contract & offscreen Metal replay (#19)
bash scripts/render-replay.sh "<PIN>"

# Desktop resource & latency gate (#20 Mac lane: 100 NSWindow cycles + 15s default soak)
bash scripts/desktop-gate.sh "<PIN>"

# Full 2-hour wall-clock soak required to close #20 Mac soak completely:
bash scripts/desktop-gate.sh "<PIN>" --soak-seconds 7200
```

Clean disposable staging artifacts afterward without touching tracked repository files:

```bash
rm -rf build/
```

---

## 4. Exact Rollback Procedure

### A. Rollback Staged Toolchain / Patch Workspace
Because `Blood-v0.0.22/source` is never modified in place, staged patch rollback is immediate and deterministic:
1. Discard the disposable staged workspace and caches:
   ```bash
   rm -rf build/
   ```
2. If reversing a single patch inside an existing staged workspace `$ws`, apply the patch in reverse in exact LIFO order and re-verify `.before.sha256`:
   ```bash
   cd "$ws"
   git apply -R /path/to/vein-ui/patches/blood-v0.0.22-mac-a11y.patch
   shasum -a 256 -c /path/to/vein-ui/patches/blood-v0.0.22-mac-a11y.before.sha256
   ```
3. Re-extract a clean toolchain and std-store from the pinned archive (`c25990eff...`) with `BLOOD_NO_VERDICT_CACHE=1` and fresh `BLOOD_OBJ_CACHE` / `BLOOD_PKG_CACHE` directories so no stale compiled objects remain.

### B. Rollback Vein Engine / Host Changes in Git
To roll back to a prior verified commit (for example, pre-A5 `implement/engine-13-17-18-mac` at `74cd04b`, or pre-A4 `228ce29`, or `main` at `68d30bf`):
```bash
# Option 1: Non-destructive revert commit on a release branch
git revert --no-commit <bad_commit_range>
git commit -m "revert: roll back vein-ui to verified pin"

# Option 2: Reset an unreleased staging branch to prior verified tag/commit
git reset --hard <prior_verified_sha>
rm -rf build/

# Re-verify portable & Mac native invariants after rollback
bash scripts/identity.sh "<PIN>"
bash scripts/mac-inspector.sh "<PIN>"
```

### C. Consumer Package Pin Downgrade
1. Restore the consumer's `workspace.blood` / dependency lock to the previous `vein_ui_engine` (`engine/package.blood`) and `vein_host_mac` (`host_mac/package.blood`) commit SHA.
2. Delete the consumer's `BLOOD_OBJ_CACHE`, `BLOOD_PKG_CACHE`, and `--db` query database directories before rebuilding with `BLOOD_NO_VERDICT_CACHE=1`.
3. Re-run `scripts/identity.sh "<PIN>"` and `scripts/render-replay.sh "<PIN>"` to confirm deterministic replay equivalence after downgrade.
