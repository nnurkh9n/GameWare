// GWMenu.mm - floating settings button + declarative tabbed panel.
//
// Rows bind to Config member pointers. The catalog generates persistence;
// new controls must still be added to the appropriate page explicitly.

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>

#include "GWMenu.hpp"
#include "GWConfig.hpp"
#include "GWDevice.hpp"
#include "GWRuntime.hpp"
#include "GWFeatures.hpp"
#include "GWSkinCatalog.hpp"

#import <QuartzCore/CAShapeLayer.h>

#include <cstdarg>
#include <cmath>
#include <cstring>

using namespace gw;

static UIWindow* gWindow = nil;
static id gSceneObserver = nil;
static NSTimer* gCanvasTimer = nil;
static void ApplyUiSettings();

static CGRect SafeBounds(UIView* root) {
    CGRect bounds = UIEdgeInsetsInsetRect(root.bounds, root.safeAreaInsets);
    return CGRectInset(bounds, 8, 8);
}

static CGRect ClampToSafeBounds(CGRect frame, UIView* root) {
    CGRect safe = SafeBounds(root);
    frame.origin.x = MAX(CGRectGetMinX(safe), MIN(frame.origin.x, CGRectGetMaxX(safe) - frame.size.width));
    frame.origin.y = MAX(CGRectGetMinY(safe), MIN(frame.origin.y, CGRectGetMaxY(safe) - frame.size.height));
    return frame;
}

// ---------------------------------------------------------------- feature snapshots
// The menu never performs gameplay writes. It reads this read-only reflection
// of the feature engine; the bridge is implemented in GWFeatures.mm.

static std::vector<gw::LogLine> logs;

static void RefreshFeatureSnapshots() {
    logs = gw::Features::Logs();
}

// ---------------------------------------------------------------- styling
static UIColor* Accent()   { return [UIColor colorWithRed:0.65 green:0.37 blue:0.96 alpha:1]; }
static UIColor* CardBg()   { return [UIColor colorWithWhite:1.0 alpha:0.045]; }
static UIColor* CardEdge() { return [UIColor colorWithWhite:1.0 alpha:0.07]; }
static UIColor* TextMain() { return [UIColor whiteColor]; }
static UIColor* TextDim()  { return [UIColor colorWithWhite:0.55 alpha:1]; }

static UILabel* MakeLabel(NSString* text, CGFloat size, UIColor* color, UIFontWeight weight) {
    UILabel* l = [[UILabel alloc] init];
    l.text = text;
    l.font = [UIFont systemFontOfSize:size weight:weight];
    l.textColor = color;
    l.numberOfLines = 1;
    return l;
}

static UIView* Card(NSString* title, CGFloat width) {
    UIView* v = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 0)];
    v.backgroundColor = CardBg();
    v.layer.cornerRadius = 10;
    v.layer.borderWidth = 1;
    v.layer.borderColor = CardEdge().CGColor;
    UILabel* t = MakeLabel([title uppercaseString], 10, TextDim(), UIFontWeightSemibold);
    t.frame = CGRectMake(12, 8, width - 24, 14);
    [v addSubview:t];
    CGFloat h = 28;
    for (UIView* s in v.subviews) h = MAX(h, CGRectGetMaxY(s.frame) + 4);
    v.frame = CGRectMake(0, 0, width, h);
    return v;
}

static void AppendRow(UIView* card, UIView* row, CGFloat* y, CGFloat width) {
    row.frame = CGRectMake(0, *y, width, row.frame.size.height);
    [card addSubview:row];
    *y += row.frame.size.height;
    CGRect f = card.frame;
    f.size.height = *y + 4;
    card.frame = f;
}

static void AppendCard(UIScrollView* sv, UIView* card) {
    CGFloat off = 10;
    for (UIView* v in sv.subviews) off = MAX(off, CGRectGetMaxY(v.frame) + 10);
    card.frame = CGRectOffset(card.frame, 0, off);
    [sv addSubview:card];
    sv.contentSize = CGSizeMake(sv.bounds.size.width, CGRectGetMaxY(card.frame) + 16);
}

// ---------------------------------------------------------------- bound rows

static UIView* ToggleRow(CGFloat w, NSString* title, bool Config::*m, void (^after)(bool) = nil) {
    UIView* row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 42)];
    UILabel* l = MakeLabel(title, 13, TextMain(), UIFontWeightRegular);
    l.frame = CGRectMake(12, 0, w - 80, 42);
    l.numberOfLines = 2;
    [row addSubview:l];
    UISwitch* sw = [[UISwitch alloc] initWithFrame:CGRectMake(w - 62, 6, 51, 31)];
    sw.onTintColor = Accent();
    sw.on = (Cfg().*m);
    sw.transform = CGAffineTransformMakeScale(0.78, 0.78);
    [sw addAction:[UIAction actionWithHandler:^(UIAction* a) {
        BOOL v = ((UISwitch*)a.sender).isOn;
        Cfg().*m = v;
        if (m == &Config::fabHidden) ApplyUiSettings();
        SaveConfig();
        if (after) after(v);
    }] forControlEvents:UIControlEventValueChanged];
    [row addSubview:sw];
    return row;
}

static UIView* SliderRow(CGFloat w, NSString* title, float Config::*m, float lo, float hi) {
    UIView* row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 56)];
    UILabel* l = MakeLabel(title, 13, TextMain(), UIFontWeightRegular);
    l.frame = CGRectMake(12, 0, w - 100, 24);
    [row addSubview:l];
    UILabel* val = MakeLabel([NSString stringWithFormat:@"%.2f", Cfg().*m], 11,
                             TextDim(), UIFontWeightMedium);
    val.textAlignment = NSTextAlignmentRight;
    val.frame = CGRectMake(w - 88, 0, 76, 24);
    [row addSubview:val];
    UISlider* sl = [[UISlider alloc] initWithFrame:CGRectMake(10, 24, w - 20, 30)];
    sl.minimumValue = lo; sl.maximumValue = hi; sl.value = (Cfg().*m);
    sl.minimumTrackTintColor = Accent();
    [sl addAction:[UIAction actionWithHandler:^(UIAction* a) {
        UISlider* s = (UISlider*)a.sender;
        val.text = [NSString stringWithFormat:@"%.2f", s.value];
        Cfg().*m = s.value;
        if (m == &Config::menuScale) ApplyUiSettings();
        SaveConfig();
    }] forControlEvents:UIControlEventValueChanged];
    [row addSubview:sl];
    return row;
}

static UIView* IntSliderRow(CGFloat w, NSString* title, int Config::*m, int lo, int hi) {
    UIView* row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 56)];
    UILabel* l = MakeLabel(title, 13, TextMain(), UIFontWeightRegular);
    l.frame = CGRectMake(12, 0, w - 100, 24);
    [row addSubview:l];
    UILabel* val = MakeLabel([NSString stringWithFormat:@"%d", Cfg().*m], 11,
                             TextDim(), UIFontWeightMedium);
    val.textAlignment = NSTextAlignmentRight;
    val.frame = CGRectMake(w - 88, 0, 76, 24);
    [row addSubview:val];
    UISlider* sl = [[UISlider alloc] initWithFrame:CGRectMake(10, 24, w - 20, 30)];
    sl.minimumValue = (float)lo; sl.maximumValue = (float)hi; sl.value = (float)(Cfg().*m);
    sl.minimumTrackTintColor = Accent();
    [sl addAction:[UIAction actionWithHandler:^(UIAction* a) {
        int v = (int)lroundf(((UISlider*)a.sender).value);
        val.text = [NSString stringWithFormat:@"%d", v];
        Cfg().*m = v;
        if (m == &Config::fabSize) ApplyUiSettings();
        SaveConfig();
    }] forControlEvents:UIControlEventValueChanged];
    [row addSubview:sl];
    return row;
}

static UIView* PickerRow(CGFloat w, NSString* title, int Config::*m, NSArray<NSString*>* opts) {
    BOOL stacked = w < 360;
    UIView* row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, stacked ? 72 : 42)];
    UILabel* l = MakeLabel(title, 13, TextMain(), UIFontWeightRegular);
    l.frame = stacked ? CGRectMake(12, 0, w - 24, 30) : CGRectMake(12, 0, w - 150, 42);
    l.numberOfLines = 2;
    [row addSubview:l];
    UIButton* b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.tag = 77;
    b.frame = stacked ? CGRectMake(12, 30, w - 24, 36) : CGRectMake(w - 138, 7, 126, 28);
    NSInteger idx = MIN(MAX(0, Cfg().*m), (NSInteger)opts.count - 1);
    [b setTitle:opts[idx] forState:UIControlStateNormal];
    [b setTitleColor:TextMain() forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
    b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
    b.layer.cornerRadius = 8;
    [b addAction:[UIAction actionWithHandler:^(UIAction* a) {
        NSInteger current = MAX(0, MIN(Cfg().*m, (NSInteger)opts.count - 1));
        Cfg().*m = (int)((current + 1) % opts.count);
        [(UIButton*)a.sender setTitle:opts[Cfg().*m] forState:UIControlStateNormal];
        SaveConfig();
    }] forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:b];
    return row;
}

static UIView* ColorRow(CGFloat w, NSString* title, int Config::*m) {
    BOOL stacked = w < 360;
    UIView* row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, stacked ? 72 : 42)];
    UILabel* l = MakeLabel(title, 13, TextMain(), UIFontWeightRegular);
    l.frame = stacked ? CGRectMake(12, 0, w - 24, 30) : CGRectMake(12, 0, w - 150, 42);
    l.numberOfLines = 2;
    [row addSubview:l];
    UIButton* b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.tag = 77;
    b.frame = stacked ? CGRectMake(12, 30, w - 24, 36) : CGRectMake(w - 138, 10, 126, 22);
    b.layer.cornerRadius = 6;
    b.layer.borderWidth = 1;
    b.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.2].CGColor;
    b.titleLabel.font = [UIFont systemFontOfSize:10 weight:UIFontWeightMedium];
    float rgba[4];
    PaletteColor(Cfg().*m, rgba);
    b.backgroundColor = [UIColor colorWithRed:rgba[0] green:rgba[1] blue:rgba[2] alpha:0.55];
    [b setTitle:@(PaletteName(Cfg().*m)) forState:UIControlStateNormal];
    [b setTitleColor:TextMain() forState:UIControlStateNormal];
    [b addAction:[UIAction actionWithHandler:^(UIAction* a) {
        int current = Cfg().*m;
        if (current < 0 || current >= kPaletteCount) current = 0;
        Cfg().*m = (current + 1) % kPaletteCount;
        float c[4]; PaletteColor(Cfg().*m, c);
        UIButton* bb = (UIButton*)a.sender;
        bb.backgroundColor = [UIColor colorWithRed:c[0] green:c[1] blue:c[2] alpha:0.55];
        [bb setTitle:@(PaletteName(Cfg().*m)) forState:UIControlStateNormal];
        SaveConfig();
    }] forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:b];
    return row;
}

static UIView* FieldRow(CGFloat w, NSString* label, NSString* placeholder,
                        char* buf, size_t cap, UITextField* __strong* out) {
    UIView* row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 68)];
    UILabel* l = MakeLabel(label, 11, TextDim(), UIFontWeightMedium);
    l.frame = CGRectMake(12, 0, w - 24, 18);
    [row addSubview:l];
    UITextField* tf = [[UITextField alloc] initWithFrame:CGRectMake(10, 20, w - 20, 34)];
    tf.text = @(buf); tf.placeholder = placeholder;
    tf.textColor = TextMain();
    tf.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
    tf.backgroundColor = [UIColor colorWithWhite:1 alpha:0.06];
    tf.layer.cornerRadius = 8;
    tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
    tf.autocorrectionType = UITextAutocorrectionTypeNo;
    tf.returnKeyType = UIReturnKeyDone;
    [tf addAction:[UIAction actionWithHandler:^(UIAction* a) {
        UITextField* f = (UITextField*)a.sender;
        strncpy(buf, f.text.UTF8String ?: "", cap - 1);
        buf[cap - 1] = 0;
        SaveConfig();
    }] forControlEvents:UIControlEventEditingDidEnd];
    [row addSubview:tf];
    if (out) *out = tf;
    return row;
}

static UIView* ButtonRow(CGFloat w, NSString* title, void (^cb)(void)) {
    UIView* row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 44)];
    UIButton* b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.frame = CGRectMake(10, 5, w - 20, 34);
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:TextMain() forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.07];
    b.layer.cornerRadius = 8;
    b.enabled = (cb != nil);
    b.alpha = b.enabled ? 1.0 : 0.4;
    [b addAction:[UIAction actionWithHandler:^(UIAction* a) { if (cb) cb(); }]
        forControlEvents:UIControlEventTouchUpInside];
    [row addSubview:b];
    return row;
}

// short adders
static void AddT(UIView* c, CGFloat* y, CGFloat w, NSString* s, bool Config::*m,
                 void (^after)(bool) = nil) { AppendRow(c, ToggleRow(w, s, m, after), y, w); }
static void AddS(UIView* c, CGFloat* y, CGFloat w, NSString* s, float Config::*m,
                 float lo, float hi) { AppendRow(c, SliderRow(w, s, m, lo, hi), y, w); }
static void AddSI(UIView* c, CGFloat* y, CGFloat w, NSString* s, int Config::*m,
                  int lo, int hi) { AppendRow(c, IntSliderRow(w, s, m, lo, hi), y, w); }
static void AddP(UIView* c, CGFloat* y, CGFloat w, NSString* s, int Config::*m,
                 NSArray<NSString*>* o) { AppendRow(c, PickerRow(w, s, m, o), y, w); }
static void AddC(UIView* c, CGFloat* y, CGFloat w, NSString* s, int Config::*m) {
    AppendRow(c, ColorRow(w, s, m), y, w);
}
static void AddF(UIView* c, CGFloat* y, CGFloat w, NSString* label, NSString* ph,
                 char* buf, size_t cap, UITextField* __strong* out = nullptr) {
    AppendRow(c, FieldRow(w, label, ph, buf, cap, out), y, w);
}
static void AddB(UIView* c, CGFloat* y, CGFloat w, NSString* s, void (^cb)(void)) {
    AppendRow(c, ButtonRow(w, s, cb), y, w);
}

static NSArray<NSString*>* Opts(int n, ...) {
    NSMutableArray* a = [NSMutableArray array];
    va_list ap; va_start(ap, n);
    for (int i = 0; i < n; ++i) [a addObject:va_arg(ap, NSString*)];
    va_end(ap);
    return a;
}

// ---------------------------------------------------------------- passthrough

@interface CFPassthroughView : UIView
@end
@implementation CFPassthroughView
- (UIView*)hitTest:(CGPoint)point withEvent:(UIEvent*)event {
    UIView* hit = [super hitTest:point withEvent:event];
    return (hit == self) ? nil : hit;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    ApplyUiSettings();
}
- (void)safeAreaInsetsDidChange {
    [super safeAreaInsetsDidChange];
    [self setNeedsLayout];
}
@end

// Match the two orientations declared by CounterFlame 1.4.1. UIKit owns
// the window geometry; the overlay must not request a scene rotation.
@interface GWOverlayController : UIViewController
- (void)syncOrientation;
@end
@implementation GWOverlayController {
    CGSize _lastSize;
    UIInterfaceOrientation _lastOrientation;
    CGSize _appliedSize;
    CGAffineTransform _appliedTf;
}
- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskLandscape;
}
- (UIInterfaceOrientation)preferredInterfaceOrientationForPresentation {
    UIInterfaceOrientation current = self.viewIfLoaded.window.windowScene.interfaceOrientation;
    return UIInterfaceOrientationIsLandscape(current) ? current : UIInterfaceOrientationLandscapeRight;
}
// The game renders landscape through Unity while UIKit stays portrait in some
// launches. A secondary window cannot rotate the scene, so the overlay view is
// laid out in landscape space and rotated to match the device orientation.
- (void)syncOrientation {
    if (!self.view) return;
    UIWindowScene* scene = self.view.window.windowScene;
    if (!scene) return;
    CGRect sb = scene.coordinateSpace.bounds;
    if (sb.size.width < 2 || sb.size.height < 2) return;
    const BOOL hostPortrait = sb.size.height > sb.size.width;
    CGAffineTransform tf = CGAffineTransformIdentity;
    CGSize target = sb.size;
    if (hostPortrait) {
        UIDeviceOrientation o = UIDevice.currentDevice.orientation;
        CGFloat angle = (o == UIDeviceOrientationLandscapeRight) ? -M_PI_2 : M_PI_2;
        tf = CGAffineTransformMakeRotation(angle);
        target = CGSizeMake(sb.size.height, sb.size.width);
    }
    if (CGSizeEqualToSize(target, _appliedSize) &&
        CGAffineTransformEqualToTransform(tf, _appliedTf)) return;
    _appliedSize = target;
    _appliedTf = tf;
    UIView* v = self.view;
    v.transform = CGAffineTransformIdentity;
    v.bounds = CGRectMake(0, 0, target.width, target.height);
    v.center = CGPointMake(CGRectGetMidX(sb), CGRectGetMidY(sb));
    v.transform = tf;
    Log("[layout] overlay host=%.0fx%.0f target=%.0fx%.0f rotated=%d",
        sb.size.width, sb.size.height, target.width, target.height, hostPortrait ? 1 : 0);
    // Never re-enter UIKit layout from inside a layout pass.
    dispatch_async(dispatch_get_main_queue(), ^{ ApplyUiSettings(); });
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    UIWindowScene* scene = self.view.window.windowScene;
    if (!scene) return;
    CGSize size = self.view.bounds.size;
    UIInterfaceOrientation orientation = scene.interfaceOrientation;
    if (CGSizeEqualToSize(size, _lastSize) && orientation == _lastOrientation) return;
    _lastSize = size;
    _lastOrientation = orientation;
    CGSize sceneSize = scene.coordinateSpace.bounds.size;
    Log("[layout] scene=%.0fx%.0f overlay=%.0fx%.0f landscape=%d",
        sceneSize.width, sceneSize.height, size.width, size.height,
        (int)UIInterfaceOrientationIsLandscape(orientation));
}
@end

@interface GWOverlayWindow : UIWindow
@end
@implementation GWOverlayWindow
- (UIView*)hitTest:(CGPoint)point withEvent:(UIEvent*)event {
    UIView* hit = [super hitTest:point withEvent:event];
    if (hit == self || hit == self.rootViewController.view) return nil;
    return hit;
}
@end

// ---------------------------------------------------------------- ESP canvas

@interface GWEspCanvas : UIView
- (void)reloadSnapshot;
@end

@implementation GWEspCanvas
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.userInteractionEnabled = NO;
        self.opaque = NO;
        self.contentMode = UIViewContentModeRedraw;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    }
    return self;
}
- (void)reloadSnapshot { [self setNeedsDisplay]; }
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    const CGSize size = self.bounds.size;
    if (size.width < 2 || size.height < 2) return;

    RefreshFeatureSnapshots();
    const Config& cfg = Cfg();
    // Streamer mode: while the screen is captured the canvas renders nothing,
    // so a recording cannot pick up the ESP boxes, the FOV circle or the log.
    if (cfg.streamerMode && gw::ScreenCaptured()) return;

    // Aim FOV circle.
    float fovNorm = gw::Features::FovCircleNorm();
    if (fovNorm > 0.0f) {
        float radius = fovNorm * 0.5f * size.width;
        radius = MIN(MAX(radius, 4.0f), size.height);
        CGContextSetStrokeColorWithColor(ctx, [Accent() colorWithAlphaComponent:0.55].CGColor);
        CGContextSetLineWidth(ctx, 1.0f);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(size.width * 0.5f - radius, size.height * 0.5f - radius,
                                                     radius * 2.0f, radius * 2.0f));
    }

    // ESP boxes.
    for (const auto& e : gw::Features::Esp()) {
        CGRect box = CGRectMake(e.x * size.width, e.y * size.height,
                                MAX(2.0, e.w * size.width), MAX(2.0, e.h * size.height));
        float rgba[4] = {1, 0.16f, 0.16f, 1};
        PaletteColor(e.friendly ? cfg.colorTeam : cfg.colorEnemy, rgba);
        UIColor* col = [UIColor colorWithRed:rgba[0] green:rgba[1] blue:rgba[2] alpha:0.95];
        if (cfg.espBox) {
            CGContextSetStrokeColorWithColor(ctx, col.CGColor);
            CGContextSetLineWidth(ctx, 1.4f);
            CGContextStrokeRect(ctx, box);
        }
        if (cfg.espHealth && e.health >= 0.0f) {
            float frac = MIN(MAX(e.health, 0.0f), 1.0f);
            CGRect bar = CGRectMake(box.origin.x - 5.0f, box.origin.y, 3.0f, box.size.height);
            CGContextSetFillColorWithColor(ctx, [[UIColor colorWithWhite:0.05 alpha:0.7] CGColor]);
            CGContextFillRect(ctx, bar);
            CGFloat h = box.size.height * frac;
            CGRect fill = CGRectMake(bar.origin.x, bar.origin.y + (box.size.height - h), bar.size.width, h);
            UIColor* hc = frac > 0.5f ? [UIColor colorWithRed:0.25 green:0.95 blue:0.4 alpha:0.95]
                                      : [UIColor colorWithRed:1 green:0.3 blue:0.25 alpha:0.95];
            CGContextSetFillColorWithColor(ctx, hc.CGColor);
            CGContextFillRect(ctx, fill);
        }
        if (cfg.espName || cfg.espDistance) {
            NSMutableArray<NSString*>* parts = [NSMutableArray array];
            if (cfg.espName && !e.name.empty()) [parts addObject:@(e.name.c_str())];
            if (cfg.espDistance)
                [parts addObject:[NSString stringWithFormat:@"%.0fm", e.distance]];
            if (parts.count) {
                NSString* label = [parts componentsJoinedByString:@" "];
                NSDictionary* attrs = @{
                    NSFontAttributeName: [UIFont monospacedSystemFontOfSize:9 weight:UIFontWeightMedium],
                    NSForegroundColorAttributeName: col,
                    NSBackgroundColorAttributeName: [UIColor colorWithWhite:0 alpha:0.45],
                };
                CGFloat tw = MIN(box.size.width, 180.0);
                [label drawInRect:CGRectMake(box.origin.x, box.origin.y - 12.0, MAX(tw, 40.0), 12.0)
                   withAttributes:attrs];
            }
        }
    }

    // Event log (bottom-left).
    CGFloat logY = size.height - 10.0 - (CGFloat)logs.size() * 12.0;
    if (logY < 8.0) logY = 8.0;
    for (const auto& l : logs) {
        if (logY + 12.0 > size.height - 4.0) break;
        NSDictionary* attrs = @{
            NSFontAttributeName: [UIFont monospacedSystemFontOfSize:9 weight:UIFontWeightMedium],
            NSForegroundColorAttributeName:
                [UIColor colorWithRed:l.r green:l.g blue:l.b alpha:0.92],
        };
        [@(l.text.c_str()) drawInRect:CGRectMake(10.0, logY, MAX(10.0, size.width * 0.6), 12.0)
                       withAttributes:attrs];
        logY += 12.0;
    }
}
@end

// ---------------------------------------------------------------- floating button

@interface CFFab : UIView <UIGestureRecognizerDelegate>
@property(nonatomic, copy) void (^onTap)(void);
- (instancetype)initWithSize:(CGFloat)size;
- (void)setDiameter:(CGFloat)size;
- (void)applyHiddenState:(BOOL)hidden;
- (void)handleTap:(UITapGestureRecognizer*)g;
- (void)handleTriple:(UITapGestureRecognizer*)g;
- (void)handlePan:(UIPanGestureRecognizer*)g;
- (void)handlePinch:(UIPinchGestureRecognizer*)g;
- (void)handlePress:(UILongPressGestureRecognizer*)g;
@end

@implementation CFFab { CGSize _startSize; UILabel* _glyph; }
- (instancetype)initWithSize:(CGFloat)size {
    if ((self = [super initWithFrame:CGRectMake(0, 0, size, size)])) {
        self.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.85];
        self.layer.cornerRadius = size / 2;
        self.layer.borderWidth = 1;
        self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
        _glyph = MakeLabel(@"GW", 14, TextMain(), UIFontWeightHeavy);
        _glyph.textAlignment = NSTextAlignmentCenter;
        _glyph.frame = self.bounds;
        _glyph.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_glyph];
        UITapGestureRecognizer* tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)];
        [self addGestureRecognizer:tap];
        UITapGestureRecognizer* tri = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTriple:)];
        tri.numberOfTapsRequired = 3;
        [self addGestureRecognizer:tri];
        [tap requireGestureRecognizerToFail:tri];
        UIPanGestureRecognizer* pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
        pan.delegate = self;
        [self addGestureRecognizer:pan];
        UIPinchGestureRecognizer* pinch = [[UIPinchGestureRecognizer alloc] initWithTarget:self action:@selector(handlePinch:)];
        pinch.delegate = self;
        [self addGestureRecognizer:pinch];
        UILongPressGestureRecognizer* press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handlePress:)];
        press.minimumPressDuration = 0.6;
        [self addGestureRecognizer:press];
    }
    return self;
}
- (void)setDiameter:(CGFloat)size {
    CGRect f = self.frame; f.size = CGSizeMake(size, size); self.frame = f;
    if (self.superview) {
        self.frame = ClampToSafeBounds(f, self.superview);
    }
    self.layer.cornerRadius = size / 2;
    _glyph.font = [UIFont systemFontOfSize:MAX(11.0, size * 0.25) weight:UIFontWeightHeavy];
}
- (void)applyHiddenState:(BOOL)hidden {
    CGFloat size = hidden ? 22 : (Cfg().fabSize > 24 ? Cfg().fabSize : 56);
    self.alpha = hidden ? 0.28 : 1.0;
    [self setDiameter:size];
    self.backgroundColor = hidden ? [UIColor colorWithWhite:0.10 alpha:0.5]
                                  : [UIColor colorWithWhite:0.06 alpha:0.85];
    _glyph.hidden = hidden;
    Cfg().fabHidden = hidden;
}
- (void)handleTap:(UITapGestureRecognizer*)g {
    if (!Cfg().fabHidden && self.onTap) self.onTap();
}
- (void)handleTriple:(UITapGestureRecognizer*)g { [self applyHiddenState:NO]; SaveConfig(); }
- (void)handlePan:(UIPanGestureRecognizer*)g {
    CGPoint d = [g translationInView:self.superview];
    CGRect f = self.frame;
    f.origin.x += d.x; f.origin.y += d.y;
    f = ClampToSafeBounds(f, self.superview);
    self.frame = f;
    [g setTranslation:CGPointZero inView:self.superview];
    if (g.state == UIGestureRecognizerStateEnded) {
        Cfg().fabX = f.origin.x; Cfg().fabY = f.origin.y; SaveUi();
    }
}
- (void)handlePinch:(UIPinchGestureRecognizer*)g {
    if (Cfg().fabHidden) return;
    if (g.state == UIGestureRecognizerStateBegan) _startSize = self.frame.size;
    CGFloat size = MAX(40.0, MIN(110.0, _startSize.width * g.scale));
    [self setDiameter:size];
    if (g.state == UIGestureRecognizerStateEnded || g.state == UIGestureRecognizerStateCancelled) {
        Cfg().fabSize = (int)lround(size); SaveUi();
    }
}
- (void)handlePress:(UILongPressGestureRecognizer*)g {
    if (g.state != UIGestureRecognizerStateBegan) return;
    [self applyHiddenState:!Cfg().fabHidden]; SaveConfig();
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer*)a
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer*)b { return YES; }
@end

// ---------------------------------------------------------------- streamer mode
// While the screen is captured (ReplayKit broadcast, recording, AirPlay mirror,
// or a screenshot flash) the overlay is concealed with alpha, never `hidden`:
// the panel keeps its own visibility state and nothing re-lays out. The game
// window is never touched, so the landscape presentation stays as it was.

static int gConcealedMask = 0;

static void ApplyStreamerState() {
    UIView* root = gWindow.rootViewController.view;
    if (!root) return;
    const Config& cfg = Cfg();
    const bool capturing = cfg.streamerMode && ScreenCaptured();
    int mask = 0;
    if (capturing) {
        if (cfg.streamerHideEsp)  mask |= 1;
        if (cfg.streamerHideMenu) mask |= 2;
        if (cfg.streamerHideFab)  mask |= 4;
    }

    UIView* canvas = [root viewWithTag:97];
    UIView* panel  = [root viewWithTag:99];
    CFFab*  fab    = (CFFab*)[root viewWithTag:98];

    // Enforced on every tick, not only on transitions: ApplyUiSettings() may
    // reset the fab alpha underneath a running capture.
    if (canvas) {
        if (mask & 1) canvas.alpha = 0.0;
        else if (canvas.alpha == 0.0) canvas.alpha = 1.0;
    }
    if (panel) {
        if (mask & 2) {
            panel.alpha = 0.0;
            panel.userInteractionEnabled = NO;
        } else if (panel.alpha == 0.0) {
            panel.alpha = 1.0;
            panel.userInteractionEnabled = YES;
        }
    }
    if (fab) {
        if (mask & 4) {
            fab.alpha = 0.0;
            fab.userInteractionEnabled = NO;
        } else if (fab.alpha == 0.0) {
            fab.userInteractionEnabled = YES;
            [fab applyHiddenState:Cfg().fabHidden];
        }
    }

    if (mask == gConcealedMask) return;
    const bool wasConcealed = gConcealedMask != 0;
    gConcealedMask = mask;
    if (mask) Log("[streamer] overlay concealed (mask=%d)", mask);
    else if (wasConcealed) Log("[streamer] overlay restored");
}

// ---------------------------------------------------------------- skin picker
// Previews come from a generated atlas packed into the dylib; the picker only
// writes config, the feature engine owns what (if anything) is applied.

static UIImage* SkinAtlasImage() {
    static UIImage* atlas = nil;
    if (atlas) return atlas;
    NSData* data = [NSData dataWithBytes:skins::kAtlasJPEG length:skins::kAtlasJPEGLength];
    atlas = [UIImage imageWithData:data];
    if (!atlas) Log("[skins] atlas decode failed (%u bytes)", skins::kAtlasJPEGLength);
    return atlas;
}

static UIImage* SkinTileImage(unsigned index) {
    UIImage* atlas = SkinAtlasImage();
    if (!atlas || !atlas.CGImage || index >= skins::kTileCount) return nil;
    const unsigned cols = skins::kAtlasColumns;
    CGRect cell = CGRectMake((CGFloat)(index % cols) * (CGFloat)skins::kAtlasCellW,
                             (CGFloat)(index / cols) * (CGFloat)skins::kAtlasCellH,
                             (CGFloat)skins::kAtlasCellW, (CGFloat)skins::kAtlasCellH);
    CGImageRef tile = CGImageCreateWithImageInRect(atlas.CGImage, cell);
    if (!tile) return nil;
    UIImage* image = [UIImage imageWithCGImage:tile];
    CGImageRelease(tile);
    return image;
}

static const skins::Category& SelectedCategory() {
    const int count = (int)skins::kCategoryCount;
    const int index = MIN(MAX(Cfg().invCategory, 0), count - 1);
    return skins::kCategories[index];
}

static int SelectedWeaponIndex(const skins::Category& category) {
    return MIN(MAX(Cfg().invWeaponSel, 0), (int)category.count - 1);
}

static bool SkinIsApplied(const char* id) {
    return (Cfg().skinId[0] && strcmp(Cfg().skinId, id) == 0) ||
           (Cfg().invKnifeId[0] && strcmp(Cfg().invKnifeId, id) == 0) ||
           (Cfg().invGlovesId[0] && strcmp(Cfg().invGlovesId, id) == 0);
}

static void ApplySkinPick(unsigned tile) {
    if (tile >= skins::kTileCount) return;
    const char* id = skins::kTiles[tile].id;
    const char* category = SelectedCategory().label;
    if (strcmp(category, "Knives") == 0) {
        strncpy(Cfg().invKnifeId, id, sizeof(Cfg().invKnifeId) - 1);
        Cfg().invKnifeId[sizeof(Cfg().invKnifeId) - 1] = 0;
        Cfg().invKnife = true;
    } else if (strcmp(category, "Gloves") == 0) {
        strncpy(Cfg().invGlovesId, id, sizeof(Cfg().invGlovesId) - 1);
        Cfg().invGlovesId[sizeof(Cfg().invGlovesId) - 1] = 0;
        Cfg().invGloves = true;
    } else {
        strncpy(Cfg().invWeaponId, id, sizeof(Cfg().invWeaponId) - 1);
        Cfg().invWeaponId[sizeof(Cfg().invWeaponId) - 1] = 0;
        strncpy(Cfg().skinId, id, sizeof(Cfg().skinId) - 1);
        Cfg().skinId[sizeof(Cfg().skinId) - 1] = 0;
    }
    Cfg().invSkinSel = (int)tile;
    SaveConfig();
    Log("[skins] picked %s (%s)", id, category);
}

static UIView* ChipsRow(CGFloat w, NSArray<NSString*>* titles, NSInteger selected,
                        void (^onPick)(NSInteger)) {
    const CGFloat pad = 10, gap = 6, height = 26;
    UIFont* font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
    CGFloat x = pad, y = 6;
    UIView* row = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, height + 12)];
    for (NSUInteger i = 0; i < titles.count; ++i) {
        NSString* title = titles[i];
        CGFloat tw = ceil([title sizeWithAttributes:@{NSFontAttributeName: font}].width) + 16;
        tw = MIN(tw, w - 2 * pad);
        if (x > pad && x + tw + pad > w) { x = pad; y += height + gap; }
        UIButton* b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = CGRectMake(x, y, tw, height);
        b.titleLabel.font = font;
        b.layer.cornerRadius = height / 2;
        const BOOL on = ((NSInteger)i == selected);
        b.backgroundColor = on ? [Accent() colorWithAlphaComponent:0.32]
                               : [UIColor colorWithWhite:1 alpha:0.07];
        [b setTitle:title forState:UIControlStateNormal];
        [b setTitleColor:on ? TextMain() : TextDim() forState:UIControlStateNormal];
        NSInteger index = (NSInteger)i;
        [b addAction:[UIAction actionWithHandler:^(UIAction* a) { if (onPick) onPick(index); }]
            forControlEvents:UIControlEventTouchUpInside];
        [row addSubview:b];
        x += tw + gap;
    }
    CGRect frame = row.frame;
    frame.size.height = y + height + 8;
    row.frame = frame;
    return row;
}

static UIView* SkinGridRow(CGFloat w, const skins::Weapon& weapon, void (^onPick)(unsigned)) {
    const CGFloat pad = 8, gap = 6;
    const int cols = w >= 460 ? 5 : w >= 380 ? 4 : 3;
    const CGFloat cw = (w - 2 * pad - gap * (cols - 1)) / cols;
    const CGFloat imgH = cw * 0.66f;
    const CGFloat ch = imgH + 16.0f;
    const NSInteger rows = ((NSInteger)weapon.count + cols - 1) / cols;
    UIView* grid = [[UIView alloc] initWithFrame:
        CGRectMake(0, 0, w, 8.0f + rows * (ch + gap) + 4.0f)];
    for (unsigned i = 0; i < weapon.count; ++i) {
        const unsigned tile = (unsigned)weapon.first + i;
        const NSInteger col = (NSInteger)(i % cols), row = (NSInteger)(i / cols);
        UIButton* b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(pad + col * (cw + gap), 8.0f + row * (ch + gap), cw, ch);
        b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.05];
        b.layer.cornerRadius = 7;
        b.layer.borderColor = Accent().CGColor;
        b.layer.borderWidth = SkinIsApplied(skins::kTiles[tile].id) ? 1.5 : 0.0;
        UIImageView* preview = [[UIImageView alloc] initWithImage:SkinTileImage(tile)];
        preview.frame = CGRectMake(2, 2, cw - 4, imgH);
        preview.contentMode = UIViewContentModeScaleAspectFit;
        preview.userInteractionEnabled = NO;
        [b addSubview:preview];
        UILabel* caption = MakeLabel(@(skins::kTiles[tile].label), 8, TextDim(), UIFontWeightMedium);
        caption.textAlignment = NSTextAlignmentCenter;
        caption.frame = CGRectMake(2, imgH + 1, cw - 4, 13);
        caption.adjustsFontSizeToFitWidth = YES;
        caption.minimumScaleFactor = 0.7;
        [b addSubview:caption];
        [b addAction:[UIAction actionWithHandler:^(UIAction* a) { if (onPick) onPick(tile); }]
            forControlEvents:UIControlEventTouchUpInside];
        [grid addSubview:b];
    }
    return grid;
}

// ---------------------------------------------------------------- panel

@interface CFPanel : UIView
- (void)selectTab:(NSInteger)index;
- (void)refresh;
- (void)updateStatusWithText:(NSString*)text;
- (void)refreshStatus;
- (void)reloadList;
- (void)buildHeader;
- (void)buildTabs;
- (void)buildPages;
- (void)buildRagePage:(UIScrollView*)page;
- (void)buildLegitPage:(UIScrollView*)page;
- (void)buildVisPage:(UIScrollView*)page;
- (void)buildMiscPage:(UIScrollView*)page;
- (void)buildAmbPage:(UIScrollView*)page;
- (void)buildInvPage:(UIScrollView*)page;
- (void)rebuildInvPage;
- (void)buildCfgPage:(UIScrollView*)page;
@end

@implementation CFPanel {
    NSMutableArray<UIButton*>* _tabs;
    NSMutableArray<UIScrollView*>* _pages;
    NSInteger _active;
    UILabel* _status;
    UITextField* _cfgName;
    UILabel* _cfgList;
    CGSize _builtSize;
    BOOL _compactLayout;
    BOOL _buildingLayout;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor colorWithWhite:0.05 alpha:0.94];
        self.layer.cornerRadius = 12;
        self.layer.borderWidth = 1;
        self.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.14].CGColor;
        _active = 0;
        _builtSize = frame.size;
        _compactLayout = frame.size.width <= 520;
        [self buildHeader];
        [self buildTabs];
        [self buildPages];
    }
    return self;
}

- (void)buildHeader {
    UILabel* t = MakeLabel(@"GameWare", 13, Accent(), UIFontWeightHeavy);
    t.frame = CGRectMake(12, 8, 180, 20);
    [self addSubview:t];
    _status = MakeLabel(@"features: loading...", 9, TextDim(), UIFontWeightRegular);
    _status.frame = CGRectMake(12, 26, self.bounds.size.width - 24, 22);
    _status.numberOfLines = 2;
    [self addSubview:_status];
    UIButton* x = [UIButton buttonWithType:UIButtonTypeSystem];
    [x setTitle:@"✕" forState:UIControlStateNormal];
    [x setTitleColor:TextDim() forState:UIControlStateNormal];
    x.frame = CGRectMake(self.bounds.size.width - 42, 6, 34, 30);
    __weak CFPanel* weakSelf = self;
    [x addAction:[UIAction actionWithHandler:^(UIAction* a) {
        [weakSelf endEditing:YES];
        weakSelf.hidden = YES;
    }]
        forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:x];
}

- (void)buildTabs {
    NSArray* names = @[@"Rage", @"Legit", @"Visuals", @"Misc", @"World", @"Inventory", @"Settings"];
    UIScrollView* rail = _compactLayout
        ? [[UIScrollView alloc] initWithFrame:CGRectMake(8, 52, self.bounds.size.width - 16, 42)]
        : [[UIScrollView alloc] initWithFrame:CGRectMake(6, 54, 94, self.bounds.size.height - 60)];
    rail.showsVerticalScrollIndicator = !_compactLayout;
    rail.showsHorizontalScrollIndicator = NO;
    rail.alwaysBounceHorizontal = _compactLayout;
    _tabs = [NSMutableArray array];
    CGFloat y = 0;
    __weak CFPanel* weakSelf = self;
    for (NSString* n in names) {
        UIButton* b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.frame = _compactLayout ? CGRectMake(y, 2, 82, 38) : CGRectMake(0, y, 94, 38);
        [b setTitle:n forState:UIControlStateNormal];
        b.titleLabel.font = [UIFont systemFontOfSize:10 weight:UIFontWeightSemibold];
        [b setTitleColor:TextMain() forState:UIControlStateNormal];
        b.backgroundColor = [UIColor colorWithWhite:1 alpha:0.05];
        b.layer.cornerRadius = 7;
        NSInteger idx = [_tabs count];
        [b addAction:[UIAction actionWithHandler:^(UIAction* a) { [weakSelf selectTab:idx]; }]
            forControlEvents:UIControlEventTouchUpInside];
        [rail addSubview:b];
        [_tabs addObject:b];
        y += _compactLayout ? 88 : 44;
    }
    rail.contentSize = _compactLayout ? CGSizeMake(y, 42) : CGSizeMake(94, y);
    [self addSubview:rail];
}

- (UIScrollView*)newPage {
    CGFloat x = _compactLayout ? 8 : 108;
    CGFloat top = _compactLayout ? 100 : 54;
    CGFloat leftInset = _compactLayout ? 16 : 114;
    UIScrollView* sv = [[UIScrollView alloc] initWithFrame:
        CGRectMake(x, top, MAX(1, self.bounds.size.width - leftInset),
                   MAX(1, self.bounds.size.height - top - 8))];
    sv.showsVerticalScrollIndicator = YES;
    sv.hidden = YES;
    [self addSubview:sv];
    return sv;
}

- (void)buildPages {
    _pages = [NSMutableArray array];
    for (int i = 0; i < 7; ++i) [_pages addObject:[self newPage]];
    [self buildRagePage:_pages[0]];
    [self buildLegitPage:_pages[1]];
    [self buildVisPage:_pages[2]];
    [self buildMiscPage:_pages[3]];
    [self buildAmbPage:_pages[4]];
    [self buildInvPage:_pages[5]];
    [self buildCfgPage:_pages[6]];
    [self selectTab:0];
}

- (void)buildRagePage:(UIScrollView*)sv {
    CGFloat w = sv.bounds.size.width, y = 28;
    UIView* c = Card(@"MAIN", w);
    AddT(c, &y, w, @"Enabled", &Config::rageEnabled);
    AddT(c, &y, w, @"Silent Aim", &Config::rageSilentAim);
    AddT(c, &y, w, @"Automatic Fire", &Config::rageAutoFire);
    AddS(c, &y, w, @"Aim FOV", &Config::aimFovPx, 0, 500);
    AddS(c, &y, w, @"Aim Speed", &Config::rageAimSpeed, 0, 20);
    AddS(c, &y, w, @"Reaction Time", &Config::rageReactionTime, 0, 500);
    AddS(c, &y, w, @"Kill Delay", &Config::rageKillDelay, 0, 500);
    AddS(c, &y, w, @"Max Walls", &Config::rageMaxWalls, 0, 10);
    AddS(c, &y, w, @"Backtrack", &Config::backtrackTime, 0, 500);
    AddT(c, &y, w, @"Selftrack", &Config::rageSelftrack);
    AddT(c, &y, w, @"Spoof FPS", &Config::rageSpoofFps);
    AddT(c, &y, w, @"Refine Shot", &Config::rageRefineShot);
    AddT(c, &y, w, @"Field of View", &Config::rageFovOn);
    AddT(c, &y, w, @"Rapid Fire", &Config::rageRapidFire);
    AppendCard(sv, c);

    y = 28; c = Card(@"SELECTION", w);
    AddP(c, &y, w, @"Weapon Profile", &Config::rageWeaponProfile,
         Opts(7, @"Global", @"Pistols", @"SMGs", @"Rifles", @"Shotguns", @"Snipers", @"LMGs"));
    AddT(c, &y, w, @"Head", &Config::rageHitHead);
    AddT(c, &y, w, @"Chest", &Config::rageHitChest);
    AddT(c, &y, w, @"Stomach", &Config::rageHitStomach);
    AddT(c, &y, w, @"Arms", &Config::rageHitArms);
    AddT(c, &y, w, @"Legs", &Config::rageHitLegs);
    AddT(c, &y, w, @"Feet", &Config::rageHitFeet);
    AddT(c, &y, w, @"Extrapolation", &Config::rageExtrapolation);
    AddT(c, &y, w, @"Hit Chance", &Config::rageHitChance);
    AddT(c, &y, w, @"Double Tap (HC)", &Config::rageDoubleTapHC);
    AddT(c, &y, w, @"Strict", &Config::rageStrict);
    AddS(c, &y, w, @"Min Damage", &Config::rageMinDamage, 0, 200);
    AddP(c, &y, w, @"Quick Stop", &Config::rageQuickStopMode,
         Opts(4, @"Early", @"Between Shots", @"Force Accuracy", @"In Air"));
    AddT(c, &y, w, @"Quick Scope", &Config::rageQuickScope);
    AppendCard(sv, c);

    y = 28; c = Card(@"OTHER", w);
    AddP(c, &y, w, @"History", &Config::rageHistory, Opts(3, @"Disabled", @"Minimum", @"Maximum"));
    AddT(c, &y, w, @"Delay Shot: On Peek", &Config::rageDelayOnPeek);
    AddT(c, &y, w, @"Delay Shot: Unlag", &Config::rageDelayUnlag);
    AddT(c, &y, w, @"Delay Shot: Lethal", &Config::rageDelayLethal);
    AddP(c, &y, w, @"Remove Spread", &Config::rageRemoveSpread, Opts(3, @"Off", @"Full", @"Seed Only"));
    AddT(c, &y, w, @"Only Scope", &Config::rageOnlyScope);
    AddT(c, &y, w, @"Force Shot", &Config::rageForceShot);
    AddT(c, &y, w, @"Peek Assist", &Config::ragePeekAssist);
    AddT(c, &y, w, @"Duck Peek", &Config::rageDuckPeek);
    AddT(c, &y, w, @"Quick Peek", &Config::rageQuickPeek);
    AddC(c, &y, w, @"Quick Peek Color", &Config::ragePeekColor);
    AddT(c, &y, w, @"Retreat On Shot", &Config::rageRetreatOnShot);
    AddT(c, &y, w, @"Auto Stop", &Config::rageAutoStop);
    AddT(c, &y, w, @"Double Precision", &Config::rageDoublePrecision);
    AddT(c, &y, w, @"Double Tap", &Config::rageDoubleTap);
    AddP(c, &y, w, @"Double Tap Mode", &Config::rageDoubleTapMode, Opts(2, @"Fast", @"Slow"));
    AddSI(c, &y, w, @"Double Tap Shots", &Config::rageDoubleTapShots, 1, 10);
    AddSI(c, &y, w, @"Max Charge", &Config::rageDoubleTapCharge, 0, 20);
    AddT(c, &y, w, @"Stop On Shift", &Config::rageStopOnShift);
    AddT(c, &y, w, @"Tickbase Shift", &Config::rageTickbaseShift);
    AppendCard(sv, c);

    y = 28; c = Card(@"ANTI-AIM", w);
    AddT(c, &y, w, @"Enabled", &Config::antiAimEnabled);
    AddT(c, &y, w, @"Disable On Use", &Config::aaDisableOnUse);
    AddT(c, &y, w, @"Disable On Freeze", &Config::aaDisableOnFreeze);
    AddP(c, &y, w, @"Yaw Base", &Config::rageYawBase, Opts(2, @"Local View", @"At Targets"));
    AddP(c, &y, w, @"Pitch", &Config::aaPitchMode, Opts(5, @"Disabled", @"Down", @"Up", @"Zero", @"Random"));
    AddS(c, &y, w, @"Pitch Offset", &Config::aaPitchOffset, -90, 90);
    AddP(c, &y, w, @"Yaw", &Config::aaYawMode, Opts(4, @"Backward", @"Static", @"Spin", @"Jitter"));
    AddS(c, &y, w, @"Yaw Offset", &Config::aaYawOffset, -180, 180);
    AddS(c, &y, w, @"Spin Speed", &Config::aaSpinSpeed, 0, 100);
    AddS(c, &y, w, @"Spin Range", &Config::aaSpinRange, 0, 360);
    AddS(c, &y, w, @"Jitter Range", &Config::aaJitterRange, 0, 180);
    AddS(c, &y, w, @"Jitter Speed", &Config::aaJitterSpeed, 0, 100);
    AddT(c, &y, w, @"Random Jitter", &Config::aaRandomJitter);
    AddP(c, &y, w, @"Modifier", &Config::aaModifier, Opts(2, @"Off", @"Degree"));
    AddS(c, &y, w, @"Degree", &Config::aaModifierDegree, -180, 180);
    AddC(c, &y, w, @"Color", &Config::aaColor);
    AddT(c, &y, w, @"Free Stand", &Config::aaFreeStand);
    AddT(c, &y, w, @"Avoid Backstab", &Config::aaAvoidBackstab);
    AddT(c, &y, w, @"Manual Left", &Config::aaManualLeft);
    AddT(c, &y, w, @"Manual Right", &Config::aaManualRight);
    AddT(c, &y, w, @"Mouse Override", &Config::aaMouseOverride);
    AddS(c, &y, w, @"Mouse Speed", &Config::aaMouseSpeed, 0, 10);
    AddT(c, &y, w, @"Return To Base", &Config::aaMouseReturn);
    AppendCard(sv, c);
}

- (void)buildLegitPage:(UIScrollView*)sv {
    CGFloat w = sv.bounds.size.width, y = 28;
    UIView* c = Card(@"AIMBOT", w);
    AddT(c, &y, w, @"Aim Assist", &Config::aimAssist);
    AddP(c, &y, w, @"Aim Part", &Config::aimPart, Opts(2, @"Head", @"Chest"));
    AddS(c, &y, w, @"Gain", &Config::aimGain, 0.05f, 2.0f);
    AddS(c, &y, w, @"Max Deg/Tick", &Config::aimMaxDegPerTick, 0.5f, 30.0f);
    AddS(c, &y, w, @"Head Height", &Config::headHeight, 0.5f, 2.2f);
    AddS(c, &y, w, @"Head Bias", &Config::aimHeadBias, -0.5f, 0.5f);
    AddT(c, &y, w, @"Ignore Teammates", &Config::aimIgnoreTeammates);
    AppendCard(sv, c);

    y = 28; c = Card(@"AIMBOT", w);
    AddP(c, &y, w, @"Weapon", &Config::legitWeapon,
         Opts(7, @"Global", @"Pistols", @"SMGs", @"Rifles", @"Shotguns", @"Snipers", @"LMGs"));
    AddT(c, &y, w, @"Enabled", &Config::legitAimEnabled);
    AddS(c, &y, w, @"Field of View", &Config::legitAimFov, 0, 300);
    AddS(c, &y, w, @"Smoothing", &Config::legitSmoothing, 0, 1);
    AddS(c, &y, w, @"Humanize", &Config::legitHumanize, 0, 1);
    AddT(c, &y, w, @"Recoil Horizontal", &Config::legitRecoilH);
    AddS(c, &y, w, @"  Horizontal", &Config::legitRecoilHValue, 0, 10);
    AddT(c, &y, w, @"Recoil Vertical", &Config::legitRecoilV);
    AddS(c, &y, w, @"  Vertical", &Config::legitRecoilVValue, 0, 10);
    AddP(c, &y, w, @"Target", &Config::legitTarget, Opts(4, @"Head", @"Neck", @"Chest", @"Nearest"));
    AddT(c, &y, w, @"Auto Wall", &Config::legitAutoWall);
    AddT(c, &y, w, @"Multi Point", &Config::legitMultiPoint);
    AddT(c, &y, w, @"Lethal Only", &Config::legitLethalOnly);
    AddS(c, &y, w, @"Min Damage", &Config::legitMinDamage, 0, 200);
    AddP(c, &y, w, @"Walls", &Config::legitWalls, Opts(3, @"Block", @"Penetrate", @"Ignore"));
    AddT(c, &y, w, @"Airborne", &Config::legitAirborne);
    AddS(c, &y, w, @"Reaction Time", &Config::legitReactionTime, 0, 500);
    AddT(c, &y, w, @"Visible Only", &Config::legitVisibleOnly);
    AddT(c, &y, w, @"Smoke Check", &Config::legitSmokeCheck);
    AddT(c, &y, w, @"Flash Check", &Config::legitFlashCheck);
    AppendCard(sv, c);

    y = 28; c = Card(@"TRIGGERBOT", w);
    AddT(c, &y, w, @"Enabled", &Config::triggerEnabled);
    AddS(c, &y, w, @"Delay", &Config::triggerDelay, 0, 500);
    AddS(c, &y, w, @"Hit Chance", &Config::triggerHitChance, 0, 100);
    AddT(c, &y, w, @"Magnet", &Config::triggerMagnet);
    AddT(c, &y, w, @"Smoke Check", &Config::trigSmoke);
    AddT(c, &y, w, @"Flash Check", &Config::trigFlash);
    AddT(c, &y, w, @"Auto Wall", &Config::trigAutoWall);
    AddT(c, &y, w, @"Lethal Only", &Config::trigLethalOnly);
    AddS(c, &y, w, @"Min Damage", &Config::triggerMinDamageVal, 0, 200);
    AddT(c, &y, w, @"Auto Stop", &Config::trigAutoStop);
    AddP(c, &y, w, @"Seed", &Config::triggerSeed, Opts(3, @"None", @"Restricted", @"Unrestricted"));
    AppendCard(sv, c);

    y = 28; c = Card(@"BACKTRACK", w);
    AddT(c, &y, w, @"Enabled", &Config::backtrackEnabled);
    AddS(c, &y, w, @"Time", &Config::backtrackTime, 0, 500);
    AppendCard(sv, c);
}

- (void)buildVisPage:(UIScrollView*)sv {
    CGFloat w = sv.bounds.size.width, y = 28;
    UIView* c = Card(@"VISUALS", w);
    AddT(c, &y, w, @"Wallhack", &Config::wallhack);
    AddT(c, &y, w, @"No Culling", &Config::noCulling);
    AddT(c, &y, w, @"Box", &Config::espBox);
    AddT(c, &y, w, @"Health", &Config::espHealth);
    AddT(c, &y, w, @"Name", &Config::espName);
    AddT(c, &y, w, @"Distance", &Config::espDistance);
    AddT(c, &y, w, @"Team Check", &Config::espTeamCheck);
    AddS(c, &y, w, @"Max Distance", &Config::espMaxDistance, 10, 500);
    AddC(c, &y, w, @"Enemy Color", &Config::colorEnemy);
    AddC(c, &y, w, @"Team Color", &Config::colorTeam);
    AddS(c, &y, w, @"Refresh", &Config::whRefreshSec, 0.05f, 2.0f);
    AddT(c, &y, w, @"Hit Marker", &Config::hitMarkerOn);
    AddC(c, &y, w, @"Hit Marker Color", &Config::hitMarkerColor);
    AddT(c, &y, w, @"Tracers", &Config::tracerOn);
    AddSI(c, &y, w, @"Tracer Style", &Config::tracerStyle, 0, 8);
    AddC(c, &y, w, @"Tracer Local", &Config::tracerLocalColor);
    AddC(c, &y, w, @"Tracer Enemy", &Config::tracerEnemyColor);
    AddC(c, &y, w, @"Tracer Team", &Config::tracerTeamColor);
    AppendCard(sv, c);
}

- (void)buildMiscPage:(UIScrollView*)sv {
    CGFloat w = sv.bounds.size.width, y = 28;
    UIView* c = Card(@"MOVEMENT", w);
    AddT(c, &y, w, @"Bunny Hop", &Config::bunnyHop);
    AddT(c, &y, w, @"Air Strafe", &Config::airStrafe);
    AddT(c, &y, w, @"Avoid Collisions", &Config::strafeAvoidCollision);
    AddT(c, &y, w, @"View Angles", &Config::strafeViewAngles);
    AddT(c, &y, w, @"Movement Keys", &Config::strafeMovementKeys);
    AddT(c, &y, w, @"Only While Holding Jump", &Config::strafeHoldJump);
    AddT(c, &y, w, @"Stop On Shift", &Config::strafeStopShift);
    AddT(c, &y, w, @"Stop On Key Release", &Config::strafeStopRelease);
    AddT(c, &y, w, @"Subtick Mode", &Config::strafeSubtick);
    AddT(c, &y, w, @"Strafe Bot", &Config::strafeBot);
    AddS(c, &y, w, @"Turn Speed", &Config::turnSpeed, 0, 20);
    AddT(c, &y, w, @"Jump Bug", &Config::jumpBug);
    AddP(c, &y, w, @"Jump Bug Mode", &Config::jumpBugMode, Opts(2, @"Always", @"On Key"));
    AddT(c, &y, w, @"Only On Landing", &Config::jumpBugOnLanding);
    AddT(c, &y, w, @"No Fall Damage", &Config::noFallDamage);
    AddT(c, &y, w, @"Standalone Quick Stop", &Config::standaloneQuickStop);
    AddT(c, &y, w, @"Strafe Assist", &Config::strafeAssist);
    AddT(c, &y, w, @"Edge Jump", &Config::edgeJump);
    AddT(c, &y, w, @"Slow Walk", &Config::slowWalk);
    AddS(c, &y, w, @"Slow Walk Speed", &Config::slowWalkSpeed, 0, 1);
    AddT(c, &y, w, @"Randomize", &Config::slowWalkRandomize);
    AddT(c, &y, w, @"Fast Ladder", &Config::fastLadder);
    AddT(c, &y, w, @"Air Duck", &Config::airDuck);
    AppendCard(sv, c);

    y = 28; c = Card(@"FEATURES", w);
    AddT(c, &y, w, @"Radar Hack", &Config::radarHack);
    AddT(c, &y, w, @"Quick Switch", &Config::quickSwitch);
    AddT(c, &y, w, @"Super Toss", &Config::superToss);
    AddT(c, &y, w, @"Knife Bot", &Config::knifeBot);
    AddT(c, &y, w, @"Prevent AFK Kick", &Config::preventAfk);
    AddT(c, &y, w, @"Hit Sound", &Config::hitSound);
    AddS(c, &y, w, @"Hit Volume", &Config::hitSoundVolume, 0, 1);
    AddT(c, &y, w, @"Kill Sound", &Config::killSound);
    AddS(c, &y, w, @"Kill Volume", &Config::killSoundVolume, 0, 1);
    AddT(c, &y, w, @"Auto Purchase: Primary", &Config::autoBuyPrimary);
    AddT(c, &y, w, @"Auto Purchase: Secondary", &Config::autoBuySecondary);
    AddT(c, &y, w, @"Auto Purchase: Utility", &Config::autoBuyUtility);
    AddT(c, &y, w, @"Auto Grenade Release", &Config::autoGrenade);
    AddS(c, &y, w, @"  Minimum Damage", &Config::autoGrenadeMinDamage, 0, 200);
    AddT(c, &y, w, @"Auto-Accept Matchmaking", &Config::autoAccept);
    AppendCard(sv, c);

    y = 28; c = Card(@"LOG EVENTS", w);
    AddT(c, &y, w, @"Damage Dealt", &Config::logDamageDealt); AddC(c, &y, w, @"  Color", &Config::logColorDealt);
    AddT(c, &y, w, @"Damage Taken", &Config::logDamageTaken); AddC(c, &y, w, @"  Color", &Config::logColorTaken);
    AddT(c, &y, w, @"Purchases", &Config::logPurchases);     AddC(c, &y, w, @"  Color", &Config::logColorBuy);
    AddT(c, &y, w, @"Bomb", &Config::logBomb);               AddC(c, &y, w, @"  Color", &Config::logColorBomb);
    AddT(c, &y, w, @"Misses", &Config::logMisses);           AddC(c, &y, w, @"  Color", &Config::logColorMiss);
    AppendCard(sv, c);

    y = 28; c = Card(@"IDENTITY", w);
    AddT(c, &y, w, @"Override Name", &Config::overrideName);
    AddF(c, &y, w, @"Name", @"name", Cfg().identityName, sizeof(Cfg().identityName), nullptr);
    AddT(c, &y, w, @"Clan Tag", &Config::clanTag);
    AddF(c, &y, w, @"Tag", @"tag", Cfg().identityTag, sizeof(Cfg().identityTag), nullptr);
    AddT(c, &y, w, @"Tag Animation", &Config::tagAnimation);
    AppendCard(sv, c);

    y = 28; c = Card(@"CHAT", w);
    AddT(c, &y, w, @"Kill Say", &Config::killSay);
    AddF(c, &y, w, @"Kill Message", @"message", Cfg().killSayText, sizeof(Cfg().killSayText), nullptr);
    AddT(c, &y, w, @"Death Say", &Config::deathSay);
    AddF(c, &y, w, @"Death Message", @"message", Cfg().deathSayText, sizeof(Cfg().deathSayText), nullptr);
    AppendCard(sv, c);
}

- (void)buildAmbPage:(UIScrollView*)sv {
    CGFloat w = sv.bounds.size.width, y = 28;
    UIView* c = Card(@"MAP SELECTION", w);
    AddP(c, &y, w, @"Map", &Config::ambMap,
         Opts(5, @"Global", @"Mirage", @"Dust", @"Inferno", @"Nuke"));
    AddB(c, &y, w, @"Reset Global (unavailable)", nil);
    AddB(c, &y, w, @"Copy From Global (unavailable)", nil);
    AddB(c, &y, w, @"Delete Map (unavailable)", nil);
    AddB(c, &y, w, @"Add Current Map (unavailable)", nil);
    AppendCard(sv, c);

    y = 28; c = Card(@"EFFECTS / PRESETS", w);
    AddP(c, &y, w, @"Preset", &Config::ambPreset,
         Opts(6, @"Midnight", @"Sunset", @"Storm", @"Neon", @"Winter", @"Clear Everything"));
    AddT(c, &y, w, @"Nightmode", &Config::ambNight); AddC(c, &y, w, @"  Color", &Config::ambNightColor);
    AddS(c, &y, w, @"  Darkness", &Config::ambDarkness, 0, 1);
    AddT(c, &y, w, @"Fullbright", &Config::ambFullbright); AddC(c, &y, w, @"  Color", &Config::ambFullbrightColor);
    AddS(c, &y, w, @"  Intensity", &Config::ambFullbrightInt, 0, 3);
    AddT(c, &y, w, @"Override Sky", &Config::ambSky); AddC(c, &y, w, @"  Color", &Config::ambSkyColor);
    AddP(c, &y, w, @"  Skybox", &Config::ambSkybox, Opts(4, @"Default", @"Clear", @"Night", @"Custom"));
    AddT(c, &y, w, @"Sunlight", &Config::ambSun); AddC(c, &y, w, @"  Color", &Config::ambSunColor);
    AddS(c, &y, w, @"  Intensity", &Config::ambSunInt, 0, 5);
    AddT(c, &y, w, @"Fog", &Config::ambFog); AddC(c, &y, w, @"  Color", &Config::ambFogColor);
    AddS(c, &y, w, @"  Distance", &Config::ambFogDistance, 0, 1000);
    AddS(c, &y, w, @"  Density", &Config::ambFogDensity, 0, 2);
    AddS(c, &y, w, @"  Falloff", &Config::ambFogFalloff, 0, 2);
    AppendCard(sv, c);

    y = 28; c = Card(@"POST PROCESSING", w);
    AddT(c, &y, w, @"Bloom", &Config::ambBloom); AddS(c, &y, w, @"  Amount", &Config::ambBloomAmount, 0, 10);
    AddT(c, &y, w, @"Exposure", &Config::ambExposure); AddS(c, &y, w, @"  Level", &Config::ambExposureLevel, 0, 5);
    AddT(c, &y, w, @"Depth of Field", &Config::ambDof);
    AddS(c, &y, w, @"  Near", &Config::ambDofNear, 0, 100);
    AddS(c, &y, w, @"  Far", &Config::ambDofFar, 0, 500);
    AppendCard(sv, c);

    y = 28; c = Card(@"WEATHER", w);
    AddT(c, &y, w, @"Rain", &Config::ambRain);
    AddT(c, &y, w, @"Snow", &Config::ambSnow);
    AddT(c, &y, w, @"Stars", &Config::ambStars);
    AddT(c, &y, w, @"Wind", &Config::ambWind);
    AddS(c, &y, w, @"  Strength", &Config::ambWindStrength, 0, 5);
    AddS(c, &y, w, @"  Direction", &Config::ambWindDirection, 0, 360);
    AddS(c, &y, w, @"  Gusts", &Config::ambWindGusts, 0, 5);
    AddT(c, &y, w, @"Lightning", &Config::ambLightning);
    AddS(c, &y, w, @"  Interval", &Config::ambLightInterval, 1, 120);
    AddT(c, &y, w, @"  Strike On Kill", &Config::ambLightStrikeKill);
    AddT(c, &y, w, @"  Sky Flash", &Config::ambLightSkyFlash);
    AddS(c, &y, w, @"  Thunder Volume", &Config::ambLightVolume, 0, 1);
    AddT(c, &y, w, @"Wet Surfaces", &Config::ambWet);
    AddS(c, &y, w, @"  Wetness", &Config::ambWetness, 0, 1);
    AppendCard(sv, c);

    y = 28; c = Card(@"REMOVALS", w);
    AddT(c, &y, w, @"Fog", &Config::remFog);
    AddT(c, &y, w, @"Lighting", &Config::remLighting);
    AddT(c, &y, w, @"Post Processing", &Config::remPost);
    AddT(c, &y, w, @"Shadows", &Config::remShadows);
    AddT(c, &y, w, @"Skybox", &Config::remSkybox);
    AddT(c, &y, w, @"Particles", &Config::remParticles);
    AppendCard(sv, c);
}

- (void)rebuildInvPage {
    if (!_pages || _pages.count <= 5) return;
    UIScrollView* sv = _pages[5];
    for (UIView* v in sv.subviews) [v removeFromSuperview];
    sv.contentSize = CGSizeMake(sv.bounds.size.width, 0);
    [self buildInvPage:sv];
}

- (void)buildInvPage:(UIScrollView*)sv {
    CGFloat w = sv.bounds.size.width, y = 28;
    __weak CFPanel* weakSelf = self;

    UIView* c = Card(@"INVENTORY CHANGER", w);
    AddT(c, &y, w, @"Skin Changer", &Config::skinChanger);
    AddT(c, &y, w, @"StatTrack", &Config::invStattrack);
    AddT(c, &y, w, @"Stickers", &Config::invStickers);
    AddT(c, &y, w, @"Graffiti", &Config::invGraffiti);
    AddT(c, &y, w, @"Knife", &Config::invKnife);
    AddT(c, &y, w, @"Gloves", &Config::invGloves);
    AppendCard(sv, c);

    y = 28; c = Card(@"CATEGORY", w);
    NSMutableArray<NSString*>* categories = [NSMutableArray array];
    for (unsigned i = 0; i < skins::kCategoryCount; ++i)
        [categories addObject:@(skins::kCategories[i].label)];
    NSInteger activeCategory = MIN(MAX(Cfg().invCategory, 0), (NSInteger)skins::kCategoryCount - 1);
    AppendRow(c, ChipsRow(w, categories, activeCategory, ^(NSInteger index) {
        Cfg().invCategory = (int)index;
        Cfg().invWeaponSel = 0;
        Cfg().invSkinSel = -1;
        SaveConfig();
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf rebuildInvPage]; });
    }), &y, w);
    AppendCard(sv, c);

    const skins::Category& category = SelectedCategory();
    y = 28; c = Card(@"WEAPON", w);
    NSMutableArray<NSString*>* weapons = [NSMutableArray array];
    for (unsigned i = 0; i < category.count; ++i) {
        const skins::Weapon& entry = skins::kWeapons[category.first + i];
        [weapons addObject:[NSString stringWithFormat:@"%s  %u", entry.label, entry.count]];
    }
    AppendRow(c, ChipsRow(w, weapons, SelectedWeaponIndex(category), ^(NSInteger index) {
        Cfg().invWeaponSel = (int)index;
        Cfg().invSkinSel = -1;
        SaveConfig();
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf rebuildInvPage]; });
    }), &y, w);
    AppendCard(sv, c);

    const skins::Weapon& weapon = skins::kWeapons[category.first + SelectedWeaponIndex(category)];
    y = 28; c = Card([NSString stringWithFormat:@"%s - %u SKINS", weapon.label, weapon.count], w);
    AppendRow(c, SkinGridRow(w, weapon, ^(unsigned tile) {
        ApplySkinPick(tile);
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf rebuildInvPage]; });
    }), &y, w);
    AppendCard(sv, c);

    y = 28; c = Card(@"ADVANCED", w);
    AddF(c, &y, w, @"Weapon Skin ID", @"ak47_asiimov", Cfg().invWeaponId,
         sizeof(Cfg().invWeaponId), nullptr);
    AddB(c, &y, w, @"Save Weapon Skin Setting", ^{
        strncpy(Cfg().skinId, Cfg().invWeaponId, sizeof(Cfg().skinId) - 1);
        Cfg().skinId[sizeof(Cfg().skinId) - 1] = 0;
        SaveConfig();
    });
    AddF(c, &y, w, @"Knife Skin ID", @"knife_default", Cfg().invKnifeId,
         sizeof(Cfg().invKnifeId), nullptr);
    AddF(c, &y, w, @"Gloves Skin ID", @"ctgloves", Cfg().invGlovesId,
         sizeof(Cfg().invGlovesId), nullptr);
    AppendCard(sv, c);
}

- (void)buildCfgPage:(UIScrollView*)sv {
    CGFloat w = sv.bounds.size.width, y = 28;
    __weak CFPanel* weakSelf = self;
    UIView* c = Card(@"PRESETS", w);
    static char presetBuf[64] = "";
    AddF(c, &y, w, @"Preset Name", @"name", presetBuf, sizeof(presetBuf), &_cfgName);
    AddB(c, &y, w, @"Save Preset", ^{
        CFPanel* panel = weakSelf;
        if (!panel) return;
        [panel endEditing:YES];
        SaveNamedConfig(panel->_cfgName.text.UTF8String ?: "");
        [panel reloadList];
    });
    AddB(c, &y, w, @"Load Preset", ^{
        CFPanel* panel = weakSelf;
        if (!panel) return;
        [panel endEditing:YES];
        if (LoadNamedConfig(panel->_cfgName.text.UTF8String ?: "")) [panel refresh];
    });
    AddB(c, &y, w, @"Delete Preset", ^{
        CFPanel* panel = weakSelf;
        if (!panel) return;
        [panel endEditing:YES];
        DeleteNamedConfig(panel->_cfgName.text.UTF8String ?: "");
        [panel reloadList];
    });
    _cfgList = MakeLabel(@"", 11, TextDim(), UIFontWeightRegular);
    _cfgList.frame = CGRectMake(12, y, w - 24, 44);
    _cfgList.numberOfLines = 2;
    [c addSubview:_cfgList];
    y += 48; c.frame = CGRectMake(0, 0, w, y + 4);
    AppendCard(sv, c);

    y = 28; c = Card(@"OFFENSE", w);
    AddT(c, &y, w, @"HWID Spoof", &Config::hwidSpoof);
    AddT(c, &y, w, @"Unlock All Skins", &Config::unlockAllSkins);
    AddT(c, &y, w, @"Kill All Players", &Config::killAllPlayers);
    AddT(c, &y, w, @"Player Lagger", &Config::laggerOn);
    AddSI(c, &y, w, @"Lagger Target", &Config::laggerTarget, 0, 31);
    AddB(c, &y, w, @"Rotate Device ID", ^{ gw::device::Rotate(); });
    AppendCard(sv, c);

    y = 28; c = Card(@"STREAMER MODE", w);
    AddT(c, &y, w, @"Hide While Captured", &Config::streamerMode, ^(bool on) {
        gConcealedMask = 0;
        ApplyStreamerState();
    });
    AddT(c, &y, w, @"Hide ESP + Log", &Config::streamerHideEsp);
    AddT(c, &y, w, @"Hide Menu", &Config::streamerHideMenu);
    AddT(c, &y, w, @"Hide Circle", &Config::streamerHideFab);
    AppendCard(sv, c);

    y = 28; c = Card(@"UI / RUNTIME", w);
    AddSI(c, &y, w, @"Tick (ms)", &Config::tickMs, 1, 50);
    AddT(c, &y, w, @"Verbose Log", &Config::uiVerbose);
    AddT(c, &y, w, @"Dump Once", &Config::uiDumpOnce);
    AddT(c, &y, w, @"Menu On Launch", &Config::showMenu);
    AddT(c, &y, w, @"Hide Circle", &Config::fabHidden);
    AddSI(c, &y, w, @"Circle Size", &Config::fabSize, 40, 110);
    AddS(c, &y, w, @"Menu Scale", &Config::menuScale, 0.65f, 1.25f);
    AddB(c, &y, w, @"Reset Defaults", ^{
        [weakSelf endEditing:YES];
        ResetDefaults();
        [weakSelf refresh];
    });
    AddB(c, &y, w, @"Save Now", ^{ SaveConfig(); });
    AppendCard(sv, c);
    [self reloadList];
}

- (void)reloadList {
    if (!_cfgList) return;
    auto names = ListNamedConfigs();
    if (names.empty()) { _cfgList.text = @"(no saved presets)"; return; }
    NSMutableString* s = [NSMutableString string];
    for (size_t i = 0; i < names.size() && i < 4; ++i)
        [s appendFormat:@"%@%s", i ? @"\n" : @"", names[i].c_str()];
    _cfgList.text = s;
}

- (void)refresh {
    NSInteger previous = _active;
    for (UIScrollView* sv in _pages) [sv removeFromSuperview];
    [self buildPages];
    [self selectTab:previous];
    RefreshFeatureSnapshots();
    [self refreshStatus];
    ApplyUiSettings();
}

- (void)selectTab:(NSInteger)index {
    _active = MIN(MAX(index, 0), (NSInteger)_pages.count - 1);
    for (NSInteger i = 0; i < _pages.count; ++i) {
        _pages[i].hidden = (i != _active);
        UIButton* b = _tabs[i];
        b.backgroundColor = (i == _active)
            ? [Accent() colorWithAlphaComponent:0.35]
            : [UIColor colorWithWhite:1 alpha:0.05];
    }
}

- (void)updateStatusWithText:(NSString*)text { _status.text = text; }

- (void)refreshStatus {
    if (!_status) return;
    NSString* text = @(Features::StatusSummary().c_str());
    if (![_status.text isEqualToString:text]) _status.text = text;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGSize size = self.bounds.size;
    BOOL compact = size.width <= 520;
    if (_buildingLayout || (CGSizeEqualToSize(size, _builtSize) && compact == _compactLayout)) return;
    _buildingLayout = YES;
    NSInteger selected = _active;
    [self endEditing:YES];
    NSMutableArray<NSValue*>* offsets = [NSMutableArray array];
    for (UIScrollView* page in _pages) [offsets addObject:[NSValue valueWithCGPoint:page.contentOffset]];
    for (UIView* view in self.subviews) [view removeFromSuperview];
    _builtSize = size;
    _compactLayout = compact;
    [self buildHeader];
    [self buildTabs];
    [self buildPages];
    for (NSUInteger i = 0; i < MIN(offsets.count, _pages.count); ++i) {
        UIScrollView* page = _pages[i];
        CGFloat maxY = MAX(0, page.contentSize.height - page.bounds.size.height);
        page.contentOffset = CGPointMake(0, MIN(MAX(0, offsets[i].CGPointValue.y), maxY));
    }
    [self selectTab:selected];
    RefreshFeatureSnapshots();
    [self refreshStatus];
    _buildingLayout = NO;
}

@end

static CGSize PanelSize(CGRect available) {
    CGFloat limit = available.size.width > available.size.height ? 680 : 430;
    return CGSizeMake(MIN(available.size.width, limit), MIN(available.size.height, 600));
}

static void ApplyUiSettings() {
    UIView* root = gWindow.rootViewController.view;
    UIView* canvas = [root viewWithTag:97];
    if (canvas) {
        canvas.frame = root.bounds;
        [(GWEspCanvas*)canvas reloadSnapshot];
    }
    CFPanel* panel = (CFPanel*)[root viewWithTag:99];
    if (panel) {
        CGRect available = SafeBounds(root);
        if (available.size.width <= 1 || available.size.height <= 1) return;
        CGSize size = PanelSize(available);
        panel.bounds = CGRectMake(0, 0, size.width, size.height);
        CGFloat scale = std::isfinite(Cfg().menuScale)
            ? MAX(0.65, MIN(1.25, Cfg().menuScale)) : 1.0;
        scale = MIN(scale, MIN(available.size.width / size.width, available.size.height / size.height));
        panel.transform = CGAffineTransformMakeScale(scale, scale);
        panel.center = CGPointMake(CGRectGetMidX(available), CGRectGetMidY(available));
        [panel layoutIfNeeded];
    }
    CFFab* fab = (CFFab*)[root viewWithTag:98];
    [fab applyHiddenState:Cfg().fabHidden];
}

void gw::PresentMenu() {
    dispatch_async(dispatch_get_main_queue(), ^{
        @try {
        gw::CrashStage("menu:present");
        if (gWindow) return;
        UIWindowScene* scene = nil;
        for (UIScene* s in UIApplication.sharedApplication.connectedScenes)
            if ([s isKindOfClass:[UIWindowScene class]] &&
                s.activationState == UISceneActivationStateForegroundActive) {
                scene = (UIWindowScene*)s;
                break;
            }
        if (!scene) {
            if (!gSceneObserver) {
                gSceneObserver = [NSNotificationCenter.defaultCenter
                    addObserverForName:UISceneDidActivateNotification object:nil
                    queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification* note) {
                        gw::PresentMenu();
                    }];
                Log("[menu] waiting for an active window scene");
            }
            return;
        }
        if (gSceneObserver) {
            [NSNotificationCenter.defaultCenter removeObserver:gSceneObserver];
            gSceneObserver = nil;
        }

        CGSize before = scene.coordinateSpace.bounds.size;
        Log("[layout] before overlay scene=%.0fx%.0f landscape=%d", before.width, before.height,
            (int)UIInterfaceOrientationIsLandscape(scene.interfaceOrientation));
        gWindow = [[GWOverlayWindow alloc] initWithWindowScene:scene];
        gWindow.windowLevel = UIWindowLevelAlert + 1;
        gWindow.backgroundColor = UIColor.clearColor;
        GWOverlayController* vc = [[GWOverlayController alloc] init];
        CFPassthroughView* root = [[CFPassthroughView alloc] initWithFrame:gWindow.bounds];
        root.backgroundColor = UIColor.clearColor;
        root.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        vc.view = root;
        gWindow.rootViewController = vc;

        GWEspCanvas* canvas = [[GWEspCanvas alloc] initWithFrame:root.bounds];
        canvas.tag = 97;
        [root addSubview:canvas];

        CGSize size = PanelSize(SafeBounds(root));
        CFPanel* panel = [[CFPanel alloc] initWithFrame:CGRectMake(0, 0, size.width, size.height)];
        panel.tag = 99;
        panel.hidden = !Cfg().showMenu;
        [root addSubview:panel];

        CGFloat fs = Cfg().fabSize > 24 ? Cfg().fabSize : 56;
        CFFab* fab = [[CFFab alloc] initWithSize:fs];
        fab.tag = 98;
        CGFloat fx = Cfg().fabX >= 0 ? Cfg().fabX : root.bounds.size.width - fs - 14;
        CGFloat fy = Cfg().fabY >= 0 ? Cfg().fabY : 96;
        fab.frame = CGRectMake(fx, fy, fs, fs);
        __weak CFPanel* weakPanel = panel;
        fab.onTap = ^{
            [weakPanel endEditing:YES];
            weakPanel.hidden = !weakPanel.hidden;
        };
        [root addSubview:fab];
        {
            char crash[192];
            if (gw::CopyLastCrash(crash, sizeof(crash))) {
                UILabel* banner = MakeLabel(@(crash), 11, [UIColor yellowColor], UIFontWeightBold);
                banner.tag = 96;
                banner.numberOfLines = 0;
                banner.backgroundColor = [UIColor colorWithRed:0.30 green:0.03 blue:0.03 alpha:0.88];
                banner.textAlignment = NSTextAlignmentCenter;
                banner.userInteractionEnabled = NO;
                banner.frame = CGRectMake(8, 4, MAX(120.0, root.bounds.size.width - 16), 34);
                banner.autoresizingMask = UIViewAutoresizingFlexibleWidth;
                [root addSubview:banner];
            }
        }
        ApplyUiSettings();
        RefreshFeatureSnapshots();
        [panel refreshStatus];
        if (gCanvasTimer) { [gCanvasTimer invalidate]; gCanvasTimer = nil; }
        gConcealedMask = 0;
        __weak GWEspCanvas* weakCanvas = canvas;
        __weak GWOverlayController* weakVC = vc;
        __block unsigned statusTick = 0;
        [[UIDevice currentDevice] beginGeneratingDeviceOrientationNotifications];
        [vc syncOrientation];
        gCanvasTimer = [NSTimer scheduledTimerWithTimeInterval:0.06 repeats:YES
                                                        block:^(NSTimer* t) {
            @try {
                gw::CrashStage("menu:timer");
                [weakVC syncOrientation];
                ApplyStreamerState();
                [weakCanvas reloadSnapshot];
                if ((++statusTick % 8u) == 0u) [weakPanel refreshStatus];
                gw::CrashStage("tick:idle");
            } @catch (NSException* e) {
                Log("[menu] timer exception: %s", e.reason.UTF8String ?: e.name.UTF8String ?: "?");
            }
        }];

        gWindow.hidden = NO;
        Log("[menu] presented");
        } @catch (NSException* e) {
            gw::CrashStage("menu:exception");
            Log("[menu] exception: %s", e.reason.UTF8String ?: e.name.UTF8String ?: "?");
        }
    });
}

void gw::DismissMenu() {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gSceneObserver) {
            [NSNotificationCenter.defaultCenter removeObserver:gSceneObserver];
            gSceneObserver = nil;
        }
        if (gCanvasTimer) { [gCanvasTimer invalidate]; gCanvasTimer = nil; }
        [gWindow.rootViewController.view endEditing:YES];
        CFFab* fab = (CFFab*)[gWindow.rootViewController.view viewWithTag:98];
        fab.onTap = nil;
        gWindow.hidden = YES;
        gWindow.rootViewController = nil;
        gWindow = nil;
    });
}
