#ifndef RUNNER_SHELL_IDENTITY_H_
#define RUNNER_SHELL_IDENTITY_H_
#include <windows.h>
#include <string>

namespace paperplay {
// Shared with installer.iss. Never include a version or installation path.
inline constexpr wchar_t kAppUserModelId[] = L"QianYuan1437.PaperPlay";
std::wstring ExecutablePath();
HRESULT SetProcessIdentity();
inline constexpr int kPaletteCount = 6;
HRESULT SetWindowIdentity(HWND window, int palette = 0);
HRESULT UpdateShortcutIcon(const std::wstring& path, int palette);
void SyncShortcutIcons(int palette);
void ClearWindowIdentity(HWND window);
}  // namespace paperplay
#endif
