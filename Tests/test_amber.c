#include "../Sources/AmberMode.h"
#include <assert.h>
#include <stdio.h>
int main(void) {
    assert(SSAmberPreference(SSTrueTone) == 0);
    assert(SSAmberPreference(SSAmber) == 1);
    assert(SSAmberPreference(SSMix) == 2);
    assert(SSAmberPreference(SSWhite) == -1);
    assert(SSAmberPreference((SSMode)99) == -1);
    puts("PASS: Amber preference mapping");
}
