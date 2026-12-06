#import "MPAutotypeCommand.h"

@interface MPAutotypeAction : MPAutotypeCommand
@property (readonly, copy) NSString *windowTitle;
@property (readonly) NSUInteger frequency;
@property (readonly) NSUInteger duration;
@property (readonly) pid_t activatedPID;
@property (readonly) BOOL succeeded;
- (instancetype)initWithWindowTitle:(NSString *)title;
- (instancetype)initWithFrequency:(NSUInteger)frequency duration:(NSUInteger)duration;
@end
