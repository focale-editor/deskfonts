import 'dart:typed_data';

/// Identifies an actual font face independently from synthetic character effects.
typedef FontFaceRequest = ({String family, int weight, bool italic});

/// Exact system metadata returned by Fontconfig.
final class InstalledFontFace {
  /// Typographic family understood by Flutter's system font resolver.
  final String family;

  /// PostScript face name reported by Fontconfig.
  final String postScriptName;

  /// CSS weight advertised by this specific static face.
  final int weight;

  /// Whether the face itself is italic or oblique, not synthetically slanted.
  final bool italic;

  /// Encoded printable Unicode scalars actually provided by this face.
  final Uint32List codePoints;

  /// Verified local face path used only for bounded metadata discovery.
  final String? filePath;

  /// Face index inside a font collection; zero for standalone fonts.
  final int collectionIndex;

  /// Creates immutable metadata for one verified system face.
  InstalledFontFace({
    required this.family,
    required this.postScriptName,
    required this.weight,
    required this.italic,
    required List<int> codePoints,
    this.filePath,
    this.collectionIndex = 0,
  }) : codePoints = _normalized(codePoints);

  /// Whether exporting this face preserves the requested family and styling.
  bool matches(FontFaceRequest request) => family.toLowerCase() == request.family.trim().toLowerCase() && weight == request.weight && italic == request.italic;

  /// Tests coverage by binary search, without allocating a set per query.
  bool contains(int scalar) {
    int low = 0;
    int high = codePoints.length;
    while (low < high) {
      final int middle = (low + high) ~/ 2;
      if (codePoints[middle] < scalar) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low < codePoints.length && codePoints[low] == scalar;
  }

  /// Keeps a face below 256 KiB of coverage storage with immutable sorted values.
  static Uint32List _normalized(List<int> source) {
    if (source.length > 65536 || source.any((scalar) => scalar < 0 || scalar > 0x10ffff)) {
      throw ArgumentError('Invalid font coverage.');
    }
    return (Uint32List.fromList(source)..sort()).asUnmodifiableView();
  }
}
