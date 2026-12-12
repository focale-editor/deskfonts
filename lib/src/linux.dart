import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:deskfonts/src/desk_fonts.dart';
import 'package:deskfonts/src/fontconfig_metadata.dart';
import 'package:deskfonts/src/installed_font_face.dart';

/// Uses the system Fontconfig tools without loading a native plugin.
final class DeskFontsLinux implements FontBackend {
  /// Installs Fontconfig when Flutter starts the desktop engine.
  static void registerWith() => fontBackend = DeskFontsLinux();

  @override
  Future<List<String>> families() async {
    final String output = await _query('fc-list', [r'--format=%{family[0]}\n']);
    final Set<String> names = output.split('\n').map((name) => name.trim()).where((name) => name.isNotEmpty).toSet();
    if (names.length > DeskFonts.maximumFamilies || names.any((name) => name.length > 256)) {
      throw const FormatException('Invalid Fontconfig family list');
    }
    return names.toList()..sort();
  }

  @override
  Future<Uint8List?> read(FontFaceRequest request, {String? text, required bool allowAlternateFallbacks}) async {
    final InstalledFontFace? face = text == null ? await _lookupInstalledFont(request) : await _lookupFallbackFont(request, text);
    if (face == null || (text == null && !face.matches(request))) {
      return null;
    }
    return DeskFonts.readFile(face.filePath, faceIndex: face.collectionIndex);
  }
}

/// Queries only the requested face, avoiding enumeration of every installed font.
Future<InstalledFontFace?> _lookupInstalledFont(FontFaceRequest request) {
  final String pattern = '${FontconfigMetadata.escape(request.family)}:weight=${FontconfigMetadata.weights[request.weight] ?? 80}:slant=${request.italic ? 100 : 0}';
  return _match(pattern, family: request.family);
}

/// Resolves a Linux fallback candidate for a complete unresolved text cluster.
///
/// The caller must verify shaping against the compositor: its font manager may
/// use a different family preference or fallback policy from Fontconfig's match.
Future<InstalledFontFace?> _lookupFallbackFont(FontFaceRequest request, String text) async {
  if (text.isEmpty || text.length > 128) {
    return null;
  }
  final String charset = text.runes.map((scalar) => scalar.toRadixString(16)).join(' ');
  final InstalledFontFace? face = await _match(':weight=${FontconfigMetadata.weights[request.weight] ?? 80}:slant=${request.italic ? 100 : 0}:charset=$charset');
  return face != null && face.weight == request.weight && face.italic == request.italic && text.runes.every(face.contains) ? face : null;
}

/// Shares bounded, timed Fontconfig queries between exact faces and fallbacks.
Future<InstalledFontFace?> _match(String pattern, {String? family}) async {
  final String result = await _query('fc-match', ['--format=%{family}\n%{postscriptname}\n%{weight}\n%{slant}\n%{charset}\n%{file}\n%{index}\n%{outline}', '--', pattern]);
  final List<String> lines = result.split('\n');
  // Fontconfig can also select a raster-only PCF or BDF file.
  if (lines.length != 8 || lines[7].toLowerCase() == 'false') {
    return null;
  }
  final int? index = FontconfigMetadata.collectionIndex(lines[6]);
  if (index == null || lines[5].isEmpty) {
    return null;
  }
  return FontconfigMetadata.parse(lines.take(5).join('\n'), family: family, filePath: lines[5], collectionIndex: index);
}

/// Bounds subprocess output, lifetime and diagnostics.
Future<String> _query(String tool, List<String> args) async {
  final Process process = await Process.start(tool, args);
  bool timedOut = false;
  final Timer timeout = Timer(const Duration(seconds: 5), () {
    timedOut = true;
    process.kill(ProcessSignal.sigkill);
  });
  try {
    final (int code, String? result, _) = await (process.exitCode, _readOutput(process), process.stderr.drain<void>()).wait;
    if (timedOut) {
      throw TimeoutException('Fontconfig query timed out.');
    }
    if (result == null) {
      throw const FormatException('Fontconfig response exceeds one MiB.');
    }
    if (code != 0) {
      throw ProcessException(tool, args, 'Fontconfig query failed', code);
    }
    return result;
  } finally {
    timeout.cancel();
  }
}

/// Stops an unexpectedly large system response before allocating a giant string.
Future<String?> _readOutput(Process process) async {
  final BytesBuilder bytes = BytesBuilder(copy: false);
  bool overflow = false;
  await for (final List<int> chunk in process.stdout) {
    if (overflow || bytes.length + chunk.length > 1024 * 1024) {
      overflow = true;
      process.kill();
      continue;
    }
    bytes.add(chunk);
  }
  return overflow ? null : utf8.decode(bytes.takeBytes());
}
