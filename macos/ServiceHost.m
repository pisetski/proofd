#import <AppKit/AppKit.h>
#import "DoubleCopy.h"
#import "KeyCounts.h"
#import "ProofreadService.h"

static const NSTimeInterval kCopyPollInterval = 0.05;

static NSString *portNameFromInfoPlist(void) {
    NSArray *services = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"NSServices"];
    return [services.firstObject objectForKey:@"NSPortName"];
}

@interface AppDelegate : NSObject <NSApplicationDelegate>
@end

@implementation AppDelegate {
    ProofreadService *_service;
    DoubleCopy *_copies;
    NSTimer *_copyPoll;
    id<NSObject> _keepsTimersOnTime;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    _service = [[ProofreadService alloc] init];
    NSRegisterServicesProvider(_service, portNameFromInfoPlist());

    _copies = [[DoubleCopy alloc] initWithChangeCount:[NSPasteboard generalPasteboard].changeCount];
    NSNotificationCenter *workspace = [[NSWorkspace sharedWorkspace] notificationCenter];
    [workspace addObserver:self selector:@selector(stopWatchingForCopies) name:NSWorkspaceScreensDidSleepNotification object:nil];
    [workspace addObserver:self selector:@selector(watchForCopies) name:NSWorkspaceScreensDidWakeNotification object:nil];
    [self watchForCopies];
}

// macOS has no notification for a copy. Without the activity, App Nap would delay the timer.
- (void)watchForCopies {
    [self stopWatchingForCopies];
    _keepsTimersOnTime = [[NSProcessInfo processInfo] beginActivityWithOptions:NSActivityUserInitiatedAllowingIdleSystemSleep
                                                                        reason:@"Noticing a double copy"];
    _copyPoll = [NSTimer scheduledTimerWithTimeInterval:kCopyPollInterval repeats:YES block:^(NSTimer *timer) {
        [self lookForACopy];
    }];
    _copyPoll.tolerance = kCopyPollInterval / 5;
}

- (void)stopWatchingForCopies {
    [_copyPoll invalidate];
    _copyPoll = nil;
    if (_keepsTimersOnTime) [[NSProcessInfo processInfo] endActivity:_keepsTimersOnTime];
    _keepsTimersOnTime = nil;
}

- (void)lookForACopy {
    NSInteger changeCount = [NSPasteboard generalPasteboard].changeCount;
    BOOL commandDown = ([NSEvent modifierFlags] & NSEventModifierFlagCommand) != 0;
    if (changeCount == _service.changeCountOfRevision) {
        [_copies startOverFrom:changeCount];
    }
    if ([_copies isCompletedByChangeCount:changeCount
                              commandDown:commandDown
                                     keys:keyCounts()
                                       at:[NSProcessInfo processInfo].systemUptime]) {
        [_service proofreadDoubleCopy];
    }
}
@end

static void ignoreBrokenPipes(void) {
    signal(SIGPIPE, SIG_IGN);
}

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        ignoreBrokenPipes();
        NSApplication *app = [NSApplication sharedApplication];
        [app setDelegate:[[AppDelegate alloc] init]];
        [app setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [app run];
    }
    return 0;
}
