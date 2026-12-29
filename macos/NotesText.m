#import "NotesText.h"

// The text is a protocol buffer: the string, then the length and the style of each run.
static const uint8_t kStringTag = 0x12, kRunTag = 0x2A, kRunLengthTag = 0x08;
static NSAttributedStringKey const kRunStyle = @"NotesRunStyle";

typedef struct {
    const uint8_t *next, *end;
} Reader;

static BOOL readTag(Reader *reader, uint8_t tag) {
    if (reader->next == reader->end || *reader->next != tag) return NO;
    reader->next++;
    return YES;
}

static BOOL readNumber(Reader *reader, uint64_t *number) {
    *number = 0;
    for (int shift = 0; shift < 35 && reader->next < reader->end; shift += 7) {
        uint8_t byte = *reader->next++;
        *number |= (uint64_t)(byte & 0x7F) << shift;
        if (byte < 0x80) return YES;
    }
    return NO;
}

static NSData *readBytes(Reader *reader) {
    uint64_t length;
    if (!readNumber(reader, &length) || length > (uint64_t)(reader->end - reader->next)) return nil;
    NSData *bytes = [NSData dataWithBytes:reader->next length:length];
    reader->next += length;
    return bytes;
}

static Reader readerOf(NSData *data) {
    const uint8_t *bytes = data.bytes;
    return (Reader){bytes, bytes + data.length};
}

static void appendNumber(NSMutableData *data, uint64_t number) {
    do {
        uint8_t byte = (number & 0x7F) | (number > 0x7F ? 0x80 : 0);
        [data appendBytes:&byte length:1];
        number >>= 7;
    } while (number > 0);
}

static void appendBytes(NSMutableData *data, uint8_t tag, NSData *bytes) {
    [data appendBytes:&tag length:1];
    appendNumber(data, bytes.length);
    [data appendData:bytes];
}

// An attachment has data of its own, and it may repeat the text.
static NSMutableDictionary *onlyDataIn(NSDictionary *archive) {
    if (![archive isKindOfClass:[NSDictionary class]] || ![archive[@"$objects"] isKindOfClass:[NSArray class]]) return nil;
    NSMutableDictionary *found = nil;
    for (NSMutableDictionary *object in archive[@"$objects"]) {
        if (![object isKindOfClass:[NSDictionary class]] || ![object[@"NS.data"] isKindOfClass:[NSData class]]) continue;
        if (found) return nil;
        found = object;
    }
    return found;
}

static NSDictionary *archiveOf(NSData *copy) {
    return [NSPropertyListSerialization propertyListWithData:copy options:NSPropertyListMutableContainers format:nil error:nil];
}

NSAttributedString *textOfNotesCopy(NSData *copy) {
    NSData *message = onlyDataIn(archiveOf(copy))[@"NS.data"];
    Reader reader = readerOf(message);
    NSData *utf8 = readTag(&reader, kStringTag) ? readBytes(&reader) : nil;
    NSString *string = utf8 ? [[NSString alloc] initWithData:utf8 encoding:NSUTF8StringEncoding] : nil;
    if (!string) return nil;

    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:string];
    NSUInteger start = 0;
    while (reader.next < reader.end) {
        NSData *run = readTag(&reader, kRunTag) ? readBytes(&reader) : nil;
        Reader runReader = readerOf(run);
        uint64_t length;
        if (!run || !readTag(&runReader, kRunLengthTag) || !readNumber(&runReader, &length) || length > text.length - start) return nil;
        NSData *style = [NSData dataWithBytes:runReader.next length:(NSUInteger)(runReader.end - runReader.next)];
        [text addAttribute:kRunStyle value:style range:NSMakeRange(start, length)];
        start += length;
    }
    return start == text.length ? text : nil;
}

NSData *notesCopyWithText(NSData *copy, NSAttributedString *text) {
    NSMutableData *message = [NSMutableData data];
    appendBytes(message, kStringTag, [text.string dataUsingEncoding:NSUTF8StringEncoding]);
    __block BOOL everyRunHasAStyle = YES;
    [text enumerateAttribute:kRunStyle inRange:NSMakeRange(0, text.length) options:0 usingBlock:^(NSData *style, NSRange range, BOOL *stop) {
        if (!style) everyRunHasAStyle = NO;
        NSMutableData *run = [NSMutableData dataWithBytes:&kRunLengthTag length:1];
        appendNumber(run, range.length);
        [run appendData:style ?: [NSData data]];
        appendBytes(message, kRunTag, run);
    }];
    if (!everyRunHasAStyle) return nil;
    NSDictionary *archive = archiveOf(copy);
    onlyDataIn(archive)[@"NS.data"] = message;
    return [NSPropertyListSerialization dataWithPropertyList:archive format:NSPropertyListBinaryFormat_v1_0 options:0 error:nil];
}
