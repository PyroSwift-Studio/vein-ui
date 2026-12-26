#include "cpu_packet.h"
#include <assert.h>
#include <stdio.h>
int main(void){
    uint32_t buf[35*27];
    assert(vp_fixture(buf,sizeof(buf),35,27,false));
    assert(vp_fixture(buf,sizeof(buf),35,27,true));
    assert(!vp_fixture(buf,sizeof(buf)-4,35,27,false));
    puts("WAYLAND_CPU_PACKET_ORACLE_OK frames=2 pixels=1890 atomic_refusal=1");
    return 0;
}
