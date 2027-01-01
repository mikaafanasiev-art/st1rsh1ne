#import <UIKit/UIKit.h>
#import <math.h>
#import <QuartzCore/QuartzCore.h>
#import "SSTorch.h"

static UIColor *Color(uint32_t rgb) {
    return [UIColor colorWithRed:((rgb>>16)&255)/255.0 green:((rgb>>8)&255)/255.0 blue:(rgb&255)/255.0 alpha:1];
}
static UILabel *Label(NSString *text, CGFloat size, UIFontWeight weight, UIColor *color) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont systemFontOfSize:size weight:weight];
    label.textColor = color;
    label.numberOfLines = 0;
    return label;
}
static UIColor *ModeColor(SSMode mode) {
    return mode == SSWhite ? Color(0xE4EDFF) : mode == SSMix ? Color(0xFFD29A) : mode == SSTrueTone ? Color(0xF9E8C6) : Color(0xFFAB48);
}
@interface SSStarView : UIView
@property(nonatomic, strong) UIColor *starColor;
@property(nonatomic) BOOL shining;
@property(nonatomic) CGFloat intensity;
@end
@implementation SSStarView
- (void)setShining:(BOOL)shining { _shining = shining; [self setNeedsDisplay]; }
- (void)setIntensity:(CGFloat)intensity { _intensity = MIN(1, MAX(0, intensity)); [self setNeedsDisplay]; }
- (void)setStarColor:(UIColor *)starColor { _starColor = starColor; [self setNeedsDisplay]; }
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGPoint center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    CGFloat r = MIN(self.bounds.size.width, self.bounds.size.height)/2 - 7;
    UIColor *color = self.starColor ?: Color(0xFFAB48);
    if (self.shining) {
        // Soft radial halo behind the mark, linked to the selected brightness.
        CGFloat glow = 0.18 + 0.30*self.intensity;
        NSArray *colors = @[(__bridge id)[color colorWithAlphaComponent:glow].CGColor,
                            (__bridge id)[color colorWithAlphaComponent:glow*0.28].CGColor,
                            (__bridge id)[color colorWithAlphaComponent:0.0].CGColor];
        CGFloat positions[] = {0, 0.5, 1};
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colors, positions);
        if (gradient) {
            CGContextDrawRadialGradient(ctx, gradient, center, 0, center, r, 0);
            CGGradientRelease(gradient);
        }
        CGColorSpaceRelease(space);
    }
    for (int i=0; i<3; i++) {
        CGFloat radius = r - i*17;
        CGContextSetStrokeColorWithColor(ctx, [color colorWithAlphaComponent:self.shining ? 0.15-i*0.025 : 0.055].CGColor);
        CGContextSetLineWidth(ctx, 1);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(center.x-radius, center.y-radius, radius*2,radius*2));
    }
    CGRect disc = CGRectMake(center.x-63,center.y-63,126,126);
    CGContextSetFillColorWithColor(ctx, (_shining ? [color colorWithAlphaComponent:0.16] : Color(0x202126)).CGColor);
    CGContextFillEllipseInRect(ctx, disc);
    CGContextSetStrokeColorWithColor(ctx, (_shining ? [color colorWithAlphaComponent:0.65] : Color(0x35363C)).CGColor);
    CGContextStrokeEllipseInRect(ctx, disc);
    CGFloat s=43, k=8;
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(center.x,center.y-s)];
    [path addQuadCurveToPoint:CGPointMake(center.x+s,center.y) controlPoint:CGPointMake(center.x+k,center.y-k)];
    [path addQuadCurveToPoint:CGPointMake(center.x,center.y+s) controlPoint:CGPointMake(center.x+k,center.y+k)];
    [path addQuadCurveToPoint:CGPointMake(center.x-s,center.y) controlPoint:CGPointMake(center.x-k,center.y+k)];
    [path addQuadCurveToPoint:CGPointMake(center.x,center.y-s) controlPoint:CGPointMake(center.x-k,center.y-k)];
    [path closePath];
    CGContextSaveGState(ctx);
    if (_shining) CGContextSetShadowWithColor(ctx, CGSizeZero, 10 + 16*self.intensity, color.CGColor);
    [(_shining ? color : Color(0x77716A)) setFill];
    [path fill];
    CGContextRestoreGState(ctx);
}
@end

static UISegmentedControl *Segments(NSArray<NSString *> *items, NSString *accessibilityName) {
    UISegmentedControl *s = [[UISegmentedControl alloc] initWithItems:items];
    s.selectedSegmentIndex = 0;
    s.selectedSegmentTintColor = Color(0xFFAB48);
    [s setTitleTextAttributes:@{NSForegroundColorAttributeName:Color(0x151515),NSFontAttributeName:[UIFont systemFontOfSize:13 weight:UIFontWeightSemibold]} forState:UIControlStateSelected];
    [s setTitleTextAttributes:@{NSForegroundColorAttributeName:Color(0xDDD8D1),NSFontAttributeName:[UIFont systemFontOfSize:13 weight:UIFontWeightMedium]} forState:UIControlStateNormal];
    s.accessibilityLabel = accessibilityName;
    [s.heightAnchor constraintEqualToConstant:42].active = YES;
    return s;
}
static UIButton *ActionButton(NSString *text, UIColor *background, UIColor *foreground) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    [b setTitle:text forState:UIControlStateNormal];
    [b setTitleColor:foreground forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    b.backgroundColor = background;
    b.layer.cornerRadius = 16;
    [b.heightAnchor constraintGreaterThanOrEqualToConstant:48].active = YES;
    return b;
}
static UIStackView *BrightnessCard(NSString *heading, UISlider *slider, UILabel **value, NSString *note) {
    UIStackView *card = [UIStackView new];
    card.axis = UILayoutConstraintAxisVertical;
    card.spacing = 10;
    card.layoutMargins = UIEdgeInsetsMake(14,16,14,16);
    card.layoutMarginsRelativeArrangement = YES;
    card.backgroundColor = Color(0x1C1D21);
    card.layer.cornerRadius = 18;
    UIStackView *line = [UIStackView new];
    line.alignment = UIStackViewAlignmentCenter;
    line.distribution = UIStackViewDistributionEqualSpacing;
    [line addArrangedSubview:Label(heading, 16, UIFontWeightSemibold, UIColor.whiteColor)];
    UILabel *label = Label(@"", 17, UIFontWeightSemibold, Color(0xFFAB48));
    label.font = [UIFont monospacedDigitSystemFontOfSize:17 weight:UIFontWeightSemibold];
    [line addArrangedSubview:label];
    if (value) *value = label;
    [card addArrangedSubview:line];
    [card addArrangedSubview:slider];
    if (note.length) [card addArrangedSubview:Label(note, 12, UIFontWeightRegular, Color(0xA5A19B))];
    return card;
}

@interface SSHome : UIViewController
@end
@implementation SSHome {
    SSTorch *_torch;
    SSStarView *_star;
    UIScrollView *_scroll;
    UISegmentedControl *_source, *_mode, *_screenTone;
    UISlider *_brightness, *_screenBrightness, *_overlayBrightness;
    UIStackView *_rearCard, *_screenCard;
    UIButton *_power, *_overlayTone;
    UILabel *_percent, *_screenPercent, *_overlayPercent, *_status, *_note;
    UIView *_screenOverlay;
    CGFloat _savedBrightness;
    BOOL _running, _screenSession, _savedIdleDisabled;
}
- (BOOL)isScreen { return _source.selectedSegmentIndex == 1; }
- (BOOL)isWarm { return _screenTone.selectedSegmentIndex == 1; }
- (UIColor *)screenColor { return [self isWarm] ? Color(0xFFD7A2) : UIColor.whiteColor; }
- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }
- (BOOL)prefersStatusBarHidden { return _screenSession; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = Color(0x101114);
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    _torch = [SSTorch new];

    _scroll = [UIScrollView new];
    _scroll.translatesAutoresizingMaskIntoConstraints = NO;
    _scroll.alwaysBounceVertical = YES;
    [self.view addSubview:_scroll];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [_scroll.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [_scroll.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor],
        [_scroll.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [_scroll.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor]
    ]];
    UIStackView *body = [UIStackView new];
    body.axis = UILayoutConstraintAxisVertical;
    body.spacing = 13;
    body.translatesAutoresizingMaskIntoConstraints = NO;
    [_scroll addSubview:body];
    [NSLayoutConstraint activateConstraints:@[
        [body.topAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.topAnchor constant:17],
        [body.bottomAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.bottomAnchor constant:-22],
        [body.leadingAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.leadingAnchor constant:24],
        [body.trailingAnchor constraintEqualToAnchor:_scroll.contentLayoutGuide.trailingAnchor constant:-24],
        [body.widthAnchor constraintEqualToAnchor:_scroll.frameLayoutGuide.widthAnchor constant:-48]
    ]];
    UILabel *name = Label(@"St1rsh1ne", 34, UIFontWeightHeavy, Color(0xF7F3EB));
    [body addArrangedSubview:name];
    UILabel *sub = Label(@"iPhone 7 Plus · alpha 0.3.1", 13, UIFontWeightMedium, Color(0x9B9690));
    [body addArrangedSubview:sub];
    [body setCustomSpacing:3 afterView:name];

    _source = Segments(@[@"Вспышка", @"Экран"], @"Источник света");
    [_source addTarget:self action:@selector(sourceChanged) forControlEvents:UIControlEventValueChanged];
    [body addArrangedSubview:_source];

    _star = [SSStarView new];
    _star.backgroundColor = UIColor.clearColor;
    _star.contentMode = UIViewContentModeRedraw;
    _star.isAccessibilityElement = NO;
    [_star.heightAnchor constraintEqualToConstant:190].active = YES;
    [body addArrangedSubview:_star];

    _power = ActionButton(@"Включить свет", Color(0xFFAB48), Color(0x151515));
    [_power addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [body addArrangedSubview:_power];
    _status = Label(@"Готово · свет выключен", 13, UIFontWeightMedium, Color(0xBEB7AF));
    _status.textAlignment = NSTextAlignmentCenter;
    _status.accessibilityTraits |= UIAccessibilityTraitUpdatesFrequently;
    [body addArrangedSubview:_status];
    [body setCustomSpacing:7 afterView:_power];

    _mode = Segments(@[@"Amber", @"White", @"Mix", @"True Tone"], @"Режим задней вспышки");
    _mode.selectedSegmentIndex = SSTrueTone;
    [_mode addTarget:self action:@selector(rearChanged) forControlEvents:UIControlEventValueChanged];
    [body addArrangedSubview:_mode];

    _screenTone = Segments(@[@"Белый", @"True Tone"], @"Оттенок экранного фонарика");
    [_screenTone addTarget:self action:@selector(screenChanged) forControlEvents:UIControlEventValueChanged];
    [body addArrangedSubview:_screenTone];

    _brightness = [UISlider new];
    _brightness.minimumValue = 5; _brightness.maximumValue = 100; _brightness.value = 20;
    _brightness.continuous = NO;
    _brightness.accessibilityLabel = @"Яркость вспышки";
    [_brightness addTarget:self action:@selector(rearChanged) forControlEvents:UIControlEventValueChanged];
    UILabel *rearValue = nil;
    _rearCard = BrightnessCard(@"Яркость вспышки", _brightness, &rearValue, @"Без таймера · при выходе свет гаснет.");
    _percent = rearValue;
    [body addArrangedSubview:_rearCard];

    _screenBrightness = [UISlider new];
    _screenBrightness.minimumValue = 5; _screenBrightness.maximumValue = 100; _screenBrightness.value = 60;
    _screenBrightness.continuous = YES;
    _screenBrightness.accessibilityLabel = @"Яркость экранного фонарика";
    [_screenBrightness addTarget:self action:@selector(screenChanged) forControlEvents:UIControlEventValueChanged];
    UILabel *screenValue = nil;
    _screenCard = BrightnessCard(@"Яркость экрана", _screenBrightness, &screenValue, @"Исходная яркость восстановится при выключении.");
    _screenPercent = screenValue;
    [body addArrangedSubview:_screenCard];

    _note = Label(@"", 12, UIFontWeightRegular, Color(0xA5A19B));
    _note.textAlignment = NSTextAlignmentCenter;
    [body addArrangedSubview:_note];
    UIButton *diagnostic = ActionButton(@"Диагностика LED", Color(0x28272B), Color(0xDDD8D1));
    [diagnostic addTarget:self action:@selector(showDiagnostic) forControlEvents:UIControlEventTouchUpInside];
    [body addArrangedSubview:diagnostic];
    if (_torch.lastDiagnostic.length) _status.text = @"Есть журнал последней проверки LED.";

    [self makeScreenOverlay];
    NSNotificationCenter *n = NSNotificationCenter.defaultCenter;
    [n addObserver:self selector:@selector(resign:) name:UIApplicationWillResignActiveNotification object:nil];
    [n addObserver:self selector:@selector(resign:) name:UIApplicationWillTerminateNotification object:nil];
    [n addObserver:self selector:@selector(thermal:) name:NSProcessInfoThermalStateDidChangeNotification object:nil];
    [self render];
}
- (void)showDiagnostic {
    if (_running || _torch.connected) [self shutDown:@"Свет выключен · диагностика"];
    NSString *report = _torch.lastDiagnostic;
    if (!report.length) report = @"Пока нет данных. Сначала попробуй Amber на 5%.";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Диагностика LED" message:report preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Скопировать" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        UIPasteboard.generalPasteboard.string = report;
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Закрыть" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)makeScreenOverlay {
    _screenOverlay = [UIView new];
    _screenOverlay.translatesAutoresizingMaskIntoConstraints = NO;
    _screenOverlay.backgroundColor = UIColor.whiteColor;
    _screenOverlay.hidden = YES;
    _screenOverlay.accessibilityViewIsModal = YES;
    [self.view addSubview:_screenOverlay];
    [NSLayoutConstraint activateConstraints:@[
        [_screenOverlay.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_screenOverlay.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [_screenOverlay.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_screenOverlay.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor]
    ]];

    UIStackView *panel = [UIStackView new];
    panel.translatesAutoresizingMaskIntoConstraints = NO;
    panel.axis = UILayoutConstraintAxisVertical;
    panel.spacing = 9;
    panel.layoutMargins = UIEdgeInsetsMake(14,16,14,16);
    panel.layoutMarginsRelativeArrangement = YES;
    panel.backgroundColor = Color(0x1C1D21);
    panel.layer.cornerRadius = 22;
    [_screenOverlay addSubview:panel];
    UILayoutGuide *safe = _screenOverlay.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [panel.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor constant:20],
        [panel.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor constant:-20],
        [panel.bottomAnchor constraintEqualToAnchor:safe.bottomAnchor constant:-18]
    ]];
    [panel addArrangedSubview:Label(@"Экранный свет", 17, UIFontWeightSemibold, UIColor.whiteColor)];
    _overlayBrightness = [UISlider new];
    _overlayBrightness.minimumValue = 5; _overlayBrightness.maximumValue = 100;
    _overlayBrightness.minimumTrackTintColor = Color(0xFFAB48);
    _overlayBrightness.accessibilityLabel = @"Яркость экрана";
    [_overlayBrightness addTarget:self action:@selector(overlayBrightnessChanged) forControlEvents:UIControlEventValueChanged];
    UIStackView *row = [UIStackView new];
    row.spacing = 12; row.alignment = UIStackViewAlignmentCenter;
    [row addArrangedSubview:_overlayBrightness];
    _overlayPercent = Label(@"60%", 16, UIFontWeightSemibold, Color(0xFFAB48));
    _overlayPercent.font = [UIFont monospacedDigitSystemFontOfSize:16 weight:UIFontWeightSemibold];
    [_overlayPercent.widthAnchor constraintEqualToConstant:52].active = YES;
    [row addArrangedSubview:_overlayPercent];
    [panel addArrangedSubview:row];

    _overlayTone = ActionButton(@"True Tone: выкл.", Color(0x343238), UIColor.whiteColor);
    [_overlayTone addTarget:self action:@selector(toggleScreenTone) forControlEvents:UIControlEventTouchUpInside];
    [panel addArrangedSubview:_overlayTone];
    UIButton *off = ActionButton(@"Выключить экранный свет", Color(0xEFE8DA), Color(0x151515));
    [off addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [panel addArrangedSubview:off];
}
- (void)render {
    BOOL screen = [self isScreen];
    UIColor *c = screen ? ([self isWarm] ? Color(0xFFD7A2) : Color(0xE4EDFF)) : ModeColor((SSMode)_mode.selectedSegmentIndex);
    _star.starColor = c;
    _star.shining = _running;
    _star.intensity = SSNormalizeBrightness((int)lroundf(screen ? _screenBrightness.value : _brightness.value), 100);
    _source.selectedSegmentTintColor = c;
    _mode.hidden = screen;
    _screenTone.hidden = !screen;
    _rearCard.hidden = screen;
    _screenCard.hidden = !screen;
    _mode.selectedSegmentTintColor = c;
    _screenTone.selectedSegmentTintColor = c;
    BOOL needsStop = _running || _torch.connected;
    _power.backgroundColor = needsStop ? Color(0x27272C) : c;
    [_power setTitle:needsStop ? @"Выключить свет" : screen ? @"Включить экран" : @"Включить вспышку" forState:UIControlStateNormal];
    [_power setTitleColor:needsStop ? c : Color(0x151515) forState:UIControlStateNormal];
    _percent.textColor = c;
    _percent.text = [NSString stringWithFormat:@"%d%%", (int)lroundf(_brightness.value)];
    _brightness.accessibilityValue = _percent.text;
    _brightness.minimumTrackTintColor = c;

    _screenPercent.textColor = c;
    _screenPercent.text = [NSString stringWithFormat:@"%d%%", (int)lroundf(_screenBrightness.value)];
    _screenBrightness.minimumTrackTintColor = c;
    _screenBrightness.accessibilityValue = _screenPercent.text;
    _overlayBrightness.value = _screenBrightness.value;
    _overlayBrightness.accessibilityValue = _screenPercent.text;
    _overlayPercent.text = _screenPercent.text;
    _overlayTone.selected = [self isWarm];
    [_overlayTone setTitle:[self isWarm] ? @"True Tone: вкл." : @"True Tone: выкл." forState:UIControlStateNormal];
    _overlayTone.backgroundColor = [self isWarm] ? Color(0x614426) : Color(0x343238);
    _screenOverlay.backgroundColor = [self screenColor];

    if (screen)
        _note.text = @"True Tone здесь — программный тёплый оттенок экрана, а не системная функция дисплея.";
    else if (_mode.selectedSegmentIndex == SSTrueTone)
        _note.text = @"True Tone · штатный фонарик iOS без принудительного управления цветом.";
    else
        _note.text = @"Ручной LED · экспериментально. Первый тест на 5%. При сбое открой диагностику.";
}
- (void)sourceChanged {
    // Switching sources never powers the new light on automatically.
    if (_running || _torch.connected) [self shutDown:@"Свет выключен · смена источника"];
    else _status.text = @"Готово · свет выключен";
    [self render];
}
- (void)toggle {
    if (_running || _torch.connected) { [self shutDown:@"Свет выключен"]; return; }
    if (NSProcessInfo.processInfo.thermalState >= NSProcessInfoThermalStateSerious) {
        _status.text = @"Устройство нагрелось. Дай ему остыть."; return;
    }
    if ([self isScreen]) {
        _savedBrightness = UIScreen.mainScreen.brightness;
        _screenSession = YES;
        _screenOverlay.hidden = NO;
        _scroll.accessibilityElementsHidden = YES;
        [self setNeedsStatusBarAppearanceUpdate];
        [self applyScreenBrightness];
        _running = YES;
        _status.text = @"Экранный свет включён";
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _overlayTone);
    } else {
        NSString *message = nil;
        _running = [_torch applyMode:(SSMode)_mode.selectedSegmentIndex percent:(int)lroundf(_brightness.value) error:&message];
        _status.text = _running ? (_mode.selectedSegmentIndex == SSTrueTone ? @"Штатный фонарик включён" : @"Команда отправлена · проверь цвет") : (message ?: @"Не удалось активировать свет.");
    }
    if (_running) {
        _savedIdleDisabled = UIApplication.sharedApplication.idleTimerDisabled;
        UIApplication.sharedApplication.idleTimerDisabled = YES;

    }
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    [self render];
}
- (void)rearChanged {
    if (_running && !_screenSession) {
        NSString *message = nil;
        if (![_torch applyMode:(SSMode)_mode.selectedSegmentIndex percent:(int)lroundf(_brightness.value) error:&message])
            [self shutDown:message ?: @"Не удалось изменить свет."];
        else
            _status.text = _mode.selectedSegmentIndex == SSTrueTone ? @"Штатный фонарик включён" : @"Команда отправлена · проверь цвет";
    }
    [self render];
}
- (void)applyScreenBrightness {
    if (_screenSession) UIScreen.mainScreen.brightness = SSNormalizeBrightness((int)lroundf(_screenBrightness.value), 100);
}
- (void)screenChanged {
    if (_screenSession && NSProcessInfo.processInfo.thermalState >= NSProcessInfoThermalStateSerious) {
        [self shutDown:@"Выключено · высокая температура"];
        return;
    }
    [self applyScreenBrightness];
    [self render];
}
- (void)overlayBrightnessChanged {
    _screenBrightness.value = _overlayBrightness.value;
    [self screenChanged];
}
- (void)toggleScreenTone {
    _screenTone.selectedSegmentIndex = [self isWarm] ? 0 : 1;
    [self screenChanged];
}
- (void)shutDown:(NSString *)reason {
    BOOL wasRunning = _running;
    if (_screenSession) {
        UIScreen.mainScreen.brightness = _savedBrightness;
        _screenSession = NO;
        _screenOverlay.hidden = YES;
        _scroll.accessibilityElementsHidden = NO;
        [self setNeedsStatusBarAppearanceUpdate];
        UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification, _power);
    }
    NSString *error = nil;
    BOOL ok = [_torch stop:&error];
    _running = NO;
    if (wasRunning) UIApplication.sharedApplication.idleTimerDisabled = _savedIdleDisabled;
    _status.text = ok ? reason : (error ?: @"Не подтверждено отключение света.");
    [self render];
}
- (void)resign:(NSNotification *)note {
    if (_running || _screenSession || _torch.connected) [self shutDown:@"Выключено при выходе из приложения"];
}
- (void)thermal:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self->_running && NSProcessInfo.processInfo.thermalState >= NSProcessInfoThermalStateSerious)
            [self shutDown:@"Выключено · высокая температура"];
    });
}
- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    if (_screenSession) UIScreen.mainScreen.brightness = _savedBrightness;
}
@end

@interface SSAppDelegate : UIResponder <UIApplicationDelegate>
@property(nonatomic, strong) UIWindow *window;
@end
@implementation SSAppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [SSHome new];
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    [self.window makeKeyAndVisible];
    return YES;
}
@end
int main(int argc, char **argv) {
    @autoreleasepool { return UIApplicationMain(argc, argv, nil, NSStringFromClass(SSAppDelegate.class)); }
}
