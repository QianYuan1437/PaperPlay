#pragma once
#include <windows.h>
#include <flutter/encodable_value.h>
#include <string>
#include <vector>
#include "shell_identity.h"

namespace paperplay_gpu {
inline std::wstring Read() {
  DWORD bytes = 0;
  const auto path = paperplay::ExecutablePath();
  const auto key = L"Software\\Microsoft\\DirectX\\UserGpuPreferences";
  if (RegGetValueW(HKEY_CURRENT_USER, key, path.c_str(), RRF_RT_REG_SZ, nullptr, nullptr, &bytes) != ERROR_SUCCESS) return L"";
  std::vector<wchar_t> value(bytes / sizeof(wchar_t) + 1);
  if (RegGetValueW(HKEY_CURRENT_USER, key, path.c_str(), RRF_RT_REG_SZ, nullptr, value.data(), &bytes) != ERROR_SUCCESS) return L"";
  return value.data();
}
inline std::string Choice(const std::wstring& value) {
  if (value.find(L"GpuPreference=1;") != std::wstring::npos) return "integrated";
  if (value.find(L"GpuPreference=2;") != std::wstring::npos) return "discrete";
  return "auto";
}
inline bool Write(const std::string& choice) {
  if (choice != "auto" && choice != "integrated" && choice != "discrete") return false;
  auto existing = Read();
  const auto start = existing.find(L"GpuPreference=");
  if (start != std::wstring::npos) {
    const auto end = existing.find(L';', start);
    existing.erase(start, end == std::wstring::npos ? end : end - start + 1);
  }
  if (choice != "auto") existing += choice == "integrated" ? L"GpuPreference=1;" : L"GpuPreference=2;";
  HKEY key = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, L"Software\\Microsoft\\DirectX\\UserGpuPreferences", 0,
      nullptr, 0, KEY_SET_VALUE, nullptr, &key, nullptr) != ERROR_SUCCESS) return false;
  const auto path = paperplay::ExecutablePath();
  const auto status = existing.empty() ? RegDeleteValueW(key, path.c_str()) :
    RegSetValueExW(key, path.c_str(), 0, REG_SZ, reinterpret_cast<const BYTE*>(existing.c_str()),
      static_cast<DWORD>((existing.size() + 1) * sizeof(wchar_t)));
  RegCloseKey(key);
  return status == ERROR_SUCCESS || (existing.empty() && status == ERROR_FILE_NOT_FOUND);
}
}  // namespace paperplay_gpu
