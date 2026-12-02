/*
 * S5UsbKill — 关机前把 xHCI 的唤醒许可与电源状态真正关掉。
 *
 * 为什么挂 IOResources：本机三个 xHCI（1022:15b6/15b7/15b8）上直接写 PCI 匹配
 * 一直没匹配上（kext 加载了但 0 实例），而 IOResources 一定存在，挂上去之后
 * 在关机钩子里自己遍历 IOPCIDevice 筛选目标设备，绕开匹配问题。
 *
 * 背景：本机“插着 USB 关机 → 断电 1~2 秒自己上电”，Windows 正常。Windows 的
 * USBXHCI 驱动关机时会停控制器、端口断电、清 PME_En；macOS 依赖 ACPI 的 _PTS，
 * 但这台机器的固件不配合（实测 _PTS 根本没被调用）。这里补上 Windows 的动作。
 *
 * killMode = 1：清 PME_En / PME_Status，功能置 D3hot（保守）
 * killMode = 2：额外停控制器（USBCMD.RS=0）、端口 PLS=Disabled、PP=0
 */

#include <IOKit/IOService.h>
#include <IOKit/IOLib.h>
#include <IOKit/IOMessage.h>
#include <IOKit/IODeviceTreeSupport.h>
#include <IOKit/pci/IOPCIDevice.h>
#include <IOKit/pwr_mgt/RootDomain.h>
#include <IOKit/pwr_mgt/IOPM.h>

#define LOG(fmt, ...) IOLog("S5UsbKill: " fmt "\n", ##__VA_ARGS__)

class S5UsbKill : public IOService
{
    OSDeclareDefaultStructors(S5UsbKill)

public:
    virtual bool start(IOService *provider) APPLE_KEXT_OVERRIDE;
    virtual void systemWillShutdown(IOOptionBits specifier) APPLE_KEXT_OVERRIDE;
    virtual void free(void) APPLE_KEXT_OVERRIDE;
    /* 让本服务进入电源管理树：systemWillShutdown 只发给 PM 树里的服务 */
    virtual IOReturn setPowerState(unsigned long powerStateOrdinal, IOService *whatDevice) APPLE_KEXT_OVERRIDE;

    /* 关键：非电源管理服务拿不到 systemWillShutdown，改用 PM 兴趣通知 */
    static IOReturn powerInterest(void *target, void *refCon,
                                  UInt32 messageType, IOService *provider,
                                  void *messageArgument, vm_size_t argSize);

private:
    void leaveBreadcrumb(void);

    UInt32     fKillMode;
    bool       fDidWork;
    IONotifier *fNotifier;
};

OSDefineMetaClassAndStructors(S5UsbKill, IOService)

/* 对单个 xHCI 设备动手 */
static void killXhci(IOPCIDevice *pci, UInt32 mode)
{
    UInt8 pmCap = 0;
    UInt16 status = pci->configRead16(kIOPCIConfigStatus);
    if ((status & 0x10) != 0) {
        UInt8 ptr = pci->configRead8(kIOPCIConfigCapabilitiesPtr) & 0xFC;
        for (int i = 0; i < 48 && ptr != 0; i++) {
            if (pci->configRead8(ptr) == 0x01) { pmCap = ptr; break; }
            ptr = pci->configRead8(ptr + 1) & 0xFC;
        }
    }

    if (pmCap != 0) {
        UInt16 pmc = pci->configRead16(pmCap + 2);
        UInt16 v = (UInt16)((pmc & ~0x0100u) | 0x8000u);   /* PME off + clear status */
        v = (UInt16)((v & ~0x0003u) | 0x0003u);             /* D3hot */
        pci->configWrite16(pmCap + 2, v);
        LOG("PMCSR 0x%04x -> 0x%04x", pmc, v);
    } else {
        LOG("no PCI-PM capability");
    }

    if (mode < 2) {
        return;
    }

    IOMemoryMap *map = pci->mapDeviceMemoryWithIndex(0, kIOMapAnywhere);
    if (map == NULL) {
        LOG("cannot map BAR0");
        return;
    }
    volatile UInt8 *base = (volatile UInt8 *)map->getVirtualAddress();
    UInt8 capLen = base[0x00];
    if (capLen != 0x40 && capLen != 0x20 && capLen != 0x80) {
        LOG("unexpected CAPLENGTH 0x%02x, skip", capLen);
        map->release();
        return;
    }
    UInt32 op = capLen;
    UInt32 hcs1 = *(volatile UInt32 *)(base + 0x04);
    UInt32 ports = (hcs1 >> 24) & 0xFF;
    if (ports == 0 || ports > 32) { ports = 8; }

    UInt32 cmd = *(volatile UInt32 *)(base + op + 0x00);
    *(volatile UInt32 *)(base + op + 0x00) = cmd & ~1u;     /* USBCMD.RS = 0 */
    IOSleep(20);

    for (UInt32 i = 0; i < ports; i++) {
        UInt32 off = op + 0x400 + i * 0x10;
        UInt32 sc = *(volatile UInt32 *)(base + off);
        if ((sc & 0x2u) == 0) { continue; }                 /* CCS: 没设备 */
        UInt32 v = sc & 0x0FFF0000u;
        v &= ~(0x3u << 5);
        v |=  (0x4u << 5);                                  /* PLS = Disabled */
        v &= ~(0x1u << 9);                                  /* PP = 0 */
        *(volatile UInt32 *)(base + off) = v;
    }
    IOSleep(10);
    LOG("controller stopped (%u ports)", (unsigned)ports);
    map->release();
}

/* NVRAM 面包屑：重启后能证明这个钩子真的被调用过 */
void S5UsbKill::leaveBreadcrumb(void)
{
    IORegistryEntry *options = IORegistryEntry::fromPath("/options", gIODTPlane);
    if (options == NULL) {
        LOG("cannot find /options");
        return;
    }
    options->setProperty("s5usbkill-ran", kOSBooleanTrue);
    options->setProperty("s5usbkill-mode", fKillMode, 32);
    options->release();
}

bool S5UsbKill::start(IOService *provider)
{
    if (!IOService::start(provider)) {
        return false;
    }

    /* 只对我们自己的三个 xHCI 存活：provider 是 IOPCIDevice 时按 ID 过滤，
       不是就把实例让给别人（返回 false，内核会回收）。 */
    IOPCIDevice *pci = OSDynamicCast(IOPCIDevice, provider);
    if (pci != NULL) {
        UInt32 id = pci->configRead32(0);
        UInt16 vendor = (UInt16)(id & 0xFFFF);
        UInt16 device = (UInt16)(id >> 16);
        if (vendor != 0x1022 ||
            (device != 0x15b6 && device != 0x15b7 && device != 0x15b8)) {
            return false;
        }
        LOG("attached to xHCI %04x:%04x", vendor, device);
    }

    OSNumber *mode = OSDynamicCast(OSNumber, getProperty("killMode"));
    fKillMode = (mode != NULL) ? mode->unsigned32BitValue() : 1;
    fDidWork  = false;

    /* 加入 PM 树（两个状态：sleep/on），否则 systemWillShutdown 不会被调用 */
    static IOPMPowerState pmStates[2] = {
        { kIOPMPowerStateVersion1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },
        { kIOPMPowerStateVersion1, kIOPMPowerStateVersion1, kIOPMDeviceUsable, kIOPMPowerOn, kIOPMPowerOn, 0, 0, 0, 0, 0, 0, 0 }
    };
    PMinit();
    provider->joinPMtree(this);
    registerPowerDriver(this, pmStates, 2);
    setProperty("pmTree", kOSBooleanTrue);

    fNotifier = registerSleepWakeInterest(&S5UsbKill::powerInterest, this);
    setProperty("pmInterest", (fNotifier != NULL) ? "registered" : "failed");
    LOG("pm interest = %p", fNotifier);

    setProperty("state", "loaded");
    setProperty("killMode", fKillMode, 32);
    registerService();

    LOG("loaded (provider=%s) mode=%u",
        (provider != NULL) ? provider->getName() : "?", (unsigned)fKillMode);
    return true;
}

static bool gS5DidWork = false;

IOReturn S5UsbKill::powerInterest(void *target, void *refCon,
                                 UInt32 messageType, IOService *provider,
                                 void *messageArgument, vm_size_t argSize)
{
    (void)refCon; (void)provider; (void)messageArgument; (void)argSize;
    S5UsbKill *me = OSDynamicCast(S5UsbKill, (OSObject *)target);
    if (me == NULL) { return kIOReturnSuccess; }

    LOG("pm message 0x%x", (unsigned)messageType);
    if (messageType == kIOMessageSystemWillPowerOff) {
        /* 可见痕迹：默认关机多等 15 秒 = 钩子确实被调用（IOLog 进不了 unified log）。
           可用 Info.plist 的 debugDelay（毫秒）调整，设 0 关掉。 */
        UInt32 delayMs = 15000;
        OSNumber *dn = OSDynamicCast(OSNumber, me->getProperty("debugDelay"));
        if (dn != NULL) { delayMs = dn->unsigned32BitValue(); }
        if (delayMs > 0) {
            LOG("delaying shutdown %u ms", (unsigned)delayMs);
            IOSleep(delayMs);
        }
        /* 持久痕迹：写 NVRAM，重启后 nvram -p 能查到 */
        mach_timespec_t tv = { 1, 0 };
        IOService *nv = IOService::waitForService(IOService::serviceMatching("IODTNVRAM"), &tv);
        if (nv != NULL) {
            nv->setProperty("s5usbkill-ran", kOSBooleanTrue);
            nv->setProperty("s5usbkill-mode", me->fKillMode, 32);
            LOG("nvram breadcrumb written");
        }
        me->systemWillShutdown(kIOMessageSystemWillPowerOff);
    }
    return kIOReturnSuccess;
}

IOReturn S5UsbKill::setPowerState(unsigned long powerStateOrdinal, IOService *whatDevice)
{
    (void)whatDevice;
    LOG("setPowerState %lu", powerStateOrdinal);
    return IOPMAckImplied;
}

void S5UsbKill::free(void)
{
    if (fNotifier != NULL) {
        fNotifier->remove();
        fNotifier = NULL;
    }
    IOService::free();
}

void S5UsbKill::systemWillShutdown(IOOptionBits specifier)
{
    if (specifier == kIOMessageSystemWillPowerOff && !gS5DidWork) {
        gS5DidWork = true;
        LOG("power off: scanning for xHCI (mode=%u)", (unsigned)fKillMode);
        leaveBreadcrumb();

        OSDictionary *match = IOService::serviceMatching("IOPCIDevice");
        OSIterator *it = (match != NULL) ? IOService::getMatchingServices(match) : NULL;
        int found = 0;
        if (it != NULL) {
            OSObject *obj;
            while ((obj = it->getNextObject()) != NULL) {
                IOPCIDevice *pci = OSDynamicCast(IOPCIDevice, obj);
                if (pci == NULL) { continue; }
                UInt32 id = pci->configRead32(0);
                UInt16 vendor = (UInt16)(id & 0xFFFF);
                UInt16 device = (UInt16)(id >> 16);
                if (vendor != 0x1022) { continue; }
                if (device != 0x15b6 && device != 0x15b7 && device != 0x15b8) { continue; }
                LOG("killing xHCI %04x:%04x", vendor, device);
                killXhci(pci, fKillMode);
                found++;
            }
            it->release();
        }
        if (match != NULL) { match->release(); }
        LOG("done, %d device(s)", found);
    }
    IOService::systemWillShutdown(specifier);
}
