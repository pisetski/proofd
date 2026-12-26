#import <AppKit/AppKit.h>
#import "ProofreadService.h"
#import "ServiceLog.h"

static NSString *portNameFromInfoPlist(void) {
    NSArray *services = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"NSServices"];
    return [services.firstObject objectForKey:@"NSPortName"];
}

@interface AppDelegate : NSObject <NSApplicationDelegate>
@end

@implementation AppDelegate
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    serviceLog(@"App launching, registering service provider");
    NSRegisterServicesProvider([[ProofreadService alloc] init], portNameFromInfoPlist());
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
