#import <rootless.h>
#import "PTShared.h"
#import "PTLibraryController.h"

// Copy the themes shipped in the package into the library, once each
static void installBundledThemes(void) {
    NSString *src = ROOT_PATH_NS(@"/Library/Application Support/PassThemes/Themes");
    NSArray *done = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("installed"), PT_PREFS));
    NSMutableArray *installed = [NSMutableArray arrayWithArray:done ?: @[]];

    for (NSString *file in [NSFileManager.defaultManager contentsOfDirectoryAtPath:src error:nil]) {
        if ([installed containsObject:file]) continue;
        NSString *dest = [PTRoot stringByAppendingPathComponent:file.stringByDeletingPathExtension];
        if ([NSFileManager.defaultManager fileExistsAtPath:dest] ||
            PTExtractTheme([NSData dataWithContentsOfFile:[src stringByAppendingPathComponent:file]], dest))
            [installed addObject:file];
    }
    CFPreferencesSetAppValue(CFSTR("installed"), (__bridge CFArrayRef)installed, PT_PREFS);
    CFPreferencesAppSynchronize(PT_PREFS);
}

// Draw the theme laid out like the passcode keypad
static UIImage *keypadPreview(NSString *theme) {
    NSString *dir = [PTRoot stringByAppendingPathComponent:theme];
    NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtPath:dir error:nil];
    CGFloat key = 56, gap = 8;
    CGSize size = CGSizeMake(key * 3 + gap * 4, key * 4 + gap * 5);

    return [[[UIGraphicsImageRenderer alloc] initWithSize:size] imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [[UIColor colorWithWhite:0.15 alpha:1] setFill];
        [[UIBezierPath bezierPathWithRoundedRect:(CGRect){CGPointZero, size} cornerRadius:14] fill];

        for (int d = 0; d <= 9; d++) {
            int slot = d ? d - 1 : 10;
            CGRect box = CGRectMake(gap + (slot % 3) * (key + gap), gap + (slot / 3) * (key + gap), key, key);
            for (NSString *file in files) {
                if ([file containsString:@"mask"]) continue;
                if (![file containsString:[NSString stringWithFormat:@"-%d-", d]] &&
                    ![file.stringByDeletingPathExtension isEqualToString:@(d).stringValue]) continue;
                UIImage *img = [UIImage imageWithContentsOfFile:[dir stringByAppendingPathComponent:file]];
                if (!img.size.width || !img.size.height) continue;
                CGFloat k = MIN(key / img.size.width, key / img.size.height);
                CGSize s = CGSizeMake(img.size.width * k, img.size.height * k);
                [img drawInRect:CGRectMake(CGRectGetMidX(box) - s.width / 2, CGRectGetMidY(box) - s.height / 2, s.width, s.height)];
                break;
            }
        }
    }];
}

@implementation PTLibraryController {
    NSMutableArray<NSString *> *_themes;
    NSCache *_previews;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Theme Library";
    _previews = [NSCache new];
    _themes = [NSMutableArray new];
    installBundledThemes();
    for (NSString *name in [NSFileManager.defaultManager contentsOfDirectoryAtPath:PTRoot error:nil]) {
        BOOL isDir = NO;
        [NSFileManager.defaultManager fileExistsAtPath:[PTRoot stringByAppendingPathComponent:name] isDirectory:&isDir];
        if (isDir) [_themes addObject:name];
    }
    [_themes sortUsingSelector:@selector(localizedStandardCompare:)];
    self.tableView.rowHeight = 284;
}

- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)section {
    return _themes.count;
}

- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)path {
    UITableViewCell *cell = [t dequeueReusableCellWithIdentifier:@"theme"] ?:
        [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:@"theme"];
    NSString *name = _themes[path.row];
    UIImage *preview = [_previews objectForKey:name];
    if (!preview) {
        preview = keypadPreview(name);
        [_previews setObject:preview forKey:name];
    }
    cell.imageView.image = preview;
    cell.textLabel.text = [name stringByReplacingOccurrencesOfString:@"_" withString:@" "];
    cell.textLabel.numberOfLines = 0;
    cell.accessoryType = [name isEqualToString:PTSelectedTheme()] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    return cell;
}

- (void)tableView:(UITableView *)t didSelectRowAtIndexPath:(NSIndexPath *)path {
    PTSelectTheme(_themes[path.row]);
    [t reloadData];
}

- (void)tableView:(UITableView *)t commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)path {
    if (style != UITableViewCellEditingStyleDelete) return;
    NSString *name = _themes[path.row];
    if ([name isEqualToString:PTSelectedTheme()]) PTSelectTheme(@"");
    [NSFileManager.defaultManager removeItemAtPath:[PTRoot stringByAppendingPathComponent:name] error:nil];
    [_themes removeObjectAtIndex:path.row];
    [t deleteRowsAtIndexPaths:@[path] withRowAnimation:UITableViewRowAnimationAutomatic];
}

@end
