#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Notes' own format, the only one that keeps ticks. Both return nothing for a copy they can't read in full.
NSAttributedString *_Nullable textOfNotesCopy(NSData *copy);
NSData *_Nullable notesCopyWithText(NSData *copy, NSAttributedString *text);

NS_ASSUME_NONNULL_END
