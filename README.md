<p align="center">
  <img src="screenshots/overview.png" alt="DeskFonts package illustration" width="180">
</p>

# DeskFonts

DeskFonts lists installed desktop families and reads a selected face as standalone SFNT bytes. It asks the native font manager to select a face, then uses [TextShaperLib](https://pub.dev/packages/textshaperlib) to verify the weight, slant and requested glyphs.

The Linux backend requires `fc-list` and `fc-match`. Rebuild your application after installing the plugin.

## Supported features

- Fontconfig on Linux, Core Text on macOS and DirectWrite on Windows.
- Exact family and style lookup, with optional fallback for a complete text cluster.
- Collection face extraction, table limits, padding and checksum reconstruction.
- Concurrent requests for the same face share a pending future.

## Getting started

```sh
flutter pub add deskfonts
```

```dart
import 'dart:typed_data';

import 'package:deskfonts/deskfonts.dart';
```

Run the following inside an asynchronous callback after Flutter has initialized.

```dart
final DeskFonts fonts = DeskFonts();
final List<String> families = await fonts.families();
if (families.isNotEmpty) {
  final Uint8List? face = await fonts.read(families.first);
  if (face != null) {
    final Map<int, Uint8List> tables = SfntFontProgram.readTables(face);
    print('Found ${tables.length} tables');
  }
}
```

An exact lookup returns `null` if the requested style is unavailable or the face has no exportable outlines. This includes bitmap-only fonts and some versions of PingFang on macOS. Pass `text` to allow a compatible substitute. Invalid font data can still throw a `FormatException`.

A reconstructed face can occupy up to 64 MiB. Full source files, including collections, can occupy up to 128 MiB.

See the [usage guide](docs/usage.md) for details and limits.

## Example

Run the [example](example/lib/main.dart) from a local checkout.

```sh
cd example
flutter pub get
flutter run -d linux
```

See the [contributing guidelines](CONTRIBUTING.md) for development setup and checks.

---

Built for **[Focale](https://focale-editor.app)**, an advanced local image editor. Discover what these packages make possible in a real creative workflow.
