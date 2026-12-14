// Native memcpy/memset hooks for Swing_DLL's Xbox 360 CRT routines.
//
// Xbox 360 guest RAM lives linearly at base + guest_addr (+ REX_PHYS_HOST_OFFSET
// on platforms that offset >= 0xE0000000) in big-endian byte order, so byte-wise
// host memmove/memset is exact while replacing byte-swapped guest loops.

#include <cstdint>
#include <cstring>

#include <rex/hook.h>

namespace {

inline uint8_t* GuestPtr(uint8_t* base, uint32_t guest_addr) noexcept {
#ifdef REX_PHYS_HOST_OFFSET
  return base + guest_addr + REX_PHYS_HOST_OFFSET(guest_addr);
#else
  return base + guest_addr;
#endif
}

}  // namespace

// Swing_DLL CRT memcpy(dst, src, len) -> dst
REX_HOOK_RAW(sub_8856A670) {
  const uint32_t dst = ctx.r3.u32;
  const uint32_t src = ctx.r4.u32;
  const uint32_t len = ctx.r5.u32;
  if (len != 0 && dst != src) {
    std::memmove(GuestPtr(base, dst), GuestPtr(base, src), len);
  }
  ctx.r3.u64 = dst;
}

// Swing_DLL CRT memset(dst, byte, len) -> dst
REX_HOOK_RAW(sub_8856ABA0) {
  const uint32_t dst = ctx.r3.u32;
  const int val = static_cast<int>(ctx.r4.u32 & 0xFFu);
  const uint32_t len = ctx.r5.u32;
  if (len != 0) {
    std::memset(GuestPtr(base, dst), val, len);
  }
  ctx.r3.u64 = dst;
}
