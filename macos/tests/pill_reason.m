#import "../PillReason.h"

int main(int argc, const char *argv[]) {
    @autoreleasepool {
        if (argc != 2) return 2;
        printf("%s", pillReasonForExitStatus(atol(argv[1])).UTF8String);
        return 0;
    }
}
