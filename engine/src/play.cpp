// The player of the app: music and voice from two files, always in step, each with its own volume. Because the music is the song minus the
// voice, both at full volume are exactly the original: going from original to karaoke is only a volume, without a gap.
//
// One worker reads the files into a ring and owns the sound card; the sound card's own thread only takes from the ring and never waits.
#define MINIAUDIO_IMPLEMENTATION
#define MA_NO_ENGINE
#define MA_NO_NODE_GRAPH
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_GENERATION
#include "../../third_party/miniaudio.h"
#include <atomic>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <cstdio>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>
#ifdef _WIN32
#include <windows.h>
#define OUT extern "C" __declspec(dllexport)
#else
#define OUT extern "C" __attribute__((visibility("default"), used))
#endif

namespace {
constexpr int kRate = 48000;
constexpr int64_t kRing = 1 << 15; // 0.7 s

#ifdef _WIN32
std::wstring wide(const char* s) { std::wstring w((size_t)MultiByteToWideChar(CP_UTF8, 0, s, -1, nullptr, 0), 0); MultiByteToWideChar(CP_UTF8, 0, s, -1, &w[0], (int)w.size()); return w; }
#endif
bool openFile(const char* p, ma_decoder* d, ma_uint32 rate) {
  ma_decoder_config c = ma_decoder_config_init(ma_format_f32, 2, rate);
#ifdef _WIN32
  return ma_decoder_init_file_w(wide(p).c_str(), &c, d) == MA_SUCCESS;
#else
  return ma_decoder_init_file(p, &c, d) == MA_SUCCESS;
#endif
}

struct File {
  ma_decoder d{}; bool open = false;
  ~File() { close(); }
  void close() { if (open) ma_decoder_uninit(&d); open = false; }
  bool to(const std::string& p) { close(); return p.empty() || (open = openFile(p.c_str(), &d, kRate)); }
  // Always n frames: silence where the file is over.
  int64_t read(float* x, int64_t n) {
    ma_uint64 got = 0;
    if (open) ma_decoder_read_pcm_frames(&d, x, (ma_uint64)n, &got);
    std::fill(x + got * 2, x + n * 2, 0.f);
    return (int64_t)got;
  }
  void seek(int64_t f) { if (open) ma_decoder_seek_to_pcm_frame(&d, (ma_uint64)f); }
};

struct Player {
  std::mutex m; std::condition_variable cv; std::thread worker;
  bool quit = false, fresh = false; std::string pm, pv; int64_t want = -1; // under m
  std::atomic<bool> play{false}, hold{true}, held{false}, over{false}, bad{false}, noCard{false};
  std::atomic<float> gm{1}, gv{1}, loud{1}, peak{0};
  std::atomic<int64_t> r{0}, w{0}, now{0}, length{0}, a{-1}, b{-1};
  std::vector<float> ring = std::vector<float>(kRing * 4);
  std::vector<int64_t> where = std::vector<int64_t>(kRing);
  float cm = 1, cv_ = 1, cl = 0; // the volumes now, only used by the sound card's thread
  File music, voice; int64_t head = 0; ma_device dev{}; bool card = false, running = false; // only the worker's

  static void fill(ma_device* d, void* out, const void*, ma_uint32 n) { ((Player*)d->pUserData)->take((float*)out, n); }
  void take(float* o, ma_uint32 n) {
    if (hold) { held = true; cl = 0; std::fill(o, o + n * 2, 0.f); return; }
    held = false;
    const float tm = gm, tv = gv; float top = 0;
    int64_t at = r; const int64_t end = w; const bool on = play;
    for (ma_uint32 i = 0; i < n; i++) {
      // Every change takes a few milliseconds, so nothing clicks; after a pause the last ones fade out, too.
      const float tl = on ? loud.load(std::memory_order_relaxed) : 0;
      cm += (tm - cm) * 0.004f; cv_ += (tv - cv_) * 0.004f; cl += (tl - cl) * 0.01f;
      if (at >= end || (!on && cl < 1e-3f)) { o[i * 2] = o[i * 2 + 1] = 0; continue; }
      const float* x = &ring[(size_t)(at % kRing) * 4];
      for (int c = 0; c < 2; c++) { const float y = (x[c] * cm + x[c + 2] * cv_) * cl; o[i * 2 + c] = std::max(-1.f, std::min(1.f, y)); top = std::max(top, std::fabs(y)); }
      now.store(where[(size_t)(at % kRing)], std::memory_order_relaxed); at++;
    }
    r = at; peak = std::max(top, peak * 0.9f);
  }
  void start() {
    if (!card) {
      ma_device_config c = ma_device_config_init(ma_device_type_playback);
      c.playback.format = ma_format_f32; c.playback.channels = 2; c.sampleRate = kRate; c.dataCallback = fill; c.pUserData = this;
      card = ma_device_init(nullptr, &c, &dev) == MA_SUCCESS;
    }
    running = card && ma_device_start(&dev) == MA_SUCCESS;
    noCard = !running;
    if (!running) play = false;
  }
  void still() { if (running) ma_device_stop(&dev); running = false; }
  void jump(int64_t to) {
    hold = true; held = false;
    for (int i = 0; running && !held && i < 100; i++) std::this_thread::sleep_for(std::chrono::milliseconds(2));
    if (running && !held) still(); // a card that no longer asks
    head = std::max<int64_t>(0, std::min(to, length.load())); music.seek(head); voice.seek(head);
    r = 0; w = 0; now = head; over = false;
  }
  void run() {
    std::vector<float> x(2048), y(2048); int quiet = 0;
    for (;;) {
      std::string fm, fv; int64_t to; bool f;
      {
        std::unique_lock<std::mutex> l(m);
        cv.wait_for(l, std::chrono::milliseconds(play || running ? 15 : 400), [&] { return quit || fresh || want >= 0 || (play && !running); });
        if (quit) break;
        f = fresh; fresh = false; to = want; want = -1; fm = pm; fv = pv;
      }
      if (f) {
        length = 0; jump(0);
        bad = !music.to(fm) || !voice.to(fv) || !music.open;
        ma_uint64 n = 0; if (music.open) ma_decoder_get_length_in_pcm_frames(&music.d, &n);
        length = bad ? 0 : (int64_t)n;
        if (bad) play = false;
        if (to < 0) to = 0;
      }
      if (to >= 0) jump(to);
      if (length > 0) for (int k = 0; k < 40 && w - r < kRing - 1024; k++) { // a few at a time: a wish may come in between
        const int64_t la = a, lb = b; const bool round = la >= 0 && lb > la + kRate / 10;
        if (round && head >= lb) { head = la; music.seek(la); voice.seek(la); }
        const int64_t rest = (round ? lb : length.load()) - head, n = std::min<int64_t>(1024, rest);
        if (n <= 0) break;
        music.read(x.data(), n); voice.read(y.data(), n);
        const int64_t at = w;
        for (int64_t i = 0; i < n; i++) { float* o = &ring[(size_t)((at + i) % kRing) * 4]; o[0] = x[(size_t)i * 2]; o[1] = x[(size_t)i * 2 + 1]; o[2] = y[(size_t)i * 2]; o[3] = y[(size_t)i * 2 + 1]; where[(size_t)((at + i) % kRing)] = head + i; }
        head += n; w = at + n;
      }
      hold = false;
      if (play && head >= length && r >= w && length > 0) { play = false; over = true; now = length.load(); }
      if (play && !running) start();
      quiet = play ? 0 : quiet + 1;
      if (running && quiet > 60) { still(); quiet = 0; } // a second after the pause the sound card may rest
    }
    still(); if (card) ma_device_uninit(&dev);
  }
};
std::mutex gate; std::unique_ptr<Player> P;
Player& me() { std::lock_guard<std::mutex> l(gate); if (!P) { P = std::make_unique<Player>(); P->worker = std::thread([p = P.get()] { p->run(); }); } return *P; }
int64_t frames(double s) { return (int64_t)std::llround(std::max(0., std::min(s, 1e6)) * kRate); }

FILE* toWrite(const char* p) {
#ifdef _WIN32
  return _wfopen(wide(p).c_str(), L"wb");
#else
  return fopen(p, "wb");
#endif
}
}

OUT void op_load(const char* music, const char* voice, double at) { auto& p = me(); { std::lock_guard<std::mutex> l(p.m); p.pm = music; p.pv = voice ? voice : ""; p.fresh = true; p.want = frames(at); p.a = p.b = -1; } p.play = false; p.cv.notify_all(); }
OUT void op_play(int on) { auto& p = me(); { std::lock_guard<std::mutex> l(p.m); if (on && p.over) p.want = p.a >= 0 ? p.a.load() : 0; p.play = on != 0; } p.cv.notify_all(); }
OUT void op_seek(double s) { auto& p = me(); { std::lock_guard<std::mutex> l(p.m); p.want = frames(s); } p.cv.notify_all(); }
OUT void op_mix(float music, float voice, float loud) { auto& p = me(); p.gm = music; p.gv = voice; p.loud = loud; }
OUT void op_loop(double a, double b) { auto& p = me(); p.a = b > a ? frames(a) : -1; p.b = b > a ? frames(b) : -1; std::lock_guard<std::mutex> l(p.m); if (p.want < 0) p.want = b > a && (p.now < p.a || p.now >= p.b) ? p.a.load() : p.now.load(); p.cv.notify_all(); }
OUT double op_at() { return (double)me().now / kRate; }
OUT double op_length() { return (double)me().length / kRate; }
OUT float op_peak() { return me().peak; }
// 1 playing, 2 reached the end, 4 the file cannot be read, 8 no sound card
OUT int op_state() { auto& p = me(); return (p.play ? 1 : 0) | (p.over ? 2 : 0) | (p.bad ? 4 : 0) | (p.noCard ? 8 : 0); }
OUT void op_close() { std::unique_ptr<Player> p; { std::lock_guard<std::mutex> l(gate); p = std::move(P); } if (!p) return; { std::lock_guard<std::mutex> l(p->m); p->quit = true; } p->cv.notify_all(); p->worker.join(); }

// The picture of a file: the loudest point of each of [n] equal parts, 0..1. Gives its length in seconds, or -1. Takes a moment: not on the window's thread.
OUT double op_peaks(const char* path, float* out, int n) {
  ma_decoder d; if (n < 1 || !openFile(path, &d, 0)) return -1;
  std::vector<float> all, x(512 * 2); ma_uint64 total = 0;
  for (;;) {
    ma_uint64 got = 0; ma_decoder_read_pcm_frames(&d, x.data(), 512, &got);
    float t = 0; for (ma_uint64 i = 0; i < got * 2; i++) if (std::isfinite(x[i])) t = std::max(t, std::fabs(x[i]));
    if (got) all.push_back(t);
    total += got; if (got < 512) break;
  }
  const double s = (double)total / d.outputSampleRate; ma_decoder_uninit(&d);
  for (int i = 0; i < n; i++) {
    out[i] = 0; if (all.empty()) continue;
    const size_t from = all.size() * (size_t)i / (size_t)n, to = std::max(from + 1, all.size() * (size_t)(i + 1) / (size_t)n);
    for (size_t k = from; k < std::min(to, all.size()); k++) out[i] = std::max(out[i], std::min(1.f, all[k]));
  }
  return s;
}

// Music and voice, each as loud as asked, into one WAV of 24 bits, which every program opens. 0 good, -1 cannot be read, -2 cannot be written.
OUT int op_save(const char* music, float gm, const char* voice, float gv, const char* to) {
  File m, v; ma_decoder first;
  if (!openFile(music, &first, 0)) return -1;
  const ma_uint32 rate = first.outputSampleRate; ma_decoder_uninit(&first);
  if (!(m.open = openFile(music, &m.d, rate)) || (voice && *voice && !(v.open = openFile(voice, &v.d, rate)))) return -1;
  FILE* f = toWrite(to); if (!f) return -2;
  uint8_t h[44] = {'R','I','F','F',0,0,0,0,'W','A','V','E','f','m','t',' ',16,0,0,0,1,0,2,0};
  const auto u32 = [&](int at, uint32_t x) { for (int i = 0; i < 4; i++) h[at + i] = (uint8_t)(x >> (8 * i)); };
  u32(24, rate); u32(28, rate * 6); h[32] = 6; h[34] = 24; h[36] = 'd'; h[37] = 'a'; h[38] = 't'; h[39] = 'a';
  bool ok = fwrite(h, 1, 44, f) == 44; uint32_t n = 0;
  std::vector<float> x(8192), y(8192); std::vector<uint8_t> o(4096 * 6);
  while (ok) {
    const int64_t a = m.read(x.data(), 4096), b = v.read(y.data(), 4096), k = std::max(a, b);
    for (int64_t i = 0; i < k * 2; i++) { const int32_t s = (int32_t)std::lrint(std::max(-1.f, std::min(1.f, x[(size_t)i] * gm + y[(size_t)i] * gv)) * 8388607.f); o[(size_t)i * 3] = (uint8_t)s; o[(size_t)i * 3 + 1] = (uint8_t)(s >> 8); o[(size_t)i * 3 + 2] = (uint8_t)(s >> 16); }
    ok = fwrite(o.data(), 1, (size_t)k * 6, f) == (size_t)k * 6; n += (uint32_t)k * 6;
    if (k < 4096) break;
  }
  u32(4, 36 + n); u32(40, n);
  ok = ok && fseek(f, 0, SEEK_SET) == 0 && fwrite(h, 1, 44, f) == 44;
  return fclose(f) == 0 && ok ? 0 : -2;
}
