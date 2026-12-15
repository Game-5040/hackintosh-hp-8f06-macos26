# [Performance Bug] RTX 5070 Laptop 12 GB (`10DE:2D18`) is 12.4× slower on GPU VA / Page-Table ops (`NV50_MEMORY_VIRTUAL` + `MAP_MEMORY_DMA` + `FREE`) than identical laptop with RTX 5060 Laptop 8 GB (`10DE:2D19`) on bit-identical NullMoth 3.4.1

## Summary

On two **identical HP OMEN 16 (`103c:8f06`, AMD Ryzen 9 9955HX, Discrete GPU direct)** laptops running the **exact same macOS `26.7.3 (25G342)`**, **bit-for-bit identical NullMoth `3.4.1` binaries** (verified by SHA-256), **same GSP firmware `620.70.06`**, **stock 5-line `nvrm610.conf`**, and **identical OpenCore EFI Quirks / 25 AMD patches / SMBIOS (`MacBookPro16,2`)**:

- **Control (RTX 5060 Laptop 8 GB, `10DE:2D19`, `VRAM = 8151 MB ≤ BAR1 8192 MB`)**:
  - Creating + freeing a single `3200×2000` `MTLStorageModePrivate` BGRA8 texture (24.4 MB) takes **`2.26–2.41 ms` alloc + `1.97–2.13 ms` free = `4.37 ms` total**.
  - Even 5K HiDPI (`5120×3200`) desktop & fullscreen animations are smooth.
- **Affected (RTX 5070 Laptop 12 GB, `10DE:2D18`, `VRAM = 12231 MB > BAR1 8192 MB`)**:
  - The **exact same** `3200×2000` Private texture takes **`24.77–29.38 ms` alloc + `25.67–27.96 ms` free = `54.1 ms` total (12.4× slower!)**.
  - In `1600×1000` HiDPI (`3200×2000` backing), fullscreen space-switch animations drop to **10.5 fps** (`WindowServer` main thread spends **80.3%** inside `nvrm_xnu_ioctl` behind `NVRMUserClient::esc`'s single global `_IOLockLock`).

Hardware link and bandwidth on the affected RTX 5070 12 GB are completely healthy (PCIe Gen4 ×8 upload **10.79 GB/s**, GDDR7 VRAM copy **259.7 GB/s**, empty Metal submit **0.016 ms**, GPU at `P2` 2.3–2.6 GHz / 11 GHz MCLK).

---

## Side-by-Side System & Binary Parity

| Field | Control (Smooth) | Affected (12.4× Slower) |
|---|---|---|
| Laptop / Board | HP OMEN 16 (`103c:8f06`), Discrete MUX | HP OMEN 16 (`103c:8f06`), Discrete MUX |
| CPU | AMD Ryzen 9 9955HX | AMD Ryzen 9 9955HX |
| OS | macOS 26.7.3 (`25G342`) | macOS 26.7.3 (`25G342`) |
| Driver / GSP | NullMoth `3.4.1` / GSP `620.70.06` | NullMoth `3.4.1` / GSP `620.70.06` |
| `NVRM` SHA-256 | `ba9b1fcdba0b7ee88b357635e3e248ea0e8c4fcae4325bef99218fda121e6f7b` | **Identical** |
| `libvulkan_nouveau.dylib` SHA-256 | `aea0ff958931fc728b7282c9bc1400180787bfcea8c2c8717949bf2f3101c1c0` | **Identical** |
| `NVMTLDriver` SHA-256 | `ac0fcd1e2ec9932fd527e20332a4408710911766b3cdcd23d1276d8a2707c6e5` | **Identical** |
| `nvrm610.conf` | Stock 5 lines | Stock 5 lines (identical) |
| GPU Model / PCI ID | RTX 5060 Laptop (`10DE:2D19`, GB206) | RTX 5070 Laptop (`10DE:2D18`, GB206) |
| `VRAM,totalMB` | **`8151` MB (8 GB)** | **`12231` MB (12 GB)** |
| `nvrm-bar1-firmware-mb` | `64` MB (`nvrm-rebar = off`) | `64` MB (`nvrm-rebar = off`) |
| `nvrm-bar1-mb` (after `bar1-resize-8gb`) | **`8192` MB (100% of VRAM inside BAR1)** | **`8192` MB (4 GB of VRAM outside BAR1; `nvrm-rebar-max-mb = 16384`)** |
| OpenCore Quirks / AMD Patches / SMBIOS | Identical (`MacBookPro16,2`) | Identical (`MacBookPro16,2`) |
| Extra Kexts & AMD iGPU | No `AMDRyzenCPUPowerManagement`/`GPUTemp`, iGPU `disable-gpu=true` | Also tested with those 3 kexts disabled + iGPU `disable-gpu=true` + idle system (1 NVRM log/2s): **still 54.1 ms** |

Stock `/Library/GPUBundles/nvmtl/nvrm610.conf` used on both machines:
```text
NVMTL_VRAM_WS_NONIMAGE_MB=0
NVMTL_VRAM_HEADROOM_MB=256
NVMTL_RES2_WS=1
NVMTL_GSUB_HOSTPTR_LIFT=1
NVMTL_NAK_ARR_SCRATCH=0
```

---

## Minimal Reproducer (10-line Metal Benchmark, No `sudo` Required)

```objc
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <mach/mach_time.h>
int main(void){@autoreleasepool{
  id<MTLDevice> d=MTLCreateSystemDefaultDevice();
  MTLTextureDescriptor *td=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:3200 height:2000 mipmapped:NO];
  td.storageMode=MTLStorageModePrivate; td.usage=MTLTextureUsageRenderTarget|MTLTextureUsageShaderRead;
  {id<MTLTexture> w=[d newTextureWithDescriptor:td];(void)w;}
  mach_timebase_info_data_t tb; mach_timebase_info(&tb);
  for(int i=0;i<3;i++){
    uint64_t t0=mach_absolute_time(); id<MTLTexture> t=[d newTextureWithDescriptor:td];
    uint64_t t1=mach_absolute_time(); t=nil; uint64_t t2=mach_absolute_time();
    printf("iter %d: alloc=%.2f ms free=%.2f ms\n",i,(double)(t1-t0)*tb.numer/tb.denom/1e6,(double)(t2-t1)*tb.numer/tb.denom/1e6);
  }
}}
```
Build & run: `clang -O2 -fobjc-arc mtlb.m -framework Foundation -framework Metal -o mtlb && ./mtlb`

### Measured Results

**Control — RTX 5060 Laptop 8 GB (`10DE:2D19`):**
```text
iter 0: alloc=2.36 ms free=2.13 ms
iter 1: alloc=2.41 ms free=1.99 ms
iter 2: alloc=2.26 ms free=1.97 ms
```

**Affected — RTX 5070 Laptop 12 GB (`10DE:2D18`), completely idle (extra kexts disabled, iGPU disabled, 1 NVRM log line/2s):**
```text
iter 0: alloc=28.58 ms free=26.07 ms (total=54.64 ms)
iter 1: alloc=24.77 ms free=25.67 ms (total=50.44 ms)
iter 2: alloc=29.38 ms free=27.96 ms (total=57.33 ms)
```

### Size Scaling on Affected RTX 5070 12 GB (Strictly Linear ~2.1 ms/MB on Default 64 KB Pages)

| Texture Size | Backing Size | Alloc | Free | Total |
|---|---:|---:|---:|---:|
| `256×256` | 0.25 MB | 0.23 ms | 0.45 ms | 0.68 ms |
| `1024×1024` | 4.0 MB | 4.34 ms | 4.17 ms | 8.52 ms |
| `1600×1000` | 6.1 MB | 7.81 ms | 8.12 ms | 15.94 ms |
| `2560×1600` | 15.6 MB | 17.23 ms | 17.41 ms | 34.63 ms |
| `3200×2000` | 24.4 MB | 25.69 ms | 25.84 ms | **51.54 ms** |

---

## Where the 54 ms Is Spent (Call-Stack Sample + `NVRM_XNU_TRACE=1`)

`NVRM_XNU_TRACE=1` shows each `3200×2000` texture performs only 6 RM ioctls:
```text
nvrm: ALLOC class 0x0040 parent 0xcaf00000 -> 0xcaf0003a status 0x0          (physical VRAM)
nvrm: ALLOC class 0x50a0 parent 0xcaf00000 -> 0xcaf0003b status 0x0          (NV50_MEMORY_VIRTUAL #1)
nvrm: MAP_MEMORY_DMA mem 0xcaf0003a dma 0xcaf0003b len 0x1900000 status 0x0  (map #1)
nvrm: ALLOC class 0x50a0 parent 0xcaf00000 -> 0xcaf0003c status 0x0          (NV50_MEMORY_VIRTUAL #2)
nvrm: MAP_MEMORY_DMA mem 0xcaf0003a dma 0xcaf0003c len 0x1900000 status 0x0  (map #2)
nvrm: FREE 0xcaf0003c / 0xcaf0003b / 0xcaf0003a status 0x0
```

Sampling the loop (`sample`, 257 NVK/NVMTL frames):
- Physical VRAM allocation (`ALLOC 0x0040`): **4 samples (< 1 ms)**
- **`nvkmd_nvrm_alloc_va` (`ALLOC 0x50a0`, called twice)**: **47 + 48 = 95 samples**
- **`nvkmd_nvrm_va_bind_mem` (`MAP_MEMORY_DMA`, called twice)**: **50 + 43 = 93 samples**
- **`nvkmd_nvrm_va_free` (`FREE 0x50a0`)**: **50 samples (~26 ms)**

Additional diagnostic clues:
1. Setting `NVK_HUGEPAGE=1` (2 MB pages instead of 64 KB) drops `free` from **~26 ms → 0.51–1.42 ms (20× faster!)**, proving the 26 ms cost scales directly with **number of 64 KB PTEs (~65 µs per 64 KB page!)** — however `NVK_HUGEPAGE=1` causes severe tiled-surface corruption in `WindowServer`/Chromium and cannot be used as a workaround.
2. `NVK_NO_NONCONTIG=1` and `NVK_NO_BIGPAGE=1` had no effect (~52–54 ms).
3. Hardware/bus sanity checks on the affected 5070 12 GB are all normal:
   - CPU → GPU `MTLBlitCommandEncoder` upload: **10.79 GB/s** (PCIe Gen4 ×8)
   - GPU → GPU VRAM copy: **129.85 GB/s** (259.7 GB/s read+write)
   - Empty `MTLCommandBuffer` round-trip: **0.016 ms**
   - Single GSP RPC (`0x20802068` P-State query): **229 µs** (`P2`, GPC 2362–2640 MHz, MCLK 11001 MHz, SYS 2835 MHz)
   - `NVRM_XNU_NO_WC=1` made no difference to `mtlb`.

---

## Real-World Impact on macOS `WindowServer` (Same-Pixel `3200×2000 1×` vs `1600×1000 HiDPI`)

5-second `sample WindowServer` + `debug.nvaccel_*` / `debug.nvrmfb_*` capture during identical fullscreen space-switch animations (stock 5-line `nvrm610.conf`):

| Metric | `3200×2000 1×` | `1600×1000 HiDPI` (`3200×2000` backing) | Ratio |
|---|---:|---:|---|
| Flips (fps) | **200 (35.7 fps)** | **58 (10.5 fps)** | **3.4× slower** |
| VRAM alloc count / total MB | 406 / 1,199.2 MB | 179 / **1,965.2 MB** | 1.64× |
| Avg alloc size | **2.95 MB/alloc** | **10.98 MB/alloc** | **3.72× (≈ 2²)** |
| VRAM allocated per flip | **6.0 MB/flip** | **33.9 MB/flip** | **5.65×/flip** |
| `ws_main_thread` in `nvrm_xnu_ioctl` | 54.5% | **80.3%** (`FlattenNode::retain_surface` = 55.8%) | — |
| Worker threads (`va_free`) in `nvrm_xnu_ioctl` | ~980 samples | **~1,930 samples** | 2.0× lock contention |
| `surf_gpu_waits` timeouts | `+0` | **`+1` (100.5 ms)** | — |

Because `NVRMUserClient::esc` acquires a single global `_IOLockLock` for every ioctl, background `va_free` threads (`nvmtl_vk_submit_finish` / `delete_image`) serialize directly against `ws_main_thread` (`create_surface_from_iosurface` and `0xe3 surface_dirty`), turning 33.9 MB/flip × 2.1 ms/MB into ~95 ms/frame (**10.5 fps**).

---

## Hypothesis & Questions for Maintainers

1. **BAR1 8 GB cap vs 12 GB VRAM (`bar1-resize-8gb`)**: On the smooth RTX 5060 8 GB, `VRAM (8151 MB) ≤ BAR1 (8192 MB)` so 100% of VRAM is CPU-visible via BAR1. On the RTX 5070 12 GB (`nvrm-rebar-max-mb = 16384`), `bar1-resize-8gb` caps BAR1 at `8192 MB`, leaving 4 GB of VRAM non-CPU-visible. Could GPU page tables (`NV50_MEMORY_VIRTUAL` / `MAP_MEMORY_DMA` / `FREE`) on a 12 GB card be allocated above the 8 GB BAR1 boundary (or taking a slower BAR2 / GSP RPC per-PTE update path) that an 8 GB card avoids?
2. **Double VA allocation per texture**: `nvmtl_vk_image_create_typed` currently calls `nvkmd_nvrm_alloc_va` + `nvRmApiMapMemoryDma` **twice** per private image (once in `nvk_AllocateMemory`, once in `nvk_BindImageMemory2`), doubling the cost when VA ops are slow.
3. **Diagnostic offer**: Happy to run any debug build, trace flag, or `NVRM` test you suggest on this RTX 5070 Laptop 12 GB (`10DE:2D18`) and compare directly against the same-model RTX 5060 8 GB (`10DE:2D19`).

---

## Update (2026-12-15) — Root Cause 100% Confirmed & 13× Fix Verified: 16 GB BAR1 (`static-bar1`)

Hypothesis #1 (**8 GB BAR1 cap preventing Static BAR1 on 12 GB VRAM**) is now **100% confirmed**!

### Additional Intermediate Findings
Before testing 16 GB BAR1, we also tested:
- `nvregdwords=RMInstLoc=0x01000001` (moving `GMMU PDE/PTE` to coherent sysmem): booted cleanly, `3200×2000` stayed at `46.5–54.5 ms` (and `MTLStorageModeShared` sysmem textures were also `50.8 ms`).
- `getrusage` during 5× `3200×2000` showed `wall=277.6 ms, sys=242.2 ms, user=0.25 ms, nvcsw=0` (100% kernel busy time, zero sleeps).

### Verified Fix: Keeping 16 GB BAR1 (`ResizeGpuBars=14` + `ResizeAppleGpuBars=-1` + `-nvrmkeepbar1`)
Changing **only** OpenCore `UEFI.Quirks.ResizeGpuBars = 14`, `Booter.Quirks.ResizeAppleGpuBars = -1`, and adding `-nvrmkeepbar1` to `boot-args` (same macOS 26.7.3, same NullMoth 3.4.1 binaries, same stock `nvrm610.conf`):

- **`ioreg` after reboot**:
  ```text
  "VRAM,totalMB" = 12231
  "nvrm-bar1-firmware-mb" = 16384
  "nvrm-bar1-mb" = 16384
  "nvrm-rebar" = "on"
  ```
- **`NVRM` boot log**:
  ```text
  NVRM-xnu: bar1: PLACED — BAR1 16384 MB live at 0xf800000000
  NVRM-xnu: gpu profile: Blackwell GB206, 3d 0xce97 copy 0xcab5 nvenc 0xcfb7 nvdec 0xcfb0, BAR1 16384 MB of 12231 MB VRAM -> scanout static-bar1
  ```
  *(Previously with 8192 MB BAR1 it logged `BAR1 8192 MB of 12231 MB VRAM -> scanout by-handle`.)*
- **Same `3200×2000` Private Texture benchmark (`mtlb`)**:
  ```text
  iter 0: alloc=2.90 ms free=2.03 ms (total=4.93 ms)
  iter 1: alloc=2.21 ms free=1.90 ms (total=4.10 ms)
  iter 2: alloc=2.28 ms free=1.92 ms (total=4.20 ms)
  ```
  **`54.1 ms` → `4.10–4.20 ms` (13.0× faster — slightly faster than the control RTX 5060 8 GB at `4.37 ms`)!**

### Takeaway & Feature Request for NullMoth
On 12 GB+ GPUs (like RTX 5070 Laptop 12 GB `10DE:2D18` on hosts with a large 64-bit ACPI `_CRS` window), `NVRM::placeLargeBar1()` capping BAR1 at 8192 MB (`0x2000` / `1 << 33`) disables Static BAR1 (`scanout by-handle` instead of `scanout static-bar1`) and triggers a **12–13× regression** on every GPU VA / page-table alloc/map/free (`NV50_MEMORY_VIRTUAL` + `MAP_MEMORY_DMA` + `FREE`).

Allowing `NVRM::placeLargeBar1()` to auto-grow BAR1 to **16 GB** when `VRAM > 8 GB` and the GPU's ReBAR capability mask advertises 16 GB (`bit 14 / 0x4000`) would:
1. Completely eliminate the 12–13× VA/page-table regression out of the box on 12 GB / 16 GB cards;
2. Let users keep OpenCore `ResizeAppleGpuBars = 0` so early `boot.efi` / `IOPCIFamily` retains a working low-memory boot progress bar before `NVRM` takes over (whereas the current `ResizeGpuBars=14` + `ResizeAppleGpuBars=-1` + `-nvrmkeepbar1` workaround causes the early boot progress bar to freeze/disappear until `NVRMFB` arms scanout).
