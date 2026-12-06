#import <Foundation/Foundation.h>

@class KPKEntry;

@interface MPAutotypeSequence : NSObject

@property (nonatomic, readonly, copy) NSString *error;

+ (NSString *)normalize:(NSString *)sequence;
- (instancetype)initWithEntry:(KPKEntry *)entry preview:(BOOL)preview;
- (NSString *)evaluate:(NSString *)sequence encode:(BOOL)encode;

@end
