// SPDX-License-Identifier: GPL-3.0-or-later
// emu.h - the few MAME definitions sh4fpu.cpp needs, for fpuref.cpp
#pragma once
#include <cstdint>
#include <cstdlib>
typedef uint8_t u8; typedef uint16_t u16; typedef uint32_t u32; typedef uint64_t u64;
typedef int32_t s32; typedef int64_t s64;
template <typename T> constexpr int BIT(T x, int n) { return (x >> n) & 1; }
template <typename T> constexpr u32 BIT(T x, int n, int w) { return (x >> n) & ((u64(1) << w) - 1); }
namespace util {
template <typename T> constexpr s64 sext(T v, int n) { return s64(u64(v) << (64 - n)) >> (64 - n); }
template <typename T> constexpr T make_bitmask(int n) { return n >= 64 ? ~T(0) : (T(1) << n) - 1; }
}
