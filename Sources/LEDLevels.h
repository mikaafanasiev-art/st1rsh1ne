#ifndef SS_LED_LEVELS_H
#define SS_LED_LEVELS_H
#include <stdint.h>
typedef enum { SSAmber = 0, SSWhite = 1, SSMix = 2, SSTrueTone = 3 } SSMode;
typedef struct { uint8_t cool0, cool1, warm0, warm1; } SSLevels;
/* Normal documented 8-bit channel range 0–255. Mix shares the per-pair budget. */
SSLevels SSComputeLevels(SSMode mode, int percent);
float SSNormalizeBrightness(int percent, int limit);
#endif
