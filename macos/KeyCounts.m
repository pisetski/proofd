#import "KeyCounts.h"
#import <CoreGraphics/CoreGraphics.h>

KeyCounts keyCounts(void) {
    CGEventSourceStateID session = kCGEventSourceStateCombinedSessionState;
    return (KeyCounts){
        CGEventSourceCounterForEventType(session, kCGEventKeyDown),
        CGEventSourceCounterForEventType(session, kCGEventKeyUp),
    };
}
