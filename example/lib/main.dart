import 'dart:typed_data';

import 'package:deskfonts/deskfonts.dart';
import 'package:material_ui/material_ui.dart';

/// Starts the standalone DeskFonts playground.
void main() => runApp(const DemoApp());

/// Demonstrates a host application with an independent layout and theme.
class DemoApp extends StatelessWidget {
  /// Creates the sample application.
  const DemoApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'DeskFonts',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff315995)),
      scaffoldBackgroundColor: const Color(0xffebeff6),
    ),
    home: const Scaffold(body: SafeArea(child: _Demo())),
  );
}

/// Holds the editable example data.
class _Demo extends StatefulWidget {
  /// Creates the interactive example.
  const _Demo();

  @override
  State<_Demo> createState() => _DemoState();
}

/// Rebuilds the example on each user edit.
class _DemoState extends State<_Demo> {
  /// Asynchronous family list, requested once when the page opens.
  late final Future<List<String>> _names = DeskFonts().families();

  /// Program requested by the current list selection.
  Future<Uint8List?>? _font;

  /// Highlighted family.
  String? _family;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: Material(
          color: Colors.white,
          borderRadius: BorderRadius.circular(22),
          child: Padding(
            padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 500 ? 14 : 28),
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              children: [
                const Text(
                  'DeskFonts',
                  style: TextStyle(color: Color(0xff335ca1), fontWeight: .w700, letterSpacing: 1.2),
                ),
                const SizedBox(height: 8),
                Text('Font browser', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: .w700)),
                const SizedBox(height: 6),
                const Text('Explore the families installed on this computer. Select a face to read its original program.', style: TextStyle(color: Color(0xff475675), height: 1.5)),
                const SizedBox(height: 22),
                FutureBuilder<List<String>>(
                  future: _names,
                  builder: (context, state) {
                    if (state.hasError) {
                      return Text('Font discovery failed. ${state.error}');
                    }
                    final List<String>? names = state.data;
                    if (names == null) {
                      return const LinearProgressIndicator();
                    }
                    if (names.isEmpty) {
                      return const Text('No installed families found.');
                    }
                    return Column(
                      crossAxisAlignment: .stretch,
                      children: [
                        Text(
                          _family ?? 'Aa Bb  ·  123',
                          style: const TextStyle(fontSize: 32),
                          maxLines: 1,
                          overflow: .ellipsis,
                        ),
                        FutureBuilder<Uint8List?>(
                          future: _font,
                          builder: (context, result) {
                            if (result.hasError) {
                              return Text('Unable to read this face. ${result.error}');
                            }
                            if (result.connectionState == ConnectionState.waiting) {
                              return const LinearProgressIndicator();
                            }
                            final Uint8List? data = result.data;
                            return Text(
                              data != null
                                  ? '${SfntFontProgram.readTables(data).length} tables  ·  ${data.length} bytes'
                                  : _family == null
                                  ? '${names.length} installed families'
                                  : 'Regular face unavailable',
                            );
                          },
                        ),
                        const Divider(height: 30),
                        SizedBox(
                          height: 280,
                          child: ListView.builder(
                            itemCount: names.length,
                            itemBuilder: (context, index) {
                              final String name = names[index];
                              return ListTile(
                                selected: _family == name,
                                title: Text(name),
                                // A symbol font can make its own family name unreadable.
                                trailing: ExcludeSemantics(
                                  child: Text('Aa', style: TextStyle(fontFamily: name)),
                                ),
                                onTap: () => setState(() {
                                  _family = name;
                                  _font = DeskFonts().read(name);
                                }),
                              );
                            },
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
