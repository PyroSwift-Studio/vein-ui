# Windows composition swapchain present witness probe (#20)

**Source-only, diagnostic; native execution pending.** This standalone fixture uses
a temporary owned Win32 window, D3D12 direct command queue, two-buffer
flip-sequential composition swapchain and DirectComposition visual. It does not
modify Blood's pinned patch or Vein's production ABI, and cannot qualify #20.
It deliberately submits four sequential colored frames, measures GPU fence
completion separately, and polls statistics at 20 ms intervals (at most 100
samples per frame). This tests API availability and matching, not frame pacing.

Build from an existing x64 Visual Studio Developer Command Prompt, in a
disposable directory (no package installation needed):

```powershell
cl /nologo /W4 /EHsc /std:c++17 /Fe:dxgi_present_probe.exe <repo>\fixtures\win-rendering\dxgi_present_probe.cpp d3d12.lib dxgi.lib dcomp.lib dwmapi.lib user32.lib
```

Run from a PowerShell session on an interactive Windows desktop when it is free.
A 20-second outer watchdog covers a blocked driver/Present call. It retires only
the owned probe process, retaining raw stderr/stdout; no scheduled task or
cross-session fallback.

```powershell
$p = Start-Process -FilePath (Resolve-Path .\dxgi_present_probe.exe) -PassThru -RedirectStandardOutput probe.stdout.log -RedirectStandardError probe.stderr.log
try {
    if (-not $p.WaitForExit(20000)) { throw "probe timeout" }
    if ($p.ExitCode -ne 0) { throw "probe exit $($p.ExitCode)" }
} finally {
    if (-not $p.HasExited) {
        $p.Kill()
        if (-not $p.WaitForExit(5000)) { throw "owned probe did not exit" }
    }
    $p.Dispose()
}
python <repo>\fixtures\win-rendering\verify_dxgi_present_probe.py probe.stdout.log
```

Expected classifications:
- `EXACT_STATS_MATCH`: the submitted present ID advanced exactly once;
  statistics identify that ID in the same probe epoch, with a nonzero increasing
  refresh counter and a plausible scheduler QPC sample after submission. This
  is an OS diagnostic observation, not proof of photon/scanout or production UI
  authority. The raw witness can be correlated with physical display tests later.
- `UNKNOWN`: occlusion/non-S_OK submission, unavailable/disjoint stats, count
  not advancing exactly once, missing/stale/overshot ID, or unusable QPC/refresh.
  No inference that earlier frames displayed just because a newer ID appears.
- Remote or software matches are explicitly labeled diagnostic only.

The verifier requires exact epoch/serial ordering, one fence witness per
submission, at least one bounded statistics record, and complete transcript.
Any missing/duplicated/foreign receipt or malformed field fails parsing.
`physical_qualification` is always false. Native success means only this probe
ran, not that all its submissions were observed. Keep raw logs.

Run portable negative tests (no GPU, no native host):

```
cd fixtures/win-rendering
python -m unittest -v test_verify_dxgi_present_probe.py
```

If real composition-chain statistics are unsupported/unreliable, retain Unknown
and investigate a separately scoped presentation-manager path rather than invent
timestamps or relabeling a GPU fence. A production follow-up must retain GPU
resource ownership independently, bound unresolved presentation receipts,
invalidate affected displayed authority on ambiguous replacement, and verify
device/layer/swapchain/viewport generations and exact pending stamps.

Microsoft references:
- [DXGI flip model (present ID and frame statistic matching)](https://learn.microsoft.com/en-us/windows/win32/direct3ddxgi/dxgi-flip-model)
- [CreateSwapChainForComposition](https://learn.microsoft.com/en-us/windows/win32/api/dxgi1_2/nf-dxgi1_2-idxgifactory2-createswapchainforcomposition)
- [GetFrameStatistics](https://learn.microsoft.com/en-us/windows/win32/api/dxgi/nf-dxgi-idxgiswapchain-getframestatistics)
- [DXGI_FRAME_STATISTICS (scheduler/QPC timing)](https://learn.microsoft.com/en-us/windows/win32/api/dxgi/ns-dxgi-dxgi_frame_statistics)
- [DComp commit completion is not a display witness](https://learn.microsoft.com/en-us/windows/win32/api/dcomp/nf-dcomp-idcompositiondevice-waitforcommitcompletion)

## Actual-chain comparison

The default no-argument experiment is unchanged (two buffers, sequential, plain,
opaque). For one bounded four-case matrix use the following flags, always with
three buffers, premultiplied alpha and the same attached DComp visual:

- `discard plain`
- `discard waitable`
- `sequential plain`
- `sequential waitable`

The optional third argument `flush` adds one diagnostic DwmFlush after each
completed GPU fence, before statistics observation. Use it for one additional
discard/waitable case or where the zero-statistics path is observed. It does not
prove a displayed frame. Link `dwmapi.lib` in addition to the original SDK libs.

Each matrix case logs requested creation status, resolved GetDesc1 settings,
waitable handle validity and successful visual SetContent/SetRoot/Commit plus
WaitForCommitCompletion to stderr. Creation failure or mismatched resolved
configuration is Unsupported, with no hidden fallback. Frame records remain the
same strict verifier format on stdout; run the existing verifier separately for
each successful complete transcript. The external owned watchdog must bound
each case (15 seconds) even if a DXGI or DComp call blocks.

The chain-only probe cannot qualify actual production host UI or physical scanout.
