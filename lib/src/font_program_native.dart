import 'dart:io';
import 'dart:typed_data';

import 'package:deskfonts/src/sfnt_font_program.dart';

/// Reads at most one bounded source file, even if it grows during the read.
Future<Uint8List?> readFontProgramPath(String? path) async {
  if (path == null) {
    return null;
  }
  final RandomAccessFile file = await File(path).open();
  try {
    final int length = await file.length();
    if (length > SfntFontProgram.maximumSourceBytes) {
      throw const FormatException('Font source exceeds the byte limit.');
    }
    final Uint8List bytes = await file.read(length);
    if (bytes.length != length || await file.length() != length) {
      throw const FormatException('Font source changed during reading.');
    }
    return bytes;
  } finally {
    await file.close();
  }
}
