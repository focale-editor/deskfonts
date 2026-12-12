import 'package:deskfonts/src/installed_font_face.dart';

/// Parses bounded Fontconfig output without inferring styles from font names.
abstract final class FontconfigMetadata {
  /// CSS weights mapped to the corresponding documented Fontconfig constants.
  static const Map<int, int> weights = {100: 0, 200: 40, 300: 50, 400: 80, 500: 100, 600: 180, 700: 200, 800: 205, 900: 210};

  /// Extracts the SFNT face from a FreeType index returned by Fontconfig.
  ///
  /// The high bits identify a named variation, not another TTC face. The
  /// shaping step selects the requested weight and verifies the actual style.
  static int? collectionIndex(String value) {
    final int? index = int.tryParse(value);
    return index == null || index < 0 || index > 0x7fffffff ? null : index & 0xffff;
  }

  /// Rejects substitution, variable ranges and malformed coverage metadata.
  static InstalledFontFace? parse(String output, {String? family, String? filePath, int collectionIndex = 0}) {
    if (output.length > 1024 * 1024) {
      return null;
    }
    final List<String> lines = output.trim().split('\n');
    if (lines.length != 5) {
      return null;
    }
    final List<String> families = lines[0].split(',').map((name) => name.trim()).toList();
    final String? exactFamily = family == null ? families.first : families.where((name) => name.toLowerCase() == family.trim().toLowerCase()).firstOrNull;
    final String name = lines[1].trim();
    final int? fontconfigWeight = int.tryParse(lines[2]);
    final int? weight = weights.entries.where((entry) => entry.value == fontconfigWeight).firstOrNull?.key;
    final int? slant = int.tryParse(lines[3]);
    if (exactFamily == null || exactFamily.isEmpty || exactFamily.length > 256 || name.isEmpty || name.length > 256 || name.contains(',') || weight == null || !const {0, 100, 110}.contains(slant)) {
      return null;
    }
    final Set<int> scalars = {};
    for (final String range in lines[4].split(RegExp(r'\s+'))) {
      final List<String> ends = range.split('-');
      if (ends.isEmpty || ends.length > 2) {
        return null;
      }
      final int? start = int.tryParse(ends.first, radix: 16);
      final int? end = int.tryParse(ends.last, radix: 16);
      if (start == null || end == null || start < 0 || end < start || end > 0x10ffff || end - start > 65536) {
        return null;
      }
      for (int scalar = start; scalar <= end; scalar++) {
        if (scalar >= 0x20 && !(scalar >= 0x7f && scalar <= 0x9f) && !(scalar >= 0xd800 && scalar <= 0xdfff)) {
          scalars.add(scalar);
        }
        if (scalars.length > 65536) {
          return null;
        }
      }
    }
    return InstalledFontFace(family: exactFamily, postScriptName: name, weight: weight, italic: slant != 0, codePoints: scalars.toList()..sort(), filePath: filePath, collectionIndex: collectionIndex);
  }

  /// Escapes Fontconfig pattern punctuation instead of injecting a new property.
  static String escape(String value) => value.replaceAllMapped(RegExp(r'[\\,:=\-]'), (match) => '\\${match[0]}');
}
