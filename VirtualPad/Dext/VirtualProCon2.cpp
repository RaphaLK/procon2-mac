#include <os/log.h>
#include <DriverKit/DriverKit.h>

#include "VirtualProCon2.h"

#define LOG(fmt, ...) os_log(OS_LOG_DEFAULT, "VirtualProCon2: " fmt, ##__VA_ARGS__)

struct VirtualProCon2_IVars {
    IOService * device = nullptr;
};

kern_return_t IMPL(VirtualProCon2, Start)
{
    kern_return_t ret = Start(provider, SUPERDISPATCH);
    if (ret != kIOReturnSuccess) {
        return ret;
    }
    ivars = IONewZero(VirtualProCon2_IVars, 1);
    if (!ivars) {
        return kIOReturnNoMemory;
    }

    // The virtual gamepad lives as long as the driver does. The bridge talks
    // to it through plain HID reports — no user client, no entitlements.
    ret = Create(this, "VirtualDeviceProperties", &ivars->device);
    if (ret != kIOReturnSuccess) {
        LOG("failed to create virtual gamepad: 0x%x", ret);
        return ret;
    }

    RegisterService();
    LOG("root service started; virtual gamepad created");
    return kIOReturnSuccess;
}

kern_return_t IMPL(VirtualProCon2, Stop)
{
    if (ivars && ivars->device) {
        ivars->device->Terminate(0);
        OSSafeReleaseNULL(ivars->device);
    }
    IOSafeDeleteNULL(ivars, VirtualProCon2_IVars, 1);
    LOG("root service stopped");
    return Stop(provider, SUPERDISPATCH);
}
