#include <os/log.h>
#include <DriverKit/DriverKit.h>
#include <HIDDriverKit/HIDDriverKit.h>

#include "VirtualProCon2Device.h"

#define LOG(fmt, ...) os_log(OS_LOG_DEFAULT, "VirtualProCon2Device: " fmt, ##__VA_ARGS__)

static const uint8_t kControlReportID = 0x7F;

// The wired Switch 2 Pro Controller's USB report descriptor (captured from
// the real device), extended with vendor feature report 0x7F — the bridge's
// control channel.
static const uint8_t kReportDescriptor[] = {
    0x05, 0x01, 0x09, 0x05, 0xa1, 0x01, 0x85, 0x05, 0x05, 0xff, 0x09, 0x01,
    0x15, 0x00, 0x26, 0xff, 0x00, 0x95, 0x3f, 0x75, 0x08, 0x81, 0x02, 0x85,
    0x09, 0x09, 0x01, 0x95, 0x02, 0x81, 0x02, 0x05, 0x09, 0x19, 0x01, 0x29,
    0x15, 0x25, 0x01, 0x95, 0x15, 0x75, 0x01, 0x81, 0x02, 0x95, 0x01, 0x75,
    0x03, 0x81, 0x03, 0x05, 0x01, 0x09, 0x01, 0xa1, 0x00, 0x09, 0x30, 0x09,
    0x31, 0x09, 0x33, 0x09, 0x35, 0x26, 0xff, 0x0f, 0x95, 0x04, 0x75, 0x0c,
    0x81, 0x02, 0xc0, 0x05, 0xff, 0x09, 0x02, 0x26, 0xff, 0x00, 0x95, 0x34,
    0x75, 0x08, 0x81, 0x02, 0x85, 0x02, 0x09, 0x01, 0x95, 0x3f, 0x91, 0x02,
    // Feature report 0x7F: 64 bytes vendor control channel
    0x85, 0x7f, 0x09, 0x03, 0x96, 0x40, 0x00, 0x75, 0x08, 0xb1, 0x02,
    0xc0,
};

struct VirtualProCon2Device_IVars {
    // Latest rumble output report from games, drained by the bridge.
    uint8_t rumble[64];
    uint32_t rumbleLength = 0;
    uint64_t rumbleSeq = 0; // increments on every new rumble report
};

bool VirtualProCon2Device::init()
{
    if (!super::init()) {
        return false;
    }
    ivars = IONewZero(VirtualProCon2Device_IVars, 1);
    return ivars != nullptr;
}

void VirtualProCon2Device::free()
{
    IOSafeDeleteNULL(ivars, VirtualProCon2Device_IVars, 1);
    super::free();
}

OSDictionary * VirtualProCon2Device::newDeviceDescription(void)
{
    auto dict = OSDictionary::withCapacity(8);
    if (!dict) {
        return nullptr;
    }

    struct Entry { const char * key; uint32_t value; };
    const Entry numbers[] = {
        { "VendorID", 0x057E },
        { "ProductID", 0x2069 },
        { "VersionNumber", 0x0201 },
        { "CountryCode", 0 },
    };
    for (auto & e : numbers) {
        if (auto n = OSNumber::withNumber(e.value, 32)) {
            dict->setObject(e.key, n);
            n->release();
        }
    }

    struct SEntry { const char * key; const char * value; };
    const SEntry strings[] = {
        { "Transport", "USB" },
        { "Product", "Switch 2 Pro Controller" },
        { "Manufacturer", "Nintendo" },
        { "SerialNumber", "procon2-virtual" },
    };
    for (auto & s : strings) {
        if (auto str = OSString::withCString(s.value)) {
            dict->setObject(s.key, str);
            str->release();
        }
    }

    dict->setObject("RegisterService", kOSBooleanTrue);
    return dict;
}

OSData * VirtualProCon2Device::newReportDescriptor(void)
{
    return OSData::withBytes(kReportDescriptor, sizeof(kReportDescriptor));
}

kern_return_t VirtualProCon2Device::setReport(IOMemoryDescriptor * report,
                                              IOHIDReportType reportType,
                                              IOOptionBits options,
                                              uint32_t completionTimeout,
                                              OSAction * action)
{
    kern_return_t result = kIOReturnSuccess;

    uint64_t address = 0;
    uint64_t length = 0;
    IOMemoryMap * map = nullptr;
    if (report && report->CreateMapping(0, 0, 0, 0, 0, &map) == kIOReturnSuccess && map) {
        address = map->GetAddress();
        length = map->GetLength();
        const uint8_t * bytes = reinterpret_cast<const uint8_t *>(address);

        if (address && length >= 2) {
            if (reportType == kIOHIDReportTypeFeature && bytes[0] == kControlReportID) {
                // Control channel: bytes[1..] wrap a full input report
                // (starting with its own report ID). Republish as input.
                uint64_t inner = length - 1 > 64 ? 64 : length - 1;
                uint8_t copy[64] = {};
                memcpy(copy, bytes + 1, inner);

                IOBufferMemoryDescriptor * buffer = nullptr;
                if (IOBufferMemoryDescriptor::Create(kIOMemoryDirectionInOut, inner, 0, &buffer)
                        == kIOReturnSuccess) {
                    uint64_t bufAddr = 0, bufLen = 0;
                    buffer->Map(0, 0, 0, 0, &bufAddr, &bufLen);
                    if (bufAddr) {
                        memcpy(reinterpret_cast<void *>(bufAddr), copy, inner);
                        result = handleReport(mach_absolute_time(), buffer,
                                              static_cast<uint32_t>(inner),
                                              kIOHIDReportTypeInput, 0);
                    }
                    buffer->release();
                }
            } else if (reportType == kIOHIDReportTypeOutput) {
                // Rumble from games — queue for the bridge to drain.
                uint64_t copyLen = length > sizeof(ivars->rumble) ? sizeof(ivars->rumble) : length;
                memcpy(ivars->rumble, bytes, copyLen);
                ivars->rumbleLength = static_cast<uint32_t>(copyLen);
                ivars->rumbleSeq++;
            }
        }
        map->release();
    }

    if (action) {
        CompleteReport(action, result, 0);
    }
    return result;
}

kern_return_t VirtualProCon2Device::getReport(IOMemoryDescriptor * report,
                                              IOHIDReportType reportType,
                                              IOOptionBits options,
                                              uint32_t completionTimeout,
                                              OSAction * action)
{
    kern_return_t result = kIOReturnUnsupported;

    // The low byte of options is the requested report ID.
    if (reportType == kIOHIDReportTypeFeature && (options & 0xFF) == kControlReportID && report) {
        uint64_t address = 0;
        IOMemoryMap * map = nullptr;
        if (report->CreateMapping(0, 0, 0, 0, 0, &map) == kIOReturnSuccess && map) {
            address = map->GetAddress();
            uint64_t length = map->GetLength();
            if (address && length >= 10) { // header size, see layout below
                uint8_t * out = reinterpret_cast<uint8_t *>(address);
                // Layout: [0]=0x7F, [1]=rumble length, [2..9]=sequence,
                // [10..]=latest rumble report bytes.
                memset(out, 0, length);
                out[0] = kControlReportID;
                out[1] = static_cast<uint8_t>(ivars->rumbleLength);
                memcpy(out + 2, &ivars->rumbleSeq, sizeof(ivars->rumbleSeq));
                uint64_t space = length - 10;
                uint64_t copyLen = ivars->rumbleLength > space ? space : ivars->rumbleLength;
                memcpy(out + 10, ivars->rumble, copyLen);
                result = kIOReturnSuccess;
            }
            map->release();
        }
    }

    if (action) {
        CompleteReport(action, result, 0);
    }
    return result;
}
