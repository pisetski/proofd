#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface ProofdProcess : NSObject

@property (readonly, nullable) NSString *outputText;
@property (readonly, nullable) NSString *errorText;
@property (readonly) long exitStatus;

- (instancetype)initWithExecutable:(NSString *)path;
- (BOOL)launchWithInput:(NSString *)text error:(NSError **)error;
- (BOOL)spinRunLoopUntilExitOr:(NSDate *)deadline;
- (void)terminateThenKillAfterGrace;
- (BOOL)waitForOutputPipesToCloseBy:(NSDate *)deadline;

@end

NS_ASSUME_NONNULL_END
