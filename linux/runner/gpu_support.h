#pragma once
#include <gtk/gtk.h>
#include <flutter_linux/flutter_linux.h>
#include <vulkan/vulkan.h>
#include <dlfcn.h>
#include <unistd.h>
#include <algorithm>
#include <string>
#include <vector>

namespace paperplay_gpu {
struct Adapter { uint32_t vendor; bool integrated; std::string pci; };
inline std::vector<Adapter>& Adapters() {
  static std::vector<Adapter> adapters;
  static bool loaded = false;
  if (loaded) return adapters;
  loaded = true;
  void* library = dlopen("libvulkan.so.1", RTLD_LAZY | RTLD_LOCAL);
  if (!library) return adapters;
  auto create = reinterpret_cast<PFN_vkCreateInstance>(dlsym(library, "vkCreateInstance"));
  auto enumerate = reinterpret_cast<PFN_vkEnumeratePhysicalDevices>(dlsym(library, "vkEnumeratePhysicalDevices"));
  auto properties = reinterpret_cast<PFN_vkGetPhysicalDeviceProperties>(dlsym(library, "vkGetPhysicalDeviceProperties"));
  auto destroy = reinterpret_cast<PFN_vkDestroyInstance>(dlsym(library, "vkDestroyInstance"));
  if (create && enumerate && properties && destroy) {
    VkInstanceCreateInfo info{};
    info.sType = VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO;
    VkInstance instance{};
    if (create(&info, nullptr, &instance) == VK_SUCCESS) {
      uint32_t count = 0;
      enumerate(instance, &count, nullptr);
      std::vector<VkPhysicalDevice> devices(count);
      if (enumerate(instance, &count, devices.data()) == VK_SUCCESS) {
        for (auto device : devices) {
          VkPhysicalDeviceProperties p{};
          properties(device, &p);
          if (p.deviceType != VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU && p.deviceType != VK_PHYSICAL_DEVICE_TYPE_DISCRETE_GPU) continue;
          // Resolve Vulkan's verified device type to a PCI selector for Mesa.
          GDir* dir = g_dir_open("/sys/bus/pci/devices", 0, nullptr);
          if (!dir) continue;
          const gchar* name;
          std::vector<std::string> matches;
          while ((name = g_dir_read_name(dir))) {
            g_autofree gchar* vendor = nullptr;
            g_autofree gchar* model = nullptr;
            const auto base = std::string("/sys/bus/pci/devices/") + name;
            if (g_file_get_contents((base + "/vendor").c_str(), &vendor, nullptr, nullptr) &&
                g_file_get_contents((base + "/device").c_str(), &model, nullptr, nullptr) &&
                strtoul(vendor, nullptr, 16) == p.vendorID && strtoul(model, nullptr, 16) == p.deviceID) matches.emplace_back(name);
          }
          g_dir_close(dir);
          // Do not guess when identical adapters cannot be distinguished.
          if (matches.size() == 1) adapters.push_back({p.vendorID, p.deviceType == VK_PHYSICAL_DEVICE_TYPE_INTEGRATED_GPU, matches[0]});
        }
      }
      destroy(instance, nullptr);
    }
  }
  dlclose(library);
  return adapters;
}
inline std::string PolicyPath() { return std::string(g_get_user_config_dir()) + "/paperplay/gpu-policy"; }
inline std::string ReadPolicy() {
  g_autofree gchar* text = nullptr;
  if (!g_file_get_contents(PolicyPath().c_str(), &text, nullptr, nullptr)) return "auto";
  return g_strstrip(text);
}
inline const Adapter* Find(const std::string& policy) {
  for (const auto& a : Adapters()) {
    if ((policy == "intel" && a.integrated && a.vendor == 0x8086) ||
        (policy == "amd" && a.integrated && a.vendor == 0x1002) ||
        (policy == "discrete" && !a.integrated)) return &a;
  }
  return nullptr;
}
inline std::string& Active() { static std::string value = "auto"; return value; }
inline void Apply() {
  const auto policy = ReadPolicy();
  if (policy == "auto") return;
  const auto* adapter = Find(policy);
  if (!adapter) return;
  auto pci = adapter->pci;
  std::replace(pci.begin(), pci.end(), ':', '_');
  std::replace(pci.begin(), pci.end(), '.', '_');
  g_setenv("DRI_PRIME", ("pci-" + pci).c_str(), TRUE);
  if (adapter->vendor == 0x10de) {
    g_setenv("__NV_PRIME_RENDER_OFFLOAD", "1", TRUE);
    g_setenv("__GLX_VENDOR_LIBRARY_NAME", "nvidia", TRUE);
    g_setenv("__VK_LAYER_NV_optimus", "NVIDIA_only", TRUE);
  } else {
    g_setenv("__NV_PRIME_RENDER_OFFLOAD", "0", TRUE);
    g_unsetenv("__VK_LAYER_NV_optimus");
    // DRI_PRIME selects a GPU within Mesa. On a display driven by NVIDIA,
    // GLVND also needs to route GLX and EGL to Mesa before GTK creates a context.
    g_setenv("__GLX_VENDOR_LIBRARY_NAME", "mesa", TRUE);
    const char* mesa_egl_manifests[] = {
        "/etc/glvnd/egl_vendor.d/50_mesa.json",
        "/usr/share/glvnd/egl_vendor.d/50_mesa.json",
    };
    for (const char* manifest : mesa_egl_manifests) {
      if (g_file_test(manifest, G_FILE_TEST_IS_REGULAR)) {
        g_setenv("__EGL_VENDOR_LIBRARY_FILENAMES", manifest, TRUE);
        break;
      }
    }
  }
  Active() = policy;
}
inline void Policy(FlMethodCall* call) {
  FlValue* args = fl_method_call_get_args(call);
  if (fl_value_get_type(args) == FL_VALUE_TYPE_STRING) {
    const std::string requested = fl_value_get_string(args);
    if (requested != "auto" && !Find(requested)) {
      fl_method_call_respond_error(call, "unavailable", "未检测到对应显卡或可用的 Vulkan 驱动", nullptr, nullptr);
      return;
    }
    const auto directory = std::string(g_get_user_config_dir()) + "/paperplay";
    g_mkdir_with_parents(directory.c_str(), 0700);
    if (!g_file_set_contents(PolicyPath().c_str(), requested.c_str(), -1, nullptr)) {
      fl_method_call_respond_error(call, "write_failed", "无法保存显卡策略", nullptr, nullptr);
      return;
    }
  }
  g_autoptr(FlValue) result = fl_value_new_map();
  fl_value_set_string_take(result, "requested", fl_value_new_string(ReadPolicy().c_str()));
  fl_value_set_string_take(result, "active", fl_value_new_string(Active().c_str()));
  if (ReadPolicy() != "auto" && !Find(ReadPolicy()))
    fl_value_set_string_take(result, "error", fl_value_new_string("所选显卡或驱动当前不可用，已使用系统默认显卡"));
  fl_method_call_respond_success(call, result, nullptr);
}

// NVML is optional. Never load it unless this process has a /dev/nvidiaN FD.
struct ProcessSample { unsigned int pid; unsigned long long timeStamp; unsigned int smUtil, memUtil, encUtil, decUtil; };
struct Utilization { unsigned int gpu, memory; };
inline void Sample(FlMethodCall* call) {
  static void* library = dlopen("libnvidia-ml.so.1", RTLD_LAZY | RTLD_LOCAL);
  static unsigned long long last = 0;
  using Init = int (*)();
  using Device = int (*)(unsigned int, void**);
  using Minor = int (*)(void*, unsigned int*);
  using Processes = int (*)(void*, ProcessSample*, unsigned int*, unsigned long long);
  using Rates = int (*)(void*, Utilization*);
  double gpu = -1;
  bool device_wide = false;
  auto args = fl_method_call_get_args(call);
  auto requested = fl_value_lookup_string(args, "devices");
  auto reset = fl_value_lookup_string(args, "reset");
  if (reset && fl_value_get_bool(reset)) last = 0;
  if (library) {
    auto init = reinterpret_cast<Init>(dlsym(library, "nvmlInit_v2"));
    static bool ready = init && init() == 0;
    auto device = reinterpret_cast<Device>(dlsym(library, "nvmlDeviceGetHandleByIndex_v2"));
    auto minor = reinterpret_cast<Minor>(dlsym(library, "nvmlDeviceGetMinorNumber"));
    auto samples = reinterpret_cast<Processes>(dlsym(library, "nvmlDeviceGetProcessUtilization"));
    auto rates = reinterpret_cast<Rates>(dlsym(library, "nvmlDeviceGetUtilizationRates"));
    auto next = last;
    for (unsigned int i = 0; ready && device && minor && i < 32; i++) {
      void* handle = nullptr;
      if (device(i, &handle) != 0) break;
      unsigned int number = 0;
      if (minor(handle, &number) != 0) continue;
      bool used = false;
      for (size_t n = 0; requested && n < fl_value_get_length(requested); n++)
        used |= fl_value_get_int(fl_value_get_list_value(requested, n)) == number;
      if (!used) continue;
      unsigned int count = 0;
      int status = samples ? samples(handle, nullptr, &count, last) : 3;
      if (status == 7 && count > 0 && count < 65536) {
        std::vector<ProcessSample> values(count);
        status = samples(handle, values.data(), &count, last);
        if (status == 0) {
          gpu = std::max(gpu, 0.0);
          unsigned long long newest = 0;
          double current = 0;
          for (unsigned int n = 0; n < count; n++) {
            const auto& value = values[n];
            next = std::max(next, value.timeStamp);
            if (value.pid == static_cast<unsigned int>(getpid()) && value.timeStamp >= newest) {
              newest = value.timeStamp;
              current = std::max({value.smUtil, value.encUtil, value.decUtil});
            }
          }
          gpu = std::max(gpu, current);
        }
      }
      if (status == 6 || (status == 0 && count == 0)) gpu = std::max(gpu, 0.0);
      else if (status != 0 && rates) {
        Utilization utilization{};
        if (rates(handle, &utilization) == 0) {
          gpu = std::max(gpu, static_cast<double>(utilization.gpu));
          device_wide = true;
        }
      }
    }
    last = next;
  }
  g_autoptr(FlValue) result = fl_value_new_map();
  if (gpu >= 0) fl_value_set_string_take(result, "gpu", fl_value_new_float(std::min(gpu, 100.0)));
  fl_value_set_string_take(result, "deviceWide", fl_value_new_bool(device_wide));
  fl_method_call_respond_success(call, result, nullptr);
}
}  // namespace paperplay_gpu
