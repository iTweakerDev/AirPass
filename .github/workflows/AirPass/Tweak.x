#import <UIKit/UIKit.h>
#import <objc/runtime.h>

#define PREFS CFSTR("com.example.passthemes")
static NSString *const kRoot = @"/var/mobile/Library/PasscodeThemes";

@interface SBPasscodeNumberPadButton : UIControl
- (void)pt_apply;
@end

static BOOL enabled;
static CGFloat userScale = 1.0;
static NSString *theme;
static NSMutableDictionary<NSNumber *, UIImage *> *faces;
static CGFloat pixelsPerPoint;

static char kOverlayKey, kWasHiddenKey;

static void loadPrefs(void) {
    CFPreferencesAppSynchronize(PREFS);
    id e = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("enabled"), PREFS));
    id s = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("scale"), PREFS));
    theme = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("theme"), PREFS));
    enabled = e ? [e boolValue] : YES;
    userScale = s ? [s doubleValue] : 1.0;
    faces = nil;
}

static void loadFaces(void) {
    if (faces.count || !theme.length) return;
    faces = [NSMutableDictionary new];
    NSString *dir = [kRoot stringByAppendingPathComponent:theme];
    NSFileManager *fm = NSFileManager.defaultManager;

    // Cowabunga marks which screen class a theme was made for
    if ([fm fileExistsAtPath:[dir stringByAppendingPathComponent:@"_small"]]) pixelsPerPoint = 2;
    else if ([fm fileExistsAtPath:[dir stringByAppendingPathComponent:@"_big"]]) pixelsPerPoint = 3;
    else pixelsPerPoint = UIScreen.mainScreen.scale;

    for (NSString *file in [fm contentsOfDirectoryAtPath:dir error:nil]) {
        if (![file.pathExtension.lowercaseString isEqualToString:@"png"] || [file containsString:@"mask"]) continue;
        for (int d = 0; d <= 9; d++) {
            BOOL match = [file containsString:[NSString stringWithFormat:@"-%d-", d]] ||
                         [file.stringByDeletingPathExtension isEqualToString:@(d).stringValue];
            if (!match) continue;
            NSData *data = [NSData dataWithContentsOfFile:[dir stringByAppendingPathComponent:file]];
            UIImage *img = data ? [UIImage imageWithData:data scale:1] : nil;
            if (img) faces[@(d)] = img;
            break;
        }
    }
}

// Work out the digit from the key's place in the grid: 1-9 in rows, then 0
static int digitForButton(UIView *button) {
    NSMutableArray<UIView *> *keys = [NSMutableArray new];
    for (UIView *v in button.superview.subviews)
        if ([v isKindOfClass:button.class]) [keys addObject:v];
    if (keys.count != 10) return -1;
    [keys sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        if (fabs(a.center.y - b.center.y) > 10) return a.center.y < b.center.y ? NSOrderedAscending : NSOrderedDescending;
        return a.center.x < b.center.x ? NSOrderedAscending : NSOrderedDescending;
    }];
    NSUInteger i = [keys indexOfObjectIdenticalTo:button];
    return i == 9 ? 0 : (int)i + 1;
}

%hook SBPasscodeNumberPadButton

%new
- (void)pt_apply {
    UIImageView *overlay = objc_getAssociatedObject(self, &kOverlayKey);
    UIImage *face = nil;
    if (enabled) {
        loadFaces();
        int d = digitForButton(self);
        if (d >= 0) face = faces[@(d)];
    }

    if (face && !overlay) {
        overlay = [UIImageView new];
        overlay.userInteractionEnabled = NO;
        objc_setAssociatedObject(self, &kOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!overlay) return;

    // Hide (or restore) the stock ring, digit and letters
    for (CALayer *layer in self.layer.sublayers) {
        if (layer == overlay.layer) continue;
        NSNumber *was = objc_getAssociatedObject(layer, &kWasHiddenKey);
        if (face) {
            if (!was) objc_setAssociatedObject(layer, &kWasHiddenKey, @(layer.hidden), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            layer.hidden = YES;
        } else if (was) {
            layer.hidden = was.boolValue;
            objc_setAssociatedObject(layer, &kWasHiddenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }

    if (!face) {
        [overlay removeFromSuperview];
        return;
    }
    CGFloat k = userScale / pixelsPerPoint;
    overlay.image = face;
    overlay.bounds = CGRectMake(0, 0, face.size.width * k, face.size.height * k);
    overlay.center = CGPointMake(CGRectGetMidX(self.bounds), CGRectGetMidY(self.bounds));
    if (overlay.superview != self) [self addSubview:overlay];
    [self bringSubviewToFront:overlay];
}

- (void)layoutSubviews {
    %orig;
    [self pt_apply];
}

- (void)setHighlighted:(BOOL)highlighted {
    %orig;
    UIImageView *overlay = objc_getAssociatedObject(self, &kOverlayKey);
    overlay.alpha = highlighted ? 0.5 : 1.0;
}

%end

static void prefsChanged(CFNotificationCenterRef c, void *o, CFStringRef n, const void *obj, CFDictionaryRef info) {
    loadPrefs();
}

%ctor {
    loadPrefs();
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL, prefsChanged,
        CFSTR("com.example.passthemes/reload"), NULL, CFNotificationSuspensionBehaviorCoalesce);
}
