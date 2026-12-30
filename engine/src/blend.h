// Several separations of one song made into one that is better than each: BS-RoFormer, Mel-Band RoFormer and Demucs err in
// different places. Simply averaging them drags every slip of one model into the result; here each spot of the spectrum
// trusts the models that agree with each other there, and a model known to be stronger counts for more from the start.
// The voice and the music always add up to the song, to the last bit of what floats can hold.
#pragma once
#include <algorithm>
#include <cmath>
#include <complex>
#include <cstdint>
#include <deque>
#include <string>
#include <vector>

namespace owo {
constexpr double kPi = 3.14159265358979323846;
using cpx = std::complex<float>;

struct Fft {
  int n; std::vector<cpx> w; std::vector<int> rev;
  explicit Fft(int size) : n(size), w((size_t)size / 2), rev((size_t)size) {
    int bits = 0; while ((1 << bits) < n) bits++;
    for (int i = 0; i < n / 2; i++) w[(size_t)i] = cpx((float)std::cos(2 * kPi * i / n), (float)-std::sin(2 * kPi * i / n));
    for (int i = 0; i < n; i++) { int r = 0; for (int b = 0; b < bits; b++) r |= (i >> b & 1) << (bits - 1 - b); rev[(size_t)i] = r; }
  }
  void run(cpx* x, bool back) const {
    for (int i = 0; i < n; i++) if (rev[(size_t)i] > i) std::swap(x[i], x[rev[(size_t)i]]);
    for (int len = 2; len <= n; len *= 2) {
      const int h = len / 2, step = n / len;
      for (int i = 0; i < n; i += len) for (int k = 0; k < h; k++) {
        const cpx t = w[(size_t)(k * step)];
        const float wi = back ? -t.imag() : t.imag(), re = x[i + k + h].real(), im = x[i + k + h].imag();
        const cpx v(re * t.real() - im * wi, re * wi + im * t.real()), u = x[i + k];
        x[i + k] = u + v; x[i + k + h] = u - v;
      }
    }
  }
};

/// 10·log10 of how much stronger [want] is than what [got] differs from it.
inline double sdr(const std::vector<float>& want, const std::vector<float>& got) {
  double s = 1e-12, d = 1e-12;
  for (size_t i = 0; i < want.size(); i++) { const double e = want[i] - got[i]; s += (double)want[i] * want[i]; d += e * e; }
  return 10 * std::log10(s / d);
}

/// By how many frames [b] comes later than [a] (stereo, interleaved), within ±[most]: averaging voices that are a few samples
/// apart would dull them.
inline int lagOf(const std::vector<float>& a, const std::vector<float>& b, int most = 48) {
  const int64_t n = (int64_t)std::min(a.size(), b.size()) / 2;
  if (n < most * 4) return 0;
  // The loudest ten seconds say enough.
  const int64_t len = std::min<int64_t>(n - 2 * most, 480000), hop = std::max<int64_t>(1, len / 2);
  int64_t at = most; double top = -1;
  for (int64_t s = most; s + len + most <= n; s += hop) { double e = 0; for (int64_t i = 0; i < len; i += 7) e += (double)a[(size_t)(s + i) * 2] * a[(size_t)(s + i) * 2]; if (e > top) { top = e; at = s; } }
  double best = -1e30; int lag = 0;
  for (int l = -most; l <= most; l++) {
    double c = 0;
    for (int64_t i = 0; i < len; i++) c += (double)a[(size_t)(at + i) * 2] * b[(size_t)(at + i + l) * 2];
    if (c > best * (best > 0 ? 1.0001 : 1)) { best = c; lag = l; }
  }
  return lag;
}
inline void shiftBy(std::vector<float>& x, int lag) {
  if (!lag) return;
  std::vector<float> o(x.size(), 0.f);
  const int64_t n = (int64_t)x.size() / 2;
  for (int64_t i = 0; i < n; i++) { const int64_t j = i + lag; if (j >= 0 && j < n) { o[(size_t)i * 2] = x[(size_t)j * 2]; o[(size_t)i * 2 + 1] = x[(size_t)j * 2 + 1]; } }
  x.swap(o);
}

struct Heard { // one model's voice
  std::string name;
  std::vector<float> voice; // stereo, interleaved, as long as the song
  float trust = 1;          // from published comparisons: more = stronger
};

struct Report {
  std::vector<double> agree;  // dB, each model with the result: high = it was hardly corrected
  double doubt = 0;           // share of the voice's energy where the models really disagree, 0..1
  double sung = 0;            // share of the time in which somebody sings
};

/// The voice out of all of them.
inline std::vector<float> blend(std::vector<Heard>& h, Report& r) {
  constexpr int N = 4096, H = 1024, F = N / 2 + 1;
  const size_t len = h[0].voice.size(), K = h.size();
  if (K > 1) for (size_t k = 1; k < K; k++) shiftBy(h[k].voice, lagOf(h[0].voice, h[k].voice));
  std::vector<float> out(len, 0.f);
  if (K == 1) out = h[0].voice;
  else {
    const Fft fft(N);
    std::vector<float> win(N);
    for (int i = 0; i < N; i++) win[(size_t)i] = 0.5f - 0.5f * (float)std::cos(2 * kPi * i / N);
    const int64_t n = (int64_t)len / 2, frames = (n + N) / H + 1;
    // One frame: for each model left and right (K × 2 × F), and how far each is from what the others say (K × F).
    // (Comparing them in pairs instead was tried: worse, two that err alike then win.)
    struct Frame { std::vector<cpx> s; std::vector<float> off; };
    std::deque<Frame> q;
    double all = 1e-12, unsure = 0;
    std::vector<cpx> x(N), y(N);
    float total = 0; for (auto& m : h) total += m.trust;
    const auto take = [&](int64_t t) {
      Frame f; f.s.resize(K * 2 * F); f.off.assign(K * F, 0.f);
      if (t < frames) {
        for (size_t k = 0; k < K; k++) {
          for (int i = 0; i < N; i++) { const int64_t j = t * H - N + i; x[(size_t)i] = j >= 0 && j < n ? cpx(h[k].voice[(size_t)j * 2] * win[(size_t)i], h[k].voice[(size_t)j * 2 + 1] * win[(size_t)i]) : cpx(0, 0); }
          fft.run(x.data(), false);
          for (int b = 0; b < F; b++) { const cpx p = x[(size_t)b], c = std::conj(x[(size_t)((N - b) % N)]); f.s[(k * 2) * F + b] = (p + c) * 0.5f; f.s[(k * 2 + 1) * F + b] = cpx(0, -0.5f) * (p - c); }
        }
        for (int b = 0; b < F; b++) for (size_t k = 0; k < K; k++) for (int c = 0; c < 2; c++) {
          cpx o(0, 0); for (size_t j = 0; j < K; j++) if (j != k) o += f.s[(j * 2 + c) * F + b] * h[j].trust;
          f.off[k * F + b] += std::norm(f.s[(k * 2 + c) * F + b] - o / (total - h[k].trust));
        }
      }
      return f;
    };
    for (int t = 0; t < 2; t++) q.push_back(Frame{std::vector<cpx>(K * 2 * F), std::vector<float>(K * F, 0.f)});
    for (int t = 0; t < 3; t++) q.push_back(take(t));
    std::vector<float> d(K * F);
    for (int64_t t = 0; t < frames; t++) {
      // Looked at with its neighbours in time and pitch: a single spot says little.
      for (size_t k = 0; k < K; k++) {
        std::vector<float> run(F, 0.f);
        for (auto& f : q) for (int b = 0; b < F; b++) run[(size_t)b] += f.off[k * F + b];
        for (int b = 0; b < F; b++) { float s = 0; for (int j = std::max(0, b - 2); j <= std::min(F - 1, b + 2); j++) s += run[(size_t)j]; d[k * F + b] = s / 25; }
      }
      const Frame& f = q[2];
      std::fill(x.begin(), x.end(), cpx(0, 0));
      for (int b = 0; b < F; b++) {
        float w[16], sum = 0, low = 1e30f, loud = 0;
        for (size_t k = 0; k < K; k++) low = std::min(low, d[k * F + b]);
        for (size_t k = 0; k < K; k++) loud = std::max(loud, std::norm(f.s[k * 2 * F + b]) + std::norm(f.s[(k * 2 + 1) * F + b]));
        // With two there is no majority: the stronger one leads. With three the odd one out is hardly heard.
        for (size_t k = 0; k < K; k++) { const float e = (low + 1e-9f) / (d[k * F + b] + 1e-9f); w[k] = h[k].trust * (K > 2 ? e : 1.f); sum += w[k]; }
        cpx L(0, 0), R(0, 0);
        for (size_t k = 0; k < K; k++) { L += f.s[k * 2 * F + b] * (w[k] / sum); R += f.s[(k * 2 + 1) * F + b] * (w[k] / sum); }
        all += loud; if (low > loud * 0.25f) unsure += loud;
        const int g = (N - b) % N;
        x[(size_t)b] = L + cpx(0, 1) * R;
        if (g != b) x[(size_t)g] = std::conj(L) + cpx(0, 1) * std::conj(R);
      }
      fft.run(x.data(), true);
      const float scale = 2.f / 3 / N;
      for (int i = 0; i < N; i++) { const int64_t j = t * H - N + i; if (j >= 0 && j < n) { out[(size_t)j * 2] += x[(size_t)i].real() * win[(size_t)i] * scale; out[(size_t)j * 2 + 1] += x[(size_t)i].imag() * win[(size_t)i] * scale; } }
      q.pop_front(); q.push_back(take(t + 3));
    }
    r.doubt = unsure / all;
  }
  r.agree.clear();
  for (auto& m : h) r.agree.push_back(sdr(out, m.voice));
  return out;
}

/// Where nobody sings, what a model leaves in the "voice" is only a breath of the instruments: it goes back to the music, which is then
/// exactly the recording. Slow at both ends (a third of a second), so that no word loses its beginning or its echo.
inline void giveBack(std::vector<float>& voice, const std::vector<float>& song, int rate, Report& r) {
  const int64_t n = (int64_t)voice.size() / 2, hop = std::max(1, rate / 50);
  const int64_t blocks = (n + hop - 1) / hop;
  std::vector<double> v((size_t)blocks), s((size_t)blocks);
  double loud = 0;
  for (int64_t b = 0; b < blocks; b++) {
    for (int64_t i = b * hop; i < std::min(n, (b + 1) * hop); i++) for (int c = 0; c < 2; c++) { v[(size_t)b] += (double)voice[(size_t)i * 2 + c] * voice[(size_t)i * 2 + c]; s[(size_t)b] += (double)song[(size_t)i * 2 + c] * song[(size_t)i * 2 + c]; }
    loud = std::max(loud, v[(size_t)b]);
  }
  // Sung: not 50 dB under the loudest voice, and not 40 dB under the music of that moment.
  std::vector<char> on((size_t)blocks);
  int64_t count = 0;
  for (int64_t b = 0; b < blocks; b++) { on[(size_t)b] = v[(size_t)b] > loud * 1e-5 && v[(size_t)b] > s[(size_t)b] * 1e-4; count += on[(size_t)b]; }
  r.sung = blocks ? (double)count / (double)blocks : 0;
  const int wide = 17; // blocks: a third of a second
  std::vector<float> g((size_t)blocks);
  int64_t last = -1000000;
  std::vector<int64_t> before((size_t)blocks), after((size_t)blocks);
  for (int64_t b = 0; b < blocks; b++) { if (on[(size_t)b]) last = b; before[(size_t)b] = b - last; }
  last = blocks + 1000000;
  for (int64_t b = blocks - 1; b >= 0; b--) { if (on[(size_t)b]) last = b; after[(size_t)b] = last - b; }
  for (int64_t b = 0; b < blocks; b++) { const float d = (float)std::min(before[(size_t)b], after[(size_t)b]) / wide; g[(size_t)b] = d <= 1 ? 1.f : d >= 2 ? 0.f : 0.5f + 0.5f * (float)std::cos(kPi * (d - 1)); }
  for (int64_t i = 0; i < n; i++) {
    const int64_t b = i / hop; const float t = (float)(i % hop) / (float)hop, a = g[(size_t)b], z = g[(size_t)std::min(blocks - 1, b + 1)], k = a + (z - a) * t;
    voice[(size_t)i * 2] *= k; voice[(size_t)i * 2 + 1] *= k;
  }
}
}  // namespace owo
