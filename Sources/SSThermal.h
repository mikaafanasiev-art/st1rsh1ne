#pragma once
#import <Foundation/Foundation.h>

static inline BOOL SSRequiresShutdown(NSProcessInfoThermalState state) {
    return state >= NSProcessInfoThermalStateCritical;
}
static inline BOOL SSRequiresWarning(NSProcessInfoThermalState state) {
    return state == NSProcessInfoThermalStateSerious;
}
