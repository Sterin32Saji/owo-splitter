// owo-split: one song in, the voice (and the music) out, with one or several models. The app starts it as a program of its own, so
// that a graphics driver that falls over takes this down and not the app, and stopping is simply ending it.
//
//   owo-split --lib <libstems> --in song.wav --voice voice.wav [--music music.wav] [--halves both.owovoc] --model name:trust:file.gguf [--model …]
//             [--overlap 0.5] [--shifts 0] [--cpu]        separates
//   owo-split --decode song.mp3 --out song.wav            WAV, FLAC and MP3 made into a WAV of floats
//   owo-split --compare truth.wav --in got.wav            how near [got] is to the truth, in dB
//
// It tells how far it is in lines of JSON on its output; the last one is {"done":…} or {"error":…}.
#define MINIAUDIO_IMPLEMENTATION
#define MA_NO_DEVICE_IO
#define MA_NO_ENGINE
#define MA_NO_NODE_GRAPH
#define MA_NO_RESOURCE_MANAGER
#define MA_NO_GENERATION
#include "../../third_party/miniaudio.h"
#include "../../third_party/libstems_v1.h"
#include "blend.h"
#include "small.h"
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <stdexcept>
#ifdef _WIN32
#include <windows.h>
#include <shellapi.h>
#else
#include <dlfcn.h>
#endif

using namespace owo;
using Vec = std::vector<float>;

static std::string quoted(const std::string& s) {
  std::string o = "\"";
  for (unsigned char c : s) { if (c == '"' || c == '\\') { o += '\\'; o += (char)c; } else if (c < 32) { char b[8]; snprintf(b, sizeof b, "\\u%04x", c); o += b; } else o += (char)c; }
  return o + "\"";
}
static void say(const std::string& line) { printf("%s\n", line.c_str()); fflush(stdout); }

#ifdef _WIN32
static std::wstring wide(const std::string& s) { std::wstring w((size_t)MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, nullptr, 0), 0); MultiByteToWideChar(CP_UTF8, 0, s.c_str(), -1, w.data(), (int)w.size()); w.pop_back(); return w; }
#endif

struct Song { Vec x; int rate = 0; };
static Song readSong(const std::string& p) {
  ma_decoder_config c = ma_decoder_config_init(ma_format_f32, 2, 0);
  ma_decoder d;
#ifdef _WIN32
  const auto ok = ma_decoder_init_file_w(wide(p).c_str(), &c, &d);
#else
  const auto ok = ma_decoder_init_file(p.c_str(), &c, &d);
#endif
  if (ok != MA_SUCCESS) throw std::runtime_error("cannot read the song");
  Song s; s.rate = (int)d.outputSampleRate;
  for (Vec b(65536 * 2);;) {
    ma_uint64 got = 0;
    ma_decoder_read_pcm_frames(&d, b.data(), 65536, &got);
    s.x.insert(s.x.end(), b.begin(), b.begin() + (std::ptrdiff_t)got * 2);
    if (got < 65536) break;
    if (s.x.size() > (size_t)s.rate * 2 * 60 * 30) { ma_decoder_uninit(&d); throw std::runtime_error("longer than half an hour"); }
  }
  ma_decoder_uninit(&d);
  if (s.x.empty()) throw std::runtime_error("the song is empty");
  for (auto& v : s.x) if (!std::isfinite(v)) v = 0;
  return s;
}
static FILE* toWrite(const std::string& p) {
#ifdef _WIN32
  return _wfopen(wide(p).c_str(), L"wb");
#else
  return fopen(p.c_str(), "wb");
#endif
}
static void writeSong(const std::string& p, const Vec& x, int rate) {
  FILE* f = toWrite(p);
  if (!f) throw std::runtime_error("cannot write there");
  uint8_t h[44]; const uint32_t n = (uint32_t)(x.size() * 4), r = (uint32_t)rate;
  const auto u32 = [&](int at, uint32_t v) { for (int i = 0; i < 4; i++) h[at + i] = (uint8_t)(v >> (8 * i)); };
  const auto u16 = [&](int at, int v) { h[at] = (uint8_t)v; h[at + 1] = (uint8_t)(v >> 8); };
  memcpy(h, "RIFF", 4); u32(4, 36 + n); memcpy(h + 8, "WAVEfmt ", 8); u32(16, 16); u16(20, 3); u16(22, 2); u32(24, r); u32(28, r * 8); u16(32, 8); u16(34, 32); memcpy(h + 36, "data", 4); u32(40, n);
  const bool ok = fwrite(h, 1, 44, f) == 44 && fwrite(x.data(), 4, x.size(), f) == x.size();
  if (fclose(f) != 0 || !ok) throw std::runtime_error("no room left on the disk");
}

// Voice and music for the phone, at the 48 kHz it plays everything in. Brought there with the same converter as the phone's own, so that
// the halves lie exactly over the song.
static void writeHalves(const std::string& p, const Vec& voice, const Vec& song, int rate) {
  SmallWriter w;
  if (!w.open(toWrite(p))) throw std::runtime_error("cannot write there");
  ma_data_converter_config c = ma_data_converter_config_init(ma_format_f32, ma_format_f32, 4, 4, (ma_uint32)rate, 48000);
  c.resampling.algorithm = ma_resample_algorithm_linear; c.resampling.linear.lpfOrder = MA_MAX_FILTER_ORDER;
  ma_data_converter k;
  if (ma_data_converter_init(&c, nullptr, &k) != MA_SUCCESS) throw std::runtime_error("not enough memory");
  const size_t n = song.size() / 2; Vec four(4096 * 4), out(4096 * 4 * 8);
  bool ok = true;
  for (size_t at = 0; at < n && ok;) {
    const size_t m = std::min<size_t>(4096, n - at);
    for (size_t i = 0; i < m; i++) for (size_t s = 0; s < 2; s++) { four[i * 4 + s] = voice[(at + i) * 2 + s]; four[i * 4 + 2 + s] = song[(at + i) * 2 + s] - voice[(at + i) * 2 + s]; }
    for (size_t used = 0; used < m && ok;) {
      ma_uint64 in = m - used, made = out.size() / 4;
      if (ma_data_converter_process_pcm_frames(&k, four.data() + used * 4, &in, out.data(), &made) != MA_SUCCESS || (!in && !made)) { ok = false; break; }
      ok = w.add(out.data(), (int64_t)made); used += (size_t)in;
    }
    at += m;
  }
  ma_data_converter_uninit(&k, nullptr);
  if (!w.close() || !ok) throw std::runtime_error("no room left on the disk");
}

struct Model { std::string name, file; float trust = 1; };

static const stems_api_v1* library(const std::string& p) {
  using Get = const stems_api_v1*(STEMS_CALL*)(uint32_t);
#ifdef _WIN32
  HMODULE m = LoadLibraryExW(wide(p).c_str(), nullptr, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
  const Get get = m ? (Get)(void*)GetProcAddress(m, "stems_get_api") : nullptr;
#else
  void* m = dlopen(p.c_str(), RTLD_NOW | RTLD_LOCAL);
  const Get get = m ? (Get)dlsym(m, "stems_get_api") : nullptr;
#endif
  const auto* a = get ? get(STEMS_ABI_VERSION_1) : nullptr;
  if (!a) throw std::runtime_error("the separation library cannot be loaded");
  return a;
}

static Vec voiceOf(const stems_api_v1* api, const Model& m, const Song& s, float overlap, int shifts, bool cpu, double from, double part) {
  stems_error_v1 e{}; e.size = sizeof e; api->error_init(&e);
  stems_context_config_v1 c{}; c.size = sizeof c; api->context_config_init(&c);
  c.model_path = m.file.c_str(); if (cpu) c.device = "cpu";
  stems_context* x = nullptr;
  if (api->context_create(&c, &x, &e) != STEMS_STATUS_OK_V1) throw std::runtime_error(m.name + ": " + e.message);
  stems_model_info_v1 info{}; info.size = sizeof info; api->model_info_init(&info);
  int at = -1;
  if (api->model_info(x, &info, &e) == STEMS_STATUS_OK_V1) for (uint32_t k = 0; k < info.n_sources; k++) if (!strcmp(info.source_names[k], "vocals")) at = (int)k;
  if (at < 0) { api->context_destroy(x); throw std::runtime_error(m.name + " knows no voice"); }
  say("{\"stage\":\"model\",\"name\":" + quoted(m.name) + ",\"on\":" + quoted(info.backend ? info.backend : "") + ",\"at\":" + std::to_string(from) + "}");
  stems_request_v1 q{}; q.size = sizeof q; api->request_init(&q);
  q.input.samples = s.x.data(); q.input.n_samples = s.x.size() / 2; q.input.n_channels = 2; q.input.sample_rate = (uint32_t)s.rate; q.input.layout = STEMS_AUDIO_INTERLEAVED_V1;
  q.overlap = overlap; q.shifts = shifts;
  const std::pair<double, double> span{from, part};
  q.callback_user = (void*)&span;
  q.on_progress = [](void* u, const stems_progress_v1* p) { const auto* w = (const std::pair<double, double>*)u; say("{\"at\":" + std::to_string(w->first + w->second * p->fraction) + "}"); };
  stems_result_v1 r{}; r.size = sizeof r; api->result_init(&r);
  const auto code = api->separate(x, &q, &r, &e);
  if (code != STEMS_STATUS_OK_V1) { api->context_destroy(x); throw std::runtime_error(code == STEMS_STATUS_OUT_OF_MEMORY_V1 ? "not enough memory" : m.name + ": " + e.message); }
  const uint64_t n = r.n_samples; const uint32_t ch = r.n_channels;
  Vec o(s.x.size(), 0.f);
  for (uint64_t i = 0; i < std::min<uint64_t>(n, o.size() / 2); i++) for (int k = 0; k < 2; k++) { const float v = r.samples[((uint64_t)at * ch + std::min<uint32_t>((uint32_t)k, ch - 1)) * n + i]; o[i * 2 + (size_t)k] = std::isfinite(v) ? v : 0.f; }
  api->result_free(&r); api->context_destroy(x);
  return o;
}

static int run(const std::vector<std::string>& a) {
  std::string lib, in, voice, music, halves, decode, out, truth;
  std::vector<Model> models; float overlap = -1; int shifts = 0; bool cpu = false;
  for (size_t i = 0; i < a.size(); i++) {
    const auto next = [&] { if (++i >= a.size()) throw std::runtime_error("something is missing after " + a[i - 1]); return a[i]; };
    if (a[i] == "--lib") lib = next(); else if (a[i] == "--in") in = next(); else if (a[i] == "--voice") voice = next(); else if (a[i] == "--music") music = next(); else if (a[i] == "--halves") halves = next();
    else if (a[i] == "--decode") decode = next(); else if (a[i] == "--out") out = next(); else if (a[i] == "--compare") truth = next();
    else if (a[i] == "--overlap") overlap = (float)atof(next().c_str()); else if (a[i] == "--shifts") shifts = std::max(0, std::min(8, atoi(next().c_str()))); else if (a[i] == "--cpu") cpu = true;
    else if (a[i] == "--model") { const auto m = next(); const auto p = m.find(':'), q = m.find(':', p + 1); if (p == std::string::npos || q == std::string::npos) throw std::runtime_error("--model name:trust:file"); models.push_back({m.substr(0, p), m.substr(q + 1), (float)atof(m.substr(p + 1, q - p - 1).c_str())}); }
    else throw std::runtime_error("not known: " + a[i]);
  }
  if (!decode.empty()) { const Song s = readSong(decode); writeSong(out, s.x, s.rate); say("{\"done\":true,\"seconds\":" + std::to_string((double)s.x.size() / 2 / s.rate) + "}"); return 0; }
  if (!truth.empty()) { Song t = readSong(truth), g = readSong(in); g.x.resize(t.x.size()); say("{\"done\":true,\"sdr\":" + std::to_string(sdr(t.x, g.x)) + "}"); return 0; }
  if (in.empty() || voice.empty() || models.empty() || models.size() > 8) throw std::runtime_error("a song, a place for the voice and one to eight models are needed");
  for (auto& m : models) if (!(m.trust > 0 && m.trust < 100)) throw std::runtime_error("the trust in a model lies between 0 and 100");
  const auto t0 = std::chrono::steady_clock::now();
  const auto* api = library(lib);
  const Song s = readSong(in);
  const double last = models.size() > 1 ? 0.06 : 0.02;
  std::vector<Heard> h;
  for (size_t k = 0; k < models.size(); k++) h.push_back({models[k].name, voiceOf(api, models[k], s, overlap, shifts, cpu, (1 - last) * (double)k / (double)models.size(), (1 - last) / (double)models.size()), models[k].trust});
  say("{\"stage\":\"blend\",\"at\":" + std::to_string(1 - last) + "}");
  Report r;
  Vec v = blend(h, r);
  giveBack(v, s.x, s.rate, r);
  writeSong(voice, v, s.rate);
  if (!music.empty()) { Vec m(s.x.size()); for (size_t i = 0; i < m.size(); i++) m[i] = s.x[i] - v[i]; writeSong(music, m, s.rate); }
  if (!halves.empty()) writeHalves(halves, v, s.x, s.rate);
  std::string agree;
  for (size_t k = 0; k < h.size(); k++) agree += (k ? "," : "") + ("{\"name\":" + quoted(h[k].name)) + ",\"db\":" + std::to_string(r.agree[k]) + "}";
  say("{\"done\":true,\"seconds\":" + std::to_string((double)s.x.size() / 2 / s.rate) + ",\"took\":" + std::to_string(std::chrono::duration<double>(std::chrono::steady_clock::now() - t0).count()) +
      ",\"sung\":" + std::to_string(r.sung) + ",\"doubt\":" + std::to_string(r.doubt) + ",\"agree\":[" + agree + "]}");
  return 0;
}

int main(int argc, char** argv) {
  std::vector<std::string> a;
#ifdef _WIN32 // names of songs in any script
  int n = 0; LPWSTR* w = CommandLineToArgvW(GetCommandLineW(), &n); (void)argc; (void)argv;
  for (int i = 1; i < n; i++) { std::string s((size_t)WideCharToMultiByte(CP_UTF8, 0, w[i], -1, nullptr, 0, nullptr, nullptr), 0); WideCharToMultiByte(CP_UTF8, 0, w[i], -1, s.data(), (int)s.size(), nullptr, nullptr); s.pop_back(); a.push_back(s); }
#else
  a.assign(argv + 1, argv + argc);
#endif
  try { return run(a); }
  catch (const std::bad_alloc&) { say("{\"error\":\"not enough memory\"}"); }
  catch (const std::exception& e) { say("{\"error\":" + quoted(e.what()) + "}"); }
  return 1;
}
