// The player without a sound card: what the card would get is taken here by hand.
#include "../src/play.cpp"
#include <cassert>
#include <cstdlib>
#undef NDEBUG
#define CHECK(x) do { if (!(x)) { printf("not so: %s (line %d)\n", #x, __LINE__); fflush(stdout); std::_Exit(1); } } while (0)

static void wav(const char* p, double seconds, float (*f)(int64_t)) {
  const uint32_t n = (uint32_t)(seconds * kRate); FILE* o = toWrite(p); uint8_t h[44] = {'R','I','F','F',0,0,0,0,'W','A','V','E','f','m','t',' ',16,0,0,0,3,0,2,0};
  const auto u32 = [&](int at, uint32_t x) { for (int i = 0; i < 4; i++) h[at + i] = (uint8_t)(x >> (8 * i)); };
  u32(4, 36 + n * 8); u32(24, kRate); u32(28, kRate * 8); h[32] = 8; h[34] = 32; h[36] = 'd'; h[37] = 'a'; h[38] = 't'; h[39] = 'a'; u32(40, n * 8);
  fwrite(h, 1, 44, o); for (uint32_t i = 0; i < n; i++) { const float v = f(i), x[2] = {v, v}; fwrite(x, 4, 2, o); } fclose(o);
}
static float ramp(int64_t i) { return (float)(i % 24000) / 48000.f; }
static float half(int64_t) { return 0.25f; }

int main() {
  wav("t_music.wav", 3, ramp); wav("t_voice.wav", 3, half);
  float pk[6]; CHECK(std::fabs(op_peaks("t_voice.wav", pk, 6) - 3) < 1e-6); for (float x : pk) CHECK(std::fabs(x - 0.25f) < 1e-6f);
  CHECK(op_peaks("nothing.wav", pk, 6) == -1);
  CHECK(op_save("t_music.wav", 0, "t_voice.wav", 0.5f, "t_out.wav") == 0); CHECK(std::fabs(op_peaks("t_out.wav", pk, 1) - 3) < 1e-6); CHECK(std::fabs(pk[0] - 0.125f) < 1e-5f);
  CHECK(op_save("nothing.wav", 1, nullptr, 0, "t_out.wav") == -1);

  // By hand: the worker's steps, then the card's.
  Player p; p.running = true; p.quit = false;
  std::thread t([&] { p.run(); });
  { std::lock_guard<std::mutex> l(p.m); p.pm = "t_music.wav"; p.pv = "t_voice.wav"; p.fresh = true; p.want = 0; } p.cv.notify_all();
  std::vector<float> o(480 * 2);
  const auto card = [&](int n) { for (int i = 0; i < n; i++) { p.take(o.data(), 480); const auto till = std::chrono::steady_clock::now() + std::chrono::milliseconds(1); while (std::chrono::steady_clock::now() < till) std::this_thread::yield(); } };
  // (Not sleep_for: Windows makes 15 ms of 1, and after a second of pause the player lets the sound card rest, which is not there in a test.)
  card(300); CHECK(p.length == 3 * kRate); CHECK(p.now == 0); // paused: it waits
  p.play = true; card(100);
  { const int64_t at = p.now; CHECK(at > kRate / 2); CHECK(std::fabs(o[958] - (ramp(at) + 0.25f)) < 2e-3f); } // both at full volume: the original
  p.gv = 0; card(30); CHECK(std::fabs(o[958] - ramp(p.now)) < 2e-3f); // the voice is gone, the music stays in step
  { std::lock_guard<std::mutex> l(p.m); p.want = 2 * kRate; } p.cv.notify_all(); card(60); CHECK(p.now >= 2 * kRate && p.now < 3 * kRate);
  p.a = kRate; p.b = kRate + kRate / 2; { std::lock_guard<std::mutex> l(p.m); p.want = kRate; } p.cv.notify_all(); card(40);
  for (int i = 0; i < 200; i++) { card(1); CHECK(p.now >= kRate && p.now < kRate + kRate / 2); } // round and round
  p.a = p.b = -1; { std::lock_guard<std::mutex> l(p.m); p.want = 3 * kRate - 4800; } p.cv.notify_all(); card(200); CHECK(p.over && !p.play);
  // Pressed play before the files are open: it plays.
  { std::lock_guard<std::mutex> l(p.m); p.fresh = true; p.want = 0; p.play = true; } p.cv.notify_all(); card(200); CHECK(p.play && p.now > 0);
  p.running = false; { std::lock_guard<std::mutex> l(p.m); p.quit = true; } p.cv.notify_all(); t.join();
  for (const char* f : {"t_music.wav", "t_voice.wav", "t_out.wav"}) remove(f);
  puts("play: good"); return 0;
}
