import 'dart:io';

import 'package:deskfonts/deskfonts.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:textshaperlib/textshaperlib.dart';

/// Measures the desktop process, including the native plugin and Flutter engine.
String _memory() {
  const int unit = 1024 * 1024;
  return 'RSS ${(ProcessInfo.currentRss / unit).toStringAsFixed(1)} MiB, peak ${(ProcessInfo.maxRss / unit).toStringAsFixed(1)} MiB';
}

/// Uses only installed fonts. No original font data leaves this process.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const List<String> cjk = ['Noto Serif CJK SC', 'Noto Sans CJK SC', 'Microsoft YaHei', 'Yu Gothic', 'Songti SC', 'Apple SD Gothic Neo'];
  const List<String> pingFang = ['PingFang SC', 'PingFang HK', 'PingFang MO', 'PingFang TC'];
  final DeskFonts client = DeskFonts();
  late List<String> names;
  setUpAll(() async {
    names = await client.families();
    expect(names, isNotEmpty);
    await TextShaperLib.initialize();
  });

  testWidgets('reads and shapes a real system face', (tester) async {
    const String requested = String.fromEnvironment('DESKFONTS_TEST_FAMILY');
    final String family = requested.isNotEmpty
        ? requested
        : [...cjk, 'Arial', 'Segoe UI', 'Helvetica', 'DejaVu Sans', 'Liberation Sans', 'Noto Sans'].firstWhere(names.contains, orElse: () => names.first);
    expect(names.contains(family), isTrue, reason: 'The requested family "$family" is not installed.');
    debugPrint('DeskFonts ${Platform.operatingSystem} $family before read: ${_memory()}');
    final Future<Uint8List?> pending = client.read(family);
    expect(client.read(family), same(pending));
    final Uint8List? bytes = await pending;
    expect(bytes, isNotNull, reason: 'Choose an installed family with a regular face using DESKFONTS_TEST_FAMILY.');
    debugPrint('DeskFonts $family after read: ${bytes!.length} bytes, ${_memory()}');
    final String text = cjk.contains(family) ? '日' : 'A';
    final ShapedText result = TextShaperLib.shape(font: bytes, text: text, fontSize: 24);
    expect(result.glyphs, isNotEmpty);
    expect(result.glyphs.first.id, isNonZero);
    expect(result.glyphs.first.outline, isNotEmpty);
    debugPrint('DeskFonts $family after shaping: ${_memory()}');
    expect(await client.read('DeskFonts-absent-eac084d2'), isNull);
  });

  testWidgets('resolves an outline for a missing CJK character', (tester) async {
    if (!names.contains('Arial') || ![...cjk, ...pingFang].any(names.contains)) {
      markTestSkipped('This check needs Arial and a supported CJK family.');
      return;
    }
    const String text = '日';
    final Uint8List? primary = await client.read('Arial');
    expect(primary, isNotNull);
    final ShapedText original = TextShaperLib.shape(font: primary!, text: text, fontSize: 24);
    if (original.glyphs.every((glyph) => glyph.id != 0)) {
      markTestSkipped('This version of Arial already covers the test character.');
      return;
    }
    final Uint8List? fallback = await client.read('Arial', text: text);
    expect(fallback, isNotNull);
    final ShapedText substituted = TextShaperLib.shape(font: fallback!, text: text, fontSize: 24);
    expect(substituted.glyphs.single.id, isNonZero);
    expect(substituted.glyphs.single.outline, isNotEmpty);
    debugPrint('DeskFonts Arial fallback for $text: ${fallback.length} bytes, ${_memory()}');
  });

  if (Platform.isMacOS) {
    testWidgets('PingFang stays exact unless text permits a Core Text fallback', (tester) async {
      final List<String> installed = pingFang.where(names.contains).toList();
      if (installed.isEmpty) {
        markTestSkipped('No PingFang family is installed on this host.');
        return;
      }
      for (final String family in installed) {
        // Older system fonts may expose standard outlines. Newer hvgl-only
        // variants must be unavailable without throwing a format error.
        final Uint8List? direct = await client.read(family);
        if (direct != null) {
          final ShapedText original = TextShaperLib.shape(font: direct, text: '日', fontSize: 24);
          expect(original.glyphs.single.outline, isNotEmpty, reason: family);
        }
        debugPrint('DeskFonts $family exact lookup returned ${direct?.length ?? 0} bytes.');
        final Uint8List? bytes = await client.read(family, text: '日');
        expect(bytes, isNotNull, reason: family);
        final ShapedText shaped = TextShaperLib.shape(font: bytes!, text: '日', fontSize: 24);
        expect(shaped.weight, 400, reason: family);
        expect(shaped.italic, isFalse, reason: family);
        expect(shaped.glyphs.single.id, isNonZero, reason: family);
        expect(shaped.glyphs.single.outline, isNotEmpty, reason: family);
      }
    });
  }

  testWidgets('bitmap-only system family returns null when installed', (tester) async {
    if (!names.contains('GB18030 Bitmap')) {
      markTestSkipped('GB18030 Bitmap is not installed on this host.');
      return;
    }
    expect(await client.read('GB18030 Bitmap'), isNull);
  });
}
