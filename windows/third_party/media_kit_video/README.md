# Windows texture synchronization patch

The two C++ files are from media_kit_video 2.0.1, under the accompanying MIT license.
The texture race fixes from [upstream PR #1468](https://github.com/media-kit/media-kit/pull/1468)
are backported; the unrelated device-loss recovery change is not included.

- Publish the new texture ID under the descriptor-map lock, after insertion.
- Clear the retiring ID under that lock before unregistering its descriptor.
- Serialize D3D surface recreation with Flutter's raster-thread copy.

The original source hashes are checked at CMake configure time so a dependency
upgrade requires reviewing/removing this backport. The global pub cache is untouched.
`integration_test/video_stress_test.dart` exercises live, unblurred texture resizing
and repeated seeking; `STRESS_MEDIA` can select a 4K or large local test fixture.
Debug builds also invoke the real texture callback in the registration/publication
gap, asserting that it returns no descriptor until publication. This deterministically
detects the early-ID map lookup race; it is compiled out of release builds.

PaperPlay also adds a first-frame fence (`frame_state.cc`). The `on_load` hook
arms it after the old file stops; re-enabling a video track arms it before the
track change. `Render` captures the request before drawing, stages the rendered generation,
and notifies Flutter. The texture callback acknowledges it only after Flutter
has consumed that texture (including the D3D surface copy). Rendering alone
cannot uncover the old surface while Flutter is still copying the new one. Only `MPV_RENDER_FRAME_INFO_PRESENT`
without `REDRAW`/`REPEAT` qualifies. Old in-flight frames cannot acknowledge a
new request. The OpenGL frame-info query runs inside the active EGL context.
The acknowledgment includes the texture ID used for that frame. Dart also passes
the ID currently bound by the Video widget: an asynchronously delivered resize
must not expose the previous texture just because the new one finished drawing.
When a confirmed fresh frame is redrawn into a resized texture while paused,
its acknowledgment follows that texture; redraws cannot satisfy a new request.
Dart rechecks the fence when the bound texture changes, even after an earlier
frame became ready.
`integration_test/texture_binding_test.dart` delays binding a real resized texture
and verifies that the transition cover remains until the IDs match.

The two exported fence functions only access a mutex-protected map. They do
not call libmpv, wait for rendering, or copy pixels. Dart polls during a transition
and keeps the old texture covered until the renderer acknowledges a fresh frame.
This covers equal-size file changes and audio-to-video restoration, where texture
IDs and dimensions may never change. `integration_test/video_transition_test.dart`
checks real rendered pixels with synthetic red/blue clips, including paused
restoration and resolution changes; it also verifies the Video state is reused.
