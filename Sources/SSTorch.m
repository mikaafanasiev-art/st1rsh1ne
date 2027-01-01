// Private camera API declarations and property names informed by
// PoomSmart/TrollLEDs (MIT). See THIRD_PARTY.txt. This adapter is experimental.
#import "SSTorch.h"
#import "SSThermal.h"
#import <AVFoundation/AVFoundation.h>
#import <CoreFoundation/CoreFoundation.h>
#import <dlfcn.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <string.h>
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
- (int)registerClientWithPID:(pid_t)pid clientDescription:(NSString *)description clientPriority:(int)priority canStealFromClientsWithSamePriority:(BOOL)steal deviceSharingWithOtherClientsAllowed:(BOOL)share clientType:(int)type deviceAvailabilityChangedHandler:(id)handler;
- (int)registerClientWithPID:(pid_t)pid clientDescription:(NSString *)description clientPriority:(int)priority canStealFromClientsWithSamePriority:(BOOL)steal deviceSharingWithOtherClientsAllowed:(BOOL)share deviceAvailabilityChangedHandler:(id)handler;
- (int)registerClientWithPID:(pid_t)pid clientDescription:(NSString *)description stealingBehavior:(int)behavior deviceSharingWithOtherClientsAllowed:(BOOL)share deviceAvailabilityChangedHandler:(id)handler;
- (int)registerClientWithPID:(pid_t)pid stealingBehavior:(int)behavior deviceSharingWithOtherClientsAllowed:(BOOL)share deviceAvailabilityChangedHandler:(id)handler;
- (id)copyDeviceForClient:(int)client informClientWhenDeviceAvailableAgain:(BOOL)inform error:(int *)error;
- (id)copyDeviceForClient:(int)client error:(int *)error;
- (id)copyDeviceForClient:(int)client;
- (id<SSStream>)copyStreamForFlashlightWithPosition:(int)position deviceType:(int)type forDevice:(id)device;
- (id<SSStream>)copyStreamFromDevice:(id)device position:(int)position deviceType:(int)type deviceClientPriority:(int)priority allowsStreamControlLoss:(BOOL)loss error:(int *)error;
- (void)takeBackDevice:(id)device forClient:(int)client informClientWhenDeviceAvailableAgain:(BOOL)inform;
@end

// Do not send an Objective-C message using a guessed pointer/object ABI.
static BOOL SSTypeMatches(const char *type, char kind) {
    if (!type) return NO;
    while (*type && strchr("rnNoORV", *type)) ++type;
    switch (kind) {
        case 'p': return *type == '^';
        case 'i': return *type == 'i' || *type == 'I';
        case 'b': return *type == 'B' || *type == 'c' || *type == 'C';
        default: return *type == kind;
    }
}
static BOOL SSMatches(id target, SEL selector, char result, const char *args) {
    if (!target || ![target respondsToSelector:selector]) return NO;
    NSMethodSignature *sig = [target methodSignatureForSelector:selector];
    if (!sig || sig.numberOfArguments != strlen(args) + 2 ||
        !SSTypeMatches(sig.methodReturnType, result)) return NO;
    for (NSUInteger i = 0; args[i]; ++i)
        if (!SSTypeMatches([sig getArgumentTypeAtIndex:i + 2], args[i])) return NO;
    return YES;
}
static NSString *SSDiagnosticPath(void) {
    NSString *directory = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    if (!directory) directory = NSTemporaryDirectory();
    return [directory stringByAppendingPathComponent:@"st1rsh1ne-led-diagnostic.txt"];
}
static void SSRecord(NSString *line, BOOL reset) {
    NSString *path = SSDiagnosticPath();
    NSString *old = reset ? @"" : [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
    if (!old || old.length > 7000) old = @"";
    NSString *next = [old stringByAppendingFormat:@"%@\n", line];
    [next writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    NSLog(@"St1rsh1ne LED: %@", line);
}
static void SSRecordSignatures(id target, NSArray<NSString *> *names) {
    for (NSString *name in names) {
        SEL selector = NSSelectorFromString(name);
        Method method = class_getInstanceMethod(object_getClass(target), selector);
        if (method) {
            const char *encoding = method_getTypeEncoding(method);
            if (encoding) SSRecord([NSString stringWithFormat:@"API %@ = %s", name, encoding], NO);
        }
    }
}
static void SSBefore(SEL selector) {
    SSRecord([@"→ " stringByAppendingString:NSStringFromSelector(selector)], NO);
}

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
    BOOL _refViaVendor;
    BOOL _failedOpen;
    NSTimeInterval _stockStoppedAt;
    AVCaptureDevice *_stockDevice;
}
- (BOOL)connected { return _connected || _stockDevice != nil; }
- (BOOL)fail:(NSString *)description into:(NSString **)error {
    if (error) *error = description;
    return NO;
}
- (NSString *)lastDiagnostic {
    return [NSString stringWithContentsOfFile:SSDiagnosticPath() encoding:NSUTF8StringEncoding error:NULL];
}
- (BOOL)setupReferenceStream:(NSString **)error {
    if (!_streamRef) return [self fail:@"Поток вспышки (C API) недоступен." into:error];
    SSRecord(@"→ CoreMedia: CMBaseObjectGetVTable", NO);
    void *cm = dlopen("/System/Library/Frameworks/CoreMedia.framework/CoreMedia", RTLD_NOW);
    SSGetVTable getVTable = cm ? (SSGetVTable)dlsym(cm, "CMBaseObjectGetVTable") : NULL;
    const SSVTable *table = getVTable ? getVTable(_streamRef) : NULL;
    _setter = table && table->baseClass ? table->baseClass->setProperty : NULL;
    if (!_setter) return [self fail:@"Не найден совместимый метод LED (C API)." into:error];
    _connected = YES;
    SSRecord(@"C stream: ready", NO);
    return YES;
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
    SSRecord(@"→ Camera framework", NO);
    static void *cameraFramework;
    if (!cameraFramework) {
        cameraFramework = dlopen("/System/Library/PrivateFrameworks/CMCapture.framework/CMCapture", RTLD_NOW);
        if (!cameraFramework) cameraFramework = dlopen("/System/Library/PrivateFrameworks/Celestial.framework/Celestial", RTLD_NOW);
    }
    _vendorClass = (Class<SSVendorClass>)NSClassFromString(@"BWFigCaptureDeviceVendor");
    if (!_vendorClass) return [self fail:@"Не найден приватный API камеры." into:error];
    @try {
        SEL classDevice = @selector(copyDefaultVideoDeviceWithStealingBehavior:forPID:clientIDOut:withDeviceAvailabilityChangedHandler:);
        SEL classRelease = @selector(takeBackVideoDevice:forPID:requestDeviceWhenAvailableAgain:informOtherClients:);
        SEL flashStream = @selector(copyStreamForFlashlightWithPosition:deviceType:forDevice:);
        SEL classStream = @selector(copyStreamWithPosition:deviceType:forDevice:);
        SSRecordSignatures((id)_vendorClass, @[NSStringFromSelector(classDevice), NSStringFromSelector(classRelease), NSStringFromSelector(flashStream), NSStringFromSelector(classStream)]);
        if (SSMatches((id)_vendorClass, classDevice, 'p', "iip@") &&
            SSMatches((id)_vendorClass, classRelease, 'v', "pibb") &&
            (SSMatches((id)_vendorClass, flashStream, 'p', "iip") ||
             SSMatches((id)_vendorClass, classStream, 'p', "iip"))) {
            SSBefore(classDevice);
            _deviceRef = [_vendorClass copyDefaultVideoDeviceWithStealingBehavior:1 forPID:getpid() clientIDOut:&_client withDeviceAvailabilityChangedHandler:nil];
            if (!_deviceRef) return [self fail:@"Камера недоступна (C API)." into:error];
            if (SSMatches((id)_vendorClass, flashStream, 'p', "iip")) {
                SSBefore(flashStream);
                _streamRef = [_vendorClass copyStreamForFlashlightWithPosition:1 deviceType:2 forDevice:_deviceRef];
            } else {
                SSBefore(classStream);
                _streamRef = [_vendorClass copyStreamWithPosition:1 deviceType:2 forDevice:_deviceRef];
            }
            return [self setupReferenceStream:error];
        }

        SSRecord(@"→ Object vendor", NO);
        if (SSMatches((id)_vendorClass, @selector(sharedCaptureDeviceVendor), '@', ""))
            _vendor = [_vendorClass sharedCaptureDeviceVendor];
        else if (SSMatches((id)_vendorClass, @selector(sharedInstance), '@', ""))
            _vendor = [_vendorClass sharedInstance];
        if (!_vendor) return [self fail:@"Не найден совместимый интерфейс камеры." into:error];

        SEL regType = @selector(registerClientWithPID:clientDescription:clientPriority:canStealFromClientsWithSamePriority:deviceSharingWithOtherClientsAllowed:clientType:deviceAvailabilityChangedHandler:);
        SEL regPriority = @selector(registerClientWithPID:clientDescription:clientPriority:canStealFromClientsWithSamePriority:deviceSharingWithOtherClientsAllowed:deviceAvailabilityChangedHandler:);
        SEL regDescription = @selector(registerClientWithPID:clientDescription:stealingBehavior:deviceSharingWithOtherClientsAllowed:deviceAvailabilityChangedHandler:);
        SEL regSimple = @selector(registerClientWithPID:stealingBehavior:deviceSharingWithOtherClientsAllowed:deviceAvailabilityChangedHandler:);
        SSRecordSignatures(_vendor, @[NSStringFromSelector(regType), NSStringFromSelector(regPriority), NSStringFromSelector(regDescription), NSStringFromSelector(regSimple)]);
        if (SSMatches(_vendor, regType, 'i', "i@ibbi@")) {
            SSBefore(regType);
            _client = [_vendor registerClientWithPID:getpid() clientDescription:@"St1rsh1ne" clientPriority:1 canStealFromClientsWithSamePriority:NO deviceSharingWithOtherClientsAllowed:YES clientType:1 deviceAvailabilityChangedHandler:nil];
        } else if (SSMatches(_vendor, regPriority, 'i', "i@ibb@")) {
            SSBefore(regPriority);
            _client = [_vendor registerClientWithPID:getpid() clientDescription:@"St1rsh1ne" clientPriority:1 canStealFromClientsWithSamePriority:NO deviceSharingWithOtherClientsAllowed:YES deviceAvailabilityChangedHandler:nil];
        } else if (SSMatches(_vendor, regDescription, 'i', "i@ib@")) {
            SSBefore(regDescription);
            _client = [_vendor registerClientWithPID:getpid() clientDescription:@"St1rsh1ne" stealingBehavior:1 deviceSharingWithOtherClientsAllowed:YES deviceAvailabilityChangedHandler:nil];
        } else if (SSMatches(_vendor, regSimple, 'i', "iib@")) {
            SSBefore(regSimple);
            _client = [_vendor registerClientWithPID:getpid() stealingBehavior:1 deviceSharingWithOtherClientsAllowed:YES deviceAvailabilityChangedHandler:nil];
        } else {
            return [self fail:@"Нет совместимой регистрации клиента камеры." into:error];
        }
        if (!_client) return [self fail:@"Не удалось зарегистрировать клиент камеры." into:error];
        SSRecord(@"Client: registered", NO);
        int status = 0;
        SEL deviceInform = @selector(copyDeviceForClient:informClientWhenDeviceAvailableAgain:error:);
        SEL deviceError = @selector(copyDeviceForClient:error:);
        SEL deviceSimple = @selector(copyDeviceForClient:);
        SEL objectRelease = @selector(takeBackDevice:forClient:informClientWhenDeviceAvailableAgain:);
        SEL objectStream = @selector(copyStreamFromDevice:position:deviceType:deviceClientPriority:allowsStreamControlLoss:error:);
        SEL refRelease = NSSelectorFromString(@"takeBackFlashlightDevice:forPID:");
        SEL refReleaseClient = NSSelectorFromString(@"takeBackDevice:forClient:");
        SSRecordSignatures(_vendor, @[NSStringFromSelector(deviceInform), NSStringFromSelector(deviceError), NSStringFromSelector(deviceSimple), NSStringFromSelector(objectRelease), NSStringFromSelector(objectStream), NSStringFromSelector(flashStream), NSStringFromSelector(refRelease), NSStringFromSelector(refReleaseClient)]);
        // C references must not be stored in ARC-managed object variables.
        BOOL objectPath = SSMatches(_vendor, objectRelease, 'v', "@ib") &&
            (SSMatches(_vendor, objectStream, '@', "@iiibp") || SSMatches(_vendor, flashStream, '@', "ii@"));
        if (objectPath && SSMatches(_vendor, deviceInform, '@', "ibp")) {
            SSBefore(deviceInform);
            _device = [_vendor copyDeviceForClient:_client informClientWhenDeviceAvailableAgain:NO error:&status];
        } else if (objectPath && SSMatches(_vendor, deviceError, '@', "ip")) {
            SSBefore(deviceError);
            _device = [_vendor copyDeviceForClient:_client error:&status];
        } else if (objectPath && SSMatches(_vendor, deviceSimple, '@', "i")) {
            SSBefore(deviceSimple);
            _device = [_vendor copyDeviceForClient:_client];
        } else if (SSMatches(_vendor, deviceSimple, 'p', "i") &&
                   SSMatches(_vendor, flashStream, 'p', "iip") &&
                   (SSMatches(_vendor, refRelease, 'v', "pi") ||
                    SSMatches(_vendor, refReleaseClient, 'v', "pi"))) {
            _refViaVendor = YES;
            SSBefore(deviceSimple);
            _deviceRef = ((SSDeviceRef (*)(id,SEL,int))objc_msgSend)(_vendor, deviceSimple, _client);
            if (!_deviceRef) return [self fail:@"Камера недоступна (copyDeviceForClient:)." into:error];
            SSBefore(flashStream);
            _streamRef = ((SSStreamRef (*)(id,SEL,int,int,SSDeviceRef))objc_msgSend)(_vendor, flashStream, 1, 2, _deviceRef);
            return [self setupReferenceStream:error];
        } else {
            return [self fail:@"Нет безопасно распознанного способа получения камеры/потока." into:error];
        }
        SSRecord([NSString stringWithFormat:@"Device returned: %@, status %d (0x%08X)", _device ? @"yes" : @"no", status, (unsigned)status], NO);
        if (!_device && (uint32_t)status == 0xe00002d5u)
            return [self fail:@"Камера занята. Используй True Tone и сохрани диагностику LED." into:error];
        if (!_device) return [self fail:[NSString stringWithFormat:@"Камера не предоставлена (код %d).", status] into:error];
        status = 0;
        if (SSMatches(_vendor, objectStream, '@', "@iiibp")) {
            SSBefore(objectStream);
            _stream = [_vendor copyStreamFromDevice:_device position:1 deviceType:2 deviceClientPriority:1 allowsStreamControlLoss:NO error:&status];
        } else {
            SSBefore(flashStream);
            _stream = [_vendor copyStreamForFlashlightWithPosition:1 deviceType:2 forDevice:_device];
        }
        if (_stream) SSRecordSignatures(_stream, @[@"setProperty:value:"]);
        if (!_stream || !SSMatches(_stream, @selector(setProperty:value:), 'i', "p@"))
            return [self fail:[NSString stringWithFormat:@"Поток вспышки недоступен (код %d).", status] into:error];
        _connected = YES;
        SSRecord(@"Object stream: ready", NO);
        return YES;
    } @catch (NSException *e) {
        return [self fail:[NSString stringWithFormat:@"Ошибка камеры: %@", e.name] into:error];
    }
}
- (int)setKey:(CFStringRef)key value:(id)value {
    SSRecord([NSString stringWithFormat:@"→ Set %@", (__bridge NSString *)key], NO);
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
    if (ok) { _stockDevice = nil; _stockStoppedAt = NSProcessInfo.processInfo.systemUptime; return YES; }
    return [self fail:@"Не подтверждено отключение штатной вспышки. Проверь фонарик." into:message];
}
- (BOOL)applyMode:(SSMode)mode percent:(int)percent error:(NSString **)message {
    if (message) *message = nil;
    if (percent <= 0) return [self stop:message];
    if (SSRequiresShutdown(NSProcessInfo.processInfo.thermalState)) {
        NSString *cleanup = nil;
        if (![self stop:&cleanup])
            return [self fail:cleanup ?: @"Не подтверждено отключение." into:message];
        return [self fail:@"Критический нагрев. Дай устройству остыть." into:message];
    }
    if (mode == SSTrueTone) return [self applySystemTorch:percent error:message];
    if (mode != SSAmber && mode != SSWhite && mode != SSMix)
        return [self fail:@"Неизвестный режим." into:message];
    if (_stockDevice && ![self stopSystemTorch:message]) return NO;
    if (!_connected) {
        if (_failedOpen)
            return [self fail:@"Повторный запрос остановлен до перезапуска. Доступен True Tone." into:message];
        if (_stockStoppedAt > 0 && NSProcessInfo.processInfo.systemUptime - _stockStoppedAt < 1.0)
            return [self fail:@"Штатный фонарик выключен. Через секунду нажми «Включить вспышку»." into:message];
        NSString *previous = self.lastDiagnostic;
        if ([previous hasPrefix:@"0.4.2 · LED test"] &&
            [[previous stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
                hasSuffix:@"→ copyDeviceForClient:informClientWhenDeviceAvailableAgain:error:"])
            return [self fail:@"Запрос камеры прервался. Ручные LED приостановлены. Сохрани диагностику LED." into:message];
        AVAuthorizationStatus auth = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
        if (auth != AVAuthorizationStatusAuthorized)
            return [self fail:@"Для ручного режима разреши доступ к камере в настройках iOS." into:message];
        SSRecord(@"0.4.2 · LED test", YES);
        SSRecord(@"Camera permission: authorized", NO);
    }
    if (![self connect:message]) {
        _failedOpen = YES;
        NSString *failure = message && *message ? *message : @"Ошибка доступа к камере.";
        SSRecord(failure, NO);
        if (![self releaseConnection]) {
            SSRecord(@"Ошибка освобождения камеры.", NO);
            return [self fail:@"Не удалось подтвердить освобождение камеры." into:message];
        }
        return NO;
    }
    @try {
        int status = [self send:SSComputeLevels(mode, percent)];
        SSRecord([NSString stringWithFormat:@"LED status: %d", status], NO);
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
        if (_deviceRef && _refViaVendor) {
            SEL byPID = NSSelectorFromString(@"takeBackFlashlightDevice:forPID:");
            SEL byClient = NSSelectorFromString(@"takeBackDevice:forClient:");
            if (SSMatches(_vendor, byPID, 'v', "pi")) {
                SSBefore(byPID);
                ((void (*)(id,SEL,SSDeviceRef,pid_t))objc_msgSend)(_vendor, byPID, _deviceRef, getpid());
            } else if (SSMatches(_vendor, byClient, 'v', "pi")) {
                SSBefore(byClient);
                ((void (*)(id,SEL,SSDeviceRef,int))objc_msgSend)(_vendor, byClient, _deviceRef, _client);
            } else ok = NO;
        } else if (_deviceRef) {
            SSBefore(@selector(takeBackVideoDevice:forPID:requestDeviceWhenAvailableAgain:informOtherClients:));
            [_vendorClass takeBackVideoDevice:_deviceRef forPID:getpid() requestDeviceWhenAvailableAgain:NO informOtherClients:YES];
        } else if (_device) {
            SSBefore(@selector(takeBackDevice:forClient:informClientWhenDeviceAvailableAgain:));
            [_vendor takeBackDevice:_device forClient:_client informClientWhenDeviceAvailableAgain:NO];
        }
    } @catch (NSException *e) { ok = NO; NSLog(@"St1rsh1ne: release %@", e); }
    BOOL hadPrivateConnection = _stream || _device || _streamRef || _deviceRef;
    if (hadPrivateConnection) SSRecord(@"→ Release private references", NO);
    _stream = nil;
    _device = nil;
    if (_streamRef) { CFRelease(_streamRef); _streamRef = NULL; }
    if (_deviceRef) { CFRelease(_deviceRef); _deviceRef = NULL; }
    _setter = NULL;
    _client = 0;
    _vendor = nil;
    _connected = NO;
    _refViaVendor = NO;
    if (hadPrivateConnection) SSRecord(ok ? @"Release: OK" : @"Release: failed", NO);
    return ok;
}
- (void)dealloc { [self stop:NULL]; }
@end
