import 'dart:io';

import 'package:deskfonts/src/font_program_native.dart';
import 'package:deskfonts/src/installed_font_face.dart';
import 'package:deskfonts/src/sfnt_font_program.dart';
import 'package:flutter/services.dart';
import 'package:textshaperlib/textshaperlib.dart';

/// Queries Core Text or DirectWrite without exposing native pointers or paths.
final class _ChannelFonts implements FontBackend {
  /// Plugin channel registered separately on each Flutter engine.
  static const MethodChannel channel = MethodChannel('app.focaleeditor/deskfonts');

  @override
  Future<List<String>> families() async {
    final List<String>? names = await channel.invokeListMethod<String>('families');
    if (names == null || names.length > DeskFonts.maximumFamilies || names.any((name) => name.isEmpty || name.length > 256)) {
      throw const FormatException('Invalid system font inventory');
    }
    return names.toSet().toList()..sort();
  }

  @override
  Future<Uint8List?> read(FontFaceRequest request, {String? text, required bool allowAlternateFallbacks}) async {
    final Map<Object?, Object?>? result = await channel.invokeMapMethod<Object?, Object?>('resolve', {
      'family': request.family,
      'weight': request.weight,
      'italic': request.italic,
      'text': ?text,
      if (text != null && !allowAlternateFallbacks) 'allowAlternateFallbacks': false,
    });
    if (result == null) {
      return null;
    }
    final Object? family = result['family'];
    final Object? values = result['tables'];
    if (family is! String || family.isEmpty || family.length > 256 || values is! Map || values.length > SfntFontProgram.maximumTables) {
      throw const FormatException('Invalid system font response');
    }
    if (text == null && family.toLowerCase() != request.family.trim().toLowerCase()) {
      return null;
    }
    final Map<int, Uint8List> tables = {};
    for (final MapEntry<Object?, Object?> entry in values.entries) {
      if (entry.key is! int || entry.value is! Uint8List) {
        throw const FormatException('Invalid system font table');
      }
      tables[entry.key! as int] = entry.value! as Uint8List;
    }
    return SfntFontProgram.fromSystemTables(tables);
  }
}

/// Backend shared by the pure Dart Linux implementation and native channels.
abstract interface class FontBackend {
  /// Lists installed typographic family names.
  Future<List<String>> families();

  /// Returns a candidate face, allowing fallback for [text].
  Future<Uint8List?> read(FontFaceRequest request, {String? text, required bool allowAlternateFallbacks});
}

/// Plugin backend selected at engine registration, internal to this package.
FontBackend fontBackend = _ChannelFonts();

/// Discovers installed families and verifies original fonts with HarfBuzz.
final class DeskFonts {
  /// Largest family inventory accepted from the system font manager.
  static const int maximumFamilies = 65536;

  /// Requests currently being resolved on this client.
  final Map<(FontFaceRequest, String?), Future<Uint8List?>> _pending = {};

  /// Creates a client with independent in-flight request coalescing.
  DeskFonts({this.allowAlternateFallbacks = true});

  /// Whether to try another family if the native fallback has no usable outlines.
  ///
  /// On macOS, set this to false when matching the font chosen by the system
  /// matters more than obtaining an exportable substitute. Exact requests
  /// without text never substitute a family.
  final bool allowAlternateFallbacks;

  /// Extracts a standalone outline program from an already selected system file.
  ///
  /// Use this if the host has its own font catalogue and collection index.
  /// A missing path or a bitmap-only face returns null. Malformed fonts and
  /// files exceeding the source limit throw [FormatException].
  static Future<Uint8List?> readFile(String? path, {int faceIndex = 0}) async {
    final Uint8List? bytes = await readFontProgramPath(path);
    if (bytes == null) {
      return null;
    }
    return SfntFontProgram.fromSystemTables(SfntFontProgram.readTables(bytes, faceIndex: faceIndex));
  }

  /// Lists families without reading font programs.
  Future<List<String>> families() async {
    _checkPlatform();
    return List.unmodifiable(await fontBackend.families());
  }

  /// Reads a standalone SFNT or returns null if no compatible face is available.
  ///
  /// Bitmap-only faces and macOS faces with only `hvgl` glyphs cannot supply
  /// standalone outlines. An exact lookup never substitutes another family.
  ///
  /// A malformed font still throws a [FormatException].
  ///
  /// With [text], the system may choose a fallback family. The original
  /// weight, slant and complete coverage are checked before returning bytes.
  Future<Uint8List?> read(String family, {int weight = 400, bool italic = false, String? text}) {
    _checkPlatform();
    if (family.trim().isEmpty || family.length > 256 || family.contains('\u0000')) {
      throw ArgumentError.value(family, 'family');
    }
    if (weight < 100 || weight > 900 || weight % 100 != 0) {
      throw ArgumentError.value(weight, 'weight', 'Use a multiple of 100 between 100 and 900');
    }
    if (text != null && (text.isEmpty || text.length > 128 || text.contains('\u0000'))) {
      throw ArgumentError.value(text, 'text');
    }
    final FontFaceRequest request = (family: family.trim(), weight: weight, italic: italic);
    final (FontFaceRequest, String?) key = (request, text);
    return _pending.putIfAbsent(
      key,
      () => _resolve(request, text).whenComplete(() {
        _pending.remove(key);
      }),
    );
  }

  /// Rejects substitutions without caching stale installation decisions.
  Future<Uint8List?> _resolve(FontFaceRequest request, String? text) async {
    final Uint8List? source = await fontBackend.read(request, text: text, allowAlternateFallbacks: allowAlternateFallbacks);
    if (source == null) {
      return null;
    }
    await TextShaperLib.initialize();
    final ShapedText shaped;
    try {
      shaped = TextShaperLib.shape(font: source, text: text ?? '', fontSize: 16, variations: {'wght': request.weight.toDouble()}, outlines: false);
    } on TextShapingException catch (error) {
      if (error.code == 'font') {
        throw const FormatException('Invalid OpenType font program.');
      }
      rethrow;
    }
    if ((shaped.weight - request.weight).abs() > 1 || shaped.italic != request.italic || (text != null && (shaped.glyphs.isEmpty || shaped.glyphs.any((glyph) => glyph.id == 0)))) {
      return null;
    }
    return source.asUnmodifiableView();
  }

  /// Guards platforms without a system font backend.
  static void _checkPlatform() {
    if (!Platform.isLinux && !Platform.isMacOS && !Platform.isWindows) {
      throw UnsupportedError('DeskFonts requires a desktop host.');
    }
  }
}
