import CoreText
import Foundation

/// One selected face's original tables, independent of Flutter channel types.
struct DesktopFontFace {
  /// Native family identity, used to reject unexpected primary substitution.
  let family: String

  /// Original tables from this face, including collection-selected outlines.
  let tables: [UInt32: Data]
}

/// Resolves activated fonts through Core Text without scanning font directories.
enum DesktopFontPrograms {
  /// Reconstructed SFNT budget shared with the Dart and HarfBuzz backends.
  private static let maximumFaceBytes = 64 * 1024 * 1024

  /// Includes both halves of a TrueType directory so malformed pairs still reach validation.
  private static let outlineTags = Set(
    [kCTFontTableGlyf, kCTFontTableLoca, kCTFontTableCFF, kCTFontTableCFF2].map { CTFontTableTag($0) }
  )

  /// Enumerates the current native family inventory without reading font data.
  static func families() -> [String]? {
    let names = CTFontManagerCopyAvailableFontFamilyNames() as? [String] ?? []
    guard names.count <= 65536,
      names.allSatisfy({ !$0.isEmpty && $0.utf16.count <= 256 })
    else { return nil }
    return names.sorted()
  }

  /// Finds an actual face or a candidate covering the complete supplied cluster.
  static func resolve(family: String, weight: Int, italic: Bool, text: String?, allowAlternateFallbacks: Bool) -> DesktopFontFace? {
    guard family.utf16.count <= 256, (100...900).contains(weight),
      text.map({ !$0.isEmpty && $0.utf16.count <= 128 }) ?? true
    else { return nil }
    let primary = matching(family: family, weight: weight, italic: italic)
    guard let text = text else {
      guard let font = primary,
        (CTFontCopyFamilyName(font) as String).caseInsensitiveCompare(family) == .orderedSame
      else { return nil }
      return read(font)
    }

    let base = primary ?? CTFontCreateWithName("Helvetica" as CFString, 16, nil)
    let candidate = CTFontCreateForString(base, text as CFString, CFRange(location: 0, length: text.utf16.count))
    let selected = CTFontCopyFamilyName(candidate) as String
    if let font = matching(family: selected, weight: weight, italic: italic), let face = read(font) {
      return face
    }

    guard allowAlternateFallbacks else { return nil }

    // Some system faces can render through Core Text but have no exportable outlines.
    // Keep the system's preference order and never scan all installed families.
    let cascade = CTFontCopyDefaultCascadeListForLanguages(base, nil) as? [CTFontDescriptor] ?? []
    var visited: Set<String> = [selected]
    let characters = Array(text.utf16)
    var glyphs = [CGGlyph](repeating: 0, count: characters.count)
    for descriptor in cascade {
      let fallback = CTFontCreateWithFontDescriptor(descriptor, 16, nil)
      let name = CTFontCopyFamilyName(fallback) as String
      guard visited.insert(name).inserted,
        let font = matching(family: name, weight: weight, italic: italic),
        CTFontGetGlyphsForCharacters(font, characters, &glyphs, characters.count),
        matchesStyle(font, weight: weight, italic: italic),
        let face = read(font)
      else { continue }
      return face
    }
    return nil
  }

  /// Rejects static substitutes before copying their tables. HarfBuzz verifies the final instance.
  private static func matchesStyle(_ font: CTFont, weight: Int, italic: Bool) -> Bool {
    guard let table = CTFontCopyTable(font, CTFontTableTag(kCTFontTableOS2), []),
      CFDataGetLength(table) >= 64
    else { return false }
    // OS/2.usWeightClass and fsSelection describe the face before synthetic styling.
    let bytes = table as Data
    let actualWeight = Int(bytes[4]) * 256 + Int(bytes[5])
    let actualItalic = bytes[63] & 1 != 0
    return (abs(actualWeight - weight) <= 1 && actualItalic == italic) || CTFontCopyVariationAxes(font) != nil
  }

  /// Checks the directory before copying potentially large system-only glyph data.
  private static func read(_ font: CTFont) -> DesktopFontFace? {
    guard let directory = CTFontCopyAvailableTables(font, []), CFArrayGetCount(directory) <= 256 else { return nil }
    // Core Text returns unboxed integer tags, not NSNumber objects.
    let tags = (0..<CFArrayGetCount(directory)).map {
      UInt32(truncatingIfNeeded: UInt(bitPattern: CFArrayGetValueAtIndex(directory, $0)))
    }
    // Avoid copying tens of MiB of hvgl data that cannot be used as standalone outlines.
    if tags.contains(0x6876676C) && outlineTags.isDisjoint(with: tags) { return nil }
    var tables: [UInt32: Data] = [:]
    var total = 12  // SFNT offset table.
    for tag in tags {
      // Repacking invalidates the DSIG signature. Skip it before copying.
      if tag == CTFontTableTag(kCTFontTableDSIG) { continue }
      guard let table = CTFontCopyTable(font, tag, []) else { return nil }
      let length = CFDataGetLength(table)
      guard length <= maximumFaceBytes else { return nil }
      total += 16 + ((length + 3) & ~3)
      guard total <= maximumFaceBytes else { return nil }
      tables[tag] = table as Data
    }
    return DesktopFontFace(family: CTFontCopyFamilyName(font) as String, tables: tables)
  }

  /// Selects native weight/slant; Dart verifies the actual program's instance.
  private static func matching(family: String, weight: Int, italic: Bool) -> CTFont? {
    let weights: [Int: Double] = [100: -0.8, 200: -0.6, 300: -0.4, 400: 0, 500: 0.23, 600: 0.3, 700: 0.4, 800: 0.56, 900: 0.62]
    let attributes: [CFString: Any] = [
      kCTFontFamilyNameAttribute: family,
      kCTFontTraitsAttribute: [
        kCTFontWeightTrait: weights[weight] ?? 0,
        kCTFontSymbolicTrait: italic ? CTFontSymbolicTraits.traitItalic.rawValue : 0,
      ],
    ]
    let descriptor = CTFontDescriptorCreateWithAttributes(attributes as CFDictionary)
    guard let matched = CTFontDescriptorCreateMatchingFontDescriptor(descriptor, Set([kCTFontFamilyNameAttribute as String]) as CFSet) else { return nil }
    return CTFontCreateWithFontDescriptor(matched, 16, nil)
  }
}
