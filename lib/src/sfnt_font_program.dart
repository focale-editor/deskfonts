import 'dart:typed_data';

import 'package:textshaperlib/textshaperlib.dart';

/// Repackages one selected system face without changing any glyph tables.
abstract final class SfntFontProgram {
  /// Largest complete input file, which may contain several faces.
  static const int maximumSourceBytes = 128 * 1024 * 1024;

  /// Largest reconstructed face, including the directory and table padding.
  static const int maximumBytes = TextShaperLib.maximumFontBytes;

  /// Bounds table enumeration before allocating a directory or native response.
  static const int maximumTables = 256;

  /// Selects one standalone or collection face from a bounded font file.
  static Uint8List extract(Uint8List source, {int faceIndex = 0}) => fromTables(readTables(source, faceIndex: faceIndex));

  /// Borrows bounded read-only table slices for metadata inspection or extraction.
  ///
  /// The caller retains ownership of [source]; this method never changes bytes
  /// or replaces missing tables. Collection offsets remain file-relative.
  static Map<int, Uint8List> readTables(Uint8List source, {int faceIndex = 0}) {
    final ByteData data = ByteData.sublistView(source);
    int offset = 0;
    if (source.length < 12 || source.length > maximumSourceBytes || faceIndex < 0) {
      throw const FormatException('Invalid font program extent');
    }
    if (data.getUint32(0) == 0x74746366) {
      final int count = data.getUint32(8);
      if (faceIndex >= count || count > (source.length - 12) ~/ 4) {
        throw const FormatException('Invalid font collection index');
      }
      offset = data.getUint32(12 + faceIndex * 4);
    } else if (faceIndex != 0) {
      throw const FormatException('A standalone font has only one face');
    }
    if (offset > source.length - 12 || !const {0x00010000, 0x4f54544f, 0x74727565}.contains(data.getUint32(offset))) {
      throw const FormatException('Unsupported font container');
    }
    final int count = data.getUint16(offset + 4);
    if (count == 0 || count > maximumTables || count > (source.length - offset - 12) ~/ 16) {
      throw const FormatException('Invalid font table directory');
    }
    final Map<int, Uint8List> tables = {};
    for (int index = 0; index < count; index++) {
      final int record = offset + 12 + index * 16;
      final int tag = data.getUint32(record);
      final int start = data.getUint32(record + 8);
      final int length = data.getUint32(record + 12);
      if (tables.containsKey(tag) || start > source.length || length > source.length - start) {
        throw const FormatException('Invalid or repeated font table');
      }
      tables[tag] = Uint8List.sublistView(source, start, start + length).asUnmodifiableView();
    }
    return Map.unmodifiable(tables);
  }

  /// Reconstructs an installed face, returning null for unsupported glyph formats.
  ///
  /// Bitmap strikes and Apple `hvgl` data may coexist with standard outlines.
  /// A partial TrueType directory still indicates a malformed font.
  /// Use [fromTables] when the caller requires a standalone outline program.
  static Uint8List? fromSystemTables(Map<int, Uint8List> source) {
    final List<int> tags = _validatedTags(source);
    return _hasUnsupportedGlyphsOnly(source) ? null : _pack(source, tags);
  }

  /// Recognizes system glyph data without an exportable TrueType or CFF program.
  static bool _hasUnsupportedGlyphsOnly(Map<int, Uint8List> source) {
    // glyf, loca, CFF and CFF2 all indicate an outline program.
    if (source.containsKey(0x676c7966) || source.containsKey(0x6c6f6361) || source.containsKey(0x43464620) || source.containsKey(0x43464632)) {
      return false;
    }
    final Uint8List? header = source[0x68656164] ?? source[0x62686564]; // head or bhed
    if (header == null || header.length < 54) {
      return false;
    }

    // Some Core Text faces store their glyphs exclusively in hvgl.
    if (source.containsKey(0x68656164) && (source[0x6876676c]?.length ?? 0) >= 4) {
      return true;
    }

    /// Requires both the data version and the location header for a strike.
    bool hasPair(int data, int locations) => (source[data]?.length ?? 0) >= 4 && (source[locations]?.length ?? 0) >= 8;
    return hasPair(0x62646174, 0x626c6f63) || // bdat, bloc
        hasPair(0x45424454, 0x45424c43) || // EBDT, EBLC
        hasPair(0x43424454, 0x43424c43); // CBDT, CBLC
  }

  /// Builds a valid, padded SFNT with recalculated checksums for one face.
  ///
  /// Core Text and DirectWrite expose the selected collection face's original
  /// tables. Signatures are discarded because the enclosing container changes.
  static Uint8List fromTables(Map<int, Uint8List> source) => _pack(source, _validatedTags(source));

  /// Validates the directory before classifying a face or allocating its bytes.
  static List<int> _validatedTags(Map<int, Uint8List> source) {
    final int count = source.length - (source.containsKey(0x44534947) ? 1 : 0);
    if (count == 0 || count > maximumTables) {
      throw const FormatException('Invalid font table inventory');
    }
    final List<int> tags = source.keys.where((tag) => tag != 0x44534947).toList()..sort();
    if (tags.any((tag) => tag < 0 || tag > 0xffffffff)) {
      throw const FormatException('Invalid font table inventory');
    }
    return tags;
  }

  /// Writes the selected outline tables in tag order and repairs checksums.
  static Uint8List _pack(Map<int, Uint8List> source, List<int> tags) {
    final bool cff = source.containsKey(0x43464620) || source.containsKey(0x43464632);
    if (!source.containsKey(0x68656164) || (source[0x68656164]?.length ?? 0) < 12 || (!cff && (!source.containsKey(0x676c7966) || !source.containsKey(0x6c6f6361)))) {
      throw const FormatException('The selected face has no standalone outlines');
    }
    final int size = 12 + tags.length * 16 + tags.fold<int>(0, (total, tag) => total + ((source[tag]!.length + 3) & ~3));
    if (size > maximumBytes) {
      throw const FormatException('Font program exceeds the byte limit');
    }
    final Uint8List bytes = Uint8List(size);
    final ByteData data = ByteData.sublistView(bytes);
    int power = 1;
    int selector = 0;
    while (power * 2 <= tags.length) {
      power *= 2;
      selector++;
    }
    data
      ..setUint32(0, cff ? 0x4f54544f : 0x00010000)
      ..setUint16(4, tags.length)
      ..setUint16(6, power * 16)
      ..setUint16(8, selector)
      ..setUint16(10, tags.length * 16 - power * 16);
    int offset = 12 + tags.length * 16;
    int head = 0;
    for (int index = 0; index < tags.length; index++) {
      final int tag = tags[index];
      final Uint8List table = source[tag]!;
      final int padded = (table.length + 3) & ~3;
      bytes.setRange(offset, offset + table.length, table);
      if (tag == 0x68656164) {
        head = offset;
        data.setUint32(head + 8, 0);
      }
      final int record = 12 + index * 16;
      data
        ..setUint32(record, tag)
        ..setUint32(record + 4, _checksum(data, offset, padded))
        ..setUint32(record + 8, offset)
        ..setUint32(record + 12, table.length);
      offset += padded;
    }
    data.setUint32(head + 8, (0xb1b0afba - _checksum(data, 0, size)) & 0xffffffff);
    return bytes.asUnmodifiableView();
  }

  /// Sums padded big-endian words using OpenType's unsigned checksum rule.
  static int _checksum(ByteData data, int offset, int length) {
    int sum = 0;
    for (int index = offset; index < offset + length; index += 4) {
      sum = (sum + data.getUint32(index)) & 0xffffffff;
    }
    return sum;
  }
}
