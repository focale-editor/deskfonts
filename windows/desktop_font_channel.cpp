#include "desktop_font_channel.h"
#include "desktop_font_programs.h"

#include <flutter/standard_method_codec.h>
#include <utility>

namespace {
using flutter::EncodableList;
using flutter::EncodableMap;
using flutter::EncodableValue;

/// Private window message announcing queued channel replies.
constexpr UINT kReplyMessage = WM_APP + 0x0DF0;

/// Window class of the message-only reply window.
constexpr wchar_t kWindowClass[] = L"DeskFontsReplyWindow";

/// Decodes channel UTF-8 without accepting malformed Unicode.
std::wstring Wide(const std::string& value) {
  if (value.empty() || value.size() > 1024) return {};
  const int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
      static_cast<int>(value.size()), nullptr, 0);
  std::wstring result(size, L'\0');
  if (size > 0) MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, value.data(),
      static_cast<int>(value.size()), result.data(), size);
  return result;
}

/// Encodes native family identities for StandardMethodCodec.
std::string Utf8(const std::wstring& value) {
  const int size = WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, value.data(),
      static_cast<int>(value.size()), nullptr, 0, nullptr, nullptr);
  std::string result(size, '\0');
  if (size > 0) WideCharToMultiByte(CP_UTF8, WC_ERR_INVALID_CHARS, value.data(),
      static_cast<int>(value.size()), result.data(), size, nullptr, nullptr);
  return result;
}

/// Retrieves a typed method argument without converting a mismatched value.
template <typename T>
const T* Argument(const EncodableMap& arguments, const char* key) {
  const auto entry = arguments.find(EncodableValue(key));
  return entry == arguments.end() ? nullptr : std::get_if<T>(&entry->second);
}

/// Returns the plugin module, so the window class never outlives its procedure.
HINSTANCE PluginModule() {
  HMODULE module = nullptr;
  GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
      reinterpret_cast<LPCWSTR>(&PluginModule), &module);
  return module;
}
}  // namespace

DesktopFontChannel::DesktopFontChannel(flutter::BinaryMessenger* messenger)
    : channel_(std::make_unique<flutter::MethodChannel<EncodableValue>>(
          messenger, "app.focaleeditor/deskfonts", &flutter::StandardMethodCodec::GetInstance())) {
  WNDCLASSEXW window_class{};
  window_class.cbSize = sizeof(window_class);
  window_class.lpfnWndProc = &DesktopFontChannel::WindowProc;
  window_class.hInstance = PluginModule();
  window_class.lpszClassName = kWindowClass;
  // A second engine finds the class already registered by the first one.
  RegisterClassExW(&window_class);
  window_ = CreateWindowExW(0, kWindowClass, L"", 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr,
      window_class.hInstance, nullptr);
  if (window_) SetWindowLongPtrW(window_, GWLP_USERDATA, reinterpret_cast<LONG_PTR>(this));
  worker_ = std::thread(&DesktopFontChannel::Run, this);

  channel_->SetMethodCallHandler([this](const auto& call, auto reply) {
    std::shared_ptr<flutter::MethodResult<EncodableValue>> result = std::move(reply);
    if (!window_) {
      result->Error("font_discovery_failed", "Unable to create the DirectWrite reply window");
      return;
    }
    if (call.method_name() == "families") {
      Enqueue([this, result]() {
        const auto names = DesktopFontFamilies();
        if (!names) {
          Reply([result]() { result->Error("font_discovery_failed", "Unable to enumerate DirectWrite families"); });
          return;
        }
        EncodableList values;
        for (const auto& name : *names) values.emplace_back(Utf8(name));
        Reply([result, values = std::move(values)]() { result->Success(EncodableValue(values)); });
      });
      return;
    }
    if (call.method_name() != "resolve") {
      result->NotImplemented();
      return;
    }
    const auto* arguments = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr;
    const auto* family = arguments ? Argument<std::string>(*arguments, "family") : nullptr;
    const auto* weight = arguments ? Argument<int32_t>(*arguments, "weight") : nullptr;
    const auto* italic = arguments ? Argument<bool>(*arguments, "italic") : nullptr;
    if (!family || !weight || !italic) {
      result->Error("invalid_font_request", "Invalid font request");
      return;
    }
    const auto* text = Argument<std::string>(*arguments, "text");
    Enqueue([this, family = Wide(*family), weight = *weight, italic = *italic,
        text = text ? std::optional<std::wstring>(Wide(*text)) : std::nullopt, result]() {
      const auto face = ResolveDesktopFont(family, weight, italic, text);
      if (!face) {
        Reply([result]() { result->Success(); });
        return;
      }
      EncodableMap tables;
      for (const auto& table : face->tables) {
        tables.emplace(EncodableValue(int64_t(table.first)), EncodableValue(table.second));
      }
      EncodableValue value(EncodableMap{
          {EncodableValue("family"), EncodableValue(Utf8(face->family))},
          {EncodableValue("tables"), EncodableValue(std::move(tables))},
      });
      Reply([result, value = std::move(value)]() { result->Success(value); });
    });
  });
}

DesktopFontChannel::~DesktopFontChannel() {
  channel_->SetMethodCallHandler(nullptr);
  {
    std::lock_guard<std::mutex> lock(mutex_);
    stopping_ = true;
    std::queue<std::function<void()>>().swap(requests_);
  }
  ready_.notify_one();
  worker_.join();
  // Unanswered results are released here, on the platform thread.
  std::queue<std::function<void()>>().swap(replies_);
  if (window_) {
    SetWindowLongPtrW(window_, GWLP_USERDATA, 0);
    DestroyWindow(window_);
  }
}

void DesktopFontChannel::Enqueue(std::function<void()> request) {
  {
    std::lock_guard<std::mutex> lock(mutex_);
    requests_.push(std::move(request));
  }
  ready_.notify_one();
}

void DesktopFontChannel::Reply(std::function<void()> reply) {
  {
    // Queued even during teardown: the destructor then releases the reply on
    // the platform thread, never on the worker.
    std::lock_guard<std::mutex> lock(mutex_);
    replies_.push(std::move(reply));
  }
  PostMessageW(window_, kReplyMessage, 0, 0);
}

void DesktopFontChannel::DeliverReplies() {
  std::queue<std::function<void()>> replies;
  {
    std::lock_guard<std::mutex> lock(mutex_);
    std::swap(replies, replies_);
  }
  while (!replies.empty()) {
    replies.front()();
    replies.pop();
  }
}

void DesktopFontChannel::Run() {
  for (;;) {
    std::function<void()> request;
    {
      std::unique_lock<std::mutex> lock(mutex_);
      ready_.wait(lock, [this] { return stopping_ || !requests_.empty(); });
      if (stopping_) return;
      request = std::move(requests_.front());
      requests_.pop();
    }
    request();
  }
}

LRESULT CALLBACK DesktopFontChannel::WindowProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == kReplyMessage) {
    auto* channel = reinterpret_cast<DesktopFontChannel*>(GetWindowLongPtrW(window, GWLP_USERDATA));
    if (channel) channel->DeliverReplies();
    return 0;
  }
  return DefWindowProcW(window, message, wparam, lparam);
}
