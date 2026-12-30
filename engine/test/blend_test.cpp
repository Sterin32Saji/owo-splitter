// The blend against songs whose right answer is known: a made-up singer over made-up music, and models that each err in their own way.
#include <cstdio>
#include <random>
#include "../src/blend.h"
using namespace owo;
static int fails = 0;
#define CHECK(c, ...) do { const bool good = (c); if (!good) fails++; printf(good ? "  ok   " : "  FAIL "); printf(__VA_ARGS__); printf("\n"); } while (0)
int main() {
  constexpr int R = 44100; const int n = R * 12;
  std::mt19937 g(3); std::normal_distribution<float> z(0, 1);
  std::vector<float> voice((size_t)n * 2), music((size_t)n * 2), song((size_t)n * 2);
  double p = 0, lo = 0;
  for (int i = 0; i < n; i++) {
    const double t = (double)i / R; p += (220 * (1 + 0.02 * sin(t * 33)) * (1 + (int)(t * 2) % 5 * 0.12)) / R;
    const float sing = t > 4 && t < 9 ? (float)std::min(1.0, std::min(t - 4, 9 - t) * 8) : 0.f;
    float v = 0; for (int k = 1; k < 9; k++) v += (float)sin(2 * kPi * p * k) / (float)k;
    lo = lo * 0.97 + 0.03 * z(g);
    const float m = 0.12f * (float)(sin(2 * kPi * 110 * t) + sin(2 * kPi * 277 * t) + sin(2 * kPi * 659 * t)) + 0.4f * (float)lo;
    voice[(size_t)i * 2] = 0.12f * v * sing; voice[(size_t)i * 2 + 1] = 0.1f * v * sing; music[(size_t)i * 2] = m; music[(size_t)i * 2 + 1] = m * 0.7f;
  }
  for (size_t i = 0; i < song.size(); i++) song[i] = voice[i] + music[i];
  // Each model lets some music through and loses some voice, in stretches and pitches of its own.
  const auto model = [&](unsigned seed, float much, int lag) {
    std::mt19937 q(seed); std::vector<float> o(song.size());
    float a = 0, b = 0, ta = 0, tb = 0; double w = 0; std::uniform_real_distribution<float> u(0, 1);
    for (int i = 0; i < n; i++) {
      if (i % 15000 == 0) { ta = u(q) < 0.35f ? much : much * 0.1f; tb = u(q) < 0.35f ? much : much * 0.1f; w = 200 + u(q) * 3000; }
      a += (ta - a) * 0.001f; b += (tb - b) * 0.001f;
      const int j = std::max(0, i - lag);
      for (int c = 0; c < 2; c++) o[(size_t)i * 2 + c] = voice[(size_t)j * 2 + c] * (1 - b) + music[(size_t)j * 2 + c] * a + 0.02f * a * (float)sin(2 * kPi * w * j / R);
    }
    return o;
  };
  std::vector<Heard> h{{"A", model(1, 0.30f, 0), 1.1f}, {"B", model(2, 0.34f, 0), 1.0f}, {"C", model(5, 0.45f, 7), 0.6f}};
  double best = -99; std::vector<float> plain(song.size());
  for (auto& m : h) { const double d = sdr(voice, m.voice); best = std::max(best, d); printf("  %s alone: %.1f dB\n", m.name.c_str(), d); for (size_t i = 0; i < plain.size(); i++) plain[i] += m.voice[i] / 3; }
  Report r;
  CHECK(lagOf(h[0].voice, h[2].voice) == 7, "a model that is 7 samples late is noticed (%d)", lagOf(h[0].voice, h[2].voice));
  auto out = blend(h, r);
  const double got = sdr(voice, out);
  CHECK(got > best + 0.4 && got > sdr(voice, plain) + 0.4, "together: %.1f dB; best alone %.1f, plain average %.1f", got, best, sdr(voice, plain));
  CHECK(r.agree.size() == 3 && r.doubt >= 0 && r.doubt < 0.5, "report: %.1f %.1f %.1f dB, doubt %.2f", r.agree[0], r.agree[1], r.agree[2], r.doubt);
  std::vector<Heard> same{{"A", voice, 1}, {"B", voice, 1}, {"C", voice, 1}};
  Report r2; CHECK(sdr(voice, blend(same, r2)) > 90, "three that agree: nothing is changed (%.0f dB)", sdr(voice, blend(same, r2)));
  auto v = out; giveBack(v, song, R, r);
  float quiet = 0; for (int i = 0; i < R * 3; i++) quiet = std::max(quiet, std::fabs(v[(size_t)i * 2]));
  double kept = sdr(std::vector<float>(voice.begin() + R * 8, voice.begin() + R * 18), std::vector<float>(v.begin() + R * 8, v.begin() + R * 18)), was = sdr(std::vector<float>(voice.begin() + R * 8, voice.begin() + R * 18), std::vector<float>(out.begin() + R * 8, out.begin() + R * 18));
  printf("  before singing: %.4f left, sung %.0f %%\n", quiet, r.sung * 100);
  CHECK(std::fabs(kept - was) < 0.01, "where somebody sings nothing changes (%.2f, %.2f)", kept, was);
  auto clean = voice; for (auto& x : clean) x += 1e-5f * z(g); Report r3; giveBack(clean, song, R, r3);
  float back = 0; for (int i = 0; i < R * 3; i++) back = std::max(back, std::fabs(clean[(size_t)i * 2]));
  CHECK(back == 0 && r3.sung > 0.38 && r3.sung < 0.46, "a breath is given back whole (%g), sung %.0f %%", back, r3.sung * 100);
  std::vector<float> tiny(200, 0.1f); Report r4; std::vector<Heard> t1{{"A", tiny, 1}, {"B", tiny, 1}, {"C", tiny, 1}}; auto o4 = blend(t1, r4); giveBack(o4, tiny, R, r4);
  CHECK(o4.size() == 200, "a hundred frames are no trouble");
  printf(fails ? "FAILED %d\n" : "all good\n", fails); return fails != 0;
}
