#import <UIKit/UIKit.h>

#define PT_PREFS CFSTR("com.example.passthemes")
extern NSString *const PTRoot;

NSUInteger PTExtractTheme(NSData *zip, NSString *dest);
void PTSelectTheme(NSString *name);
NSString *PTSelectedTheme(void);
void PTAlert(UIViewController *host, NSString *message);
