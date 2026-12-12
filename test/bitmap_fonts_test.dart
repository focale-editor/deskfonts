import 'package:deskfonts/deskfonts.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Verifies behavior at the plugin boundary and in the strict SFNT API.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const MethodChannel channel = MethodChannel('app.focaleeditor/deskfonts');

  /// Returns a native response for a single face, without a platform dependency.
  void installFace(Map<int, Uint8List> tables) {
    final TestDefaultBinaryMessenger messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => {'family': 'Sample', 'tables': tables});
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  test('bitmap-only faces are unavailable to the desktop client', () async {
    for (final (int header, int data, int locations) in const [
      (0x62686564, 0x62646174, 0x626c6f63), // Apple bhed, bdat, bloc
      (0x68656164, 0x45424454, 0x45424c43), // OpenType EBDT, EBLC
      (0x68656164, 0x43424454, 0x43424c43), // OpenType CBDT, CBLC
    ]) {
      final Map<int, Uint8List> tables = {header: Uint8List(54), data: Uint8List(4), locations: Uint8List(8)};
      installFace(tables);
      expect(await DeskFonts().read('Sample'), isNull);
      expect(await DeskFonts().read('Sample', text: '日'), isNull);
      expect(() => SfntFontProgram.fromTables(tables), throwsFormatException);
    }
  });

  test('incomplete tables and broken outlines still throw', () async {
    final Map<int, Uint8List> tables = {0x68656164: Uint8List(54), 0x45424454: Uint8List(4)};
    installFace(tables);
    final DeskFonts client = DeskFonts();
    await expectLater(client.read('Sample'), throwsFormatException);
    tables[0x45424c43] = Uint8List(8);
    tables[0x676c7966] = Uint8List(4);
    await expectLater(client.read('Sample'), throwsFormatException);
    tables.remove(0x676c7966);
    tables[0x68656164] = Uint8List(2);
    await expectLater(client.read('Sample'), throwsFormatException);
  });

  test('bitmap tables do not hide invalid directory entries', () {
    final Map<int, Uint8List> tables = {0x62686564: Uint8List(54), 0x62646174: Uint8List(4), 0x626c6f63: Uint8List(8)};
    expect(() => SfntFontProgram.fromSystemTables({...tables, -1: Uint8List(4)}), throwsFormatException);
    for (int tag = 0; tag < SfntFontProgram.maximumTables; tag++) {
      tables[tag] = Uint8List(4);
    }
    expect(() => SfntFontProgram.fromSystemTables(tables), throwsFormatException);
  });

  test('invalid outline data rejected by HarfBuzz is a format error', () async {
    installFace({0x68656164: Uint8List(54), 0x676c7966: Uint8List(0), 0x6c6f6361: Uint8List(0)});
    await expectLater(DeskFonts().read('Sample'), throwsFormatException);
  });

  test('embedded bitmaps never disqualify an outline face', () {
    final Map<int, Uint8List> tables = {
      0x68656164: Uint8List(54),
      0x45424454: Uint8List(4),
      0x45424c43: Uint8List(8),
      0x676c7966: Uint8List(12),
      0x6c6f6361: Uint8List(4),
    };
    expect(SfntFontProgram.fromSystemTables(tables), SfntFontProgram.fromTables(tables));
  });
}
