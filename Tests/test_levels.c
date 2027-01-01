#include <assert.h>
#include <stdio.h>
#include <math.h>
#include "../Sources/LEDLevels.h"
int main(void) {
    for(int m=SSAmber; m<=SSMix; ++m) {
        for(int p=-100;p<=150;++p) {
            SSLevels l=SSComputeLevels((SSMode)m,p);
            assert(l.cool0==l.cool1 && l.warm0==l.warm1);
            assert(l.cool0+l.warm0<=255);
            int clamped = p < 0 ? 0 : p > 100 ? 100 : p;
            assert(l.cool0+l.warm0 == (255*clamped+50)/100);
            if(p<=0) assert(l.cool0+l.warm0==0);
            if(m==SSAmber) assert(l.cool0==0);
            if(m==SSWhite) assert(l.warm0==0);
            if(m==SSMix) assert(l.warm0-l.cool0>=0 && l.warm0-l.cool0<=1);
        }
    }
    assert(SSComputeLevels(SSAmber,100).warm0==255);
    assert(SSComputeLevels(SSWhite,100).cool0==255);
    SSLevels mixed = SSComputeLevels(SSMix,100);
    assert(mixed.warm0==128 && mixed.cool0==127);
    assert(SSComputeLevels(SSAmber,900).warm0==255);
    assert(SSComputeLevels(SSWhite,20).cool0==51);
    assert(SSComputeLevels((SSMode)99,40).warm0==0);
    // The automatic/system torch is never mapped to private LED values.
    SSLevels stock = SSComputeLevels(SSTrueTone, 100);
    assert(stock.cool0 == 0 && stock.cool1 == 0 && stock.warm0 == 0 && stock.warm1 == 0);
    for (int p=-20; p<=120; ++p) {
        float rear = SSNormalizeBrightness(p,100);
        float screen = SSNormalizeBrightness(p,100);
        assert(rear >= 0.0f && rear <= 1.0f);
        assert(screen >= 0.0f && screen <= 1.0f);
        assert(screen == rear);
    }
    assert(fabsf(SSNormalizeBrightness(20,100)-0.2f)<0.00001f);
    assert(fabsf(SSNormalizeBrightness(60,100)-0.6f)<0.00001f);
    assert(SSNormalizeBrightness(101,100)==1.0f);
    assert(SSNormalizeBrightness(100,100)==1.0f);
    assert(SSNormalizeBrightness(100,-1)==0.0f);
    assert(SSNormalizeBrightness(-1,200)==0.0f);
    puts("PASS: 753 LED combinations, 141 brightness pairs, 13 boundary checks");
    return 0;
}
