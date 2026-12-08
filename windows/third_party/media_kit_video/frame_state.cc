#include "frame_state.h"

#include <mutex>
#include <unordered_map>

namespace {
struct FrameState {
  int64_t request = 0;
  int64_t completed = 0;
  int64_t texture = 0;
  int64_t rendered = 0;
  int64_t rendered_texture = 0;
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
  return found == frames.end() ? 0 : ++found->second.request;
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
      (fresh || found->second.rendered == request)) {
    found->second.rendered = request;
    found->second.rendered_texture = texture;
  }
}

void PaperPlayPresentVideoFrame(int64_t handle, int64_t texture) {
  std::lock_guard<std::mutex> lock(frames_mutex);
  const auto found = frames.find(handle);
  if (found != frames.end() && found->second.rendered == found->second.request &&
      found->second.rendered_texture == texture) {
    found->second.completed = found->second.rendered;
    found->second.texture = texture;
  }
}

int32_t PaperPlayVideoFrameReady(int64_t handle, int64_t request,
                                int64_t texture) {
  std::lock_guard<std::mutex> lock(frames_mutex);
  const auto found = frames.find(handle);
  return request != 0 && texture != 0 && found != frames.end() &&
         found->second.request == request && found->second.completed == request &&
         found->second.texture == texture &&
         found->second.rendered_texture == texture;
}
