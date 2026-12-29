#import "../ChromiumCustomData.h"
#import "../HtmlMessage.h"
#import "Expect.h"

static NSString *const kTeamsLink = @"<a href=\"https://a.com/teh\" itemtype=\"http://schema.skype.com/HyperLink\" title=\"helo\">Teh docs</a>";
static NSString *const kTeamsEmoji = @"<readonly contenteditable=\"false\" title=\"Smile\" itemid=\"smile\" itemtype=\"http://schema.skype.com/Emoji\" "
                                     @"itemscope=\"🙂\"><img src=\"https://a.com/50_f.png?v=v83\" alt=\"Smile\" width=\"20px\"></readonly>";

static NSPasteboard *copyOf(NSString *html) {
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
    [pasteboard clearContents];
    [pasteboard setString:html forType:NSPasteboardTypeHTML];
    [pasteboard setString:@"old plain text" forType:NSPasteboardTypeString];
    [pasteboard setData:encodedChromiumCustomData(@{@"public.utf8-plain-text": @"old"}) forType:kChromiumCustomDataType];
    [pasteboard setString:@"https://teams.live.com/v2/" forType:@"org.chromium.source-url"];
    return pasteboard;
}

static HtmlMessage *messageIn(NSString *html) {
    NSPasteboard *pasteboard = copyOf(html);
    HtmlMessage *message = [HtmlMessage messageOnPasteboard:pasteboard];
    [pasteboard releaseGlobally];
    return message;
}

static NSString *stringIn(NSDictionary<NSPasteboardType, NSData *> *data, NSPasteboardType type) {
    return data[type] ? [[NSString alloc] initWithData:data[type] encoding:NSUTF8StringEncoding] : nil;
}

static void expectRevised(NSString *html, NSString *text, NSString *revised, NSString *revisedHtml) {
    HtmlMessage *message = messageIn(html);
    expect([message.text isEqualToString:text], [NSString stringWithFormat:@"%@ reads as \"%@\", expected \"%@\"", html, message.text, text]);
    if (![message.text isEqualToString:text]) return;
    NSString *got = stringIn([message pasteboardDataRevisedTo:revised], NSPasteboardTypeHTML);
    expect([got isEqualToString:revisedHtml], [NSString stringWithFormat:@"\"%@\" gives %@, expected %@", revised, got, revisedHtml]);
}

static void expectRead(NSString *html, NSString *text) {
    expectRevised(html, text, text, html);
}

static void expectRefused(NSString *html, NSString *revised) {
    NSDictionary *data = [messageIn(html) pasteboardDataRevisedTo:revised];
    expect(data == nil, [NSString stringWithFormat:@"%@ to \"%@\" is refused, got %@", html, revised, stringIn(data, NSPasteboardTypeHTML)]);
}

static void expectATeamsMessageToKeepItsLinkAndEmoji(void) {
    NSString *format = @"<meta charset='utf-8'><span data-teams=\"true\">%@ %@ %@ \u2060%@&nbsp;%@</span>";
    NSString *html = [NSString stringWithFormat:format, @"helo", kTeamsLink, @"wrld", kTeamsEmoji, @"hi"];
    expectRevised(html, @"helo Teh docs wrld 🙂 hi", @"hello Teh docs world 🙂 hi",
                  [NSString stringWithFormat:format, @"hello", kTeamsLink, @"world", kTeamsEmoji, @"hi"]);
    expectRefused(html, @"hello The docs world 🙂 hi");
    expectRefused(html, @"hello Teh docs world hi");
}

static void expectTextAddedBesideALinkToStayOutOfIt(void) {
    expectRevised(@"<p>see <a href=\"x\">docs</a></p><p>ok</p>", @"see docs\nok", @"See docs.\nOK",
                  @"<p>See <a href=\"x\">docs</a>.</p><p>OK</p>");
    expectRevised(@"<p>teh <a href=\"x\">docs </a></p><p>ok</p>", @"teh docs \nok", @"the docs\nok",
                  @"<p>the <a href=\"x\">docs </a></p><p>ok</p>");
    expectRevised(@"<p>hi</p><p><a href=\"x\">docs</a> here</p>", @"hi\ndocs here", @"hi\nThe docs here",
                  @"<p>hi</p><p>The <a href=\"x\">docs</a> here</p>");
    expectRevised(@"<p><a href=\"x\">docs</a> here</p>", @"docs here", @"The docs here", @"<p>The <a href=\"x\">docs</a> here</p>");
}

static void expectAnythingButTextToBeLocked(void) {
    expectRefused(@"run <code>mkae</code>", @"run `make`");
    expectRead(@"run <code>mkae</code>", @"run `mkae`");
    expectRevised(@"<p>helo</p><pre itemid=\"codeBlock\"><code>teh code\nadn more</code></pre><p>wrld</p>", @"helo\n\nwrld", @"hello\n\nworld",
                  @"<p>hello</p><pre itemid=\"codeBlock\"><code>teh code\nadn more</code></pre><p>world</p>");
    expectRead(@"<blockquote itemtype=\"http://schema.skype.com/Reply\"><p>teh quote</p></blockquote><p>ok</p>", @"ok");
    expectRead(@"a<pre>teh</pre>b", @"a\n\nb");
    expectRead(@"<p>a</p><blockquote><p>teh quote</p></blockquote><p>b</p>", @"a\n\nb");
    expectRefused(@"hi <span itemtype=\"http://schema.skype.com/Mention\" itemid=\"0\">Jon Smtih</span>", @"hi Jon Smith");
    expectRefused(@"hi <span contenteditable=\"false\">Jon Smtih</span>", @"hi Jon Smith");
    expectRefused(@"hi <at-mention>Jon Smtih</at-mention>", @"hi Jon Smith");
    expectRevised(@"loook <img alt=\"image\" src=\"x\"> ok", @"loook ok", @"look ok", @"look <img alt=\"image\" src=\"x\"> ok");
    expectRead(@"yes <img alt='😀' src=x>", @"yes 😀");
    expectRead(@"yes <img alt=\":thumbs-up_2:\"> <img alt=\"at 10:30: x\">ok", @"yes :thumbs-up_2: ok");
    expectRevised(@"<p>ask <a href=x>the&nbsp; docs</a> helo</p>", @"ask the docs helo", @"ask the docs hello",
                  @"<p>ask <a href=x>the&nbsp; docs</a> hello</p>");
    expectRead(@"<p>hi <div contenteditable=\"false\" style=\"display:inline\">@Ann</div> ok</p>", @"hi @Ann ok");
    expectRead(@"I <readonly itemscope=\"❤️\"><img alt=\"Heart\"></readonly> you <img alt=\"1️⃣\">", @"I ❤️ you 1️⃣");
    expectRead(@"a <img alt=\"12\"> b", @"a b");
    expectRead(@"<at-mention>a <at-mention>b</at-mention> c</at-mention> d", @"a b c d");
    expectRefused(@"<p>one</p><p>two</p>", @"one two");
}

static void expectStylesToStay(void) {
    expectRevised(@"<p>a <b>helo</b> <i>wrld</i></p>", @"a helo wrld", @"a hello world", @"<p>a <b>hello</b> <i>world</i></p>");
}

static void expectLinesToReadAsTheyLook(void) {
    expectRead(@"<p>a</p><p>b</p>", @"a\nb");
    expectRead(@"<div>a<br></div><div>b</div>", @"a\nb");
    expectRead(@"<p>a </p><p>b&nbsp;\n</p><p><b>c</b> </p><p>d</p>", @"a\nb\nc\nd");
    expectRead(@"a<br/><br>b", @"a\n\nb");
    expectRead(@"<br>a", @"a");
    expectRead(@"<p>a</p><p>&nbsp;<b>x</b></p>", @"a\nx");
    expectRead(@"<p>a</p><p>&nbsp;x</p>", @"a\nx");
    expectRead(@"<p>a</p><p><img src=x></p><p>b</p>", @"a\n\nb");
    expectRead(@"<div style=\"white-space: pre\">a\n  b</div>", @"a\n  b");
    expectRead(@"<p>a</p><p>&nbsp;</p><p>b</p>", @"a\n\nb");
    expectRead(@"<p>a\u2060</p><p>\u2060\u200B</p><p>b</p>", @"a\n\nb");
    expectRead(@"<p>a</p><p><br></p><p>b</p><p><br></p>", @"a\n\nb");
    expectRead(@"<ul>\n  <li>a</li>\n  <li>b\n c</li>\n</ul>", @"a\nb c");
    expectRead(@"<div style=\"white-space: pre-wrap\">a\nb</div>", @"a\nb");
    expectRevised(@"<div style=\"white-space:pre-wrap\">helo\nb</div>", @"helo\nb", @"hello\nb",
                  @"<div style=\"white-space:pre-wrap\">hello\nb</div>");
}

static void expectSpecialCharactersToStayEscaped(void) {
    expectRevised(@"a &amp; b &lt;c&gt; helo&nbsp;x &#39;y&#x27;", @"a & b <c> helo x 'y'", @"a & b <c> hello x 'y'",
                  @"a &amp; b &lt;c&gt; hello&nbsp;x &#39;y&#x27;");
    expectRevised(@"R D and x", @"R D and x", @"R&D and <x>", @"R&amp;D and &lt;x&gt;");
    expectRevised(@"a & b < c &nope d", @"a & b < c &nope d", @"a &b <c &nope d", @"a &amp;b &lt;c &amp;nope d");
    expectRead(@"<b title=\"a > b\">x</b><!-- a > b --><style>p > a {}</style>y", @"xy");
    expect(messageIn(@"a &hellip; b") == nil, @"an entity it can't read is refused");
}

static void expectBrokenHtmlToBeRefused(void) {
    for (NSString *html in @[@"a <a href=\"x\">b", @"a <b", @"a <!-- b", @"a <b title=\"x>y"]) {
        expect(messageIn(html) == nil, [NSString stringWithFormat:@"%@ is refused", html]);
    }
}

static void expectEveryCopyToGetTheFix(void) {
    NSDictionary *data = [messageIn(@"helo <a href=y>docs</a>") pasteboardDataRevisedTo:@"hello docs"];
    expect([stringIn(data, NSPasteboardTypeString) isEqualToString:@"hello docs"], [NSString stringWithFormat:@"plain copy: %@", data]);
    expect(data[kChromiumCustomDataType] == nil, @"no copy keeps the old text");
    expect(data[@"org.chromium.source-url"] != nil, @"Chromium's other data stays");
}

static NSString *plainCopyAfter(NSString *html, NSString *revised) {
    return stringIn([messageIn(html) pasteboardDataRevisedTo:revised], NSPasteboardTypeString);
}

static void expectThePlainCopyToKeepWhatTheModelNeverSaw(void) {
    NSString *plain = plainCopyAfter(@"<p>helo <code>x</code></p><pre>make\n  build &amp;&amp; ls</pre><p>&nbsp;</p><p>wrld</p>", @"hello `x`\n\nworld");
    expect([plain isEqualToString:@"hello x\nmake\n  build && ls\n\nworld"], [NSString stringWithFormat:@"plain copy with code: %@", plain]);
    NSString *quote = @"<blockquote itemtype=\"http://schema.skype.com/Reply\"><p>teh quote</p></blockquote><p>helo</p>";
    plain = plainCopyAfter(quote, @"hello");
    expect([plain isEqualToString:@"teh quote\nhello"], [NSString stringWithFormat:@"plain copy with a quote: %@", plain]);
}

static void expectPlainCopy(NSString *html, NSString *revised, NSString *expected) {
    NSString *plain = plainCopyAfter(html, revised);
    expect([plain isEqualToString:expected], [NSString stringWithFormat:@"plain copy of %@: \"%@\", expected \"%@\"", html, plain, expected]);
}

static void expectThePlainCopyToKeepTheIndentationOfCode(void) {
    expectPlainCopy(@"<p>helo</p><pre>def f():\n    <span>return</span> 1</pre>", @"hello", @"hello\ndef f():\n    return 1");
    expectPlainCopy(@"<p>helo</p><pre><code>  <b>a</b>\n  \n<i>  </i>\n\tb \tc</code></pre>", @"hello", @"hello\n  a\n\n\n\tb \tc");
    expectPlainCopy(@"<p>helo\n    <b>x</b>\ty</p>", @"hello x y", @"hello x y");
    expectPlainCopy(@"<p>helo</p><p>&nbsp;</p>", @"hello", @"hello");
    expectPlainCopy(@"<p>helo</p><p>&nbsp;b</p>", @"hello\nb", @"hello\n b");
}

static void expectThePlainCopyOfATableToKeepItsColumns(void) {
    expectPlainCopy(@"<table><tr><td>helo</td> <td>b</td></tr>\n<tr><td><p>c</p></td><td><p>d</p><p>e</p></td></tr></table><p>f</p>",
                    @"hello\nb\nc\nd\ne\nf", @"hello\tb\nc\td\ne\nf");
    expectPlainCopy(@"<table><tr><th>helo</th><th></th></tr><tr><td>&nbsp;</td><td>b</td><td><br></td><td>c</td></tr></table>",
                    @"hello\n\nb\n\nc", @"hello\t\n\tb\t\tc");
    expectPlainCopy(@"<table><tr><td>helo</td><td></td></tr></table><table><tr><td>b</td></tr></table>", @"hello\nb", @"hello\t\nb");
    expectPlainCopy(@"<table><tr><td>helo</td><td></td></tr></table>b", @"hello\nb", @"hello\t\nb");
}

static void expectAMarkThatStartsATextToStayWithIt(void) {
    expectRevised(@"<p>helo <b>x</b>\uFE0F</p>", @"helo x\uFE0F", @"hello x\uFE0F", @"<p>hello <b>x\uFE0F</b></p>");
    expectRevised(@"<p>helo&nbsp;\u0301</p>", @"helo \u0301", @"hello \u0301", @"<p>hello \u0301</p>");
    expectRevised(@"helo&nbsp;\u0301", @"helo \u0301", @"hello \u0301", @"hello \u0301");
}

static void expectLineBreaksToFollowTheStyleOfTheirElement(void) {
    expectRead(@"<div style=\"white-space: pre-wrap\">a <span style=\"white-space: inherit\">b\n\nc</span></div>", @"a b\n\nc");
    expectRead(@"<div style=\"white-space: pre-wrap\">a <span style=\"white-space: unset\">b\nc</span></div>", @"a b\nc");
    expectRead(@"<p>a <span style=\"white-space: inherit\">b\nc</span></p>", @"a b c");
    expectRead(@"<div style=\"white-space: pre-wrap\">a\r\nb\rc</div>", @"a\nb\nc");
    expectRead(@"<div style=\"white-space: pre-wrap\">a\tb</div>", @"a b");
    expectRead(@"<span style=\"white-space-collapse: preserve\">a\n  b</span>", @"a\n  b");
    expectRead(@"<p>a\nb</p>\n<p>c <span style=\"white-space: pre-wrap\">d\ne</span> f\ng</p>", @"a b\nc d\ne f g");
    expectRead(@"<div style=\"white-space: pre-wrap\">a\nb <b style=\"white-space: normal\">c\nd</b></div>", @"a\nb c d");
    expectRead(@"<div style=\"white-space: pre-wrap\"><b>a\nb</b></div>", @"a\nb");
}

static void expectWordsAndLinesNotToRunTogether(void) {
    expectRead(@"see<a href=\"x\"> docs</a>", @"see docs");
    expectRead(@"a<span contenteditable=\"false\"> </span>b", @"a b");
    expectRead(@"<p>a<o:p>&nbsp;</o:p></p><p><o:p>&nbsp;</o:p></p><p>b</p>", @"a\n\nb");
    expectRead(@"check this<img src=\"x\">Thanks", @"check this Thanks");
    expectRead(@"check this<img src=\"x\">.", @"check this.");
    expectRead(@"check this<a href=\"x\"><img src=\"y\"></a>Thanks", @"check this Thanks");
    expectRead(@"fan<a id=\"x\"></a>tastic", @"fantastic");
    expectRead(@"a <b> b</b>", @"a b");
    expectRead(@"<a href=\"x\"><h3>One</h3></a><a href=\"y\"><h3>Two</h3></a>end", @"One\nTwo\nend");
    expectRead(@"start<a href=\"x\"><h3>One</h3></a>", @"start\nOne");
}

static void expectTheSpaceBesideAnImageToStay(void) {
    expectRevised(@"<p>hi</p><p><img src=x> grats teh team</p>", @"hi\ngrats teh team", @"hi\ngrats the team",
                  @"<p>hi</p><p><img src=x> grats the team</p>");
    expectRevised(@"<img src=x>&nbsp;helo", @"helo", @"hello", @"<img src=x>&nbsp;hello");
    expectRevised(@"chek <img src=x>, thx", @"chek, thx", @"check, thx", @"check <img src=x>, thx");
    expectRevised(@"loook <img src=x> <img src=y> (ok)", @"loook (ok)", @"look (ok)", @"look <img src=x> <img src=y> (ok)");
    expectRead(@"look <img src=x>ok", @"look ok");
    expectRevised(@"<p>helo <img src=y> , wrld</p>", @"helo , wrld", @"hello, world", @"<p>hello <img src=y>, world</p>");
    expectRevised(@"ask <a href=x>docs </a><img src=y> ok", @"ask docs ok", @"Ask docs ok", @"Ask <a href=x>docs </a><img src=y> ok");
    expectRead(@"look <img src=x> :)", @"look :)");
    expectRead(@"<b>look</b> <img src=x>, ok", @"look, ok");
    expectRead(@"<a href=y>docs</a> <img src=x>, ok", @"docs, ok");
    expectRead(@"<p>look <img src=x></p><p>ok</p>", @"look\nok");
    expectRead(@"<div style=\"white-space: pre\"><img src=x> a\n  b</div>", @"a\n  b");
}

static void expectARemovedSpaceNotToComeBack(void) {
    expectRevised(@"<p>teh <b title=\"a > b\">plan </b> <!-- c d --> <i> </i>, ok</p>", @"teh plan , ok", @"the plan, ok",
                  @"<p>the <b title=\"a > b\">plan</b><!-- c d --><i></i>, ok</p>");
    expectRevised(@"<p>hi <img alt=\"🙂\">&nbsp; <b> wrld</b></p>", @"hi 🙂  wrld", @"hi 🙂 world", @"<p>hi <img alt=\"🙂\">&nbsp;<b>world</b></p>");
    expectRevised(@"<p>teh <b>plan </b> <i>ok</i></p>", @"teh plan ok", @"the plan ok", @"<p>the <b>plan </b> <i>ok</i></p>");
}

static void expectElementsShownAsBlocksToStartALine(void) {
    expectRead(@"<span style=\"display:block\">One</span><span style=\"color: red; DISPLAY : Flex\">Two</span>three", @"One\nTwo\nthree");
    expectRead(@"a<a href=x style=\"display: block\">docs</a>b", @"a\ndocs\nb");
    expectRead(@"a<b style=\"display: block\">b<i>c</i>d</b>e", @"a\nbcd\ne");
    expectRead(@"a<b style=\"display: inline-block\">b</b>c", @"abc");
    expectRead(@"a<b style=\"display: block ruby\">b</b><b style=\"display:table-cell\">c</b>", @"a\nb\nc");
    expectRead(@"a<b style=\"display:table-cell\">c</b>", @"ac");
    expectRead(@"ask <div style=\"display: inline-flex\"><b>Ann</b></div> now <p style=\"display:contents\">ok</p>", @"ask Ann now ok");
}

static void expectHiddenPartsToStayHidden(void) {
    NSString *html = @"<p>helo <span style=\"display: none\">a <span>b</span> c</span>d</p>";
    expectRevised(html, @"helo d", @"hello d", [html stringByReplacingOccurrencesOfString:@"helo" withString:@"hello"]);
    expectPlainCopy(html, @"hello d", @"hello d");
    expectRead(@"a<div hidden>b</div>c<b title=\"not hidden \">d</b><img hidden>e", @"acde");
    expectRead(@"<p>a</p><a name=x></a><table><colgroup><col></colgroup><tr><td>b</td></tr></table>", @"a\nb");
    expectRead(@"a<o:p><br></o:p>b", @"a\nb");
    expectRead(@"<p>a</p><o:p><br></o:p><p>b</p>", @"a\n\nb");
    expectRead(@"<p>a <a id=x></a></p><p>b</p>", @"a\nb");
    expectRead(@"<p><img alt=\"😀\"></p><p>b</p>", @"😀\nb");
}

static void expectBlankLinesToReadAsOne(void) {
    NSString *html = @"<p>%@</p><p>&nbsp;</p><p>&nbsp;</p><p>wrld</p>";
    expectRevised([NSString stringWithFormat:html, @"helo"], @"helo\n\nwrld", @"hello\n\nwrld", [NSString stringWithFormat:html, @"hello"]);
    NSString *plain = plainCopyAfter([NSString stringWithFormat:html, @"helo"], @"hello\n\nwrld");
    expect([plain isEqualToString:@"hello\n\n\nwrld"], @"the plain copy keeps every blank line");
}

static void expectCaptionsToBeFixed(void) {
    expectRevised(@"<figure><img src=\"x\"><figcaption>teh cap</figcaption></figure>", @"teh cap", @"the cap",
                  @"<figure><img src=\"x\"><figcaption>the cap</figcaption></figure>");
}

static void expectSeveralCopiedItemsToBeRefused(void) {
    NSPasteboard *pasteboard = [NSPasteboard pasteboardWithUniqueName];
    [pasteboard clearContents];
    NSMutableArray<NSPasteboardItem *> *items = [NSMutableArray array];
    for (NSString *html in @[@"<p>one</p>", @"<p>two</p>"]) {
        NSPasteboardItem *item = [[NSPasteboardItem alloc] init];
        [item setString:html forType:NSPasteboardTypeHTML];
        [items addObject:item];
    }
    [pasteboard writeObjects:items];
    expect([HtmlMessage messageOnPasteboard:pasteboard] == nil, @"several copied items are refused");
    [pasteboard releaseGlobally];
}

static void expectAnotherAppsPrivateFormatToBeRefused(void) {
    NSPasteboard *pasteboard = copyOf(@"helo");
    [pasteboard setData:encodedChromiumCustomData(@{@"other/app": @"helo"}) forType:kChromiumCustomDataType];
    expect([HtmlMessage messageOnPasteboard:pasteboard] == nil, @"a private format beside the HTML is refused");
    [pasteboard releaseGlobally];
}

static void expectReadingToStopWhenTheTextIsTooLong(void) {
    NSMutableString *html = [NSMutableString string];
    while (html.length < 3 * kMostCharacters) [html appendString:@"<p>some text</p>"];
    NSUInteger length = messageIn(html).text.length;
    expect(length > kMostCharacters && length < 1.2 * kMostCharacters, [NSString stringWithFormat:@"read %lu characters", (unsigned long)length]);
    NSString *code = [@"" stringByPaddingToLength:kMostCharacters + 10 withString:@"x" startingAtIndex:0];
    NSString *plain = plainCopyAfter([NSString stringWithFormat:@"helo<pre>%@</pre>b", code], @"hello\n\nb");
    expect([plain hasSuffix:@"x\nb"], @"a long code block stays whole");
}

static double secondsToReadACopyWith(int links) {
    NSString *image = [@"" stringByPaddingToLength:600 * links withString:@"iVBORw0KGgo" startingAtIndex:0];
    NSMutableString *html = [NSMutableString stringWithFormat:@"<p>helo <img src=\"data:image/png;base64,%@\"></p>", image];
    for (int i = 0; i < links; i++) [html appendString:@"<p style=\"margin: 0\">some <b>text</b> with <a href=\"x\">a link</a></p>\n"];
    clock_t start = clock();
    expect([messageIn(html).text hasPrefix:@"helo\nsome text"], @"a large copy is read");
    return (double)(clock() - start) / CLOCKS_PER_SEC;
}

// Compares two sizes because a limit in seconds depends on the Mac: four times the size would take 16 times as long if it were quadratic.
static void expectALargeCopyToTakeTimeInProportion(void) {
    secondsToReadACopyWith(10);
    double small = secondsToReadACopyWith(1250), large = secondsToReadACopyWith(5000);
    expect(large < 8 * small, [NSString stringWithFormat:@"four times the copy took %.1f s instead of %.1f s", large, small]);
}

int main(void) {
    @autoreleasepool {
        expectATeamsMessageToKeepItsLinkAndEmoji();
        expectTextAddedBesideALinkToStayOutOfIt();
        expectAnythingButTextToBeLocked();
        expectStylesToStay();
        expectLinesToReadAsTheyLook();
        expectSpecialCharactersToStayEscaped();
        expectBrokenHtmlToBeRefused();
        expectEveryCopyToGetTheFix();
        expectThePlainCopyToKeepWhatTheModelNeverSaw();
        expectThePlainCopyToKeepTheIndentationOfCode();
        expectThePlainCopyOfATableToKeepItsColumns();
        expectAMarkThatStartsATextToStayWithIt();
        expectLineBreaksToFollowTheStyleOfTheirElement();
        expectWordsAndLinesNotToRunTogether();
        expectTheSpaceBesideAnImageToStay();
        expectARemovedSpaceNotToComeBack();
        expectElementsShownAsBlocksToStartALine();
        expectHiddenPartsToStayHidden();
        expectBlankLinesToReadAsOne();
        expectCaptionsToBeFixed();
        expectSeveralCopiedItemsToBeRefused();
        expectAnotherAppsPrivateFormatToBeRefused();
        expectReadingToStopWhenTheTextIsTooLong();
        expectALargeCopyToTakeTimeInProportion();
        return failures == 0 ? 0 : 1;
    }
}
