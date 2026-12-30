#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, StretchKind) {
    StretchKept,
    StretchRemoved,
    StretchAdded,
};

@interface Stretch : NSObject

@property (readonly) StretchKind kind;
@property (readonly) NSString *text;

+ (instancetype)stretchOf:(StretchKind)kind text:(NSString *)text;

@end

NSArray<Stretch *> *stretchesBetween(NSString *original, NSString *revised);
NSArray<Stretch *> *withoutTextFarFromChanges(NSArray<Stretch *> *stretches, NSUInteger mostBesideAChange);
NSUInteger numberOfChanges(NSArray<Stretch *> *stretches);
NSArray<Stretch *> *upToChange(NSUInteger last, NSArray<Stretch *> *stretches);

NS_ASSUME_NONNULL_END
