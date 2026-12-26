#include <assert.h>
#include <stdint.h>
#include "win_input_authority.h"
int main(void) {
    WinInputAuthority a = {0}, b = {0};
    assert(!win_input_accept(&a, 1, 1, 1));
    win_input_hold(&a, 41);
    assert(!win_input_promote(&a, 40));
    assert(win_input_promote(&a, 41));
    uint64_t old = a.active;
    assert(old && win_input_accept(&a, 11, 11, old));
    assert(!win_input_accept(&a, 11, 12, old));
    win_input_hold(&a, 42);
    assert(!win_input_accept(&a, 11, 11, old));
    assert(!win_input_promote(&a, 41));
    win_input_hold(&b, 41);
    assert(win_input_promote(&b, 41));
    assert(win_input_accept(&b, 12, 12, b.active));
    assert(win_input_promote(&a, 42));
    assert(a.active != old);
    assert(!win_input_accept(&a, 11, 11, old));
    assert(!win_input_accept(&a, 11, 11, 0));
    assert(win_input_accept(&a, 11, 11, a.active));
    assert(win_input_payload_matches(&a, a.active, 22, a.active, 22));
    assert(!win_input_payload_matches(&a, a.active, 21, a.active, 22));
    assert(!win_input_payload_matches(&a, old, 22, old, 22));
    assert(!win_input_payload_matches(&a, a.active, 0, a.active, 0));
    assert(!win_input_promote(&a, 42));
    win_input_revoke(&a);
    assert(!win_input_promote(&a, 42));
    win_input_hold(&a, 41); /* native serial reused after recovery */
    assert(win_input_promote(&a, 41));
    assert(a.active != old);
    a.next = UINT64_MAX;
    win_input_hold(&a, 43);
    assert(!win_input_promote(&a, 43) && a.active == 0);
    assert(win_input_after_ms(1, UINT32_MAX));
    assert(!win_input_after_ms(UINT32_MAX, 1));
    assert(!win_input_after_ms(42, 42));
    return 0;
}
