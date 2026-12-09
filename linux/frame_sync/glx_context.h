#pragma once

#include <epoxy/glx.h>
#include <gdk/gdkx.h>

struct PaperPlayGlxContext {
  Display* display;
  GLXContext context;
  GLXDrawable drawable;

  bool Create() {
    display = glXGetCurrentDisplay();
    const auto shared = glXGetCurrentContext();
    auto* gdk_display = gdk_display_get_default();
    if (!display || !shared || !GDK_IS_X11_DISPLAY(gdk_display)) return false;

    int id = 0;
    int screen = 0;
    if (glXQueryContext(display, shared, GLX_FBCONFIG_ID, &id) != Success ||
        glXQueryContext(display, shared, GLX_SCREEN, &screen) != Success) {
      return false;
    }
    const int attributes[] = {GLX_FBCONFIG_ID, id, GLX_DRAWABLE_TYPE,
                              GLX_PBUFFER_BIT, None};
    int count = 0;
    auto* configs = glXChooseFBConfig(display, screen, attributes, &count);
    gdk_x11_display_error_trap_push(gdk_display);
    if (count > 0) {
      const int size[] = {GLX_PBUFFER_WIDTH, 1, GLX_PBUFFER_HEIGHT, 1, None};
      drawable = glXCreatePbuffer(display, configs[0], size);
      if (drawable) {
        context = glXCreateNewContext(display, configs[0], GLX_RGBA_TYPE,
                                     shared, True);
      }
    }
    const int error = gdk_x11_display_error_trap_pop(gdk_display);
    if (configs) XFree(configs);
    if (error || !context) {
      gdk_x11_display_error_trap_push(gdk_display);
      Destroy();
      gdk_x11_display_error_trap_pop_ignored(gdk_display);
    }
    return context != nullptr;
  }

  void Destroy() {
    if (context) glXDestroyContext(display, context);
    if (drawable) glXDestroyPbuffer(display, drawable);
    context = nullptr;
    drawable = 0;
  }
};

class PaperPlayScopedGlxContext {
 public:
  explicit PaperPlayScopedGlxContext(const PaperPlayGlxContext& target)
      : display_(target.display),
        previous_(glXGetCurrentContext()),
        draw_(glXGetCurrentDrawable()),
        read_(glXGetCurrentReadDrawable()),
        current_(glXMakeContextCurrent(display_, target.drawable, target.drawable,
                                       target.context)) {}

  ~PaperPlayScopedGlxContext() {
    if (current_) glXMakeContextCurrent(display_, draw_, read_, previous_);
  }

  explicit operator bool() const { return current_; }

 private:
  Display* display_;
  GLXContext previous_;
  GLXDrawable draw_;
  GLXDrawable read_;
  bool current_;
};

struct _VideoOutput;
const PaperPlayGlxContext* PaperPlayVideoGlxContext(_VideoOutput* output);
