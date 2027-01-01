#import "SSTorch.h"
#import "AmberMode.h"
#import "SSThermal.h"
#import <AVFoundation/AVFoundation.h>

// Interoperate only with the existing mode preference documented by
// PoomSmart/Amber (Header.h). No camera vendor or ISP calls.
static NSNumber *ReadMode(void) {
    if (!CFPreferencesAppSynchronize(CFSTR("com.apple.coremedia"))) return nil;
    id value = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("PSLEDMode"), CFSTR("com.apple.coremedia")));
    if (![value isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)value) != CFNumberGetTypeID()) return nil;
    return [@[@0,@1,@2] containsObject:value] ? value : nil;
}
static BOOL WriteMode(NSNumber *value) {
    CFPreferencesSetAppValue(CFSTR("PSLEDMode"), (__bridge CFNumberRef)value, CFSTR("com.apple.coremedia"));
    return [ReadMode() isEqual:value];
}

@implementation SSTorch {
    AVCaptureDevice *_stockDevice;
    SSMode _mode;
    BOOL _systemFallback;
}
- (NSString *)activeStatus {
    if (_systemFallback) return @"Фонарик включён · цвет из Пункта управления";
    if (_mode == SSTrueTone) return @"True Tone · штатный режим";
    return _mode == SSAmber ? @"Amber · тёплый свет" : @"Mix · обе пары LED";
}
- (BOOL)connected { return _stockDevice != nil; }
- (BOOL)fail:(NSString *)description into:(NSString **)error {
    if (error) *error = description;
    return NO;
}
- (NSString *)lastDiagnostic {
    return [NSUserDefaults.standardUserDefaults stringForKey:@"report044"];
}
- (void)logStep:(NSString *)line {
    NSString *prior = self.lastDiagnostic ?: @"";
    if (prior.length > 1500) prior = @"";
    [NSUserDefaults.standardUserDefaults setObject:[prior stringByAppendingFormat:@"%@\n",line] forKey:@"report044"];
}
- (BOOL)restoreMode {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSDictionary *pending = [defaults dictionaryForKey:@"restore043"];
    if (!pending) return YES;
    NSNumber *current = ReadMode();
    if (!current) return NO;
    // Do not undo a change made externally while the light was on.
    if ([current isEqual:pending[@"requested"]] && !WriteMode(pending[@"original"])) return NO;
    [defaults removeObjectForKey:@"restore043"];
    [self logStep:@"Настройка Amber освобождена."];
    return YES;
}
- (BOOL)prepareMode:(SSMode)mode error:(NSString **)message {
    _systemFallback = NO;
    NSNumber *original = ReadMode();
    NSNumber *requested = @(SSAmberPreference(mode));
    [self logStep:[NSString stringWithFormat:@"PSLEDMode: %@ → %@",original ?: @"недоступен",requested]];
    if (!original && mode == SSTrueTone) {
        _systemFallback = YES;
        [self logStep:@"Настройка недоступна. Системный свет без смены цвета."];
        return YES;
    }
    if (!original) return [self fail:@"Настройка Amber недоступна. Выбери цвет в Пункте управления и включи True Tone." into:message];
    if ([original isEqual:requested]) return YES;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setObject:@{@"original":original,@"requested":requested} forKey:@"restore043"];
    if (![defaults synchronize] || !WriteMode(requested)) {
        BOOL restored = [self restoreMode];
        return [self fail:restored ? @"Не удалось изменить Amber. Выбери режим в Пункте управления." : @"Проверь режим Amber в Пункте управления." into:message];
    }
    [self logStep:@"Значение прочитано обратно. Цвет не измерен."];
    return YES;
}
- (BOOL)applySystemTorch:(int)percent error:(NSString **)message {
    AVCaptureDevice *device = _stockDevice ?: [AVCaptureDevice defaultDeviceWithDeviceType:AVCaptureDeviceTypeBuiltInWideAngleCamera mediaType:AVMediaTypeVideo position:AVCaptureDevicePositionBack];
    if (!device || !device.hasTorch || ![device isTorchAvailable] || ![device isTorchModeSupported:AVCaptureTorchModeOn])
        return [self fail:@"Штатная вспышка недоступна. Закрой Камеру и попробуй снова." into:message];
    NSError *error = nil;
    if (![device lockForConfiguration:&error])
        return [self fail:error.localizedDescription ?: @"Не удалось получить доступ к штатной вспышке." into:message];
    BOOL ok = NO;
    @try {
        _stockDevice = device;
        // Full slider requests the system's available maximum, not a bypass of thermal limits.
        float level = percent >= 100 ? AVCaptureMaxAvailableTorchLevel : SSNormalizeBrightness(percent, 100);
        ok = [device setTorchModeOnWithLevel:level error:&error];
    } @catch (NSException *exception) {
        if (message) *message = exception.reason ?: @"Ошибка штатного фонарика.";
    } @finally {
        [device unlockForConfiguration];
    }
    if (!ok) {
        NSString *cleanup = nil;
        if (![self stop:&cleanup])
            return [self fail:cleanup ?: @"Не удалось подтвердить выключение." into:message];
        if (message && !*message)
            *message = error.localizedDescription ?: @"Штатный фонарик не включился.";
    }
    return ok;
}
- (BOOL)stopSystemTorch:(NSString **)message {
    AVCaptureDevice *device = _stockDevice;
    if (!device) return YES;
    NSError *error = nil;
    if (![device lockForConfiguration:&error])
        return [self fail:error.localizedDescription ?: @"Не подтверждено выключение штатной вспышки." into:message];
    BOOL ok = NO;
    @try {
        if ([device isTorchModeSupported:AVCaptureTorchModeOff]) {
            device.torchMode = AVCaptureTorchModeOff;
            ok = YES;
        }
    } @catch (NSException *exception) {
        NSLog(@"St1rsh1ne: stock torch stop %@", exception);
    } @finally {
        [device unlockForConfiguration];
    }
    if (ok) { _stockDevice = nil; return YES; }
    return [self fail:@"Не подтверждено отключение штатной вспышки. Проверь фонарик." into:message];
}
- (BOOL)applyMode:(SSMode)mode percent:(int)percent error:(NSString **)message {
    if (message) *message = nil;
    if (percent <= 0) return [self stop:message];
    if (SSRequiresShutdown(NSProcessInfo.processInfo.thermalState)) {
        if (![self stop:message]) return NO;
        return [self fail:@"Критический нагрев. Дай iPhone остыть." into:message];
    }
    if (SSAmberPreference(mode) < 0)
        return [self fail:@"Режим недоступен." into:message];
    if (_stockDevice && mode != _mode && ![self stop:message]) return NO;
    BOOL starting = !_stockDevice;
    if (starting) {
        [NSUserDefaults.standardUserDefaults setObject:@"0.4.4 · AVFoundation\n" forKey:@"report044"];
        if (![self restoreMode] && mode != SSTrueTone)
            return [self fail:@"Проверь режим Amber в Пункте управления." into:message];
        if (![self prepareMode:mode error:message]) return NO;
        _mode = mode;
    }
    BOOL ok = [self applySystemTorch:MIN(100, percent) error:message];
    if (!ok) {
        [self logStep:@"Штатный фонарик недоступен."];
        if (![self stop:NULL]) return [self fail:@"Проверь фонарик и режим Amber." into:message];
    } else if (starting) [self logStep:@"Штатный фонарик включён."];
    return ok;
}
- (BOOL)stop:(NSString **)message {
    if (![self stopSystemTorch:message]) return NO;
    if (![self restoreMode]) return [self fail:@"Свет выключен. Проверь режим Amber в Пункте управления." into:message];
    return YES;
}
- (void)dealloc { if (_stockDevice) [self stop:NULL]; }
@end
