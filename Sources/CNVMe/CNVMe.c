#include "CNVMe.h"
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <string.h>

// Apple ships the plug-in (NVMeSMARTLib) but no public header for it. These IDs and
// the start of the interface layout are the ones smartmontools documents.
#define kYarrowNVMeUserClient CFUUIDGetConstantUUIDWithBytes(NULL, \
    0xAA,0x0F,0xA6,0xF9,0xC2,0xD6,0x45,0x7F,0xB1,0x0B,0x59,0xA1,0x32,0x53,0x29,0x2F)
#define kYarrowNVMeInterface CFUUIDGetConstantUUIDWithBytes(NULL, \
    0xCC,0xD1,0xDB,0x19,0xFD,0x9A,0x4D,0xAF,0xBF,0x95,0x12,0x45,0x4B,0x23,0x0A,0xB6)

typedef struct {
    IUNKNOWN_C_GUTS;
    UInt16 version;
    UInt16 revision;
    IOReturn (*SMARTReadData)(void *self, void *log);
} YarrowNVMeInterface;

int32_t yarrow_read_nvme_smart(uint8_t out[512]) {
    const void *key = CFSTR("NVMe SMART Capable");
    const void *value = kCFBooleanTrue;
    CFDictionaryRef property = CFDictionaryCreate(NULL, &key, &value, 1,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFMutableDictionaryRef match = CFDictionaryCreateMutable(NULL, 0,
        &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFDictionarySetValue(match, CFSTR(kIOPropertyMatchKey), property);
    CFRelease(property);

    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, match); // consumes match
    if (!service) return kIOReturnNoDevice;

    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    IOReturn result = IOCreatePlugInInterfaceForService(service, kYarrowNVMeUserClient,
                                                        kIOCFPlugInInterfaceID, &plugin, &score);
    IOObjectRelease(service);
    if (result != kIOReturnSuccess) return result;
    if (!plugin) return kIOReturnUnsupported;

    YarrowNVMeInterface **nvme = NULL;
    (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kYarrowNVMeInterface), (LPVOID *)&nvme);
    if (nvme) {
        // Oversized so a longer log than expected can't overrun the caller's buffer.
        uint8_t buffer[4096];
        memset(buffer, 0, sizeof buffer);
        result = (*nvme)->SMARTReadData(nvme, buffer);
        if (result == kIOReturnSuccess) memcpy(out, buffer, 512);
        (*nvme)->Release(nvme);
    } else {
        result = kIOReturnUnsupported;
    }
    IODestroyPlugInInterface(plugin);
    return result;
}
