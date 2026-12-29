#import "DoubleCopy.h"

static const NSTimeInterval kLongestPause = 0.5;
// The count rises before an app has written everything, and can rise more than once for a single copy.
static const NSTimeInterval kLongestSingleCopy = 0.075;

@implementation DoubleCopy {
    NSInteger _changeCount;
    NSTimeInterval _firstCopy;
    NSTimeInterval _lastChange;
    BOOL _commandDownSince;
    BOOL _wasCopiedTwice;
    uint32_t _pressesAtFirstCopy;
    uint32_t _releasesBeforeFirstCopy;
    uint32_t _releasesAtLastLook;
}

- (instancetype)initWithChangeCount:(NSInteger)changeCount {
    if (!(self = [super init])) return nil;
    [self startOverFrom:changeCount];
    return self;
}

- (void)startOverFrom:(NSInteger)changeCount {
    _changeCount = changeCount;
    _firstCopy = -INFINITY;
    _wasCopiedTwice = NO;
}

- (BOOL)isCompletedByChangeCount:(NSInteger)changeCount
                     commandDown:(BOOL)commandDown
                            keys:(KeyCounts)keys
                              at:(NSTimeInterval)time {
    uint32_t releasesBefore = _releasesAtLastLook;
    _releasesAtLastLook = keys.releases;
    _commandDownSince = _commandDownSince || commandDown;
    if (changeCount == _changeCount) {
        BOOL isCompleted = _wasCopiedTwice && time - _lastChange >= kLongestSingleCopy;
        if (isCompleted) [self startOverFrom:changeCount];
        return isCompleted;
    }

    _changeCount = changeCount;
    _lastChange = time;
    NSTimeInterval pause = time - _firstCopy;
    if (_wasCopiedTwice || pause < kLongestSingleCopy) return NO;
    BOOL wasPressedAgain = keys.presses != _pressesAtFirstCopy && keys.releases != _releasesBeforeFirstCopy;
    _wasCopiedTwice = pause <= kLongestPause && _commandDownSince && wasPressedAgain;
    if (_wasCopiedTwice) return NO;
    _firstCopy = time;
    _commandDownSince = NO;
    _pressesAtFirstCopy = keys.presses;
    _releasesBeforeFirstCopy = releasesBefore;
    return NO;
}

@end
