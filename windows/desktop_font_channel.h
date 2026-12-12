#ifndef DESKFONTS_DESKTOP_FONT_CHANNEL_H_
#define DESKFONTS_DESKTOP_FONT_CHANNEL_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/plugin_registrar.h>
#include <windows.h>

#include <condition_variable>
#include <functional>
#include <memory>
#include <mutex>
#include <queue>
#include <thread>

/// Transfers DirectWrite font programs for one Flutter engine.
///
/// DirectWrite work runs on a worker thread. Its replies are posted back to a
/// message-only window owned by the platform thread, which is the only thread
/// allowed to answer Flutter method calls.
class DesktopFontChannel final : public flutter::Plugin {
 private:
  /// Guards [requests_], [replies_] and [stopping_].
  std::mutex mutex_;

  /// Wakes the worker when a request arrives or teardown starts.
  std::condition_variable ready_;

  /// DirectWrite lookups waiting for the worker thread.
  std::queue<std::function<void()>> requests_;

  /// Channel replies waiting for the platform thread.
  std::queue<std::function<void()>> replies_;

  /// Whether teardown has started; the worker then takes no new request.
  bool stopping_ = false;

  /// Message-only window receiving reply notifications on the platform thread.
  HWND window_ = nullptr;

  /// Method channel shared by the Dart client.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;

  /// Thread running DirectWrite lookups in arrival order.
  std::thread worker_;

 public:
  /// Registers the channel and starts the lookup thread.
  explicit DesktopFontChannel(flutter::BinaryMessenger* messenger);

  /// Stops the lookup thread without answering calls after the engine stops.
  ~DesktopFontChannel() override;

  /// Copying would duplicate the thread and the native window.
  DesktopFontChannel(const DesktopFontChannel&) = delete;

  /// Copying would duplicate the thread and the native window.
  DesktopFontChannel& operator=(const DesktopFontChannel&) = delete;

 private:
  /// Queues [request] for the worker thread.
  void Enqueue(std::function<void()> request);

  /// Queues [reply] for the platform thread and wakes its message loop.
  void Reply(std::function<void()> reply);

  /// Runs queued replies; called on the platform thread.
  void DeliverReplies();

  /// Processes requests until teardown.
  void Run();

  /// Dispatches reply notifications to the owning channel.
  static LRESULT CALLBACK WindowProc(HWND window, UINT message, WPARAM wparam, LPARAM lparam);
};

#endif  // DESKFONTS_DESKTOP_FONT_CHANNEL_H_
