#import "../ServiceLog.h"
#import "Expect.h"

static const NSUInteger kFullLogBytes = 1024 * 1024;

static NSString *temporaryHome(void) {
    NSString *name = [NSString stringWithFormat:@"proofd-home-%@", [NSUUID UUID].UUIDString];
    return [NSTemporaryDirectory() stringByAppendingPathComponent:name];
}

static NSString *contentsOf(NSString *path) {
    return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
}

int main(void) {
    @autoreleasepool {
        NSString *home = temporaryHome();
        setenv("CFFIXED_USER_HOME", home.UTF8String, 1);
        if (![NSHomeDirectory() isEqualToString:home]) {
            fprintf(stderr, "FAIL the test would write to the real log in %s\n", NSHomeDirectory().UTF8String);
            return 1;
        }
        NSString *log = [home stringByAppendingPathComponent:@"Library/Logs/proofd-service.log"];
        NSString *oldLog = [log stringByAppendingString:@".old"];

        serviceLog(@"exited %d", 86);
        serviceLog(@"second");
        NSArray<NSString *> *lines = [contentsOf(log) componentsSeparatedByString:@"\n"];
        expect(lines.count == 3 && [lines[0] hasSuffix:@"] exited 86"] && [lines[1] hasSuffix:@"] second"],
               [NSString stringWithFormat:@"each message gets a line, got %@", lines]);
        expect(contentsOf(oldLog) == nil, @"a short log is not moved away");

        NSString *full = [@"" stringByPaddingToLength:kFullLogBytes withString:@"x" startingAtIndex:0];
        [full writeToFile:log atomically:YES encoding:NSUTF8StringEncoding error:nil];
        serviceLog(@"after");
        expect([contentsOf(oldLog) isEqualToString:full], @"a full log is kept as the old one");
        expect([contentsOf(log) hasSuffix:@"] after\n"] && contentsOf(log).length < 100, @"a full log gives way to a new one");

        [[NSFileManager defaultManager] removeItemAtPath:home error:nil];
        return failures == 0 ? 0 : 1;
    }
}
