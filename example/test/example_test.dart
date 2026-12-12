import 'package:deskfonts_example/main.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('renders the DeskFonts controls in desktop and compact windows', (tester) async {
    const MethodChannel channel = MethodChannel('app.focaleeditor/deskfonts');
    final TestDefaultBinaryMessenger messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async => call.method == 'families' ? ['Example Sans', 'Marlett'] : null);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final double width in [1024, 360]) {
      await tester.binding.setSurfaceSize(Size(width, 740));
      await tester.pumpWidget(const DemoApp());
      await tester.pumpAndSettle();
      expect(find.text('2 installed families'), findsOneWidget);
      final Finder label = find.text('Marlett');
      expect(tester.widget<Text>(label).style?.fontFamily, isNot('Marlett'));
      expect(tester.widgetList<Text>(find.text('Aa')).map((sample) => sample.style?.fontFamily), contains('Marlett'));
      await tester.tap(label);
      await tester.pumpAndSettle();
      expect(find.text('Regular face unavailable'), findsOneWidget);
      expect(label, findsNWidgets(2));
      for (final Text name in tester.widgetList<Text>(label)) {
        expect(name.style?.fontFamily, isNot('Marlett'));
      }
      expect(find.text('Font browser'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });
}
