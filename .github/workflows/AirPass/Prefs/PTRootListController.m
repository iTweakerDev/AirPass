#import <Preferences/PSListController.h>
#import <Preferences/PSSpecifier.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <rootless.h>
#import <spawn.h>
#import "PTShared.h"
#import "PTLibraryController.h"

@interface PTRootListController : PSListController <UIDocumentPickerDelegate>
@end

@implementation PTRootListController

- (NSArray *)specifiers {
    if (!_specifiers) _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    return _specifiers;
}

- (void)openLibrary {
    [self.navigationController pushViewController:[PTLibraryController new] animated:YES];
}

- (void)importTheme {
    UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeData] asCopy:YES];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    NSString *name = url.lastPathComponent.stringByDeletingPathExtension;
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (!data || !name.length || [name hasPrefix:@"."]) return PTAlert(self, @"Could not read that file.");

    NSString *dest = [PTRoot stringByAppendingPathComponent:name];
    if ([NSFileManager.defaultManager fileExistsAtPath:dest])
        return PTAlert(self, @"A theme with that name already exists.");
    if (!PTExtractTheme(data, dest)) return PTAlert(self, @"No key images found in that file.");
    PTSelectTheme(name);
    PTAlert(self, @"Theme imported and selected.");
}

- (void)respring {
    pid_t pid;
    const char *path = ROOT_PATH("/usr/bin/sbreload");
    char *const args[] = { (char *)"sbreload", NULL };
    if (posix_spawn(&pid, path, NULL, NULL, args, NULL) != 0) PTAlert(self, @"Could not run sbreload.");
}

@end
