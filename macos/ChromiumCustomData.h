#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

extern NSPasteboardType const kChromiumCustomDataType;

NSDictionary<NSString *, NSString *> *_Nullable decodedChromiumCustomData(NSData *data);
NSData *encodedChromiumCustomData(NSDictionary<NSString *, NSString *> *entries);

NS_ASSUME_NONNULL_END
