#import "DoubleCopy.h"

static const NSTimeInterval kLongestPause = 0.5;
// The count rises before an app has written everything, and can rise more than once for a single copy.
static const NSTimeInterval kLongestSingleCopy = 0.075;

typedef struct {
    NSTimeInterval time;
    uint32_t presses;
    uint32_t releasesBefore;
} Copy;

@implementation DoubleCopy {
    NSInteger _changeCount;
    Copy _first;
    Copy _second;
    NSTimeInterval _lastChange;
    BOOL _commandDownSince;
    BOOL _wasCopiedTwice;
    BOOL _wasLetGoBetween;
    uint32_t _releasesAtLastLook;
}

- (instancetype)initWithChangeCount:(NSInteger)changeCount {
    if (!(self = [super init])) return nil;
    [self startOverFrom:changeCount];
    return self;
}

- (void)startOverFrom:(NSInteger)changeCount {
    _changeCount = changeCount;
    _first.time = -INFINITY;
    _wasCopiedTwice = NO;
}

- (BOOL)isCompletedByChangeCount:(NSInteger)changeCount
                     commandDown:(BOOL)commandDown
                            keys:(KeyCounts)keys
                              at:(NSTimeInterval)time {
    Copy copy = {time, keys.presses, _releasesAtLastLook};
    _releasesAtLastLook = keys.releases;
    _commandDownSince = _commandDownSince || commandDown;
    if (changeCount != _changeCount) {
        _changeCount = changeCount;
        [self addCopy:copy releases:keys.releases];
        return NO;
    }
    if (!_wasCopiedTwice || time - _lastChange < kLongestSingleCopy) return NO;

    // ⌘X can go down before the C of ⌘C is up. A key held down repeats its press, but is let go once.
    BOOL areBothLetGo = keys.releases - _first.releasesBefore > keys.presses - _first.presses;
    BOOL isCompleted = _wasLetGoBetween || (areBothLetGo && time - _lastChange <= kLongestPause);
    if (isCompleted) [self startOverFrom:changeCount];
    return isCompleted;
}

- (void)addCopy:(Copy)copy releases:(uint32_t)releases {
    BOOL isStillBeingWritten = copy.time - _lastChange < kLongestSingleCopy;
    _lastChange = copy.time;
    if (_wasCopiedTwice && _wasLetGoBetween) return;
    if (_wasCopiedTwice && isStillBeingWritten) {
        _second = copy;
        return;
    }
    if (_wasCopiedTwice) _first = _second;
    if (copy.time - _first.time < kLongestSingleCopy) return;

    _wasCopiedTwice = copy.time - _first.time <= kLongestPause && _commandDownSince && copy.presses != _first.presses;
    _wasLetGoBetween = releases != _first.releasesBefore;
    if (_wasCopiedTwice) {
        _second = copy;
    } else {
        _first = copy;
        _commandDownSince = NO;
    }
}

@end
