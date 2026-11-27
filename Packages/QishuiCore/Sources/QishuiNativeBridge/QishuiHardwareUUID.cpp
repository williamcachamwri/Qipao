#include "QishuiNativeBridge.h"

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <cstring>

extern "C" bool qishui_read_platform_uuid(char* out_buf, size_t out_cap) {
    if (!out_buf || out_cap < 8) {
        return false;
    }
    io_service_t service = IOServiceGetMatchingService(
        kIOMainPortDefault,
        IOServiceMatching("IOPlatformExpertDevice"));
    if (!service) {
        return false;
    }
    CFTypeRef prop = IORegistryEntryCreateCFProperty(
        service,
        CFSTR(kIOPlatformUUIDKey),
        kCFAllocatorDefault,
        0);
    IOObjectRelease(service);
    if (!prop) {
        return false;
    }
    bool ok = false;
    if (CFGetTypeID(prop) == CFStringGetTypeID()) {
        ok = CFStringGetCString(
            static_cast<CFStringRef>(prop),
            out_buf,
            static_cast<CFIndex>(out_cap),
            kCFStringEncodingUTF8);
    }
    CFRelease(prop);
    return ok;
}
