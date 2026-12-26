#include "retirement_frame.h"
#include <assert.h>
#include <stdio.h>

int main(void) {
    UiWinFrameMailbox m={0}; UiWinRetireKey owner={10,20};
    UiWinFrameKey a,b;
    assert(ui_win_frame_reserve(&m,owner,1,2,3,4,&a) && a.serial==1);
    assert(!ui_win_frame_reserve(&m,owner,1,2,3,4,&b));
    b=a;b.owner.owner++;
    assert(!ui_win_frame_arm(&m,b) && !ui_win_frame_cancel(&m,b));
    assert(!ui_win_frame_begin(&m,a));
    assert(ui_win_frame_cancel(&m,a));
    assert(m.receipt.state==UI_WIN_FRAME_NOT_EXECUTED);
    UiWinFrameReceipt old=m.receipt;
    assert(!ui_win_frame_reserve(&m,owner,1,2,3,4,&b));
    assert(ui_win_frame_ack(&m,old));
    assert(!ui_win_frame_ack(&m,old));
    assert(ui_win_frame_reserve(&m,owner,1,2,3,5,&b) && b.serial==2);
    assert(!ui_win_frame_ack(&m,old) && !ui_win_frame_arm(&m,a));
    assert(ui_win_frame_arm(&m,b) && ui_win_frame_begin(&m,b));
    assert(ui_win_frame_executed(&m,b));
    assert(!ui_win_frame_cancel(&m,b));
    assert(!ui_win_frame_ack(&m,m.receipt));
    assert(ui_win_frame_signal(&m,b,21));
    assert(!ui_win_frame_observe(&m,b,UI_WIN_RETIRE_PENDING,20));
    assert(!ui_win_frame_observe(&m,b,UI_WIN_RETIRE_RETIRED,UINT64_MAX));
    assert(!ui_win_frame_observe(&m,b,UI_WIN_RETIRE_UNFENCED,21));
    assert(ui_win_frame_observe(&m,b,UI_WIN_RETIRE_RETIRED,21));
    assert(m.receipt.state==UI_WIN_FRAME_RETIRED && m.receipt.fence==21);
    UiWinFrameReceipt wrong=m.receipt;wrong.key.layer++;
    assert(!ui_win_frame_ack(&m,wrong));
    wrong=m.receipt;wrong.fence++;
    assert(!ui_win_frame_ack(&m,wrong));
    assert(!ui_win_frame_observe(&m,b,UI_WIN_RETIRE_REMOVED,0));
    assert(ui_win_frame_ack(&m,m.receipt));
    assert(ui_win_frame_reserve(&m,owner,1,2,3,6,&b));
    assert(ui_win_frame_arm(&m,b) && ui_win_frame_begin(&m,b) && ui_win_frame_executed(&m,b));
    assert(ui_win_frame_signal(&m,b,0) && m.receipt.state==UI_WIN_FRAME_UNFENCED);
    assert(!ui_win_frame_observe(&m,b,UI_WIN_RETIRE_RETIRED,100));
    assert(!ui_win_frame_cancel(&m,b) && !ui_win_frame_ack(&m,m.receipt));
    assert(ui_win_frame_observe(&m,b,UI_WIN_RETIRE_REMOVED,0));
    assert(ui_win_frame_ack(&m,m.receipt));
    m.last_serial=UINT64_MAX-1u;
    assert(!ui_win_frame_reserve(&m,owner,1,2,3,7,&b));
    puts("FRAME_ADMISSION_NOT_EXECUTED_AND_EXACT_STICKY_ACK_OK");
    return 0;
}
