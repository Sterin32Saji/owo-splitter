// The file AP-OWO plays the two halves from. The same as in its engine (packages/owo_engine/src/voices.h there): change both.
#pragma once
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <vector>

namespace owo {
// Voice and music as one file, an eighth of what WAVs would need, any place found at once. "OWOVOC1\n", frames (8 bytes), then
// blocks of 1024 frames, each with its own beginning: the voice's left and right, then the music's; 4 bits a sample (IMA ADPCM).
// Both halves lie here, so they are always in step with each other: a song's own file need not land on the exact frame after a jump.
struct Small {
  static constexpr int kCh = 4, kBlock = 1024, kBytes = kCh * (4 + kBlock / 2), kHead = 16;
  static int stepOf(int i) {
    static const int16_t t[89] = {7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767};
    return t[i];
  }
  static int next(int code, int& at, int& idx) {
    static const int8_t move[8] = {-1, -1, -1, -1, 2, 4, 6, 8};
    const int s = stepOf(idx);
    int d = s >> 3;
    if (code & 4) d += s;
    if (code & 2) d += s >> 1;
    if (code & 1) d += s >> 2;
    at = std::max(-32768, std::min(32767, code & 8 ? at - d : at + d));
    idx = std::max(0, std::min(88, idx + move[code & 7]));
    return at;
  }
  static void pack(const float* x, uint8_t* o, int (&idx)[kCh]) {
    for (int c = 0; c < kCh; c++, o += kBytes / kCh) {
      auto want = [&](int i) { return (int)std::lround(std::max(-1.f, std::min(1.f, x[i * kCh + c])) * 32767); };
      int at = want(0);
      o[0] = (uint8_t)at; o[1] = (uint8_t)(at >> 8); o[2] = (uint8_t)idx[c]; o[3] = 0;
      for (int i = 0; i < kBlock; i++) {
        const int s = stepOf(idx[c]); int d = want(i) - at, k = 0;
        if (d < 0) { k = 8; d = -d; }
        if (d >= s) { k |= 4; d -= s; }
        if (d >= s >> 1) { k |= 2; d -= s >> 1; }
        if (d >= s >> 2) k |= 1;
        next(k, at, idx[c]);
        if (i & 1) o[4 + i / 2] = (uint8_t)(o[4 + i / 2] | k << 4); else o[4 + i / 2] = (uint8_t)k;
      }
    }
  }
  static void unpack(const uint8_t* o, float* x) {
    for (int c = 0; c < kCh; c++, o += kBytes / kCh) {
      int at = (int16_t)(o[0] | o[1] << 8), idx = std::min<int>(88, o[2]);
      for (int i = 0; i < kBlock; i++) x[i * kCh + c] = (float)next(i & 1 ? o[4 + i / 2] >> 4 : o[4 + i / 2] & 15, at, idx) / 32768.f;
    }
  }
};

struct SmallWriter {
  FILE* f = nullptr; int64_t frames = 0; int fill = 0, idx[Small::kCh] = {0, 0, 0, 0}; bool ok = false;
  std::vector<float> block = std::vector<float>(Small::kBlock * Small::kCh);
  bool open(FILE* file) { f = file; const uint8_t head[16] = {}; ok = f && fwrite(head, 1, 16, f) == 16; return ok; }
  void flush() { uint8_t b[Small::kBytes]; Small::pack(block.data(), b, idx); ok = ok && fwrite(b, 1, sizeof b, f) == sizeof b; fill = 0; }
  bool add(const float* x, int64_t n) {
    for (int64_t i = 0; i < n && ok;) {
      const int k = (int)std::min<int64_t>(n - i, Small::kBlock - fill);
      memcpy(block.data() + fill * Small::kCh, x + i * Small::kCh, (size_t)k * 4 * Small::kCh);
      fill += k; i += k; frames += k;
      if (fill == Small::kBlock) flush();
    }
    return ok;
  }
  bool close() {
    if (!f) return false;
    if (fill) { std::fill(block.begin() + fill * Small::kCh, block.end(), 0.f); flush(); }
    ok = ok && fseek(f, 0, SEEK_SET) == 0 && fwrite("OWOVOC1\n", 1, 8, f) == 8 && fwrite(&frames, 8, 1, f) == 1;
    ok = (fclose(f) == 0) && ok; f = nullptr;
    return ok;
  }
  ~SmallWriter() { if (f) fclose(f); }
};

}  // namespace owo
