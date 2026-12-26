#import "ProofdProcess.h"

static const NSTimeInterval kTerminateGrace = 0.5;
static const NSTimeInterval kRunLoopSlice = 0.05;

static NSDictionary<NSString *, NSString *> *environmentLoggingAtInfo(void) {
    NSMutableDictionary *environment = [[[NSProcessInfo processInfo] environment] mutableCopy];
    if (!environment[@"RUST_LOG"]) environment[@"RUST_LOG"] = @"info";
    return environment;
}

@implementation ProofdProcess {
    NSTask *_task;
    NSPipe *_inputPipe;
    NSPipe *_outputPipe;
    NSPipe *_errorPipe;
    dispatch_group_t _outputDrained;
    NSData *_outputData;
    NSData *_errorData;
}

- (instancetype)initWithExecutable:(NSString *)path {
    if (!(self = [super init])) return nil;
    _inputPipe = [NSPipe pipe];
    _outputPipe = [NSPipe pipe];
    _errorPipe = [NSPipe pipe];
    _outputDrained = dispatch_group_create();
    _task = [[NSTask alloc] init];
    _task.executableURL = [NSURL fileURLWithPath:path];
    _task.environment = environmentLoggingAtInfo();
    _task.standardInput = _inputPipe;
    _task.standardOutput = _outputPipe;
    _task.standardError = _errorPipe;
    return self;
}

- (BOOL)launchWithInput:(NSString *)text error:(NSError **)error {
    if (![_task launchAndReturnError:error]) return NO;
    [self writeInputInBackground:[text dataUsingEncoding:NSUTF8StringEncoding]];
    [self drainOutputInBackground];
    return YES;
}

// After launch and off the main thread: input larger than the pipe buffer blocks until proofd reads it.
- (void)writeInputInBackground:(NSData *)input {
    NSFileHandle *stdinHandle = _inputPipe.fileHandleForWriting;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        [stdinHandle writeData:input error:nil];
        [stdinHandle closeAndReturnError:nil];
    });
}

// Undrained, output larger than the pipe buffer (64 KB) would block proofd until the deadline.
- (void)drainOutputInBackground {
    dispatch_queue_t readQueue = dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0);
    NSFileHandle *output = _outputPipe.fileHandleForReading, *errors = _errorPipe.fileHandleForReading;
    dispatch_group_async(_outputDrained, readQueue, ^{
        self->_outputData = [output readDataToEndOfFile];
    });
    dispatch_group_async(_outputDrained, readQueue, ^{
        self->_errorData = [errors readDataToEndOfFile];
    });
}

- (BOOL)spinRunLoopUntilExitOr:(NSDate *)deadline {
    while (_task.isRunning && deadline.timeIntervalSinceNow > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:kRunLoopSlice]];
    }
    return !_task.isRunning;
}

- (void)terminateThenKillAfterGrace {
    [_task terminate];
    if (![self spinRunLoopUntilExitOr:[NSDate dateWithTimeIntervalSinceNow:kTerminateGrace]]) {
        kill(_task.processIdentifier, SIGKILL);
    }
    [_task waitUntilExit];
}

// A process proofd started can inherit the pipes and hold them open after proofd exits.
- (BOOL)waitForOutputPipesToCloseBy:(NSDate *)deadline {
    int64_t budget = (int64_t)(MAX(deadline.timeIntervalSinceNow, 0) * NSEC_PER_SEC);
    return dispatch_group_wait(_outputDrained, dispatch_time(DISPATCH_TIME_NOW, budget)) == 0;
}

- (long)exitStatus {
    return _task.terminationStatus;
}

- (NSString *)outputText {
    return [[NSString alloc] initWithData:_outputData encoding:NSUTF8StringEncoding];
}

- (NSString *)errorText {
    return [[NSString alloc] initWithData:_errorData encoding:NSUTF8StringEncoding];
}

@end
