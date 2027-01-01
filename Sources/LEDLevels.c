#include "LEDLevels.h"
SSLevels SSComputeLevels(SSMode mode, int percent) {
    if (percent < 0) percent = 0;
    if (percent > 100) percent = 100;
    int amount = (255 * percent + 50) / 100;
    int cool = 0, warm = 0;
    switch (mode) {
        case SSAmber: warm = amount; break;
        case SSWhite: cool = amount; break;
        case SSMix: warm = (amount + 1) / 2; cool = amount / 2; break;
        default: break;
    }
    return (SSLevels){cool, cool, warm, warm};
}

float SSNormalizeBrightness(int percent, int limit) {
    if (limit < 0) limit = 0;
    if (limit > 100) limit = 100;
    if (percent < 0) percent = 0;
    if (percent > limit) percent = limit;
    return percent / 100.0f;
}
