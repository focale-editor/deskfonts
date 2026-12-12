import 'dart:io';

import 'package:deskfonts/deskfonts.dart';
import 'package:deskfonts/src/desk_fonts.dart' show FontBackend, fontBackend;
import 'package:deskfonts/src/linux.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Creates a tiny SFNT directory to exercise alignment without shipping fonts.
Uint8List _program(int id) => SfntFontProgram.fromTables({
  0x68656164: Uint8List(12),
  0x676c7966: Uint8List.fromList([id, 2, 3]),
  0x6c6f6361: Uint8List(4),
  0x44534947: Uint8List(1),
});

/// Exercises SFNT table extraction and font collection offsets.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('packs a standalone face with corrected checksum and no obsolete signature', () {
    final Uint8List font = _program(1);
    final ByteData data = ByteData.sublistView(font);
    int sum = 0;
    for (int word = 0; word < font.length; word += 4) {
      sum = (sum + data.getUint32(word)) & 0xffffffff;
    }
    expect(sum, 0xb1b0afba);
    expect(SfntFontProgram.readTables(font).containsKey(0x44534947), isFalse);
    expect(() => font[0] = 1, throwsUnsupportedError);
    expect(() => SfntFontProgram.extract(font, faceIndex: 1), throwsFormatException);
    expect(() => SfntFontProgram.extract(Uint8List(11)), throwsFormatException);
  });
  test('collection offsets select the second face', () {
    final List<Uint8List> fonts = [_program(4), _program(8)];
    final Uint8List collection = Uint8List.fromList([...Uint8List(20), ...fonts.expand((font) => font)]);
    final ByteData data = ByteData.sublistView(collection)
      ..setUint32(0, 0x74746366)
      ..setUint32(4, 0x10000)
      ..setUint32(8, 2);
    int offset = 20;
    for (int face = 0; face < fonts.length; face++) {
      data.setUint32(12 + face * 4, offset);
      for (int table = 0; table < 3; table++) {
        final int index = offset + 20 + table * 16;
        data.setUint32(index, offset + data.getUint32(index));
      }
      offset += fonts[face].length;
    }
    expect(SfntFontProgram.extract(collection, faceIndex: 1), fonts[1]);
    expect(() => SfntFontProgram.extract(collection, faceIndex: 2), throwsFormatException);
    data.setUint32(40, 0xffffffff);
    expect(() => SfntFontProgram.extract(collection), throwsFormatException);
  });
  test('rejects invalid requests before native lookup', () {
    final DeskFonts client = DeskFonts();
    expect(() => client.read(' '), throwsArgumentError);
    expect(() => client.read('Demo', weight: 450), throwsArgumentError);
    expect(() => client.read('Demo', text: 'x' * 129), throwsArgumentError);
  });
  test('native bridge validates replies, merges requests and allows retries', () async {
    const MethodChannel channel = MethodChannel('app.focaleeditor/deskfonts');
    final TestDefaultBinaryMessenger messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    int calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'families') {
        return ['Zebra', 'Alpha', 'Alpha'];
      }
      calls++;
      return {'family': 'Other', 'tables': <int, Uint8List>{}};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final DeskFonts client = DeskFonts();
    expect(await client.families(), ['Alpha', 'Zebra']);
    final Future<Uint8List?> pending = client.read('Demo');
    expect(client.read('Demo'), same(pending));
    expect(await pending, isNull);
    expect(calls, 1);
    await expectLater(client.read('Demo', text: 'a'), throwsFormatException);
    expect(calls, 2);
  });
  test('reads a real Fontconfig face and refuses a nonexistent family', () async {
    final FontBackend previous = fontBackend;
    addTearDown(() => fontBackend = previous);
    DeskFontsLinux.registerWith();
    final DeskFonts client = DeskFonts();
    final List<String> names = await client.families();
    expect(names, isNotEmpty);
    expect(await client.read('Absent 4d97c6838'), isNull);
    for (final String name in names) {
      final Uint8List? bytes = await client.read(name);
      if (bytes != null) {
        expect(SfntFontProgram.readTables(bytes).containsKey(0x68656164), isTrue);
        expect(() => bytes[0] = 0, throwsUnsupportedError);
        return;
      }
    }
    fail('Install at least one regular static TrueType or OpenType face.');
  }, skip: !Platform.isLinux);
}
