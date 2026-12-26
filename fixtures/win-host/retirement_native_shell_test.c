/* Source-only owned hidden WARP HWND/DComp shell fixture.
 * Future SDK compile/link must use all four diagnostic macros. A native
 * windowed fixture run requires separate approval; no product host route. */
#if !defined(UI_WIN_TEST) || !defined(UI_WIN_RETIREMENT_HEADLESS_TEST) || !defined(UI_WIN_RETIREMENT_FAULT_TEST) || !defined(UI_WIN_RETIREMENT_SHELL_TEST)
#error retirement_native_shell_test requires all four diagnostic macros
#endif
#include <windows.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include "retirement_shell.h"

static bool partial_close(bool hwnd_only) {
    uint64_t host=ui_win_test_retirement_shell_open(true,hwnd_only);
    if (host) { (void)ui_win_test_retirement_shell_close(host);return false; }
    if (ui_win_test_retirement_shell_close_status()!=UI_WIN_SHELL_CLOSE_DEFERRED) return false;
    uint32_t bits=ui_win_test_retirement_shell_close_snapshot();
    /* Exact whole root, uncertain local upload pair, original live STA,
     * marked HWND. DComp branch must also have actual three DComp refs. */
    bool custody=(bits&47u)==47u && ((bits&16u)!=0u)==!hwnd_only;
    UiWinShellCloseStatus status=ui_win_test_retirement_shell_release_hold();
    if (status==UI_WIN_SHELL_CLOSE_DEFERRED)
        status=ui_win_test_retirement_shell_close_status();
    /* Release hold only; this cannot fabricate GPU retirement or removal. */
    return custody && status==UI_WIN_SHELL_CLOSE_RETIRED &&
        ui_win_test_retirement_shell_close_snapshot()==0u;
}
int main(void) {
    if (!partial_close(true)) { puts("HWND_PARTIAL_CUSTODY_NO_GO");return 1; }
    puts("HWND_PARTIAL_CUSTODY_OK");
    if (!partial_close(false)) { puts("DCOMP_PARTIAL_CUSTODY_NO_GO");return 2; }
    puts("DCOMP_PARTIAL_CUSTODY_OK");
    uint64_t host=ui_win_test_retirement_shell_open(false,true);
    if (!host) { puts("READY_SHELL_OPEN_NO_GO");return 3; }
    UiWinShellCloseStatus status=ui_win_test_retirement_shell_close(host);
    if (status==UI_WIN_SHELL_CLOSE_DEFERRED) status=ui_win_test_retirement_shell_close_status();
    if (status!=UI_WIN_SHELL_CLOSE_RETIRED || ui_win_test_retirement_shell_close_snapshot()!=0u) {
        puts("EXACT_READY_SHELL_CLOSE_NO_GO");return 4;
    }
    puts("EXACT_READY_SHELL_CLOSE_ACK_OK");
    return 0;
}
