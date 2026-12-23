#import "private.h"

CFIndex getOnScreenWindowIds(uint32_t *buffer, CFIndex capacity) {
    CFArrayRef array = CGWindowListCreate(kCGWindowListOptionOnScreenOnly, kCGNullWindowID);
    if (array == NULL) return 0;
    CFIndex count = CFArrayGetCount(array);
    for (CFIndex i = 0; i < count && i < capacity; i++) {
        buffer[i] = (uint32_t)(uintptr_t)CFArrayGetValueAtIndex(array, i);
    }
    CFRelease(array);
    return count;
}
