#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface Piece : NSObject

@property (readonly) NSString *text;
@property (readonly) BOOL locked;
@property (readonly, nullable) id origin;

+ (instancetype)editable:(NSString *)text origin:(nullable id)origin;
+ (instancetype)locked:(NSString *)text origin:(nullable id)origin;

@end

NSString *textOfPieces(NSArray<Piece *> *pieces);
NSArray<Piece *> *withEditablePiecesAroundLockedOnes(NSArray<Piece *> *pieces);
NSArray<NSString *> *_Nullable textsOfPiecesRevisedTo(NSArray<Piece *> *pieces, NSString *revised);

NS_ASSUME_NONNULL_END
