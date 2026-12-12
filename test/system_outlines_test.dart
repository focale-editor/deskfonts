import 'package:deskfonts/deskfonts.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Exercises system-only outlines without relying on a particular macOS release.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const int head = 0x68656164;
  const int hvgl = 0x6876676c;
  const int glyf = 0x676c7966;
  const int loca = 0x6c6f6361;
  const int cff = 0x43464620;
  const int cff2 = 0x43464632;

  test('a host can restrict fallback to the system choice without affecting other clients', () async {
    const MethodChannel channel = MethodChannel('app.focaleeditor/deskfonts');
    final TestDefaultBinaryMessenger messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final List<Object?> choices = [];
    messenger.setMockMethodCallHandler(channel, (call) async {
      choices.add((call.arguments as Map<Object?, Object?>)['allowAlternateFallbacks']);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final DeskFonts client = DeskFonts(allowAlternateFallbacks: false);
    await client.read('Arial', text: '漢');
    await client.read('Arial');
    await DeskFonts().read('Arial', text: '漢');
    expect(choices, [false, null, null]);
  });

  test('hvgl-only glyphs are unavailable through the channel and strict packing still fails', () async {
    final Map<int, Uint8List> tables = {head: Uint8List(54), hvgl: Uint8List(64)};
    const MethodChannel channel = MethodChannel('app.focaleeditor/deskfonts');
    final TestDefaultBinaryMessenger messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => {'family': 'Sample', 'tables': tables});
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    expect(await DeskFonts().read('Sample'), isNull);
    expect(() => SfntFontProgram.fromTables(tables), throwsFormatException);
  });

  test('hvgl does not hide a malformed table directory or an incomplete outline pair', () {
    final Map<int, Uint8List> tables = {head: Uint8List(54), hvgl: Uint8List(64)};
    for (final int tag in [glyf, loca, -1]) {
      expect(() => SfntFontProgram.fromSystemTables({...tables, tag: Uint8List(12)}), throwsFormatException);
    }
    expect(() => SfntFontProgram.fromSystemTables({...tables, head: Uint8List(2)}), throwsFormatException);
    expect(() => SfntFontProgram.fromSystemTables({...tables, hvgl: Uint8List(0)}), throwsFormatException);
  });

  test('standard outlines remain usable alongside hvgl', () {
    for (final Map<int, Uint8List> outlines in [
      {glyf: Uint8List(12), loca: Uint8List(4)},
      {cff: Uint8List(12)},
      {cff2: Uint8List(12)},
    ]) {
      final Map<int, Uint8List> tables = {head: Uint8List(54), hvgl: Uint8List(64), ...outlines};
      expect(SfntFontProgram.fromSystemTables(tables), SfntFontProgram.fromTables(tables));
    }
  });
}
