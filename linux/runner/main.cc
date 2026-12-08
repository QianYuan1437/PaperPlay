#include "my_application.h"
#include "gpu_support.h"

int main(int argc, char** argv) {
  paperplay_gpu::Apply();
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
