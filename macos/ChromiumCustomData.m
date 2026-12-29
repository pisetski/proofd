#import "ChromiumCustomData.h"

// The layout is base::Pickle's: little-endian lengths, then UTF-16 text padded to four bytes.
NSPasteboardType const kChromiumCustomDataType = @"org.chromium.web-custom-data";

static const NSUInteger kAlignment = 4;

static BOOL readNumber(NSData *data, NSUInteger *position, uint32_t *number) {
    if (data.length - *position < sizeof *number) return NO;
    [data getBytes:number range:NSMakeRange(*position, sizeof *number)];
    *number = CFSwapInt32LittleToHost(*number);
    *position += sizeof *number;
    return YES;
}

static NSString *readText(NSData *data, NSUInteger *position) {
    uint32_t length;
    if (!readNumber(data, position, &length)) return nil;
    NSUInteger bytes = (NSUInteger)length * sizeof(unichar);
    if (bytes > data.length - *position) return nil;
    NSString *text = [[NSString alloc] initWithData:[data subdataWithRange:NSMakeRange(*position, bytes)]
                                           encoding:NSUTF16LittleEndianStringEncoding];
    *position = MIN(*position + (bytes + kAlignment - 1) / kAlignment * kAlignment, data.length);
    return text;
}

static void appendNumber(NSMutableData *data, NSUInteger number) {
    uint32_t littleEndian = CFSwapInt32HostToLittle((uint32_t)number);
    [data appendBytes:&littleEndian length:sizeof littleEndian];
}

static void appendText(NSMutableData *data, NSString *text) {
    appendNumber(data, text.length);
    [data appendData:[text dataUsingEncoding:NSUTF16LittleEndianStringEncoding]];
    while (data.length % kAlignment != 0) [data increaseLengthBy:1];
}

NSDictionary<NSString *, NSString *> *decodedChromiumCustomData(NSData *data) {
    NSUInteger position = 0;
    uint32_t payloadSize, count;
    if (!readNumber(data, &position, &payloadSize) || !readNumber(data, &position, &count)) return nil;
    NSMutableDictionary<NSString *, NSString *> *entries = [NSMutableDictionary dictionary];
    for (uint32_t i = 0; i < count; i++) {
        NSString *type = readText(data, &position);
        NSString *text = type ? readText(data, &position) : nil;
        if (!text) return nil;
        entries[type] = text;
    }
    return entries;
}

NSData *encodedChromiumCustomData(NSDictionary<NSString *, NSString *> *entries) {
    NSMutableData *payload = [NSMutableData data];
    appendNumber(payload, entries.count);
    [entries enumerateKeysAndObjectsUsingBlock:^(NSString *type, NSString *text, BOOL *stop) {
        appendText(payload, type);
        appendText(payload, text);
    }];
    NSMutableData *data = [NSMutableData data];
    appendNumber(data, payload.length);
    [data appendData:payload];
    return data;
}

NSDictionary<NSPasteboardType, NSData *> *chromiumMetadataOn(NSPasteboard *pasteboard) {
    NSMutableDictionary<NSPasteboardType, NSData *> *metadata = [NSMutableDictionary dictionary];
    for (NSPasteboardType type in pasteboard.types) {
        BOOL isMetadata = [type hasPrefix:@"org.chromium."] && ![type isEqualToString:kChromiumCustomDataType];
        if (isMetadata) metadata[type] = [pasteboard dataForType:type];
    }
    return metadata;
}
