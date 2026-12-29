#import <Foundation/Foundation.h>

// How many keys were pressed and let go since login. macOS tells this without a permission, but not which keys.
typedef struct {
    uint32_t presses;
    uint32_t releases;
} KeyCounts;

KeyCounts keyCounts(void);
