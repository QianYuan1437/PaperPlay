// A seekable, read-only libmpv source. No Dart calls on mpv worker threads.
#ifdef _WIN32
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <stream_cb.h>
#define EXPORT extern "C" __declspec(dllexport)
#else
#include <mpv/stream_cb.h>
#define EXPORT extern "C" __attribute__((visibility("default")))
#endif
#include <algorithm>
#include <fstream>
#include <string>

// Use the platform's stream_cb.h for the mpv ABI and Rust for all ownership,
// file loading, per-reader cursors and bounds checks.
extern "C" {
int32_t ram_load(uintptr_t key, const char* name, uint64_t limit);
void ram_release(uintptr_t key);
void* ram_open(uintptr_t key);
int64_t ram_read(void*, char*, uint64_t);
int64_t ram_seek(void*, int64_t);
int64_t ram_size(void*);
void ram_close(void*);
}

namespace {
int Open(void* player, char*, mpv_stream_cb_info* info) {
  info->cookie = ram_open(reinterpret_cast<uintptr_t>(player));
  if (!info->cookie) return MPV_ERROR_LOADING_FAILED;
  info->read_fn = ram_read;
  info->seek_fn = ram_seek;
  info->size_fn = ram_size;
  info->close_fn = ram_close;
  return 0;
}

uint64_t AvailableBytes() {
#ifdef _WIN32
  MEMORYSTATUSEX state{};
  state.dwLength = sizeof(state);
  if (!GlobalMemoryStatusEx(&state)) return 0;
  return std::min(state.ullAvailPhys, state.ullAvailPageFile);
#else
  std::ifstream status("/proc/meminfo");
  std::string key;
  while (status >> key) {
    if (key == "MemAvailable:") {
      uint64_t kib = 0;
      status >> kib;
      return kib * 1024;
    }
    std::getline(status, key);
  }
  return 0;
#endif
}
}  // namespace

EXPORT int32_t PaperPlayRegisterRam(mpv_handle* player) {
  return mpv_stream_cb_add_ro(player, "paperplayram", player, Open);
}

EXPORT void PaperPlayReleaseRam(void* player) {
  ram_release(reinterpret_cast<uintptr_t>(player));
}

EXPORT int32_t PaperPlayLoadRam(void* player, const char* path) {
  return ram_load(reinterpret_cast<uintptr_t>(player), path, AvailableBytes() / 2);
}
