# Transition fixtures

`switch-red.mp4` and `switch-blue.mp4` are eight-second 960×540 solid-color
H.264/AAC clips. `switch-small.mp4` is the blue clip at 320×180.
`switch-audio.mp4` is red for four seconds, then blue for sixteen seconds, with one
twenty-second GOP. Audio-only seeking to the blue section before restoring video
makes stale pre-audio pixels unambiguous, even if dimensions never change.

These clips were generated with FFmpeg's `color` and `sine` sources; they contain
no downloaded or user media. Encoding uses libx264, `-preset ultrafast -g 240
-keyint_min 240 -sc_threshold 0 -pix_fmt yuv420p`, plus AAC. The red/blue splice
uses `concat=n=2:v=1:a=0`, with 440 Hz audio. The blue clip uses 660 Hz audio. The audio-transition clip uses `-g 600 -keyint_min 600` and lasts twenty seconds so slow software-rendered screenshots cannot reach EOF during a sample window.

`video_transition_test.dart` samples real Flutter texture pixels. It checks
same-size replacement, resized replacement, and audio restoration both playing
and paused, while keeping the same Video state mounted.

`tray-audio.mp4` is a 30-second 1280×720 navy color clip with 440 Hz audio,
generated with FFmpeg `color` and `sine`, libx264 `-preset veryfast -crf 28
-g 900 -keyint_min 900 -sc_threshold 0`, and AAC at 64 kbps. It exercises the
actual tray show callback, playback clock continuity, pause preservation,
taskbar restore, and explicit video recovery without wrapping at end-of-file.

`animated-preview.gif` is a generated 64×64 red/blue looping GIF (three seconds per loop), used to detect recurring blurred-artwork flashes.
