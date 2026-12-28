#import "PTShared.h"
#import <zlib.h>

NSString *const PTRoot = @"/var/mobile/Library/PasscodeThemes";

static uint16_t rd16(const uint8_t *p) { return p[0] | p[1] << 8; }
static uint32_t rd32(const uint8_t *p) { return rd16(p) | (uint32_t)rd16(p + 2) << 16; }

// Minimal zip reader: extracts only PNGs and size markers, flattened into dest
NSUInteger PTExtractTheme(NSData *zip, NSString *dest) {
    const uint8_t *b = zip.bytes;
    size_t len = zip.length;
    if (len < 22) return 0;

    size_t eocd = len - 22;
    while (rd32(b + eocd) != 0x06054b50) {
        if (eocd == 0 || len - eocd > 65557) return 0;
        eocd--;
    }
    uint16_t count = rd16(b + eocd + 10);
    size_t p = rd32(b + eocd + 16);
    NSUInteger images = 0;

    for (uint16_t i = 0; i < count; i++) {
        if (p + 46 > len || rd32(b + p) != 0x02014b50) break;
        uint16_t method = rd16(b + p + 10);
        uint32_t csize = rd32(b + p + 20), usize = rd32(b + p + 24);
        uint16_t nlen = rd16(b + p + 28), xlen = rd16(b + p + 30), clen = rd16(b + p + 32);
        size_t local = rd32(b + p + 42);
        if (p + 46 + nlen > len) break;
        NSString *path = [[NSString alloc] initWithBytes:b + p + 46 length:nlen encoding:NSUTF8StringEncoding];
        p += 46 + nlen + xlen + clen;

        NSString *name = path.lastPathComponent;
        BOOL png = [name.pathExtension.lowercaseString isEqualToString:@"png"];
        BOOL marker = [name isEqualToString:@"_small"] || [name isEqualToString:@"_big"];
        if ((!png && !marker) || [name hasPrefix:@"._"] || [path hasPrefix:@"__MACOSX"]) continue;
        if (usize > 10 * 1024 * 1024 || local + 30 > len) continue;

        size_t start = local + 30 + rd16(b + local + 26) + rd16(b + local + 28);
        if (start + csize > len) continue;

        NSData *out = nil;
        if (method == 0) {
            out = [NSData dataWithBytes:b + start length:csize];
        } else if (method == 8) {
            NSMutableData *buf = [NSMutableData dataWithLength:usize];
            z_stream z = {0};
            z.next_in = (Bytef *)(b + start);
            z.avail_in = csize;
            z.next_out = buf.mutableBytes;
            z.avail_out = usize;
            if (inflateInit2(&z, -MAX_WBITS) != Z_OK) continue;
            int r = inflate(&z, Z_FINISH);
            inflateEnd(&z);
            if (r == Z_STREAM_END) out = buf;
        }
        if (!out) continue;

        [NSFileManager.defaultManager createDirectoryAtPath:dest withIntermediateDirectories:YES attributes:nil error:nil];
        if ([out writeToFile:[dest stringByAppendingPathComponent:name]
                     options:NSDataWritingFileProtectionNone error:nil] && png) images++;
    }
    return images;
}

void PTSelectTheme(NSString *name) {
    CFPreferencesSetAppValue(CFSTR("theme"), (__bridge CFStringRef)name, PT_PREFS);
    CFPreferencesAppSynchronize(PT_PREFS);
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
        CFSTR("com.example.passthemes/reload"), NULL, NULL, YES);
}

NSString *PTSelectedTheme(void) {
    CFPreferencesAppSynchronize(PT_PREFS);
    return CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("theme"), PT_PREFS));
}

void PTAlert(UIViewController *host, NSString *message) {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:@"AirPass" message:message preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [host presentViewController:a animated:YES completion:nil];
}
