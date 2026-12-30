#import "../Review.h"
#import "Expect.h"

static NSString *marked(NSArray<Stretch *> *stretches) {
    NSMutableString *text = [NSMutableString string];
    for (Stretch *stretch in stretches) {
        NSString *format = stretch.kind == StretchRemoved ? @"[-%@-]" : stretch.kind == StretchAdded ? @"{+%@+}" : @"%@";
        [text appendFormat:format, stretch.text];
    }
    return text;
}

static void expectMarked(NSArray<Stretch *> *stretches, NSString *wanted, NSString *what) {
    expect([marked(stretches) isEqualToString:wanted], [NSString stringWithFormat:@"%@\n  wanted %@\n  got    %@", what, wanted, marked(stretches)]);
}

static void expectChanges(NSString *original, NSString *revised, NSString *wanted) {
    expectMarked(stretchesBetween(original, revised), wanted, @"changes");
}

static void expectEachChangeToShowTheOldWordBesideTheNew(void) {
    expectChanges(@"I has sent the reprot to @Dana", @"I have sent the report to @Dana",
                  @"I [-has-]{+have+} sent the [-reprot-]{+report+} to @Dana");
    expectChanges(@"helo wrld", @"hello world", @"[-helo-]{+hello+} [-wrld-]{+world+}");
    expectChanges(@"all good", @"all good", @"all good");
    expectChanges(@"helo", @"hello", @"[-helo-]{+hello+}");
}

static void expectAWordThatIsOnlyLeftOutToHaveNothingBesideIt(void) {
    expectChanges(@"do not send", @"do send", @"do [-not -]send");
    expectChanges(@"send it now", @"send it right now", @"send it {+right +}now");
}

static void expectWordsToStayWholeAroundAnApostrophe(void) {
    expectChanges(@"I dont know", @"I don't know", @"I [-dont-]{+don't+} know");
    expectChanges(@"I don t know", @"I don't know", @"I [-don t-]{+don't+} know");
    expectChanges(@"I cant't go", @"I can't go", @"I [-cant't-]{+can't+} go");
    expectChanges(@"they woud'nt go", @"they would't go", @"they [-woud'nt-]{+would't+} go");
    expectChanges(@"the dogs bone", @"the dogs’ bone", @"the [-dogs-]{+dogs’+} bone");
}

static void expectPunctuationToBeMarkedWithItsWord(void) {
    expectChanges(@"However I agree", @"However, I agree", @"[-However-]{+However,+} I agree");
    expectChanges(@"Is it done.", @"Is it done?", @"Is it [-done.-]{+done?+}");
    expectChanges(@"the meeting, he said", @"the meeting; he said", @"the [-meeting,-]{+meeting;+} he said");
    expectChanges(@"a so called fix", @"a \"so called\" fix", @"a [-so-]{+\"so+} [-called-]{+called\"+} fix");
    expectChanges(@"a well known fix", @"a well-known fix", @"a [-well known-]{+well-known+} fix");
    expectChanges(@"the reprot, he said", @"the report; he said", @"the [-reprot,-]{+report;+} he said");
    expectChanges(@"nice 👍🏽 wrk", @"nice 👍🏽 work", @"nice 👍🏽 [-wrk-]{+work+}");
    expectChanges(@"one  two", @"one two", @"one [- -]two");
}

static NSArray<Stretch *> *shortenedText(NSArray<Stretch *> *stretches) {
    return withoutTextFarFromChanges(stretches, 40);
}

static NSString *words(NSString *word, NSUInteger count) {
    return [@"" stringByPaddingToLength:(word.length + 1) * count withString:[word stringByAppendingString:@" "] startingAtIndex:0];
}

static void expectOnlyLongTextToBeCut(void) {
    NSArray<Stretch *> *brief = stretchesBetween([words(@"okay", 20) stringByAppendingString:@"helo"], [words(@"okay", 20) stringByAppendingString:@"hello"]);
    expectMarked(shortenedText(brief), marked(brief), @"a short message stays whole");

    NSString *before = words(@"before", 40), *between = words(@"between", 40), *after = [@" " stringByAppendingString:words(@"after", 40)];
    NSString *original = [NSString stringWithFormat:@"%@helo %@wrld%@", before, between, after];
    NSString *revised = [NSString stringWithFormat:@"%@hello %@world%@", before, between, after];
    expectMarked(shortenedText(stretchesBetween(original, revised)),
                 @"… before before before before before [-helo-]{+hello+} between between between between … "
                 @"between between between between between [-wrld-]{+world+} after after after after after after …",
                 @"a long message keeps the words around each change");
    expectMarked(withoutTextFarFromChanges(stretchesBetween(original, revised), 20),
                 @"… before before [-helo-]{+hello+} between between … between between [-wrld-]{+world+} after after after …",
                 @"it keeps fewer words when there is less room");
}

static void expectALongChangeToBeCut(void) {
    NSArray<Stretch *> *stretches = @[[Stretch stretchOf:StretchKept text:@"so "], [Stretch stretchOf:StretchRemoved text:words(@"gone", 60)]];
    expectMarked(shortenedText(stretches),
                 @"so [-gone gone gone gone gone gone gone gone … gone gone gone gone gone gone gone gone -]", @"a long change keeps its ends");
}

static void expectNoCutThatLeavesOutNothing(void) {
    NSString *word = [@"" stringByPaddingToLength:40 withString:@"w" startingAtIndex:0];
    NSString *kept = [NSString stringWithFormat:@"%@ %@", word, word];
    Stretch *change = [Stretch stretchOf:StretchAdded text:words(@"new", 25)];
    NSArray<Stretch *> *stretches = @[change, [Stretch stretchOf:StretchKept text:kept], change];
    expectMarked(shortenedText(stretches), marked(stretches), @"a space alone is not left out");
}

static void expectACutToKeepLinesApart(void) {
    NSString *line = [words(@"line", 30) stringByAppendingString:@"\n"];
    NSString *kept = [NSString stringWithFormat:@"%@%@%@", line, line, line];
    NSArray<Stretch *> *stretches = stretchesBetween([NSString stringWithFormat:@"helo %@wrld", kept], [NSString stringWithFormat:@"hello %@world", kept]);
    NSString *cut = marked(shortenedText(stretches));
    expect([cut containsString:@" …\n… "], [NSString stringWithFormat:@"lines left out are not joined: %@", cut]);
}

static void expectManyShortLinesToBeCut(void) {
    NSArray<Stretch *> *stretches = stretchesBetween(@"a\nb\nc\nd\ne\nhelo\na\nb\nc\nd\ne", @"a\nb\nc\nd\ne\nhello\na\nb\nc\nd\ne");
    expectMarked(shortenedText(stretches), @"… d\ne\n[-helo-]{+hello+}\na\nb …", @"short lines far from a change are left out");
}

static void expectACutNotToSplitACharacter(void) {
    NSString *emoji = [@"" stringByPaddingToLength:4 * 120 withString:@"👍🏽" startingAtIndex:0];
    NSString *cut = marked(shortenedText(stretchesBetween([@"helo " stringByAppendingString:emoji], [@"hello " stringByAppendingString:emoji])));
    NSString *kept = [cut stringByReplacingOccurrencesOfString:@"👍🏽" withString:@""];
    expect([kept isEqualToString:@"[-helo-]{+hello+}  …"], [NSString stringWithFormat:@"whole emoji stay: %@", kept]);
}

static void expectChangesToBeCounted(void) {
    expect(numberOfChanges(stretchesBetween(@"same", @"same")) == 0, @"no change");
    NSArray<Stretch *> *stretches = stretchesBetween(@"helo do not go wrld ok", @"hello do go world ok");
    expect(numberOfChanges(stretches) == 3, [NSString stringWithFormat:@"a replaced word is one change, got %lu", numberOfChanges(stretches)]);
    expectMarked(upToChange(2, stretches), @"[-helo-]{+hello+} do [-not -]go …", @"the first two changes");
    expectMarked(upToChange(3, stretches), marked(stretches), @"all the changes");
}

int main(void) {
    @autoreleasepool {
        expectEachChangeToShowTheOldWordBesideTheNew();
        expectAWordThatIsOnlyLeftOutToHaveNothingBesideIt();
        expectWordsToStayWholeAroundAnApostrophe();
        expectPunctuationToBeMarkedWithItsWord();
        expectOnlyLongTextToBeCut();
        expectALongChangeToBeCut();
        expectNoCutThatLeavesOutNothing();
        expectACutToKeepLinesApart();
        expectManyShortLinesToBeCut();
        expectACutNotToSplitACharacter();
        expectChangesToBeCounted();
        return failures == 0 ? 0 : 1;
    }
}
