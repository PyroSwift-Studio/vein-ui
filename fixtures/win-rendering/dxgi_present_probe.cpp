// Diagnostic only: one owned D3D12/DComp composition swapchain, no Vein ABI change.
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <d3d12.h>
#include <dxgi1_4.h>
#include <dcomp.h>
#include <wrl/client.h>
#include <cstdio>
#include <cstdint>

using Microsoft::WRL::ComPtr;
static bool check(HRESULT hr, const char* step) {
    if (hr == S_OK) return true;
    std::fprintf(stderr, "%s hr=0x%08lx\n", step, static_cast<unsigned long>(hr));
    return false;
}
#define REQUIRE(call) do { if (!check((call), #call)) return 2; } while (0)

static LRESULT CALLBACK wndproc(HWND hwnd, UINT msg, WPARAM w, LPARAM l) {
    if (msg == WM_CLOSE) { DestroyWindow(hwnd); return 0; }
    if (msg == WM_DESTROY) { PostQuitMessage(0); return 0; }
    return DefWindowProcW(hwnd, msg, w, l);
}
static bool pump() {
    MSG m{};
    while (PeekMessageW(&m, nullptr, 0, 0, PM_REMOVE)) {
        if (m.message == WM_QUIT) return false;
        TranslateMessage(&m); DispatchMessageW(&m);
    }
    return true;
}
static long long qpc() {
    LARGE_INTEGER n{}; QueryPerformanceCounter(&n); return n.QuadPart;
}
struct OwnedWindow { HWND h{}; ~OwnedWindow() { if (h && IsWindow(h)) DestroyWindow(h); } };
struct OwnedEvent { HANDLE h{}; ~OwnedEvent() { if (h) CloseHandle(h); } };

int main() {
    // Deliberately visible, sequential diagnostic. Never qualify physical scanout.
    std::setvbuf(stdout, nullptr, _IONBF, 0);
    LARGE_INTEGER freq{};
    if (!QueryPerformanceFrequency(&freq) || freq.QuadPart <= 0) return 2;
    WNDCLASSW wc{}; wc.lpfnWndProc = wndproc; wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = L"VeinDxgiWitnessProbe";
    if (!RegisterClassW(&wc)) return 2;
    OwnedWindow window{CreateWindowW(wc.lpszClassName, L"Vein DXGI witness probe (temporary)",
        WS_OVERLAPPEDWINDOW | WS_VISIBLE, CW_USEDEFAULT, CW_USEDEFAULT, 400, 300,
        nullptr, nullptr, wc.hInstance, nullptr)};
    if (!window.h) return 2;
    ShowWindow(window.h, SW_SHOWNORMAL);
    ComPtr<IDXGIFactory4> factory;
    REQUIRE(CreateDXGIFactory1(IID_PPV_ARGS(&factory)));
    ComPtr<ID3D12Device> device;
    REQUIRE(D3D12CreateDevice(nullptr, D3D_FEATURE_LEVEL_11_0, IID_PPV_ARGS(&device)));
    ComPtr<IDXGIAdapter1> adapter;
    REQUIRE(factory->EnumAdapterByLuid(device->GetAdapterLuid(), IID_PPV_ARGS(&adapter)));
    DXGI_ADAPTER_DESC1 ad{};
    REQUIRE(adapter->GetDesc1(&ad));
    std::printf("PROBE remote=%d software=%d vendor=%u device=%u qpc_freq=%lld\n",
        GetSystemMetrics(SM_REMOTESESSION) != 0, (ad.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) != 0,
        ad.VendorId, ad.DeviceId, freq.QuadPart);

    D3D12_COMMAND_QUEUE_DESC qd{}; qd.Type = D3D12_COMMAND_LIST_TYPE_DIRECT;
    ComPtr<ID3D12CommandQueue> queue;
    REQUIRE(device->CreateCommandQueue(&qd, IID_PPV_ARGS(&queue)));
    DXGI_SWAP_CHAIN_DESC1 sd{};
    sd.Width = 320; sd.Height = 240; sd.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
    sd.SampleDesc.Count = 1; sd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    sd.BufferCount = 2; sd.Scaling = DXGI_SCALING_STRETCH;
    sd.SwapEffect = DXGI_SWAP_EFFECT_FLIP_SEQUENTIAL; sd.AlphaMode = DXGI_ALPHA_MODE_IGNORE;
    ComPtr<IDXGISwapChain1> sc1;
    REQUIRE(factory->CreateSwapChainForComposition(queue.Get(), &sd, nullptr, &sc1));
    ComPtr<IDXGISwapChain3> sc;
    REQUIRE(sc1.As(&sc));
    ComPtr<IDCompositionDevice> composition;
    REQUIRE(DCompositionCreateDevice(nullptr, IID_PPV_ARGS(&composition)));
    ComPtr<IDCompositionTarget> target;
    ComPtr<IDCompositionVisual> visual;
    REQUIRE(composition->CreateTargetForHwnd(window.h, TRUE, &target));
    REQUIRE(composition->CreateVisual(&visual));
    REQUIRE(visual->SetContent(sc.Get()));
    REQUIRE(target->SetRoot(visual.Get()));
    REQUIRE(composition->Commit());

    D3D12_DESCRIPTOR_HEAP_DESC hd{}; hd.Type = D3D12_DESCRIPTOR_HEAP_TYPE_RTV; hd.NumDescriptors = 2;
    ComPtr<ID3D12DescriptorHeap> heap;
    REQUIRE(device->CreateDescriptorHeap(&hd, IID_PPV_ARGS(&heap)));
    D3D12_CPU_DESCRIPTOR_HANDLE rtv[2];
    ComPtr<ID3D12Resource> buffers[2];
    auto handle = heap->GetCPUDescriptorHandleForHeapStart();
    for (UINT i = 0; i < 2; ++i) {
        REQUIRE(sc->GetBuffer(i, IID_PPV_ARGS(&buffers[i])));
        rtv[i] = handle;
        device->CreateRenderTargetView(buffers[i].Get(), nullptr, handle);
        handle.ptr += device->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_RTV);
    }
    ComPtr<ID3D12CommandAllocator> allocator;
    ComPtr<ID3D12GraphicsCommandList> cmd;
    REQUIRE(device->CreateCommandAllocator(qd.Type, IID_PPV_ARGS(&allocator)));
    REQUIRE(device->CreateCommandList(0, qd.Type, allocator.Get(), nullptr, IID_PPV_ARGS(&cmd)));
    REQUIRE(cmd->Close());
    ComPtr<ID3D12Fence> fence;
    REQUIRE(device->CreateFence(0, D3D12_FENCE_FLAG_NONE, IID_PPV_ARGS(&fence)));
    OwnedEvent done{CreateEventW(nullptr, FALSE, FALSE, nullptr)};
    if (!done.h) return 2;

    // Baseline statistics may return DISJOINT on first call. Log raw evidence.
    DXGI_FRAME_STATISTICS baseline{};
    HRESULT baseline_hr = sc->GetFrameStatistics(&baseline);
    std::printf("BASE hr=%08lx id=%u refresh=%u sync_refresh=%u qpc=%lld\n",
        static_cast<unsigned long>(baseline_hr), baseline.PresentCount, baseline.PresentRefreshCount,
        baseline.SyncRefreshCount, baseline.SyncQPCTime.QuadPart);
    for (UINT serial = 1; serial <= 4; ++serial) {
        if (!pump()) return 3;
        REQUIRE(allocator->Reset()); REQUIRE(cmd->Reset(allocator.Get(), nullptr));
        UINT index = sc->GetCurrentBackBufferIndex();
        if (index >= 2) return 2;
        D3D12_RESOURCE_BARRIER barrier{}; barrier.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
        barrier.Transition.pResource = buffers[index].Get();
        barrier.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
        barrier.Transition.StateBefore = D3D12_RESOURCE_STATE_PRESENT;
        barrier.Transition.StateAfter = D3D12_RESOURCE_STATE_RENDER_TARGET;
        cmd->ResourceBarrier(1, &barrier);
        const float color[4]{serial & 1 ? 0.2f : 0.8f, 0.3f, 0.5f, 1.0f};
        cmd->ClearRenderTargetView(rtv[index], color, 0, nullptr);
        barrier.Transition.StateBefore = D3D12_RESOURCE_STATE_RENDER_TARGET;
        barrier.Transition.StateAfter = D3D12_RESOURCE_STATE_PRESENT;
        cmd->ResourceBarrier(1, &barrier);
        REQUIRE(cmd->Close());
        ID3D12CommandList* lists[]{cmd.Get()};
        UINT before = 0, after = 0;
        HRESULT before_hr = sc->GetLastPresentCount(&before);
        queue->ExecuteCommandLists(1, lists);
        long long submitted = qpc();
        HRESULT present_hr = sc->Present(1, 0);
        HRESULT after_hr = sc->GetLastPresentCount(&after);
        std::printf("SUBMIT epoch=1 serial=%u before_hr=%08lx before=%u present_hr=%08lx after_hr=%08lx after=%u qpc=%lld\n",
            serial, static_cast<unsigned long>(before_hr), before, static_cast<unsigned long>(present_hr),
            static_cast<unsigned long>(after_hr), after, submitted);
        REQUIRE(queue->Signal(fence.Get(), serial));
        REQUIRE(fence->SetEventOnCompletion(serial, done.h));
        if (WaitForSingleObject(done.h, 2000) != WAIT_OBJECT_0 || fence->GetCompletedValue() == UINT64_MAX) return 3;
        std::printf("FENCE epoch=1 serial=%u qpc=%lld\n", serial, qpc());
        // Sleep-backed sampling, at most two seconds; never use fence as a presentation receipt.
        for (unsigned sample = 0; sample < 100; ++sample) {
            if (!pump()) return 3;
            DXGI_FRAME_STATISTICS stats{};
            HRESULT hr = sc->GetFrameStatistics(&stats);
            long long observed = qpc();
            std::printf("STAT epoch=1 serial=%u hr=%08lx id=%u refresh=%u sync_refresh=%u qpc=%lld observed=%lld\n",
                serial, static_cast<unsigned long>(hr), stats.PresentCount,
                stats.PresentRefreshCount, stats.SyncRefreshCount, stats.SyncQPCTime.QuadPart, observed);
            if (present_hr != S_OK || before_hr != S_OK || after_hr != S_OK ||
                (hr == S_OK && stats.PresentCount >= after) ||
                (FAILED(hr) && hr != DXGI_ERROR_FRAME_STATISTICS_DISJOINT)) break;
            Sleep(20);
        }
        std::printf("END epoch=1 serial=%u\n", serial);
    }
    std::puts("PROBE_END");
    return 0;
}
