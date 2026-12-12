import 'dart:io';
import 'dart:typed_data';

import 'package:deskfonts/deskfonts.dart';
import 'package:deskfonts/src/fontconfig_metadata.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:textshaperlib/textshaperlib.dart';

/// Exercises the separate source and reconstructed face budgets.
void main() {
  test('accepts a source at 128 MiB but rejects one additional byte', () {
    const int limit = 128 * 1024 * 1024;
    expect(SfntFontProgram.maximumSourceBytes, limit);
    final Uint8List source = Uint8List(limit + 1);
    // One small face in a large collection. Table offsets are file-relative.
    ByteData.sublistView(source)
      ..setUint32(0, 0x74746366)
      ..setUint32(4, 0x10000)
      ..setUint32(8, 1)
      ..setUint32(12, 16)
      ..setUint32(16, 0x10000)
      ..setUint16(20, 1)
      ..setUint32(28, 0x68656164)
      ..setUint32(36, limit - 54)
      ..setUint32(40, 54);
    expect(SfntFontProgram.readTables(Uint8List.sublistView(source, 0, limit))[0x68656164], hasLength(54));
    expect(() => SfntFontProgram.readTables(source), throwsFormatException);
  });

  test('a source over budget is rejected before reading its contents', () async {
    final Directory directory = await Directory.systemTemp.createTemp('deskfonts-test-');
    addTearDown(() => directory.delete(recursive: true));
    final File file = File('${directory.path}/oversize.ttc');
    final RandomAccessFile handle = await file.open(mode: FileMode.write);
    try {
      await handle.truncate(SfntFontProgram.maximumSourceBytes + 1);
    } finally {
      await handle.close();
    }
    await expectLater(DeskFonts.readFile(file.path), throwsFormatException);
  });

  test('the reconstructed size includes directory records and four-byte padding', () {
    const int limit = 64 * 1024 * 1024;
    expect(SfntFontProgram.maximumBytes, limit);
    expect(SfntFontProgram.maximumBytes, TextShaperLib.maximumFontBytes);
    const int header = 12 + 2 * 16 + 56;
    final Uint8List data = Uint8List(limit - header + 1);
    final Map<int, Uint8List> tables = {0x68656164: Uint8List(54), 0x43464620: data};
    expect(() => SfntFontProgram.fromTables(tables), throwsFormatException);
    tables[0x43464620] = Uint8List.sublistView(data, 0, data.length - 2);
    expect(SfntFontProgram.fromTables(tables), hasLength(limit));
  });

  test('Fontconfig named instances retain the underlying collection face', () {
    expect(FontconfigMetadata.collectionIndex('2'), 2);
    expect(FontconfigMetadata.collectionIndex('196610'), 2);
    expect(FontconfigMetadata.collectionIndex('262144'), 0);
    expect(FontconfigMetadata.collectionIndex('-1'), isNull);
    expect(FontconfigMetadata.collectionIndex('2147483648'), isNull);
    expect(FontconfigMetadata.collectionIndex('bad'), isNull);
  });
}
