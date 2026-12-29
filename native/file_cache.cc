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
#include <cstring>
#include <filesystem>
#include <fstream>
#include <memory>
#include <mutex>
#include <string>
#include <unordered_map>

namespace {
struct FileData {
  std::unique_ptr<char[]> bytes;
  int64_t size;
};

struct Reader {
  std::shared_ptr<const FileData> file;
  int64_t offset;
};

// The controller releases its reference on stop/switch. mpv may still be
// closing a decoder, so each open stream owns an independent reference.
std::mutex cache_mutex;
std::unordered_map<void*, std::shared_ptr<const FileData>> cache;

int Open(void* player, char*, mpv_stream_cb_info* info) {
  std::lock_guard<std::mutex> lock(cache_mutex);
  const auto it = cache.find(player);
  if (it == cache.end()) return MPV_ERROR_LOADING_FAILED;
  auto* reader = new (std::nothrow) Reader{it->second, 0};
  if (!reader) return MPV_ERROR_NOMEM;
  info->cookie = reader;
  info->read_fn = [](void* cookie, char* dst, uint64_t count) -> int64_t {
    auto& r = *static_cast<Reader*>(cookie);
    const auto n = std::min<uint64_t>(count, r.file->size - r.offset);
    if (n) std::memcpy(dst, r.file->bytes.get() + r.offset, n);
    r.offset += static_cast<int64_t>(n);
    return static_cast<int64_t>(n);
  };
  info->seek_fn = [](void* cookie, int64_t offset) -> int64_t {
    auto& r = *static_cast<Reader*>(cookie);
    if (offset < 0 || offset > r.file->size) return -1;
    return r.offset = offset;
  };
  info->size_fn = [](void* cookie) {
    return static_cast<Reader*>(cookie)->file->size;
  };
  info->close_fn = [](void* cookie) { delete static_cast<Reader*>(cookie); };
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
  std::lock_guard<std::mutex> lock(cache_mutex);
  cache.erase(player);
}

// Called on a background isolate. Keep headroom for decoders and other apps.
// On low memory or a short read, use normal bounded playback instead.
EXPORT int32_t PaperPlayLoadRam(void* player, const char* path) {
  try {
    std::ifstream input(std::filesystem::u8path(path),
                        std::ios::binary | std::ios::ate);
    const int64_t size = input.tellg();
    if (size <= 0 || static_cast<uint64_t>(size) > AvailableBytes() / 2)
      return 0;
    auto data = std::make_shared<FileData>();
    data->size = size;
    data->bytes.reset(new char[size]);
    input.seekg(0);
    if (!input.read(data->bytes.get(), size) || input.peek() != EOF) return 0;
    std::lock_guard<std::mutex> lock(cache_mutex);
    cache[player] = std::move(data);
    return 1;
  } catch (...) {
    return 0;
  }
}
