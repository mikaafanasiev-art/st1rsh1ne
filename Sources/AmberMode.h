#pragma once
#include "LEDLevels.h"
// PSLEDMode values from PoomSmart/Amber/Header.h, independent of UI order.
static inline int SSAmberPreference(SSMode mode) {
    switch (mode) {
        case SSTrueTone: return 0;
        case SSAmber: return 1;
        case SSMix: return 2;
        default: return -1;
    }
}
