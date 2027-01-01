#include "../Sources/ColorWheel.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    const uint32_t colors[] = {0xff0000,0xffff00,0x00ff00,0x00ffff,0x0000ff,0xff00ff};
    assert(SSColorAt(0,0)==0xffffff);
    assert(SSColorAt(0,-0.5)==0xff8080);
    for (int i=0;i<6;i++) {
        double a=i*SS_TAU/6;
        assert(SSColorAt(sin(a),-cos(a))==colors[i]);
        assert(SSColorAt(2*sin(a),-2*cos(a))==colors[i]);
    }
    for (int i=0;i<360;i++) {
        double a=i*SS_TAU/360;
        for(int j=0;j<=100;j++) {
            double r=j/100.;
            uint32_t rgb=SSColorAt(r*sin(a),-r*cos(a));
            assert((rgb>>16)==255 || ((rgb>>8)&255)==255 || (rgb&255)==255);
        }
    }
    puts("PASS: wheel center, primaries, secondaries, saturation, edge clamp");
}
