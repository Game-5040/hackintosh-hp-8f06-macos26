/* 没有 Xcode/kextsymboltool 时，手工提供 _kmod_info（196 字节，pragma pack(4)）。 */
#include <stdint.h>

struct S5KmodInfo {
    uint64_t next;
    uint32_t info_version;
    uint32_t id;
    char     name[64];
    char     version[64];
    int32_t  reference_count;
    uint64_t reference_list;
    uint64_t address;
    uint64_t size;
    uint64_t hdr_size;
    uint64_t start;
    uint64_t stop;
} __attribute__((packed));

extern "C" int s5usbkill_kmod_start(void) { return 0; }
extern "C" int s5usbkill_kmod_stop(void)  { return 0; }

extern "C" {

__attribute__((used, section("__DATA,__data")))
struct S5KmodInfo kmod_info = {
    0,
    1,
    0xffffffffu,
    "org.shang.driver.S5UsbKill",
    "0.1.0",
    -1,
    0,
    0,
    0,
    0,
    (uint64_t)&s5usbkill_kmod_start,
    (uint64_t)&s5usbkill_kmod_stop
};

/* 保证 kmod_info 不在 __DATA 末尾（OpenCore 要求符号后面还有空间） */
__attribute__((used, section("__DATA,__data")))
char s5usbkill_kmod_pad[256] = {0};
}
