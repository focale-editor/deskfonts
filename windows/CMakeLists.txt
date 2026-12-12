cmake_minimum_required(VERSION 3.14)
project(deskfonts LANGUAGES CXX)
cmake_policy(VERSION 3.14...3.25)

set(PLUGIN_NAME "deskfonts_plugin")

add_library(${PLUGIN_NAME} SHARED
  "include/deskfonts/desk_fonts_plugin_c_api.h"
  "deskfonts_plugin_c_api.cpp"
  "desktop_font_channel.cpp"
  "desktop_font_programs.cpp"
  "desktop_font_channel.h"
  "desktop_font_programs.h"
)
apply_standard_settings(${PLUGIN_NAME})
set_target_properties(${PLUGIN_NAME} PROPERTIES CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE
  FLUTTER_PLUGIN_IMPL NOMINMAX _WIN32_WINNT=0x0A00)
target_include_directories(${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(${PLUGIN_NAME} PRIVATE
  flutter flutter_wrapper_plugin dwrite)
set(deskfonts_bundled_libraries "" PARENT_SCOPE)
