/* Private, source-only actual renderer admission fixture. No live input,
 * swapchain presentation, images or product route. Running the hidden
 * shell requires separately approved native test scope. */
#if !defined(UI_WIN_TEST) || !defined(UI_WIN_RETIREMENT_HEADLESS_TEST) || !defined(UI_WIN_RETIREMENT_FAULT_TEST) || !defined(UI_WIN_RETIREMENT_SHELL_TEST)
#error retirement_native_frame_test requires all four diagnostic macros
#endif
#include <windows.h>
#include <stdio.h>
#include "retirement_shell.h"
#include "ui_host_abi.h"
#define CHECK(x) do { if (!(x)) { printf("FRAME_FAIL_LINE=%d\n",__LINE__);return 1; } } while(0)
int main(void) {
    uint64_t host=ui_win_test_retirement_shell_open(false,true);
    CHECK(host);
    UiWinFrameKey a,b;
    UiWinFrameReceipt receipt;
    CHECK(blood_ui_close(host)==UI_CLOSE_WRONG_THREAD);
    CHECK(ui_win_test_frame_reserve(host,42u,1u,&a));
    CHECK(blood_ui_close(host)==UI_CLOSE_WRONG_THREAD);
    CHECK(ui_win_test_frame_poll(host,a,&receipt) && receipt.state==UI_WIN_FRAME_RESERVED);
    CHECK(ui_win_test_retirement_shell_close(host)==UI_WIN_SHELL_CLOSE_REJECTED);
    CHECK(!ui_win_test_frame_render(host,a,NULL,0u));
    CHECK(ui_win_test_frame_cancel(host,a));
    CHECK(ui_win_test_frame_poll(host,a,&receipt) && receipt.state==UI_WIN_FRAME_NOT_EXECUTED);
    CHECK(!ui_win_test_frame_reserve(host,42u,2u,&b));
    CHECK(ui_win_test_frame_ack(host,receipt));
    CHECK(!ui_win_test_frame_ack(host,receipt));
    CHECK(ui_win_test_frame_reserve(host,42u,2u,&b) && b.serial>a.serial);
    CHECK(!ui_win_test_frame_arm(host,a) && ui_win_test_frame_arm(host,b));
    CHECK(ui_win_test_frame_render(host,b,NULL,0u)); /* actual clear-only packet */
    CHECK(!ui_win_test_frame_cancel(host,b));
    /* Typed poll is not an implicit ACK. Bounded observation, no fake completion. */
    for (unsigned i=0;i<20u;i++) {
        CHECK(ui_win_test_frame_poll(host,b,&receipt));
        if (receipt.state==UI_WIN_FRAME_RETIRED) break;
        CHECK(receipt.state==UI_WIN_FRAME_PENDING);Sleep(10u);
    }
    CHECK(receipt.state==UI_WIN_FRAME_RETIRED && receipt.fence);
    CHECK(blood_ui_close(host)==UI_CLOSE_WRONG_THREAD);
    UiWinFrameReceipt still;
    CHECK(ui_win_test_frame_poll(host,b,&still) && still.state==receipt.state &&
        still.fence==receipt.fence && ui_win_frame_key_eq(still.key,receipt.key));
    CHECK(ui_win_test_retirement_shell_close(host)==UI_WIN_SHELL_CLOSE_REJECTED);
    CHECK(!ui_win_test_frame_ack(host,(UiWinFrameReceipt){.key=a,.state=UI_WIN_FRAME_RETIRED,.fence=receipt.fence}));
    CHECK(ui_win_test_frame_ack(host,receipt));
    CHECK(blood_ui_close(host)==UI_CLOSE_WRONG_THREAD);
    CHECK(ui_win_test_retirement_shell_close(host)==UI_WIN_SHELL_CLOSE_RETIRED);
    puts("NATIVE_FRAME_PRE_EXECUTE_ADMISSION_EXACT_ACK_OK");
    return 0;
}
