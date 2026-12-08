#include "frame_state.h"

#include <mutex>
#include <unordered_map>

namespace {
struct FrameState {
  int64_t request = 0;
  int64_t completed = 0;
  int64_t texture = 0;
  int64_t flags = 0;
  int64_t observations = 0;
};
std::mutex frames_mutex;
std::unordered_map<int64_t, FrameState> frames;
}  // namespace

void PaperPlayRegisterVideo(int64_t handle) {
  std::lock_guard<std::mutex> lock(frames_mutex);
  frames[handle] = {};
}

void PaperPlayForgetVideo(int64_t handle) {
  std::lock_guard<std::mutex> lock(frames_mutex);
  frames.erase(handle);
}

int64_t PaperPlayRequestVideoFrame(int64_t handle) {
  std::lock_guard<std::mutex> lock(frames_mutex);
  const auto found = frames.find(handle);
  if (found == frames.end()) return 0;
  found->second.flags = 0;
  found->second.observations = 0;
  return ++found->second.request;
}

void PaperPlayObserveVideoFrame(int64_t handle, int64_t request, uint64_t flags) {
  std::lock_guard<std::mutex> lock(frames_mutex);
  auto found = frames.find(handle);
  if (found != frames.end() && found->second.request == request) {
    found->second.flags |= flags;
    ++found->second.observations;
  }
}

int64_t PaperPlayFrameDiagnostic(int64_t handle, int64_t field) {
  std::lock_guard<std::mutex> lock(frames_mutex);
  auto found = frames.find(handle);
  if (found == frames.end()) return -1;
  auto state = found->second;
  switch (field) {
    case 0: return state.request;
    case 1: return state.completed;
    case 2: return state.texture;
    case 3: return state.flags;
    default: return state.observations;
  }
}

int64_t PaperPlayRenderingRequest(int64_t handle) {
  std::lock_guard<std::mutex> lock(frames_mutex);
  const auto found = frames.find(handle);
  return found == frames.end() ? 0 : found->second.request;
}

void PaperPlayCompleteVideoFrame(int64_t handle, int64_t request,
                                int64_t texture, bool fresh) {
  std::lock_guard<std::mutex> lock(frames_mutex);
  const auto found = frames.find(handle);
  if (found != frames.end() && found->second.request == request &&
      (fresh || found->second.completed == request)) {
    found->second.completed = request;
    found->second.texture = texture;
  }
}

int32_t PaperPlayVideoFrameReady(int64_t handle, int64_t request,
                                int64_t texture) {
  std::lock_guard<std::mutex> lock(frames_mutex);
  const auto found = frames.find(handle);
  return request != 0 && texture != 0 && found != frames.end() &&
         found->second.request == request && found->second.completed == request &&
         found->second.texture == texture;
}
