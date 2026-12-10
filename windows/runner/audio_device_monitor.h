#pragma once
#include <windows.h>
#include <mmdeviceapi.h>
#include <atomic>

// Notifications only enqueue a UI-thread message; never call Flutter from COM.
class AudioDeviceMonitor final : public IMMNotificationClient {
 public:
  static constexpr UINT kChanged = WM_APP + 73;
  explicit AudioDeviceMonitor(HWND window) : window_(window) {}
  bool Start() {
    if (FAILED(CoCreateInstance(__uuidof(MMDeviceEnumerator), nullptr, CLSCTX_ALL,
        IID_PPV_ARGS(&enumerator_)))) return false;
    return SUCCEEDED(enumerator_->RegisterEndpointNotificationCallback(this));
  }
  void Stop() {
    window_.store(nullptr);
    if (enumerator_) {
      enumerator_->UnregisterEndpointNotificationCallback(this);
      enumerator_->Release();
      enumerator_ = nullptr;
    }
  }
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID iid, void** out) override {
    if (!out) return E_POINTER;
    *out = nullptr;
    if (iid != __uuidof(IUnknown) && iid != __uuidof(IMMNotificationClient)) return E_NOINTERFACE;
    *out = static_cast<IMMNotificationClient*>(this); AddRef(); return S_OK;
  }
  ULONG STDMETHODCALLTYPE AddRef() override { return ++references_; }
  ULONG STDMETHODCALLTYPE Release() override {
    const auto remaining = --references_;
    if (!remaining) delete this;
    return remaining;
  }
  HRESULT STDMETHODCALLTYPE OnDefaultDeviceChanged(EDataFlow flow, ERole role, LPCWSTR) override {
    if (flow == eRender && (role == eConsole || role == eMultimedia)) Signal();
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE OnDeviceStateChanged(LPCWSTR id, DWORD) override {
    IMMDevice* device = nullptr;
    IMMEndpoint* endpoint = nullptr;
    EDataFlow flow = eAll;
    if (enumerator_ && SUCCEEDED(enumerator_->GetDevice(id, &device))) {
      if (SUCCEEDED(device->QueryInterface(IID_PPV_ARGS(&endpoint)))) {
        if (SUCCEEDED(endpoint->GetDataFlow(&flow)) && flow == eRender) Signal();
        endpoint->Release();
      }
      device->Release();
    }
    return S_OK;
  }
  HRESULT STDMETHODCALLTYPE OnDeviceAdded(LPCWSTR) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE OnDeviceRemoved(LPCWSTR) override { return S_OK; }
  HRESULT STDMETHODCALLTYPE OnPropertyValueChanged(LPCWSTR, const PROPERTYKEY) override { return S_OK; }
 private:
  void Signal() { if (auto window = window_.load()) PostMessage(window, kChanged, 0, 0); }
  std::atomic<ULONG> references_{1};
  std::atomic<HWND> window_;
  IMMDeviceEnumerator* enumerator_ = nullptr;
};
