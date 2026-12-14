#import <UIKit/UIKit.h>
#import <CoreText/CoreText.h>
#import <objc/runtime.h>

@interface CSProminentTimeView : UIView
- (void)cs_update;
@end

static NSString *const kDomain = @"com.local.clockstretch";
static BOOL enabled = YES;
static NSInteger sizeMode = 1, colorMode = 0, glassMode = 0, fontMode = 0;
static CGFloat clockAlpha = 1.0;
static NSString *hexColor = nil;
static NSHashTable *timeViews;
static char kOverlayKey;

static id pref(NSString *key) {
    return CFBridgingRelease(CFPreferencesCopyAppValue((__bridge CFStringRef)key, (__bridge CFStringRef)kDomain));
}

static void loadPrefs(void) {
    CFPreferencesAppSynchronize((__bridge CFStringRef)kDomain);
    enabled    = pref(@"enabled") ? [pref(@"enabled") boolValue] : YES;
    sizeMode   = pref(@"size")    ? [pref(@"size") integerValue] : 1;
    colorMode  = [pref(@"color") integerValue];
    glassMode  = [pref(@"glass") integerValue];
    fontMode   = [pref(@"font") integerValue];
    clockAlpha = pref(@"alpha")   ? [pref(@"alpha") doubleValue] : 1.0;
    id hex = pref(@"hex");
    hexColor = [hex isKindOfClass:[NSString class]] ? hex : @"FF8800";
}

static UIColor *colorFromHex(NSString *s) {
    s = [[s stringByReplacingOccurrencesOfString:@"#" withString:@""]
            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    unsigned int v = 0;
    if (s.length != 6 || ![[NSScanner scannerWithString:s] scanHexInt:&v]) return nil;
    return [UIColor colorWithRed:((v >> 16) & 0xFF) / 255.0
                           green:((v >> 8) & 0xFF) / 255.0
                            blue:(v & 0xFF) / 255.0 alpha:1];
}

static UIColor *chosenColor(UIColor *system) {
    switch (colorMode) {
        case 1: return [UIColor whiteColor];
        case 2: return [UIColor blackColor];
        case 3: return [UIColor systemRedColor];
        case 4: return [UIColor systemOrangeColor];
        case 5: return [UIColor systemYellowColor];
        case 6: return [UIColor systemGreenColor];
        case 7: return [UIColor systemTealColor];
        case 8: return [UIColor systemBlueColor];
        case 9: return [UIColor systemPurpleColor];
        case 10: return [UIColor systemPinkColor];
        case 11: return colorFromHex(hexColor) ?: [UIColor whiteColor];
        default: return system ?: [UIColor whiteColor];
    }
}

static UIFont *chosenFont(UIFont *system) {
    CGFloat size = system.pointSize;
    UIFontDescriptorSystemDesign design = nil;
    switch (fontMode) {
        case 1: design = UIFontDescriptorSystemDesignRounded; break;
        case 2: design = UIFontDescriptorSystemDesignSerif; break;
        case 3: design = UIFontDescriptorSystemDesignMonospaced; break;
        case 4: return [UIFont systemFontOfSize:size weight:UIFontWeightSemibold width:UIFontWidthCondensed];
        case 5: return [UIFont systemFontOfSize:size weight:UIFontWeightThin];
        case 6: return [UIFont systemFontOfSize:size weight:UIFontWeightBlack];
        default: return system;
    }
    UIFont *base = [UIFont systemFontOfSize:size weight:UIFontWeightSemibold];
    UIFontDescriptor *d = [base.fontDescriptor fontDescriptorWithDesign:design];
    return d ? [UIFont fontWithDescriptor:d size:size] : base;
}

// Векторный контур текста (начало координат: базовая линия, ось Y вверх).
static CGPathRef copyTextPath(NSString *text, UIFont *font) {
    NSAttributedString *as = [[NSAttributedString alloc] initWithString:text attributes:@{NSFontAttributeName: font}];
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)as);
    CGMutablePathRef path = CGPathCreateMutable();
    for (id obj in (__bridge NSArray *)CTLineGetGlyphRuns(line)) {
        CTRunRef run = (__bridge CTRunRef)obj;
        CTFontRef f = (CTFontRef)CFDictionaryGetValue(CTRunGetAttributes(run), kCTFontAttributeName);
        CFIndex count = CTRunGetGlyphCount(run);
        for (CFIndex i = 0; i < count; i++) {
            CGGlyph glyph;
            CGPoint pos;
            CTRunGetGlyphs(run, CFRangeMake(i, 1), &glyph);
            CTRunGetPositions(run, CFRangeMake(i, 1), &pos);
            CGPathRef g = CTFontCreatePathForGlyph(f, glyph, NULL);
            if (!g) continue;
            CGAffineTransform t = CGAffineTransformMakeTranslation(pos.x, pos.y);
            CGPathAddPath(path, &t, g);
            CGPathRelease(g);
        }
    }
    CFRelease(line);
    return path;
}

@interface CSTOverlay : UIView
@property (nonatomic, strong) CAShapeLayer *fill;
@property (nonatomic, strong) CAShapeLayer *edge;
@property (nonatomic, strong) UIVisualEffectView *blur;
@property (nonatomic, assign) NSInteger blurMode;
@end

@implementation CSTOverlay
- (instancetype)init {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.userInteractionEnabled = NO;
        _fill = [CAShapeLayer layer];
        _edge = [CAShapeLayer layer];
        _edge.fillColor = nil;
        _edge.lineWidth = 0.8;
        [self.layer addSublayer:_fill];
        [self.layer addSublayer:_edge];
    }
    return self;
}

- (void)setPath:(CGPathRef)path color:(UIColor *)color {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];

    if (self.blurMode != glassMode) {
        [self.blur removeFromSuperview];
        self.blur = nil;
        self.blurMode = glassMode;
    }
    if (glassMode > 0) {
        if (!self.blur) {
            UIBlurEffectStyle style = glassMode == 1 ? UIBlurEffectStyleSystemUltraThinMaterialLight
                                    : glassMode == 2 ? UIBlurEffectStyleSystemThinMaterialLight
                                    : UIBlurEffectStyleSystemMaterialLight;
            self.blur = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:style]];
            [self addSubview:self.blur];
        }
        self.blur.frame = self.bounds;
        UIView *mask = [[UIView alloc] initWithFrame:self.bounds];
        CAShapeLayer *shape = [CAShapeLayer layer];
        shape.path = path;
        [mask.layer addSublayer:shape];
        self.blur.maskView = mask;
    }

    // Цвет поверх стекла полупрозрачный, чтобы фон просвечивал.
    CGFloat tint = glassMode > 0 ? 0.35 : 1.0;
    self.fill.path = path;
    self.fill.fillColor = [color colorWithAlphaComponent:tint].CGColor;
    self.edge.path = path;
    self.edge.strokeColor = [UIColor colorWithWhite:1 alpha:0.55].CGColor;
    self.edge.hidden = glassMode == 0;
    // Слои с цветом и кантом должны быть над размытием.
    [self.layer addSublayer:self.fill];
    [self.layer addSublayer:self.edge];
    self.alpha = clockAlpha;

    [CATransaction commit];
}
@end

static UILabel *largestLabel(UIView *view) {
    UILabel *best = nil;
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:[CSTOverlay class]]) continue;
        UILabel *found = [sub isKindOfClass:[UILabel class]] ? (UILabel *)sub : largestLabel(sub);
        if (found.text.length && found.font.pointSize > best.font.pointSize) best = found;
    }
    return best;
}

// Система обрезает цифры по рамке часов, снимаем обрезку.
static void unclip(UIView *view) {
    UIView *v = view;
    for (int i = 0; v && i < 6; i++, v = v.superview) {
        v.clipsToBounds = NO;
        if (i < 3) v.layer.mask = nil;
    }
}

%hook CSProminentTimeView

- (void)didMoveToWindow {
    %orig;
    [timeViews addObject:self];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    %orig;
    [self cs_update];
}

%new
- (void)cs_update {
    CSTOverlay *overlay = objc_getAssociatedObject(self, &kOverlayKey);
    UILabel *label = largestLabel(self);
    if (!label) return;

    if (!enabled) {
        if (overlay) {
            label.layer.opacity = 1;
            [overlay removeFromSuperview];
            objc_setAssociatedObject(self, &kOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (label.bounds.size.height < 1) return;

    UIFont *font = chosenFont(label.font);
    CGPathRef raw = copyTextPath(label.text, font);
    CGRect ink = CGPathGetBoundingBox(raw);
    if (CGRectIsEmpty(ink)) { CGPathRelease(raw); return; }

    // Где у системной надписи находится верх цифр.
    CGRect frame = [self convertRect:label.bounds fromView:label];
    UIFont *sys = label.font;
    CGFloat baseline = CGRectGetMidY(frame) - sys.lineHeight / 2 + sys.ascender;
    CGFloat top = baseline - sys.capHeight;

    // Стандартный, средний, максимальный.
    CGFloat stretch = sizeMode == 2 ? 2.3 : sizeMode == 1 ? 1.6 : 1.0;
    // Не выходить за ширину экрана.
    CGFloat maxWidth = [UIScreen mainScreen].bounds.size.width - 24;
    CGFloat sx = MIN(1.0, maxWidth / ink.size.width);

    // Переворот оси Y и вытягивание вниз от верхней кромки.
    CGFloat w = ink.size.width * sx, h = ink.size.height * stretch;
    CGAffineTransform t = CGAffineTransformMake(sx, 0, 0, -stretch,
                                                -CGRectGetMinX(ink) * sx,
                                                CGRectGetMaxY(ink) * stretch);
    CGPathRef path = CGPathCreateCopyByTransformingPath(raw, &t);
    CGPathRelease(raw);

    if (!overlay) {
        overlay = [CSTOverlay new];
        objc_setAssociatedObject(self, &kOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [self addSubview:overlay];
    }
    overlay.frame = CGRectMake(CGRectGetMidX(frame) - w / 2, top, w, h);
    [overlay setPath:path color:chosenColor(label.textColor)];
    CGPathRelease(path);

    label.layer.opacity = 0;
    unclip(self);
}

%end

// Обновляем рисунок, когда меняется время.
static void labelChanged(UILabel *label) {
    Class cls = %c(CSProminentTimeView);
    UIView *v = label.superview;
    for (int i = 0; v && i < 4; i++, v = v.superview) {
        if ([v isKindOfClass:cls]) { [v setNeedsLayout]; return; }
    }
}

%hook UILabel
- (void)setText:(NSString *)text { %orig; labelChanged(self); }
- (void)setAttributedText:(NSAttributedString *)text { %orig; labelChanged(self); }
%end

static void prefsChanged(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef info) {
    dispatch_async(dispatch_get_main_queue(), ^{
        loadPrefs();
        for (UIView *v in timeViews) [v setNeedsLayout];
    });
}

%ctor {
    timeViews = [NSHashTable weakObjectsHashTable];
    loadPrefs();
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, prefsChanged,
        CFSTR("com.local.clockstretch/reload"), NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    %init;
}
