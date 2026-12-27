#define main hostMain
#include "../ServiceHost.m"
#undef main

static const int kSecondsToRegister = 10;

static NSString *expectedPortName;

// Takes the place of AppKit's function, which would answer for the installed proofd on this Mac.
void NSRegisterServicesProvider(id provider, NSServiceProviderName name) {
    BOOL ok = [provider isKindOfClass:[ProofreadService class]] && [name isEqualToString:expectedPortName];
    if (!ok) fprintf(stderr, "FAIL registered %s as %s\n", [provider description].UTF8String, name.UTF8String);
    exit(ok ? 0 : 1);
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
        return hostMain(argc, argv);
    }
}
