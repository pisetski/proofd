#define main hostMain
#include "../ServiceHost.m"
#undef main
#import "Expect.h"
#import <objc/runtime.h>

static const int kSecondsToRegister = 10;
static const NSTimeInterval kLongerThanALook = 0.3;

static NSString *expectedPortName;
static NSUInteger looks;
static NSInteger changeCount = 1;
static KeyCounts keysSoFar;
static NSUInteger doubleCopies;

KeyCounts keyCounts(void) {
    return keysSoFar;
}

static void countLooksAtTheClipboard(void) {
    Method method = class_getInstanceMethod([[NSPasteboard generalPasteboard] class], @selector(changeCount));
    method_setImplementation(method, imp_implementationWithBlock(^NSInteger(NSPasteboard *clipboard) {
        looks++;
        return changeCount;
    }));
}

static void replace(Class class, SEL selector, id block) {
    method_setImplementation(class_getInstanceMethod(class, selector), imp_implementationWithBlock(block));
}

static void holdCommandAndCountDoubleCopies(void) {
    replace(object_getClass([NSEvent class]), @selector(modifierFlags), ^NSEventModifierFlags(Class class) {
        return NSEventModifierFlagCommand;
    });
    replace([ProofreadService class], @selector(changeCountOfRevision), ^NSInteger(ProofreadService *service) {
        return 1;
    });
    replace([ProofreadService class], @selector(proofreadDoubleCopy), ^(ProofreadService *service) {
        doubleCopies++;
    });
}

static void copyWith(KeyCounts keys) {
    changeCount++;
    keysSoFar = keys;
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
}

static void expectOnlyTwoPressesToProofread(void) {
    changeCount = 1;
    keysSoFar = (KeyCounts){5, 5};
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
    copyWith((KeyCounts){6, 5});
    copyWith((KeyCounts){7, 5});
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.6]];
    expect(doubleCopies == 0, @"a key held down after a fix is not a double copy");

    copyWith((KeyCounts){8, 6});
    copyWith((KeyCounts){9, 7});
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
    expect(doubleCopies == 1, @"the host proofreads a double copy once");
}

static NSUInteger looksAfter(NSNotificationName screenChange) {
    if (screenChange) [[[NSWorkspace sharedWorkspace] notificationCenter] postNotificationName:screenChange object:[NSWorkspace sharedWorkspace]];
    looks = 0;
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:kLongerThanALook]];
    return looks;
}

static void expectNoLooksWhileTheDisplaySleeps(void) {
    expect(looksAfter(nil) > 0, @"the host looks for copies");
    expect(looksAfter(NSWorkspaceScreensDidSleepNotification) == 0, @"the host rests while the display sleeps");
    NSUInteger awake = looksAfter(NSWorkspaceScreensDidWakeNotification);
    expect(awake > 0, @"the host looks for copies again after the display wakes");
    expect(looksAfter(NSWorkspaceScreensDidWakeNotification) < 2 * awake, @"waking twice doesn't look twice as often");
    expect(looksAfter(NSWorkspaceScreensDidSleepNotification) == 0, @"the host rests again");
}

// Takes the place of AppKit's function, which would answer for the installed proofd on this Mac.
void NSRegisterServicesProvider(id provider, NSServiceProviderName name) {
    BOOL ok = [provider isKindOfClass:[ProofreadService class]] && [name isEqualToString:expectedPortName];
    if (!ok) fprintf(stderr, "FAIL registered %s as %s\n", [provider description].UTF8String, name.UTF8String);
    if (!ok) exit(1);
    dispatch_async(dispatch_get_main_queue(), ^{
        holdCommandAndCountDoubleCopies();
        expectOnlyTwoPressesToProofread();
        expectNoLooksWhileTheDisplaySleeps();
        exit(failures == 0 ? 0 : 1);
    });
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        expectedPortName = [NSDictionary dictionaryWithContentsOfFile:@(argv[1])][@"NSServices"][0][@"NSPortName"];
        if (expectedPortName.length == 0) {
            fprintf(stderr, "FAIL Info.plist names no NSPortName\n");
            return 1;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, kSecondsToRegister * NSEC_PER_SEC), dispatch_get_global_queue(0, 0), ^{
            fprintf(stderr, "FAIL the host registered no service\n");
            exit(1);
        });
        countLooksAtTheClipboard();
        return hostMain(argc, argv);
    }
}
