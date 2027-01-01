// Private camera API declarations and property names informed by
// PoomSmart/TrollLEDs (MIT). See THIRD_PARTY.txt. This adapter is experimental.
#import "SSTorch.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <dlfcn.h>
#import <unistd.h>
#import <sys/sysctl.h>

typedef const void *SSDeviceRef;
typedef const void *SSStreamRef;
typedef int32_t (*SSSetProperty)(const void *, CFStringRef, CFTypeRef);
typedef struct {
    uint32_t version;
    size_t storageSize;
    Boolean (*equal)(const void *, const void *);
    int32_t (*invalidate)(const void *);
    void (*finalize)(const void *);
    CFStringRef (*describe)(const void *);
    int32_t (*copyProperty)(const void *, CFStringRef, CFAllocatorRef, void *);
    SSSetProperty setProperty;
} SSBaseClass;
typedef struct { const void *reserved; const SSBaseClass *baseClass; } SSVTable;
typedef const SSVTable *(*SSGetVTable)(const void *);

@protocol SSVendorClass
+ (id)sharedCaptureDeviceVendor;
+ (id)sharedInstance;
+ (SSDeviceRef)copyDefaultVideoDeviceWithStealingBehavior:(int)behavior forPID:(pid_t)pid clientIDOut:(int *)client withDeviceAvailabilityChangedHandler:(id)handler;
+ (SSStreamRef)copyStreamForFlashlightWithPosition:(int)position deviceType:(int)type forDevice:(SSDeviceRef)device;
+ (SSStreamRef)copyStreamWithPosition:(int)position deviceType:(int)type forDevice:(SSDeviceRef)device;
+ (void)takeBackVideoDevice:(SSDeviceRef)device forPID:(pid_t)pid requestDeviceWhenAvailableAgain:(BOOL)request informOtherClients:(BOOL)inform;
@end
@protocol SSStream <NSObject>
- (int)setProperty:(CFStringRef)key value:(id)value;
@end
@protocol SSVendor <NSObject>
- (int)registerClientWithPID:(pid_t)pid clientDescription:(NSString *)description clientPriority:(int)priority canStealFromClientsWithSamePriority:(BOOL)steal deviceSharingWithOtherClientsAllowed:(BOOL)share deviceAvailabilityChangedHandler:(id)handler;
- (int)registerClientWithPID:(pid_t)pid clientDescription:(NSString *)description stealingBehavior:(int)behavior deviceSharingWithOtherClientsAllowed:(BOOL)share deviceAvailabilityChangedHandler:(id)handler;
- (int)registerClientWithPID:(pid_t)pid stealingBehavior:(int)behavior deviceSharingWithOtherClientsAllowed:(BOOL)share deviceAvailabilityChangedHandler:(id)handler;
- (id)copyDeviceForClient:(int)client informClientWhenDeviceAvailableAgain:(BOOL)inform error:(int *)error;
- (id)copyDeviceForClient:(int)client error:(int *)error;
- (id<SSStream>)copyStreamForFlashlightWithPosition:(int)position deviceType:(int)type forDevice:(id)device;
- (id<SSStream>)copyStreamFromDevice:(id)device position:(int)position deviceType:(int)type deviceClientPriority:(int)priority allowsStreamControlLoss:(BOOL)loss error:(int *)error;
- (void)takeBackDevice:(id)device forClient:(int)client informClientWhenDeviceAvailableAgain:(BOOL)inform;
@end

@implementation SSTorch {
    Class<SSVendorClass> _vendorClass;
    id<SSVendor> _vendor;
    id _device;
    id<SSStream> _stream;
    SSDeviceRef _deviceRef;
    SSStreamRef _streamRef;
    SSSetProperty _setter;
    int _client;
    BOOL _connected;
    AVCaptureDevice *_stockDevice;
}
- (BOOL)connected { return _connected || _stockDevice != nil; }
- (BOOL)fail:(NSString *)description into:(NSString **)error {
    if (error) *error = description;
    return NO;
}
- (BOOL)connect:(NSString **)error {
    if (_connected) return YES;
    char model[64] = {0};
    size_t length = sizeof(model);
    if (sysctlbyname("hw.machine", model, &length, NULL, 0) != 0 ||
        (![[NSString stringWithUTF8String:model] isEqualToString:@"iPhone9,2"] &&
         ![[NSString stringWithUTF8String:model] isEqualToString:@"iPhone9,4"])) {
        return [self fail:@"Пробник рассчитан на iPhone 7 Plus." into:error];
    }
    // Keep the frameworks loaded for the life of the app because their ObjC classes remain registered.
    static void *cameraFramework;
    if (!cameraFramework) {
        cameraFramework = dlopen("/System/Library/PrivateFrameworks/CMCapture.framework/CMCapture", RTLD_NOW);
        if (!cameraFramework) cameraFramework = dlopen("/System/Library/PrivateFrameworks/Celestial.framework/Celestial", RTLD_NOW);
    }
    _vendorClass = (Class<SSVendorClass>)NSClassFromString(@"BWFigCaptureDeviceVendor");
    if (!_vendorClass) return [self fail:@"Не найден приватный API камеры." into:error];
    @try {
        // C-reference API (only when a compatible release selector exists).
        if ([(Class)_vendorClass respondsToSelector:@selector(copyDefaultVideoDeviceWithStealingBehavior:forPID:clientIDOut:withDeviceAvailabilityChangedHandler:)] &&
            [(Class)_vendorClass respondsToSelector:@selector(takeBackVideoDevice:forPID:requestDeviceWhenAvailableAgain:informOtherClients:)] &&
            ([(Class)_vendorClass respondsToSelector:@selector(copyStreamForFlashlightWithPosition:deviceType:forDevice:)] ||
             [(Class)_vendorClass respondsToSelector:@selector(copyStreamWithPosition:deviceType:forDevice:)])) {
            _deviceRef = [_vendorClass copyDefaultVideoDeviceWithStealingBehavior:1 forPID:getpid() clientIDOut:&_client withDeviceAvailabilityChangedHandler:nil];
            if (_deviceRef) {
                if ([(Class)_vendorClass respondsToSelector:@selector(copyStreamForFlashlightWithPosition:deviceType:forDevice:)])
                    _streamRef = [_vendorClass copyStreamForFlashlightWithPosition:1 deviceType:2 forDevice:_deviceRef];
                else
                    _streamRef = [_vendorClass copyStreamWithPosition:1 deviceType:2 forDevice:_deviceRef];
            }
            if (_streamRef) {
                void *cm = dlopen("/System/Library/Frameworks/CoreMedia.framework/CoreMedia", RTLD_NOW);
                SSGetVTable getVTable = cm ? (SSGetVTable)dlsym(cm, "CMBaseObjectGetVTable") : NULL;
                const SSVTable *table = getVTable ? getVTable(_streamRef) : NULL;
                _setter = table && table->baseClass ? table->baseClass->setProperty : NULL;
            }
            if (_streamRef && _setter) { _connected = YES; return YES; }
            [self releaseConnection];
            return [self fail:@"Не удалось получить поток вспышки (C API)." into:error];
        }
        // Object API on older systems, including the iOS 15 generation.
        if ([(Class)_vendorClass respondsToSelector:@selector(sharedCaptureDeviceVendor)])
            _vendor = [_vendorClass sharedCaptureDeviceVendor];
        else if ([(Class)_vendorClass respondsToSelector:@selector(sharedInstance)])
            _vendor = [_vendorClass sharedInstance];
        if (!_vendor || ![_vendor respondsToSelector:@selector(takeBackDevice:forClient:informClientWhenDeviceAvailableAgain:)])
            return [self fail:@"Не найден совместимый интерфейс освобождения камеры." into:error];
        if ([_vendor respondsToSelector:@selector(registerClientWithPID:clientDescription:clientPriority:canStealFromClientsWithSamePriority:deviceSharingWithOtherClientsAllowed:deviceAvailabilityChangedHandler:)])
            _client = [_vendor registerClientWithPID:getpid() clientDescription:@"St1rsh1ne" clientPriority:1 canStealFromClientsWithSamePriority:NO deviceSharingWithOtherClientsAllowed:YES deviceAvailabilityChangedHandler:nil];
        else if ([_vendor respondsToSelector:@selector(registerClientWithPID:clientDescription:stealingBehavior:deviceSharingWithOtherClientsAllowed:deviceAvailabilityChangedHandler:)])
            _client = [_vendor registerClientWithPID:getpid() clientDescription:@"St1rsh1ne" stealingBehavior:1 deviceSharingWithOtherClientsAllowed:YES deviceAvailabilityChangedHandler:nil];
        else if ([_vendor respondsToSelector:@selector(registerClientWithPID:stealingBehavior:deviceSharingWithOtherClientsAllowed:deviceAvailabilityChangedHandler:)])
            _client = [_vendor registerClientWithPID:getpid() stealingBehavior:1 deviceSharingWithOtherClientsAllowed:YES deviceAvailabilityChangedHandler:nil];
        if (!_client) { [self releaseConnection]; return [self fail:@"Камера недоступна. Закрой другие приложения камеры." into:error]; }
        int status = 0;
        if ([_vendor respondsToSelector:@selector(copyDeviceForClient:informClientWhenDeviceAvailableAgain:error:)])
            _device = [_vendor copyDeviceForClient:_client informClientWhenDeviceAvailableAgain:NO error:&status];
        else if ([_vendor respondsToSelector:@selector(copyDeviceForClient:error:)])
            _device = [_vendor copyDeviceForClient:_client error:&status];
        if (!_device) { [self releaseConnection]; return [self fail:[NSString stringWithFormat:@"Камера занята или недоступна (%d).", status] into:error]; }
        if ([_vendor respondsToSelector:@selector(copyStreamForFlashlightWithPosition:deviceType:forDevice:)])
            _stream = [_vendor copyStreamForFlashlightWithPosition:1 deviceType:2 forDevice:_device];
        else if ([_vendor respondsToSelector:@selector(copyStreamFromDevice:position:deviceType:deviceClientPriority:allowsStreamControlLoss:error:)])
            _stream = [_vendor copyStreamFromDevice:_device position:1 deviceType:2 deviceClientPriority:1 allowsStreamControlLoss:NO error:&status];
        if (!_stream || ![_stream respondsToSelector:@selector(setProperty:value:)]) {
            [self releaseConnection];
            return [self fail:[NSString stringWithFormat:@"Поток вспышки недоступен (%d).", status] into:error];
        }
        _connected = YES;
        return YES;
    } @catch (NSException *e) {
        [self releaseConnection];
        return [self fail:[NSString stringWithFormat:@"Ошибка камеры: %@", e.reason ?: e.name] into:error];
    }
}
- (int)setKey:(CFStringRef)key value:(id)value {
    if (_stream) return [_stream setProperty:key value:value];
    if (_streamRef && _setter) return _setter(_streamRef, key, (__bridge CFTypeRef)value);
    return -1;
}
- (int)send:(SSLevels)levels {
    NSDictionary *payload = @{@"CoolLED0Level": @(levels.cool0),
                              @"CoolLED1Level": @(levels.cool1),
                              @"WarmLED0Level": @(levels.warm0),
                              @"WarmLED1Level": @(levels.warm1)};
    return [self setKey:CFSTR("TorchManualParameters") value:payload];
}
// System torch deliberately does not force any LED temperatures.
- (BOOL)applySystemTorch:(int)percent error:(NSString **)message {
    if (_connected && ![self stop:message]) return NO;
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
    if (NSProcessInfo.processInfo.thermalState >= NSProcessInfoThermalStateSerious) {
        NSString *cleanup = nil;
        if (![self stop:&cleanup])
            return [self fail:cleanup ?: @"Не подтверждено отключение." into:message];
        return [self fail:@"Высокая температура. Дай устройству остыть." into:message];
    }
    if (mode == SSTrueTone) return [self applySystemTorch:percent error:message];
    if (mode != SSAmber && mode != SSWhite && mode != SSMix)
        return [self fail:@"Неизвестный режим." into:message];
    if (_stockDevice && ![self stopSystemTorch:message]) return NO;
    if (![self connect:message]) return NO;
    @try {
        int status = [self send:SSComputeLevels(mode, percent)];
        if (status == 0) return YES;
        NSString *cleanup = nil;
        if (![self stop:&cleanup]) return [self fail:cleanup ?: @"Не подтверждено отключение LED." into:message];
        return [self fail:[NSString stringWithFormat:@"Команда LED отклонена (%d).", status] into:message];
    } @catch (NSException *e) {
        NSString *cleanup = nil;
        if (![self stop:&cleanup]) return [self fail:cleanup ?: @"Не подтверждено отключение LED." into:message];
        return [self fail:[NSString stringWithFormat:@"Ошибка LED: %@", e.reason ?: e.name] into:message];
    }
}
- (BOOL)stop:(NSString **)message {
    BOOL ok = [self stopSystemTorch:message];
    if (_stream || (_streamRef && _setter)) {
        @try {
            int status = [self send:(SSLevels){0,0,0,0}];
            if (status != 0) status = [self setKey:CFSTR("TorchLevel") value:@0];
            if (status != 0) ok = [self fail:[NSString stringWithFormat:@"Не подтверждено отключение (%d). Закрой приложение и проверь фонарик.", status] into:message];
        } @catch (NSException *e) {
            ok = [self fail:@"Не подтверждено отключение. Закрой приложение и проверь фонарик." into:message];
        }
    }
    if (![self releaseConnection]) ok = [self fail:@"Не удалось подтвердить освобождение камеры." into:message];
    return ok;
}
- (BOOL)releaseConnection {
    BOOL ok = YES;
    @try {
        if (_deviceRef)
            [_vendorClass takeBackVideoDevice:_deviceRef forPID:getpid() requestDeviceWhenAvailableAgain:NO informOtherClients:YES];
        else if (_device)
            [_vendor takeBackDevice:_device forClient:_client informClientWhenDeviceAvailableAgain:NO];
    } @catch (NSException *e) { ok = NO; NSLog(@"St1rsh1ne: release %@", e); }
    _stream = nil;
    _device = nil;
    if (_streamRef) { CFRelease(_streamRef); _streamRef = NULL; }
    if (_deviceRef) { CFRelease(_deviceRef); _deviceRef = NULL; }
    _setter = NULL;
    _client = 0;
    _vendor = nil;
    _connected = NO;
    return ok;
}
- (void)dealloc { [self stop:NULL]; }
@end
