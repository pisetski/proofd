#import "PillReason.h"

NSString *const kGenericFailureReason = @"Proofread failed";

// The statuses come from Failure::exit_status in src/main.rs.
NSString *pillReasonForExitStatus(long status) {
    switch (status) {
        case 80: return @"No text selected";
        case 81: return @"Selection too long";
        case 82: return @"Check proofd config";
        case 83: return @"Timed out";
        case 84: return @"Can't start provider";
        case 85: return @"Can't reach provider";
        case 86: return @"Provider error";
        case 87: return @"Empty response";
        case 88: return @"Unexpected reply";
        case 89: return @"Reply altered code";
        default: return kGenericFailureReason;
    }
}
