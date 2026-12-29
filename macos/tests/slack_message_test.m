#import "../ChromiumCustomData.h"
#import "../SlackMessage.h"
#import "Expect.h"

static NSString *const kPlainEntry = @"public.utf8-plain-text";
static NSString *const kMention = @"{\"attributes\":{\"slackmention\":{\"id\":\"U00000001\",\"label\":\"@Ann\",\"mention\":false}},\"insert\":\"@Ann\"}";
static NSString *const kLink = @"{\"attributes\":{\"slackslug\":{\"url\":\"https://a.com/teh\",\"label\":\"a.com/teh\"}},\"insert\":\"a.com/teh\"}";
static NSString *const kEmoji = @"{\"insert\":{\"slackemoji\":{\"text\":\":wave:\"}}}";

static id parsed(NSString *json) {
    return [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
}

static NSString *messageOf(NSArray<NSString *> *ops) {
    return [NSString stringWithFormat:@"{\"ops\":[%@]}", [ops componentsJoinedByString:@","]];
}

static NSString *plain(NSString *text) {
    return [NSString stringWithFormat:@"{\"insert\":\"%@\"}", text];
}

static NSString *styled(NSString *text, NSString *attributes) {
    return [NSString stringWithFormat:@"{\"attributes\":{%@},\"insert\":\"%@\"}", attributes, text];
}

static NSPasteboard *slackCopyOf(NSString *texty) {
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
    [pasteboard clearContents];
    [pasteboard setString:@"old plain text" forType:NSPasteboardTypeString];
    [pasteboard setData:encodedChromiumCustomData(@{kPlainEntry: @"old plain text", @"slack/texty": texty}) forType:kChromiumCustomDataType];
    [pasteboard setString:@"https://app.slack.com/" forType:@"org.chromium.source-url"];
    return pasteboard;
}

static SlackMessage *slackMessage(NSString *texty) {
    NSPasteboard *pasteboard = slackCopyOf(texty);
    SlackMessage *message = [SlackMessage messageOnPasteboard:pasteboard];
    [pasteboard releaseGlobally];
    return message;
}

static NSString *plainTextIn(NSDictionary<NSPasteboardType, NSData *> *data) {
    return [[NSString alloc] initWithData:data[NSPasteboardTypeString] encoding:NSUTF8StringEncoding];
}

static NSDictionary<NSString *, NSString *> *customDataIn(NSDictionary<NSPasteboardType, NSData *> *data) {
    return decodedChromiumCustomData(data[kChromiumCustomDataType]);
}

static void expectRevised(NSArray<NSString *> *ops, NSString *text, NSString *revised, NSArray<NSString *> *revisedOps) {
    SlackMessage *message = slackMessage(messageOf(ops));
    expect([message.text isEqualToString:text], [NSString stringWithFormat:@"text is \"%@\", expected \"%@\"", message.text, text]);
    id got = parsed(customDataIn([message pasteboardDataRevisedTo:revised])[@"slack/texty"] ?: @"");
    expect([got isEqual:parsed(messageOf(revisedOps))],
           [NSString stringWithFormat:@"\"%@\" revised to \"%@\": got %@", text, revised, got]);
}

static void expectRefused(NSArray<NSString *> *ops, NSString *revised) {
    NSDictionary *data = [slackMessage(messageOf(ops)) pasteboardDataRevisedTo:revised];
    expect(data == nil, [NSString stringWithFormat:@"\"%@\" is refused, got %@", revised, customDataIn(data)]);
}

static void expectCustomDataToSurviveARoundTrip(void) {
    NSDictionary *entries = @{@"slack/texty": @"👋 é", @"odd": @"abc", @"": @""};
    expect([decodedChromiumCustomData(encodedChromiumCustomData(entries)) isEqual:entries], @"custom data round trip");

    // As Chromium wrote it: a payload size, one entry, then "a" and "bc" padded to four bytes.
    const uint8_t fromChromium[] = {20, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 'a', 0, 0, 0, 2, 0, 0, 0, 'b', 0, 'c', 0};
    NSData *data = [NSData dataWithBytes:fromChromium length:sizeof fromChromium];
    expect([decodedChromiumCustomData(data) isEqual:@{@"a": @"bc"}], @"decodes Chromium's layout");
    expect([encodedChromiumCustomData(@{@"a": @"bc"}) isEqual:data], @"encodes Chromium's layout");
}

static void expectCutOffCustomDataToBeRefused(void) {
    NSData *whole = encodedChromiumCustomData(@{@"slack/texty": @"some text"});
    for (NSUInteger length = 0; length < whole.length - 3; length++) {
        expect(decodedChromiumCustomData([whole subdataWithRange:NSMakeRange(0, length)]) == nil,
               [NSString stringWithFormat:@"custom data cut to %lu bytes is refused", (unsigned long)length]);
    }
    const uint8_t hugeLength[] = {4, 0, 0, 0, 1, 0, 0, 0, 0xff, 0xff, 0xff, 0xff, 'a', 0, 0, 0};
    expect(decodedChromiumCustomData([NSData dataWithBytes:hugeLength length:sizeof hugeLength]) == nil, @"a length past the end is refused");
}

static void expectOnlyTextToChange(void) {
    expectRevised(@[plain(@"As me "), kMention, plain(@", helo "), kLink, plain(@". ok "), kEmoji, plain(@" ")],
                  @"As me @Ann, helo a.com/teh. ok :wave: ",
                  @"Ask me @Ann, hello a.com/teh. OK :wave: ",
                  @[plain(@"Ask me "), kMention, plain(@", hello "), kLink, plain(@". OK "), kEmoji, plain(@" ")]);
    expectRevised(@[kMention, plain(@" whats up")], @"@Ann whats up", @"@Ann, what's up", @[kMention, plain(@", what's up")]);
    expectRevised(@[plain(@"thanks "), kMention], @"thanks @Ann", @"Thanks @Ann.", @[plain(@"Thanks "), kMention, plain(@".")]);
    expectRevised(@[kMention, kMention, plain(@" helo")], @"@Ann@Ann helo", @"@Ann@Ann hello", @[kMention, kMention, plain(@" hello")]);
}

static void expectStylesToStay(void) {
    expectRevised(@[plain(@"a "), styled(@"helo", @"\"bold\":true,\"italic\":true"), plain(@" b\\nteh c")],
                  @"a helo b\nteh c", @"a hello b\nthe c",
                  @[plain(@"a "), styled(@"hello", @"\"bold\":true,\"italic\":true"), plain(@" b\\nthe c")]);
    expectRevised(@[plain(@"helo"), styled(@"\\n", @"\"list\":\"bullet\""), plain(@"teh end"), styled(@"\\n", @"\"list\":\"bullet\"")],
                  @"helo\nteh end\n", @"hello\nthe end\n",
                  @[plain(@"hello"), styled(@"\\n", @"\"list\":\"bullet\""), plain(@"the end"), styled(@"\\n", @"\"list\":\"bullet\"")]);
}

static void expectAnythingElseToBeLocked(void) {
    expectRefused(@[plain(@"see "), kLink], @"see a.com/the");
    expectRefused(@[plain(@"hi "), kEmoji], @"hi");
    expectRefused(@[plain(@"see "), styled(@"teh docs", @"\"link\":\"https://a.com\"")], @"see the docs");
    expectRefused(@[plain(@"run "), styled(@"mkae", @"\"code\":true")], @"run `make`");
    expectRefused(@[plain(@"see "), styled(@"teh", @"\"new-from-slack\":true")], @"see the");
    expectRefused(@[plain(@"one"), styled(@"\\n", @"\"list\":\"bullet\""), plain(@"two")], @"one two");
    NSString *newLineStyle = styled(@"\\n", @"\"new\":true");
    expectRefused(@[plain(@"teh line"), newLineStyle], @"the line\n");
    expectRevised(@[plain(@"teh line"), newLineStyle, plain(@"teh end")], @"teh line\nteh end", @"teh line\nthe end",
                  @[plain(@"teh line"), newLineStyle, plain(@"the end")]);
    NSString *codeLine = styled(@"\\n", @"\"code-block\":true");
    NSArray *withCodeBlock = @[plain(@"teh intro\\nmkae it"), codeLine, plain(@"adn run"), codeLine, plain(@"teh end")];
    expectRevised(withCodeBlock, @"teh intro\n\nteh end", @"the intro\n\nthe end",
                  @[plain(@"the intro\\nmkae it"), codeLine, plain(@"adn run"), codeLine, plain(@"the end")]);
    expectRefused(withCodeBlock, @"the intro the end");
    expectRevised(@[plain(@"helo\\n\\nls"), codeLine, plain(@"\\n\\nwrld")], @"helo\n\nwrld", @"hello\n\nworld",
                  @[plain(@"hello\\n\\nls"), codeLine, plain(@"\\n\\nworld")]);
    NSString *listItem = styled(@"\\n", @"\"list\":\"bullet\"");
    expectRevised(@[plain(@"helo"), listItem, plain(@"\\n\\nls"), codeLine, plain(@"b")], @"helo\n\nb", @"hello\n\nb",
                  @[plain(@"hello"), listItem, plain(@"\\n\\nls"), codeLine, plain(@"b")]);
    expectRevised(@[plain(@"ls"), codeLine, plain(@"\\nmake"), codeLine, plain(@"helo")], @"\nhelo", @"\nhello",
                  @[plain(@"ls"), codeLine, plain(@"\\nmake"), codeLine, plain(@"hello")]);
    expectRevised(@[plain(@"run "), styled(@"mkae", @"\"code\":true"), plain(@" agian")], @"run `mkae` agian", @"run `mkae` again",
                  @[plain(@"run "), styled(@"mkae", @"\"code\":true"), plain(@" again")]);
}

static void expectQuotesToStayOutOfTheModelsReach(void) {
    NSString *quoteEnd = styled(@"\\n", @"\"blockquote\":true");
    expectRevised(@[plain(@"helo\\nteh quote"), quoteEnd, plain(@"ok teh\\n")], @"helo\n\nok teh\n", @"hello\n\nok the\n",
                  @[plain(@"hello\\nteh quote"), quoteEnd, plain(@"ok the\\n")]);
}

static void expectALineToStayOutOfTheListBelowIt(void) {
    NSString *listItem = styled(@"\\n", @"\"list\":\"bullet\"");
    expectRefused(@[plain(@"teh plan\\nitem"), listItem], @"the plan item\n");
    expectRevised(@[plain(@"teh plan\\nitem"), listItem], @"teh plan\nitem\n", @"the plan\nitem\n", @[plain(@"the plan\\nitem"), listItem]);
    expectRevised(@[plain(@"teh\\nplan")], @"teh\nplan", @"the plan", @[plain(@"the plan")]);
    expectRefused(@[plain(@"teh plan\\nfoo"), styled(@"\\n", @"\"new\":true")], @"the plan foo\n");
}

static void expectBlankLinesToReadAsOne(void) {
    NSString *listItem = styled(@"\\n", @"\"list\":\"bullet\"");
    expectRevised(@[plain(@"helo\\n\\n\\n\\nwrld\\n")], @"helo\n\nwrld\n", @"hello\n\nworld\n", @[plain(@"hello\\n\\n\\n\\nworld\\n")]);
    expectRevised(@[plain(@"helo\\n\\n\\n\\nitem"), listItem, plain(@"\\n\\n\\nwrld")], @"helo\n\nitem\n\nwrld", @"hello\n\nitem\n\nworld",
                  @[plain(@"hello\\n\\n\\n\\nitem"), listItem, plain(@"\\n\\n\\nworld")]);
    expectRevised(@[plain(@"\\nhelo")], @"\nhelo", @"\nhello", @[plain(@"\\nhello")]);
    expectRefused(@[plain(@"a"), listItem, plain(@"\\nteh end\\n")], @"a\nthe end\n");
    expectRevised(@[plain(@"a"), listItem, plain(@"\\nteh end\\n")], @"a\n\nteh end\n", @"a\n\nthe end\n",
                  @[plain(@"a"), listItem, plain(@"\\nthe end\\n")]);
    NSString *codeLine = styled(@"\\n", @"\"code-block\":true");
    expectRevised(@[plain(@"helo\\n\\n\\n\\nls"), codeLine, plain(@"wrld")], @"helo\n\nwrld", @"hello\n\nworld",
                  @[plain(@"hello\\n\\n\\n\\nls"), codeLine, plain(@"world")]);
}

static void expectEveryCopyToGetTheFix(void) {
    SlackMessage *message = slackMessage(messageOf(@[plain(@"helo "), kLink, plain(@" "), kEmoji]));
    NSDictionary<NSPasteboardType, NSData *> *data = [message pasteboardDataRevisedTo:@"hello a.com/teh :wave:"];
    NSString *expected = @"hello https://a.com/teh :wave:";
    expect([plainTextIn(data) isEqualToString:expected], [NSString stringWithFormat:@"plain copy: %@", plainTextIn(data)]);
    expect([customDataIn(data)[kPlainEntry] isEqualToString:expected], @"Chromium's own plain copy");
    expect(data[@"org.chromium.source-url"].length > 0, @"Chromium's other data stays");
}

static void expectALinkInSeveralStylesToBeWrittenOnce(void) {
    NSString *link = @"\"slackslug\":{\"url\":\"https://a.com/x\"}";
    SlackMessage *message = slackMessage(messageOf(@[plain(@"helo "), styled(@"a.com", link), styled(@"/x", [link stringByAppendingString:@",\"bold\":true"])]));
    NSString *written = plainTextIn([message pasteboardDataRevisedTo:@"hello a.com/x"]);
    expect([written isEqualToString:@"hello https://a.com/x"], [NSString stringWithFormat:@"plain copy of a link in two styles: %@", written]);
}

static void expectUnknownFormatsToBeRefused(void) {
    for (NSString *texty in @[@"", @"[]", @"{}", @"{\"ops\":{}}", @"{\"ops\":[1]}", @"{\"ops\":[{\"retain\":3}]}",
                              @"{\"ops\":[{\"insert\":3}]}", @"{\"ops\":[{\"insert\":\"a\",\"attributes\":3}]}"]) {
        expect(slackMessage(texty) == nil, [NSString stringWithFormat:@"%@ is refused", texty]);
    }
    NSString *unknownObject = @"{\"insert\":{\"new-from-slack\":{}}}";
    expectRefused(@[plain(@"helo "), unknownObject], @"hello");
    expectRevised(@[plain(@"helo "), unknownObject], @"helo \uFFFC", @"hello \uFFFC", @[plain(@"hello "), unknownObject]);
    NSDictionary *data = [slackMessage(messageOf(@[plain(@"helo"), unknownObject])) pasteboardDataRevisedTo:@"hello\uFFFC"];
    expect([plainTextIn(data) isEqualToString:@"hello"], @"the plain copy leaves out an unknown object");
    NSString *objectInCode = @"{\"insert\":{\"new-from-slack\":{}},\"attributes\":{\"code\":true}}";
    expectRevised(@[plain(@"helo "), objectInCode], @"helo \uFFFC", @"hello \uFFFC", @[plain(@"hello "), objectInCode]);
}

static void expectOtherCopiesNotToBeSlack(void) {
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
    [pasteboard clearContents];
    [pasteboard setString:@"helo" forType:NSPasteboardTypeString];
    expect([SlackMessage messageOnPasteboard:pasteboard] == nil, @"plain text isn't from Slack");
    [pasteboard setData:encodedChromiumCustomData(@{@"other/app": @"x"}) forType:kChromiumCustomDataType];
    expect([SlackMessage messageOnPasteboard:pasteboard] == nil, @"another app's custom data isn't from Slack");
    [pasteboard releaseGlobally];
}

int main(void) {
    @autoreleasepool {
        expectCustomDataToSurviveARoundTrip();
        expectCutOffCustomDataToBeRefused();
        expectOnlyTextToChange();
        expectStylesToStay();
        expectAnythingElseToBeLocked();
        expectQuotesToStayOutOfTheModelsReach();
        expectALineToStayOutOfTheListBelowIt();
        expectBlankLinesToReadAsOne();
        expectEveryCopyToGetTheFix();
        expectALinkInSeveralStylesToBeWrittenOnce();
        expectUnknownFormatsToBeRefused();
        expectOtherCopiesNotToBeSlack();
        return failures == 0 ? 0 : 1;
    }
}
