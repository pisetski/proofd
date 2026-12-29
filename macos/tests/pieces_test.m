#import "../Pieces.h"
#import "Expect.h"

static Piece *editable(NSString *text) {
    return [Piece editable:text origin:nil];
}

static Piece *locked(NSString *text) {
    return [Piece locked:text origin:nil];
}

static NSString *joined(NSArray<NSString *> *texts) {
    return texts ? [texts componentsJoinedByString:@"|"] : @"refused";
}

static void expectRevision(NSArray<Piece *> *pieces, NSString *revised, NSString *expected) {
    NSArray<Piece *> *surrounded = withEditablePiecesAroundLockedOnes(pieces);
    NSString *got = joined(textsOfPiecesRevisedTo(surrounded, revised));
    expect([got isEqualToString:expected],
           [NSString stringWithFormat:@"\"%@\" revised to \"%@\": got %@, expected %@", textOfPieces(surrounded), revised, got, expected]);
}

static void expectFixesToLandInTheirOwnPiece(void) {
    NSArray *message = @[editable(@"As me anything "), locked(@"@Pavel"), editable(@", helo word "), locked(@"a.com/teh"), editable(@". ok")];
    expectRevision(message, @"Ask me anything @Pavel, hello world a.com/teh. OK", @"Ask me anything |@Pavel|, hello world |a.com/teh|. OK");
    expectRevision(@[editable(@"helo "), editable(@"wrld")], @"hello world", @"hello |world");
    expectRevision(@[editable(@"so so "), editable(@"good")], @"so good", @"so |good");
}

static void expectACorrectedWordToStayInOnePiece(void) {
    expectRevision(@[editable(@"helo"), editable(@" , wrld")], @"hello, world", @"hello|, world");
    expectRevision(@[editable(@"so  "), editable(@" wrld")], @"so world", @"so |world");
    expectRevision(@[editable(@"Note"), editable(@"teh text")], @"Note: the text", @"Note|: the text");
    expectRevision(@[editable(@"Ann"), editable(@"'s plan is god")], @"Ann's plan is good", @"Ann|'s plan is good");
    expectRevision(@[editable(@"Ann’"), editable(@"s plan is god")], @"Ann’s plan is good", @"Ann’|s plan is good");
    expectRevision(@[editable(@"1"), editable(@".5 is god")], @"1.5 is good", @"1|.5 is good");
    expectRevision(@[editable(@"helo"), editable(@". wrld")], @"hello. world", @"hello|. world");
    expectRevision(@[editable(@"H"), editable(@"elo you")], @"Hello you", @"He|llo you");
    expectRevision(@[editable(@"fan"), editable(@"tas"), editable(@"tik")], @"fantastic", @"fan|tas|tic");
}

static void expectTextAddedBesideALockedPieceToStayOutOfIt(void) {
    expectRevision(@[locked(@"@Pavel"), editable(@" whats up")], @"@Pavel, what's up", @"|@Pavel|, what's up");
    expectRevision(@[editable(@"thanks "), locked(@"@Pavel")], @"thanks @Pavel.", @"thanks |@Pavel|.");
    expectRevision(@[locked(@"@Ann"), locked(@"@Pavel")], @"@Ann, @Pavel", @"|@Ann|, |@Pavel|");
    expectRevision(@[locked(@":wave:"), editable(@" all")], @"Hi :wave: all", @"Hi |:wave:| all");
    expectRevision(@[locked(@"@Ann"), editable(@" can you chek")], @"Hi @Ann, can you check", @"Hi |@Ann|, can you check");
    expectRevision(@[locked(@"it"), editable(@" works")], @"With it works", @"With |it| works");
    expectRevision(@[locked(@"it"), editable(@" works")], @"Bit it works", @"Bit |it| works");
    expectRevision(@[locked(@"it"), editable(@" works")], @"its it works", @"its |it| works");
    expectRevision(@[locked(@"a.b"), editable(@" works")], @"a-b a.b works", @"a-b |a.b| works");
    expectRevision(@[locked(@"docs "), editable(@"ok")], @"をdocs ok", @"を|docs |ok");
    expectRevision(@[editable(@"fan"), locked(@"tas"), editable(@"tic")], @"fantastic", @"fan|tas|tic");
    expectRevision(@[locked(@"docs"), editable(@" ok")], @"docsを ok", @"|docs|を ok");
}

static void expectSpacesAtTheEdgeOfALockedPieceToBeOptional(void) {
    expectRevision(@[editable(@"see teh "), locked(@"docs "), editable(@"\nwrld")], @"see the docs\nworld", @"see the |docs |\nworld");
    expectRevision(@[editable(@"see "), locked(@"docs "), editable(@"more")], @"see docs, more", @"refused");
    expectRevision(@[editable(@"see "), locked(@"docs "), locked(@"@Ann")], @"see docs, @Ann", @"refused");
    expectRevision(@[editable(@"see"), locked(@" docs"), editable(@" more")], @"see:docs more", @"refused");
    expectRevision(@[editable(@"see"), locked(@"\n"), locked(@" docs"), editable(@" more")], @"see\ndocs more", @"see|\n|| docs| more");
    expectRevision(@[editable(@"see "), locked(@"docs ")], @"see docs", @"see |docs |");
    expectRevision(@[editable(@"see\n"), locked(@" docs")], @"see\ndocs", @"see\n| docs|");
    expectRevision(@[editable(@"a"), locked(@"\n"), editable(@"b")], @"a b", @"refused");
    expectRevision(@[locked(@"line\n"), editable(@"wrld")], @"line world", @"refused");
}

static void expectAMissingSpaceBesideALockedPieceToBeFixed(void) {
    expectRevision(@[editable(@"see "), locked(@"docs"), editable(@"for it")], @"see docs for it", @"see |docs| for it");
    expectRevision(@[editable(@"see the"), locked(@"docs"), editable(@" for it")], @"see the docs for it", @"see the |docs| for it");
    expectRevision(@[locked(@"Ann"), editable(@"about teh "), editable(@"thing"), locked(@"\n"), editable(@"seeAnn"), locked(@"Ann")],
                   @"Ann about the thing\nsee Ann Ann", @"|Ann| about the |thing|\n|see Ann |Ann|");
    expectRevision(@[editable(@"docs in"), locked(@"docs"), editable(@"for it")], @"in docs for it", @"refused");
    expectRevision(@[locked(@"docs"), editable(@"for"), locked(@"Ann")], @"Ann for docs", @"refused");
    expectRevision(@[editable(@"xa"), locked(@"aa"), editable(@"b c")], @"xa aa b c", @"refused");
}

static void expectSpacesInsideALockedPieceToReadAsOne(void) {
    expectRevision(@[editable(@"ask "), locked(@"the   docs"), editable(@" helo")], @"ask the docs hello", @"ask |the docs| hello");
    expectRevision(@[editable(@"ask "), locked(@"the\u00A0docs"), editable(@" helo")], @"ask the docs hello", @"ask |the docs| hello");
}

static void expectCapitalsInALockedPieceToStay(void) {
    expectRevision(@[editable(@"Hello "), locked(@"Download Teams Desktop Apps | Teams"), editable(@" hi")],
                   @"Hello, download Teams desktop apps | Teams hi", @"Hello, |Download Teams Desktop Apps | Teams| hi");
    expectRevision(@[editable(@"see teh "), locked(@"Docs "), editable(@"\nwrld")], @"see the docs\nworld", @"see the |Docs |\nworld");
    expectRevision(@[editable(@"ask "), locked(@"Docs "), editable(@"now")], @"ask docs now", @"ask |Docs |now");
    expectRevision(@[locked(@"IT"), editable(@" works")], @"With it works", @"refused");
    expectRevision(@[editable(@"see "), locked(@"Docs "), editable(@"\nmore")], @"see the docs Docs\nmore", @"see the docs |Docs |\nmore");
    expectRevision(@[editable(@"foo"), locked(@"\t"), editable(@"bar")], @"foo, bar", @"refused");
    expectRevision(@[locked(@"it"), editable(@" works")], @"IT it works", @"IT |it| works");
}

static void expectARevisionThatChangesALockedPieceToBeRefused(void) {
    NSArray *message = @[editable(@"see "), locked(@"teh docs"), editable(@" plese")];
    expectRevision(message, @"see the docs please", @"refused");
    expectRevision(message, @"see please", @"refused");
    expectRevision(message, @"see teh, docs please", @"refused");
    expectRevision(@[locked(@"@Ann"), editable(@" and "), locked(@"@Pavel")], @"@Pavel and @Ann", @"refused");
}

int main(void) {
    @autoreleasepool {
        expectFixesToLandInTheirOwnPiece();
        expectACorrectedWordToStayInOnePiece();
        expectTextAddedBesideALockedPieceToStayOutOfIt();
        expectSpacesAtTheEdgeOfALockedPieceToBeOptional();
        expectAMissingSpaceBesideALockedPieceToBeFixed();
        expectSpacesInsideALockedPieceToReadAsOne();
        expectCapitalsInALockedPieceToStay();
        expectARevisionThatChangesALockedPieceToBeRefused();
        return failures == 0 ? 0 : 1;
    }
}
