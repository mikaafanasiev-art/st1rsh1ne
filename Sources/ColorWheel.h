#pragma once
#include <math.h>
#include <stdint.h>
#define SS_TAU 6.28318530717958647692
// UIKit coordinates: positive y points down. Red is at the top.
static inline uint32_t SSColorAt(double x, double y) {
    double s = fmin(1.0, hypot(x,y));
    if (s < 0.035) return 0xffffff;
    double h = atan2(x,-y) / SS_TAU;
    h = (h - floor(h)) * 6;
    double low = 1-s, mid = low + s*(1-fabs(fmod(h,2)-1));
    uint32_t l = (uint32_t)lround(low*255), m = (uint32_t)lround(mid*255);
    switch ((int)h % 6) {
        case 0: return 0xff0000 | (m<<8) | l;
        case 1: return (m<<16) | 0xff00 | l;
        case 2: return (l<<16) | 0xff00 | m;
        case 3: return (l<<16) | (m<<8) | 255;
        case 4: return (m<<16) | (l<<8) | 255;
        default: return 0xff0000 | (l<<8) | m;
    }
}
