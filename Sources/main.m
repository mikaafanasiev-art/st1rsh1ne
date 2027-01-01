#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <math.h>
#import <QuartzCore/QuartzCore.h>
#import "SSTorch.h"
#import "SSThermal.h"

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

#import "ColorWheel.h"
static UIImage *SSSpectrum(void) {
    static UIImage *image;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const size_t n = 600;
        NSMutableData *data = [NSMutableData dataWithLength:n*n*4];
        uint8_t *bytes = data.mutableBytes;
        for (size_t y=0;y<n;y++) for (size_t x=0;x<n;x++) {
            uint32_t c=SSColorAt((x+0.5)*2/n-1,(y+0.5)*2/n-1);
            size_t k=(y*n+x)*4;
            bytes[k]=c>>16; bytes[k+1]=c>>8; bytes[k+2]=c; bytes[k+3]=255;
        }
        CGColorSpaceRef space=CGColorSpaceCreateDeviceRGB();
        CGDataProviderRef provider=CGDataProviderCreateWithCFData((__bridge CFDataRef)data);
        CGImageRef ref=CGImageCreate(n,n,8,32,n*4,space,kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big,provider,NULL,true,kCGRenderingIntentDefault);
        if (ref) { image=[UIImage imageWithCGImage:ref]; CGImageRelease(ref); }
        CGDataProviderRelease(provider);
        CGColorSpaceRelease(space);
    });
    return image;
}

@interface SSColorWheel : UIControl
@property(nonatomic) uint32_t rgb;
- (void)displayRGB:(uint32_t)rgb;
@end
@implementation SSColorWheel
- (instancetype)init {
    if ((self=[super initWithFrame:CGRectZero])) {
        self.backgroundColor=UIColor.clearColor;
        self.opaque=NO;
        self.contentMode=UIViewContentModeRedraw;
        self.isAccessibilityElement=YES;
        self.accessibilityLabel=@"Цвет экранного света";
        self.accessibilityTraits=UIAccessibilityTraitAdjustable;
        self.accessibilityHint=@"Смахни вверх или вниз для выбора оттенка или белого цвета.";
        NSLayoutConstraint *height=[self.heightAnchor constraintEqualToConstant:206];
        height.priority=999; height.active=YES;
    }
    return self;
}
- (CGFloat)radius { return MAX(1, MIN(self.bounds.size.width,self.bounds.size.height)/2-13); }
- (CGPoint)centerPoint { return CGPointMake(CGRectGetMidX(self.bounds),CGRectGetMidY(self.bounds)); }
- (void)displayRGB:(uint32_t)rgb {
    if (_rgb == rgb) return;
    _rgb=rgb;
    self.accessibilityValue=[NSString stringWithFormat:@"#%06X",(unsigned)rgb];
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    CGPoint p=[self centerPoint];
    CGFloat r=[self radius];
    CGRect disk=CGRectMake(p.x-r,p.y-r,2*r,2*r);
    CGContextRef ctx=UIGraphicsGetCurrentContext();
    CGContextSaveGState(ctx);
    [[UIBezierPath bezierPathWithOvalInRect:disk] addClip];
    [SSSpectrum() drawInRect:disk];
    CGContextRestoreGState(ctx);
    CGFloat h=0,s=0;
    UIColor *selected=Color(_rgb);
    [selected getHue:&h saturation:&s brightness:NULL alpha:NULL];
    CGFloat x=p.x+r*s*sin(SS_TAU*h), y=p.y-r*s*cos(SS_TAU*h);
    CGRect marker=CGRectMake(x-10,y-10,20,20);
    CGContextSetShadowWithColor(ctx, CGSizeMake(0,1), 3, UIColor.blackColor.CGColor);
    CGContextSetFillColorWithColor(ctx,selected.CGColor);
    CGContextFillEllipseInRect(ctx,marker);
    CGContextSetStrokeColorWithColor(ctx,UIColor.whiteColor.CGColor);
    CGContextSetLineWidth(ctx,3);
    CGContextStrokeEllipseInRect(ctx,marker);
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    CGPoint p=[self centerPoint];
    return hypot(point.x-p.x,point.y-p.y)<=[self radius]+12;
}
- (void)pick:(uint32_t)rgb {
    if (rgb==_rgb) return;
    [self displayRGB:rgb];
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}
- (void)track:(UITouch *)touch {
    CGPoint p=[self centerPoint], q=[touch locationInView:self];
    CGFloat r=[self radius];
    [self pick:SSColorAt((q.x-p.x)/r,(q.y-p.y)/r)];
}
- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event { [self track:touch]; return YES; }
- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event { [self track:touch]; return YES; }
- (void)endTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event { if (touch) [self track:touch]; }
- (void)step:(int)direction {
    CGFloat h=0,s=0;
    [Color(_rgb) getHue:&h saturation:&s brightness:NULL alpha:NULL];
    int i=s<0.01 ? 12 : (int)lround(h*12)%12;
    i=(i+direction+13)%13;
    double a=SS_TAU*i/12;
    [self pick:i==12 ? 0xffffff : SSColorAt(sin(a),-cos(a))];
}
- (void)accessibilityIncrement { [self step:1]; }
- (void)accessibilityDecrement { [self step:-1]; }
@end

@interface SSHome : UIViewController
@end
@implementation SSHome {
    SSTorch *_torch;
    SSStarView *_star;
    UIScrollView *_scroll;
    UISegmentedControl *_source, *_mode, *_screenTone;
    UISlider *_brightness, *_screenBrightness, *_overlayBrightness;
    UIStackView *_rearCard, *_screenCard;
    UIButton *_power;
    UISegmentedControl *_overlayTone;
    SSColorWheel *_wheel, *_overlayWheel;
    uint32_t _rgb;
    NSUInteger _rearGeneration;
    BOOL _rearPending;
    int _lastPercent;
    UILabel *_heat, *_overlayHeat;
    UILabel *_percent, *_screenPercent, *_overlayPercent, *_status, *_note;
    UIView *_screenOverlay;
    CGFloat _savedBrightness;
    BOOL _running, _screenSession, _savedIdleDisabled;
}
- (SSMode)rearMode {
    switch (_mode.selectedSegmentIndex) {
        case 1: return SSAmber;
        case 2: return SSMix;
        default: return SSTrueTone;
    }
}
- (BOOL)isScreen { return _source.selectedSegmentIndex == 1; }
- (BOOL)isWarm { return _screenTone.selectedSegmentIndex == 1; }
- (BOOL)isRGB { return _screenTone.selectedSegmentIndex == 2; }
- (UIColor *)screenColor { if ([self isRGB]) return Color(_rgb); return [self isWarm] ? Color(0xFFD7A2) : UIColor.whiteColor; }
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
    UILabel *sub = Label(@"iPhone 7 Plus · alpha 0.4.5", 13, UIFontWeightMedium, Color(0x9B9690));
    [body addArrangedSubview:sub];
    [body setCustomSpacing:3 afterView:name];

    _source = Segments(@[@"Вспышка", @"Экран"], @"Источник света");
    [_source addTarget:self action:@selector(sourceChanged) forControlEvents:UIControlEventValueChanged];
    [body addArrangedSubview:_source];

    _star = [SSStarView new];
    _star.backgroundColor = UIColor.clearColor;
    _star.contentMode = UIViewContentModeRedraw;
    _star.isAccessibilityElement = NO;
    NSLayoutConstraint *starHeight = [_star.heightAnchor constraintEqualToConstant:190];
    starHeight.priority = 999; starHeight.active = YES;
    [body addArrangedSubview:_star];
    _wheel = [SSColorWheel new];
    [body addArrangedSubview:_wheel];
    _scroll.delaysContentTouches = NO;

    _power = ActionButton(@"Включить свет", Color(0xFFAB48), Color(0x151515));
    [_power addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [body addArrangedSubview:_power];
    _status = Label(@"Готово · свет выключен", 13, UIFontWeightMedium, Color(0xBEB7AF));
    _status.textAlignment = NSTextAlignmentCenter;
    _status.accessibilityTraits |= UIAccessibilityTraitUpdatesFrequently;
    [body addArrangedSubview:_status];
    _heat = Label(@"", 14, UIFontWeightSemibold, Color(0xFFB05D));
    _heat.textAlignment = NSTextAlignmentCenter;
    [body addArrangedSubview:_heat];
    [body setCustomSpacing:7 afterView:_power];

    _mode = Segments(@[@"True Tone", @"Amber", @"Mix"], @"Режим задней вспышки");
    _mode.selectedSegmentIndex = 0;
    [_mode addTarget:self action:@selector(rearChanged) forControlEvents:UIControlEventValueChanged];
    [body addArrangedSubview:_mode];

    _rgb = 0xFF8030;
    _screenTone = Segments(@[@"Белый", @"True Tone", @"RGB"], @"Оттенок экранного фонарика");
    [_screenTone addTarget:self action:@selector(screenChanged) forControlEvents:UIControlEventValueChanged];
    [body addArrangedSubview:_screenTone];

    _brightness = [UISlider new];
    _brightness.minimumValue = 5; _brightness.maximumValue = 100; _brightness.value = 5;
    _brightness.continuous = YES;
    _brightness.accessibilityLabel = @"Яркость вспышки";
    [_brightness addTarget:self action:@selector(liveRearBrightness) forControlEvents:UIControlEventValueChanged];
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
    if (![_torch restoreMode]) _status.text = @"Проверь режим Amber в Пункте управления.";

    [self makeScreenOverlay];
    NSNotificationCenter *n = NSNotificationCenter.defaultCenter;
    [n addObserver:self selector:@selector(resign:) name:UIApplicationWillResignActiveNotification object:nil];
    [n addObserver:self selector:@selector(resign:) name:UIApplicationWillTerminateNotification object:nil];
    [self updateHeatWarning];
    [n addObserver:self selector:@selector(thermal:) name:NSProcessInfoThermalStateDidChangeNotification object:nil];
    [n addObserver:self selector:@selector(thermal:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [self render];
}
- (void)showDiagnostic {
    if (_running || _torch.connected) [self shutDown:@"Свет выключен · диагностика"];
    NSString *report = _torch.lastDiagnostic;
    if (!report.length) report = @"Пока нет данных. Включи фонарик.";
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
    _overlayHeat = Label(@"", 14, UIFontWeightSemibold, Color(0xFFB05D));
    [panel addArrangedSubview:_overlayHeat];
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

    _overlayBrightness.continuous = YES;
    _overlayTone = Segments(@[@"Белый", @"True Tone", @"RGB"], @"Оттенок экрана");
    [_overlayTone addTarget:self action:@selector(overlayToneChanged) forControlEvents:UIControlEventValueChanged];
    [panel addArrangedSubview:_overlayTone];
    _overlayWheel = [SSColorWheel new];
    [panel addArrangedSubview:_overlayWheel];
    for (SSColorWheel *wheel in @[_wheel, _overlayWheel])
        [wheel addTarget:self action:@selector(rgbChanged:) forControlEvents:UIControlEventValueChanged];
    UIButton *off = ActionButton(@"Выключить экранный свет", Color(0xEFE8DA), Color(0x151515));
    [off addTarget:self action:@selector(toggle) forControlEvents:UIControlEventTouchUpInside];
    [panel addArrangedSubview:off];
}
- (void)render {
    BOOL screen = [self isScreen];
    UIColor *c = screen ? ([self isWarm] ? Color(0xFFD7A2) : Color(0xE4EDFF)) : ModeColor([self rearMode]);
    _star.starColor = screen && [self isRGB] ? [self screenColor] : c;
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
    if (!_overlayBrightness.tracking) _overlayBrightness.value = _screenBrightness.value;
    _overlayBrightness.accessibilityValue = _screenPercent.text;
    _overlayPercent.text = _screenPercent.text;
    _overlayTone.selectedSegmentIndex = _screenTone.selectedSegmentIndex;
    _star.hidden = screen && [self isRGB];
    _wheel.hidden = !_star.hidden;
    _overlayWheel.hidden = ![self isRGB];
    if ([self isRGB]) {
        [_wheel displayRGB:_rgb];
        [_overlayWheel displayRGB:_rgb];
    }
    _screenOverlay.backgroundColor = [self screenColor];

    if (screen && [self isRGB])
        _note.text = [NSString stringWithFormat:@"RGB · #%06X", (unsigned)_rgb];
    else if (screen)
        _note.text = @"True Tone здесь — программный тёплый оттенок экрана, а не системная функция дисплея.";
    else if ([self rearMode] == SSTrueTone)
        _note.text = @"True Tone временно выбирает штатный режим. При выключении вернём прежнюю настройку Amber.";
    else
        _note.text = @"Нужен активный твик Amber. На время свечения меняется общий режим фонарика и камеры. При выключении вернём прежний режим.";
}
- (void)sourceChanged {
    // Switching sources never powers the new light on automatically.
    if (_running || _torch.connected) [self shutDown:@"Свет выключен · смена источника"];
    else _status.text = @"Готово · свет выключен";
    [self render];
}
- (void)toggle {
    if (_running || _torch.connected) { [self shutDown:@"Свет выключен"]; return; }
    [self updateHeatWarning];
    if (SSRequiresShutdown(NSProcessInfo.processInfo.thermalState)) {
        return;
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
        _lastPercent = (int)lroundf(_brightness.value);
        _running = [_torch applyMode:[self rearMode] percent:(int)lroundf(_brightness.value) error:&message];
        _status.text = _running ? (_torch.activeStatus) : (message ?: @"Не удалось активировать свет.");
    }
    if (_running) {
        _savedIdleDisabled = UIApplication.sharedApplication.idleTimerDisabled;
        UIApplication.sharedApplication.idleTimerDisabled = YES;

    }
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    [self render];
}
- (void)liveRearBrightness {
    [self render];
    if (!_running || _screenSession || _rearPending) return;
    _rearPending = YES;
    NSUInteger generation = _rearGeneration;
    // Coalesce drag events without waiting for finger-up. Read the newest value.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 33 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (generation != self->_rearGeneration) return;
        self->_rearPending = NO;
        if (self->_running && !self->_screenSession && ![self isScreen] &&
            self->_lastPercent != (int)lroundf(self->_brightness.value)) [self rearChanged];
    });
}
- (void)rearChanged {
    ++_rearGeneration;
    _rearPending = NO;
    _lastPercent = (int)lroundf(_brightness.value);
    if (_running && !_screenSession) {
        NSString *message = nil;
        if (![_torch applyMode:[self rearMode] percent:(int)lroundf(_brightness.value) error:&message])
            [self shutDown:message ?: @"Не удалось изменить свет."];
        else
            _status.text = _torch.activeStatus;
    }
    [self render];
}
- (void)applyScreenBrightness {
    if (_screenSession) UIScreen.mainScreen.brightness = SSNormalizeBrightness((int)lroundf(_screenBrightness.value), 100);
}
- (void)screenChanged {
    if (_screenSession && SSRequiresShutdown(NSProcessInfo.processInfo.thermalState)) {
        [self shutDown:@"Выключено из-за критического нагрева"];
        return;
    }
    [self applyScreenBrightness];
    [self render];
}
- (void)overlayBrightnessChanged {
    _screenBrightness.value = _overlayBrightness.value;
    [self screenChanged];
}
- (void)rgbChanged:(SSColorWheel *)wheel {
    _rgb = wheel.rgb;
    [_wheel displayRGB:_rgb];
    [_overlayWheel displayRGB:_rgb];
    _screenOverlay.backgroundColor = Color(_rgb);
    _note.text = [NSString stringWithFormat:@"RGB · #%06X", (unsigned)_rgb];
}
- (void)overlayToneChanged {
    _screenTone.selectedSegmentIndex = _overlayTone.selectedSegmentIndex;
    [self screenChanged];
}
- (void)shutDown:(NSString *)reason {
    ++_rearGeneration; _rearPending = NO;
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
- (void)updateHeatWarning {
    NSProcessInfoThermalState state = NSProcessInfo.processInfo.thermalState;
    NSString *message = nil;
    if (SSRequiresShutdown(state))
        message = @"Критический нагрев. Дай iPhone остыть.";
    else if (SSRequiresWarning(state))
        message = @"iPhone сильно нагрелся. Уменьши яркость или выключи свет.";
    _heat.text = _overlayHeat.text = message;
    _heat.hidden = _overlayHeat.hidden = !message;
}
- (void)thermal:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        [self updateHeatWarning];
        if ((self->_running || self->_screenSession || self->_torch.connected) &&
            SSRequiresShutdown(NSProcessInfo.processInfo.thermalState))
            [self shutDown:@"Выключено из-за критического нагрева"];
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
