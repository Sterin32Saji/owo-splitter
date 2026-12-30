/* A stand-in for libstems, so that owo-split and the app can be tested without models: its "voice" is what left and right share, halved
 * by a number in the file it is given ("0.5"), and it takes a moment, as the real one does. */
#define STEMS_BUILD_DLL
#include "../../third_party/libstems_v1.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#define nap() Sleep(20)
#else
#include <unistd.h>
#define nap() usleep(20000)
#endif
struct stems_context { float much; };
static const char* version(void) { return "pretend"; }
static void i_err(stems_error_v1* e) { e->code = 0; e->message[0] = 0; }
static void i_cfg(stems_context_config_v1* c) { c->model_path = 0; c->device = 0; c->cpu_threads = 0; }
static void i_view(stems_audio_view_v1* v) { (void)v; }
static void i_req(stems_request_v1* r) { r->overlap = -1; r->input.size = sizeof r->input; }
static void i_res(stems_result_v1* r) { r->samples = 0; }
static void i_info(stems_model_info_v1* i) { (void)i; }
static stems_status_v1 create(const stems_context_config_v1* c, stems_context** out, stems_error_v1* e) {
  FILE* f = fopen(c->model_path, "r"); float m = 0;
  if (!f || fscanf(f, "%f", &m) != 1) { if (f) fclose(f); strcpy(e->message, "no such model"); return STEMS_STATUS_MODEL_ERROR_V1; }
  fclose(f); *out = malloc(sizeof **out); (*out)->much = m; return 0;
}
static void destroy(stems_context* c) { free(c); }
static stems_status_v1 info(stems_context* c, stems_model_info_v1* i, stems_error_v1* e) { (void)c; (void)e; i->name = "pretend"; i->backend = "CPU"; i->n_sources = 2; i->source_names[0] = "instrumental"; i->source_names[1] = "vocals"; return 0; }
static stems_status_v1 separate(stems_context* c, const stems_request_v1* q, stems_result_v1* r, stems_error_v1* e) {
  const uint64_t n = q->input.n_samples; (void)e;
  r->samples = calloc((size_t)n * 4, 4); r->n_sources = 2; r->n_channels = 2; r->n_samples = n; r->sample_rate = q->input.sample_rate;
  for (int k = 1; k <= 10; k++) { nap(); if (q->on_progress) { stems_progress_v1 p = {sizeof p, k, 10, k / 10.f}; q->on_progress(q->callback_user, &p); } }
  for (uint64_t i = 0; i < n; i++) { const float m = (q->input.samples[i * 2] + q->input.samples[i * 2 + 1]) * 0.5f * c->much; r->samples[2 * n + i] = m; r->samples[3 * n + i] = m; }
  return 0;
}
static void gone(stems_result_v1* r) { free(r->samples); r->samples = 0; }
static const stems_api_v1 api = {sizeof api, 1, version, i_err, i_cfg, i_view, i_req, i_res, i_info, create, destroy, info, separate, gone, {0}};
STEMS_API const stems_api_v1* STEMS_CALL stems_get_api(uint32_t v) { return v == 1 ? &api : 0; }
