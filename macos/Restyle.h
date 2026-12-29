#import <AppKit/AppKit.h>

NSAttributedString *revisedTextStyledLike(NSAttributedString *original, NSString *revised);

NSData *rtfOf(NSAttributedString *text);

// Calls the block for each place where the texts differ, with the ranges that stand for each other.
void enumerateDifferences(NSString *original, NSString *revised, void (^block)(NSRange original, NSRange revised));
