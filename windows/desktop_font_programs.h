#ifndef DESKFONTS_DESKTOP_FONT_PROGRAMS_H_
#define DESKFONTS_DESKTOP_FONT_PROGRAMS_H_

#include <cstdint>
#include <map>
#include <optional>
#include <string>
#include <vector>

/// Original tables for the selected face, independent of Flutter channel types.
struct DesktopFontFace {
  /// Family that DirectWrite actually selected.
  std::wstring family;

  /// Original table bytes keyed by big-endian OpenType tag.
  std::map<uint32_t, std::vector<uint8_t>> tables;
};

/// Enumerates installed DirectWrite families without loading their programs.
std::optional<std::vector<std::wstring>> DesktopFontFamilies();

/// Resolves an actual face or one fallback covering the entire UTF-16 cluster.
std::optional<DesktopFontFace> ResolveDesktopFont(
    const std::wstring& family, int weight, bool italic,
    const std::optional<std::wstring>& text);

#endif  // DESKFONTS_DESKTOP_FONT_PROGRAMS_H_
