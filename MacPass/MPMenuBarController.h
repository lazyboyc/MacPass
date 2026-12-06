#import <Cocoa/Cocoa.h>

@interface MPMenuBarController : NSObject <NSMenuDelegate>

@property (nonatomic) BOOL enabled;

- (BOOL)hideDatabaseWindow:(NSWindow *)window;
- (BOOL)showDatabaseWindows:(id)sender;

@end
