#pragma once

#include <cstdint>

// A per-output fence. These functions never call the player core or wait on GPU
// work. A request made during Render cannot be completed by that old frame.
void PaperPlayRegisterVideo(int64_t handle);
void PaperPlayForgetVideo(int64_t handle);
int64_t PaperPlayRenderingRequest(int64_t handle);
void PaperPlayCompleteVideoFrame(int64_t handle, int64_t request,
                                int64_t texture, bool fresh);

void PaperPlayPresentVideoFrame(int64_t handle, int64_t texture);

extern "C" {
__declspec(dllexport) int64_t PaperPlayRequestVideoFrame(int64_t handle);
__declspec(dllexport) int32_t PaperPlayVideoFrameReady(int64_t handle,
                                                    int64_t request,
                                                    int64_t texture);
}
