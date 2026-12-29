#import "../DoubleCopy.h"
#import "Expect.h"

typedef struct {
    double time;
    NSInteger changeCount;
    BOOL commandDown;
    KeyCounts keys;
} Look;

static NSUInteger timesCompleted(const Look *looks, NSUInteger count) {
    DoubleCopy *copies = [[DoubleCopy alloc] initWithChangeCount:7];
    NSUInteger completed = 0;
    for (NSUInteger i = 0; i < count; i++) {
        completed += [copies isCompletedByChangeCount:looks[i].changeCount commandDown:looks[i].commandDown keys:looks[i].keys at:looks[i].time];
    }
    return completed;
}

#define EXPECT_COMPLETED(times, what, ...) do { \
    const Look looks[] = {{-0.05, 7, NO, {0, 0}}, __VA_ARGS__}; \
    NSUInteger completed = timesCompleted(looks, sizeof looks / sizeof *looks); \
    expect(completed == times, [NSString stringWithFormat:@"%s: completed %lu times", what, completed]); \
} while (0)

static void expectTwoPressesToCount(void) {
    EXPECT_COMPLETED(1, "two quick copies", {0, 8, YES, {1, 0}}, {0.1, 8, YES, {1, 1}}, {0.2, 9, YES, {2, 1}}, {0.3, 9, YES, {2, 2}}, {0.4, 9, NO, {2, 2}});
    EXPECT_COMPLETED(1, "the first key let go before the first look", {0, 8, YES, {1, 1}}, {0.2, 9, YES, {2, 1}}, {0.3, 9, YES, {2, 1}});
    EXPECT_COMPLETED(1, "command let go between the copies", {0, 8, YES, {1, 0}}, {0.05, 8, NO, {1, 1}}, {0.15, 8, YES, {1, 1}}, {0.2, 9, NO, {2, 1}}, {0.3, 9, NO, {2, 2}});
    EXPECT_COMPLETED(1, "a slow copy, then a quick one", {0, 8, YES, {1, 0}}, {0.7, 9, YES, {2, 1}}, {0.95, 10, YES, {3, 2}}, {1.05, 10, YES, {3, 3}});
    EXPECT_COMPLETED(1, "a quick tap whose copy counts twice, then another", {0, 8, YES, {1, 0}}, {0.03, 8, YES, {1, 1}}, {0.06, 9, YES, {1, 1}}, {0.2, 10, YES, {2, 1}}, {0.3, 10, YES, {2, 2}});
    EXPECT_COMPLETED(1, "a second copy still being written when the pause runs out", {0, 8, YES, {1, 0}}, {0.45, 9, YES, {2, 1}}, {0.52, 10, YES, {2, 2}}, {0.65, 10, YES, {2, 2}});
    EXPECT_COMPLETED(1, "a cut before the C of the copy is let go", {0, 8, YES, {1, 0}}, {0.1, 9, YES, {2, 0}}, {0.15, 9, YES, {2, 1}}, {0.2, 9, YES, {2, 2}}, {0.3, 9, YES, {2, 2}});
    EXPECT_COMPLETED(1, "two quick copies after a key held down", {0, 8, YES, {1, 0}}, {0.3, 9, YES, {2, 0}}, {0.4, 9, YES, {2, 1}}, {1, 9, YES, {2, 1}}, {2, 10, YES, {3, 1}}, {2.1, 10, YES, {3, 2}}, {2.2, 11, YES, {4, 2}}, {2.3, 11, YES, {4, 3}});
    EXPECT_COMPLETED(1, "a key held long enough to repeat once, then pressed again", {0, 8, YES, {1, 0}}, {0.3, 9, YES, {2, 0}}, {0.35, 9, YES, {2, 1}}, {0.5, 10, YES, {3, 1}}, {0.6, 10, YES, {3, 2}}, {0.7, 10, YES, {3, 2}});
    EXPECT_COMPLETED(1, "a key held down for a while, then pressed again", {0, 8, YES, {1, 0}}, {0.3, 9, YES, {2, 0}}, {0.35, 10, YES, {3, 0}}, {0.4, 11, YES, {4, 0}}, {0.45, 12, YES, {5, 0}}, {0.5, 13, YES, {6, 0}}, {0.55, 13, YES, {6, 1}}, {0.85, 14, YES, {7, 1}}, {0.95, 14, YES, {7, 2}});
    EXPECT_COMPLETED(1, "a late look at a second copy that counts twice", {0, 8, YES, {1, 0}}, {0.1, 8, YES, {1, 1}}, {0.2, 9, YES, {2, 1}}, {0.28, 10, YES, {2, 2}}, {0.4, 10, YES, {2, 2}});
    EXPECT_COMPLETED(1, "three quick copies", {0, 8, YES, {1, 0}}, {0.2, 9, YES, {2, 1}}, {0.3, 9, YES, {2, 2}}, {0.4, 10, YES, {3, 2}}, {0.6, 10, YES, {3, 3}});
}

static void expectAnythingElseNotToCount(void) {
    EXPECT_COMPLETED(0, "nothing copied", {0, 7, YES, {1, 0}}, {0.2, 7, YES, {2, 1}}, {0.4, 7, YES, {3, 2}});
    EXPECT_COMPLETED(0, "one copy", {0, 8, YES, {1, 0}}, {0.2, 8, YES, {1, 1}}, {0.4, 8, YES, {1, 1}});
    EXPECT_COMPLETED(0, "one copy that counts twice across two looks", {0, 8, YES, {1, 0}}, {0.05, 9, YES, {1, 0}}, {0.2, 9, YES, {1, 1}}, {0.4, 9, YES, {1, 1}});
    EXPECT_COMPLETED(0, "two slow copies", {0, 8, YES, {1, 0}}, {0.7, 9, YES, {2, 1}}, {0.9, 9, YES, {2, 2}});
    EXPECT_COMPLETED(0, "a tool that rewrites what was copied", {0, 8, YES, {1, 0}}, {0.15, 9, YES, {1, 1}}, {0.3, 9, YES, {1, 1}});
    EXPECT_COMPLETED(0, "a key held down", {0, 8, YES, {1, 0}}, {0.3, 9, YES, {2, 0}}, {0.4, 10, YES, {3, 0}}, {0.5, 11, YES, {4, 0}}, {0.6, 11, YES, {4, 1}}, {0.8, 11, NO, {4, 1}});
    EXPECT_COMPLETED(0, "a key held down in an app whose copies count twice", {0, 8, YES, {1, 0}}, {0.3, 9, YES, {2, 0}}, {0.35, 10, YES, {2, 0}}, {0.4, 10, YES, {2, 1}}, {0.5, 10, YES, {2, 1}});
    EXPECT_COMPLETED(0, "a key held down, then a quick paste", {0, 8, YES, {1, 0}}, {0.3, 9, YES, {2, 0}}, {0.35, 9, YES, {2, 1}}, {0.45, 9, YES, {3, 1}}, {0.5, 9, YES, {3, 2}}, {0.6, 9, YES, {3, 2}});
    EXPECT_COMPLETED(0, "a key held down, then typing with extra releases", {0, 8, YES, {1, 0}}, {0.3, 9, YES, {2, 0}}, {0.35, 9, YES, {2, 1}}, {1.5, 9, NO, {2, 2}}, {1.6, 9, NO, {2, 2}});
    EXPECT_COMPLETED(0, "an app that copies twice while the user types", {0, 8, NO, {1, 0}}, {0.2, 9, NO, {2, 1}}, {0.4, 9, NO, {3, 2}});
    EXPECT_COMPLETED(0, "typing after a copy", {0, 8, YES, {1, 0}}, {2, 9, NO, {5, 5}}, {2.2, 10, NO, {6, 6}}, {2.4, 10, NO, {6, 6}});
}

static void expectTheSecondCopyToBeFinishedFirst(void) {
    DoubleCopy *copies = [[DoubleCopy alloc] initWithChangeCount:7];
    BOOL (^look)(double, NSInteger) = ^BOOL(double time, NSInteger changeCount) {
        return [copies isCompletedByChangeCount:changeCount commandDown:YES keys:(KeyCounts){(uint32_t)(time * 100), (uint32_t)(time * 100)} at:time];
    };
    look(0.05, 7);
    look(0.10, 8);
    expect(!look(0.30, 9), @"the app may still be writing the second copy");
    expect(!look(0.35, 10), @"the app is still writing the second copy");
    expect(!look(0.40, 10), @"the second copy was written a moment ago");
    expect(look(0.45, 10), @"the second copy is finished");
    expect(!look(0.50, 10), @"a double copy completes once");
}

static void expectProofdsOwnCopyNotToCount(void) {
    DoubleCopy *copies = [[DoubleCopy alloc] initWithChangeCount:7];
    [copies isCompletedByChangeCount:8 commandDown:YES keys:(KeyCounts){1, 1} at:0];
    [copies startOverFrom:9];
    [copies isCompletedByChangeCount:10 commandDown:YES keys:(KeyCounts){2, 2} at:0.2];
    expect(![copies isCompletedByChangeCount:10 commandDown:YES keys:(KeyCounts){2, 2} at:0.4], @"one copy right after proofd's own is not a double copy");
}

int main(void) {
    @autoreleasepool {
        expectTwoPressesToCount();
        expectAnythingElseNotToCount();
        expectTheSecondCopyToBeFinishedFirst();
        expectProofdsOwnCopyNotToCount();
        return failures == 0 ? 0 : 1;
    }
}
