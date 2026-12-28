// Wallet card artwork overlay.
// Defensive implementation for iOS 15-18.
// The iOS 17 PassKitUI runtime headers still contain PKPassFrontFaceView;
// this implementation therefore keeps that hook and hardens its lifecycle.

#import <UIKit/UIKit.h>
#import <PhotosUI/PhotosUI.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <rootless.h>

@interface PKPassFrontFaceView : UIView
- (void)pt_applyArt;
- (void)pt_artChanged:(NSNotification *)notification;
@end

static NSString *const kArtChanged = @"PTCardArtChanged";
static char kOverlayKey, kSetupKey, kApplyingKey, kTapKey;

static id PTReadObject(id object, NSString *selectorName) {
    SEL selector = NSSelectorFromString(selectorName);
    if (!object || ![object respondsToSelector:selector]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

static NSString *PTCleanIdentifier(id value) {
    if (![value isKindOfClass:NSString.class] || ![(NSString *)value length]) return nil;
    NSCharacterSet *bad = NSCharacterSet.alphanumericCharacterSet.invertedSet;
    NSString *clean = [[(NSString *)value componentsSeparatedByCharactersInSet:bad]
                       componentsJoinedByString:@"_"];
    return clean.length ? clean : nil;
}

static NSString *cardID(PKPassFrontFaceView *view) {
    id pass = PTReadObject(view, @"pass");
    // uniqueID is private and is not part of the public PKPass API.
    // Fall back to the public serialNumber on OS versions where needed.
    NSString *identifier = PTReadObject(pass, @"uniqueID");
    if (![identifier isKindOfClass:NSString.class] || !identifier.length)
        identifier = PTReadObject(pass, @"serialNumber");
    if (![identifier isKindOfClass:NSString.class] || !identifier.length)
        identifier = PTReadObject(pass, @"primaryAccountNumberSuffix");
    return PTCleanIdentifier(identifier);
}

static NSArray<NSString *> *artPaths(NSString *card) {
    if (!card.length) return @[];
    NSString *name = [card stringByAppendingPathExtension:@"jpg"];
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSMutableArray *paths = [NSMutableArray array];
    [paths addObject:[ROOT_PATH_NS(@"/var/mobile/PassThemesCards") stringByAppendingPathComponent:name]];
    if (docs.length)
        [paths addObject:[docs stringByAppendingPathComponent:[@"PassThemes_" stringByAppendingString:name]]];
    return paths;
}

static UIImage *loadArt(NSString *card) {
    if (!card.length) return nil;
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; });

    for (NSString *path in artPaths(card)) {
        NSDate *date = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil].fileModificationDate;
        if (!date) continue;
        NSString *key = [NSString stringWithFormat:@"%@|%.3f", path, date.timeIntervalSince1970];
        UIImage *img = [cache objectForKey:key];
        if (!img) {
            img = [UIImage imageWithContentsOfFile:path];
            if (img) [cache setObject:img forKey:key];
        }
        if (img) return img;
    }
    return nil;
}

static void removeArt(NSString *card) {
    if (!card.length) return;
    for (NSString *path in artPaths(card))
        [NSFileManager.defaultManager removeItemAtPath:path error:nil];
}

static BOOL saveArt(UIImage *image, NSString *card) {
    if (![image isKindOfClass:UIImage.class] || !card.length ||
        image.size.width <= 0 || image.size.height <= 0) return NO;

    CGFloat scale = MIN(1.0, 1200.0 / MAX(image.size.width, image.size.height));
    CGSize size = CGSizeMake(MAX(1, round(image.size.width * scale)),
                             MAX(1, round(image.size.height * scale)));
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat new];
    format.scale = 1;
    NSData *jpeg = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:format]
        JPEGDataWithCompressionQuality:0.85 actions:^(UIGraphicsImageRendererContext *ctx) {
            [image drawInRect:(CGRect){CGPointZero, size}];
        }];
    if (!jpeg.length) return NO;

    for (NSString *path in artPaths(card)) {
        NSString *directory = [path stringByDeletingLastPathComponent];
        [NSFileManager.defaultManager createDirectoryAtPath:directory
                                withIntermediateDirectories:YES attributes:nil error:nil];
        if ([jpeg writeToFile:path options:NSDataWritingAtomic error:nil]) return YES;
    }
    return NO;
}

static UIViewController *controllerFor(UIView *view) {
    UIResponder *responder = view;
    while (responder && ![responder isKindOfClass:UIViewController.class])
        responder = responder.nextResponder;
    return (UIViewController *)responder;
}

@interface PTCardPicker : NSObject <PHPickerViewControllerDelegate>
@property (nonatomic, copy) NSString *card;
@end

@implementation PTCardPicker

+ (instancetype)shared {
    static PTCardPicker *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [PTCardPicker new]; });
    return shared;
}

- (void)menuFor:(PKPassFrontFaceView *)view {
    UIViewController *host = controllerFor(view);
    NSString *card = cardID(view);
    if (!host || !card || host.isBeingDismissed || host.presentedViewController) return;
    self.card = card;

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Card image"
        message:nil preferredStyle:UIAlertControllerStyleActionSheet];

    __weak typeof(host) weakHost = host;
    [sheet addAction:[UIAlertAction actionWithTitle:@"Choose Image"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        UIViewController *strongHost = weakHost;
        if (!strongHost || strongHost.isBeingDismissed || strongHost.presentedViewController) return;
        PHPickerConfiguration *config = [PHPickerConfiguration new];
        config.filter = PHPickerFilter.imagesFilter;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:config];
        picker.delegate = self;
        [strongHost presentViewController:picker animated:YES completion:nil];
    }]];

    [sheet addAction:[UIAlertAction actionWithTitle:@"Restore Original"
        style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        removeArt(card);
        [NSNotificationCenter.defaultCenter postNotificationName:kArtChanged object:nil];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel"
        style:UIAlertActionStyleCancel handler:nil]];

    UIPopoverPresentationController *popover = sheet.popoverPresentationController;
    if (popover) {
        popover.sourceView = view;
        popover.sourceRect = CGRectMake(CGRectGetMidX(view.bounds), CGRectGetMidY(view.bounds), 1, 1);
    }
    [host presentViewController:sheet animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSString *card = self.card;
    [picker dismissViewControllerAnimated:YES completion:nil];
    NSItemProvider *item = results.firstObject.itemProvider;
    if (!card.length || ![item canLoadObjectOfClass:UIImage.class]) return;

    [item loadObjectOfClass:UIImage.class completionHandler:^(id object, NSError *error) {
        if (error || ![object isKindOfClass:UIImage.class]) return;
        UIImage *image = (UIImage *)object;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (saveArt(image, card))
                [NSNotificationCenter.defaultCenter postNotificationName:kArtChanged object:nil];
        });
    }];
}

@end

%hook PKPassFrontFaceView

%new
- (void)pt_applyArt {
    // layoutSubviews can be re-entered when an overlay is inserted or resized.
    if (objc_getAssociatedObject(self, &kApplyingKey) || !self.window) return;
    objc_setAssociatedObject(self, &kApplyingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    @try {
        UIImageView *overlay = objc_getAssociatedObject(self, &kOverlayKey);
        UIImage *art = loadArt(cardID(self));

        if (!art) {
            [overlay removeFromSuperview];
            objc_setAssociatedObject(self, &kOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return;
        }

        if (!overlay) {
            overlay = [UIImageView new];
            overlay.contentMode = UIViewContentModeScaleAspectFill;
            overlay.clipsToBounds = YES;
            overlay.userInteractionEnabled = NO;
            overlay.layer.cornerRadius = 13.0;
            if (@available(iOS 13.0, *))
                overlay.layer.cornerCurve = kCACornerCurveContinuous;

            UILabel *digits = [UILabel new];
            digits.tag = 1;
            digits.textColor = UIColor.whiteColor;
            digits.font = [UIFont monospacedDigitSystemFontOfSize:14 weight:UIFontWeightSemibold];
            digits.shadowColor = UIColor.blackColor;
            digits.shadowOffset = CGSizeMake(0, 1);
            [overlay addSubview:digits];

            objc_setAssociatedObject(self, &kOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            // Insert once. Repeated bringSubviewToFront calls during layout are avoided.
            [self addSubview:overlay];
        }

        CGRect rect = self.bounds;
        SEL shadowSelector = NSSelectorFromString(@"shadowInsets");
        if ([self respondsToSelector:shadowSelector]) {
            // shadowInsets is a UIEdgeInsets struct-returning getter, not an object.
            UIEdgeInsets (*getInsets)(id, SEL) = (UIEdgeInsets (*)(id, SEL))objc_msgSend;
            UIEdgeInsets insets = getInsets(self, shadowSelector);
            rect = UIEdgeInsetsInsetRect(rect, insets);
        }

        overlay.image = art;
        overlay.frame = rect;

        id pass = PTReadObject(self, @"pass");
        NSString *suffix = PTReadObject(pass, @"primaryAccountNumberSuffix");
        if (![suffix isKindOfClass:NSString.class]) suffix = nil;

        UILabel *digits = [overlay viewWithTag:1];
        digits.text = suffix.length ? [@"•••• " stringByAppendingString:suffix] : nil;
        digits.frame = CGRectMake(14, MAX(0, rect.size.height - 32),
                                  MAX(0, rect.size.width - 28), 20);
    } @finally {
        objc_setAssociatedObject(self, &kApplyingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

%new
- (void)pt_menu:(UITapGestureRecognizer *)tap {
    if ([tap.view isKindOfClass:NSClassFromString(@"PKPassFrontFaceView")])
        [PTCardPicker.shared menuFor:(PKPassFrontFaceView *)tap.view];
}

%new
- (void)pt_artChanged:(NSNotification *)notification {
    [self pt_applyArt];
}

- (void)didMoveToWindow {
    %orig;
    if (!self.window) return;

    if (!objc_getAssociatedObject(self, &kSetupKey)) {
        objc_setAssociatedObject(self, &kSetupKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

        if ([NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.Passbook"] &&
            !objc_getAssociatedObject(self, &kTapKey)) {
            UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc]
                initWithTarget:self action:@selector(pt_menu:)];
            tap.numberOfTouchesRequired = 2;
            [self addGestureRecognizer:tap];
            objc_setAssociatedObject(self, &kTapKey, tap, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }

        // Notification selectors receive the NSNotification argument.
        [NSNotificationCenter.defaultCenter addObserver:self
            selector:@selector(pt_artChanged:) name:kArtChanged object:nil];
    }
    [self pt_applyArt];
}

- (void)layoutSubviews {
    %orig;
    [self pt_applyArt];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self name:kArtChanged object:nil];
    %orig;
}

%end
