#include "shell_identity.h"
#include <propkey.h>
#include <propvarutil.h>
#include <shobjidl.h>
#include <shlobj.h>
#include <wrl/client.h>
#include <vector>
#include "resource.h"

namespace paperplay {
std::wstring ExecutablePath() {
  std::vector<wchar_t> buffer(32768);
  const DWORD length = ::GetModuleFileNameW(nullptr, buffer.data(),
                                          static_cast<DWORD>(buffer.size()));
  if (length == 0 || length >= buffer.size()) return {};
  return std::wstring(buffer.data(), length);
}

HRESULT SetProcessIdentity() {
  return ::SetCurrentProcessExplicitAppUserModelID(kAppUserModelId);
}

HRESULT SetWindowIdentity(HWND window, int palette) {
  if (palette < 0 || palette >= kPaletteCount) return E_INVALIDARG;
  const auto executable = ExecutablePath();
  if (executable.empty()) return E_FAIL;
  Microsoft::WRL::ComPtr<IPropertyStore> properties;
  HRESULT result = ::SHGetPropertyStoreForWindow(window, IID_PPV_ARGS(&properties));
  if (FAILED(result)) return result;
  const auto set = [&](REFPROPERTYKEY key, const std::wstring& value) {
    PROPVARIANT variant;
    HRESULT status = ::InitPropVariantFromString(value.c_str(), &variant);
    if (SUCCEEDED(status)) {
      status = properties->SetValue(key, variant);
      ::PropVariantClear(&variant);
    }
    return status;
  };
  // Pinning must resolve to the installed executable, never to a transient
  // playback icon or a command inherited from a launcher/installer.
  result = set(PKEY_AppUserModel_RelaunchCommand, L"\"" + executable + L"\"");
  if (FAILED(result)) return result;
  result = set(PKEY_AppUserModel_RelaunchIconResource, executable + L"," + std::to_wstring(palette));
  if (FAILED(result)) return result;
  result = set(PKEY_AppUserModel_RelaunchDisplayNameResource,
               L"@" + executable + L",-" + std::to_wstring(IDS_APP_TITLE));
  if (FAILED(result)) return result;
  result = set(PKEY_AppUserModel_ID, kAppUserModelId);
  return FAILED(result) ? result : properties->Commit();
}

// Leave other installations, custom artwork and user-created launch commands alone.
// Never create a desktop shortcut when the installer option was unchecked.
HRESULT UpdateShortcutIcon(const std::wstring& path, int palette) {
  if (palette < 0 || palette >= kPaletteCount) return E_INVALIDARG;
  const DWORD attributes = ::GetFileAttributesW(path.c_str());
  if (attributes == INVALID_FILE_ATTRIBUTES ||
      (attributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)))
    return S_FALSE;
  Microsoft::WRL::ComPtr<IShellLinkW> link;
  HRESULT result = ::CoCreateInstance(CLSID_ShellLink, nullptr,
                                      CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&link));
  if (FAILED(result)) return result;
  Microsoft::WRL::ComPtr<IPersistFile> file;
  result = link.As(&file);
  if (FAILED(result)) return result;
  result = file->Load(path.c_str(), STGM_READ);
  if (FAILED(result)) return result;

  const auto exe = ExecutablePath();
  std::vector<wchar_t> target(32768), icon(32768);
  int previous = 0;
  if (exe.empty() ||
      link->GetPath(target.data(), static_cast<int>(target.size()), nullptr,
                    SLGP_RAWPATH) != S_OK ||
      _wcsicmp(target.data(), exe.c_str()) != 0 ||
      FAILED(link->GetIconLocation(icon.data(), static_cast<int>(icon.size()), &previous)))
    return S_FALSE;

  // Explorer may retain the old artwork for the same (exe, index) after
  // upgrades. Give each static palette its own bundled icon cache key.
  constexpr const wchar_t* icons[kPaletteCount] = {
      L"tray.ico", L"tray_indigo.ico", L"tray_mint.ico",
      L"tray_violet.ico", L"tray_cherry.ico", L"tray_glacier.ico"};
  const auto assets = exe.substr(0, exe.find_last_of(L'\\') + 1) +
                      L"data\\flutter_assets\\assets\\";
  const auto desired = assets + icons[palette];
  const bool legacy = (!*icon.data() || _wcsicmp(icon.data(), exe.c_str()) == 0) &&
                      previous >= 0 && previous < kPaletteCount;
  if (!legacy) {
    if (previous != 0 || _wcsicmp(icon.data(), desired.c_str()) == 0)
      return S_FALSE;
    bool managed = false;
    for (const auto name : icons) {
      if (_wcsicmp(icon.data(), (assets + name).c_str()) == 0) managed = true;
    }
    if (!managed) return S_FALSE;
  }
  if (::GetFileAttributesW(desired.c_str()) == INVALID_FILE_ATTRIBUTES)
    return S_FALSE;
  result = link->SetIconLocation(desired.c_str(), 0);
  if (FAILED(result)) return result;
  result = file->Save(path.c_str(), TRUE);
  if (SUCCEEDED(result))
    ::SHChangeNotify(SHCNE_UPDATEITEM, SHCNF_PATHW, path.c_str(), nullptr);
  return result;
}

void SyncShortcutIcons(int palette) {
  const auto sync = [palette](REFKNOWNFOLDERID folder, const wchar_t* name) {
    PWSTR directory = nullptr;
    if (SUCCEEDED(::SHGetKnownFolderPath(folder, KF_FLAG_DONT_VERIFY, nullptr, &directory))) {
      UpdateShortcutIcon(std::wstring(directory) + name, palette);
    }
    ::CoTaskMemFree(directory);
  };
  sync(FOLDERID_Desktop, L"\\PaperPlay.lnk");
  sync(FOLDERID_Programs, L"\\PaperPlay\\PaperPlay.lnk");
}

void ClearWindowIdentity(HWND window) {
  if (!window) return;
  Microsoft::WRL::ComPtr<IPropertyStore> properties;
  if (FAILED(::SHGetPropertyStoreForWindow(window, IID_PPV_ARGS(&properties)))) return;
  const PROPVARIANT empty{};
  for (const auto& key : {PKEY_AppUserModel_ID, PKEY_AppUserModel_RelaunchCommand,
                         PKEY_AppUserModel_RelaunchIconResource,
                         PKEY_AppUserModel_RelaunchDisplayNameResource}) {
    properties->SetValue(key, empty);
  }
}
}  // namespace paperplay
