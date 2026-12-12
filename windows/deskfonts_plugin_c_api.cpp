#include "include/deskfonts/desk_fonts_plugin_c_api.h"

#include <flutter/plugin_registrar_windows.h>

#include "desktop_font_channel.h"

void DeskFontsPluginCApiRegisterWithRegistrar(
    FlutterDesktopPluginRegistrarRef registrar) {
  auto* plugin_registrar =
      flutter::PluginRegistrarManager::GetInstance()
          ->GetRegistrar<flutter::PluginRegistrarWindows>(registrar);
  plugin_registrar->AddPlugin(
      std::make_unique<DesktopFontChannel>(plugin_registrar->messenger()));
}
