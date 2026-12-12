<p align="center">
  <img src="screenshots/overview.png" alt="DeskFonts package illustration" width="180">
</p>

# DeskFonts

DeskFonts gives Flutter desktop applications access to the fonts installed on the computer. It lists the installed families and reads a selected face as standalone SFNT bytes, ready for a text shaper, a PDF writer or an outline converter.

The system's font manager chooses the face. DeskFonts then checks it with [TextShaperLib](https://pub.dev/packages/textshaperlib), so a request never silently returns another weight, another slant or a face missing the requested glyphs.

## Supported features

- Exact lookups by family, weight and slant, which return `null` rather than another face.
- Optional fallback to a family chosen by the system to cover a complete text cluster.
- Extraction of a face from a collection, with a rebuilt table directory, padding and checksums.
- Bounded reads, with concurrent requests for the same face sharing one pending result.

## Platform support

| Platform | Font manager | Requirements |
| --- | --- | --- |
| Linux | Fontconfig | `fc-list`, `fc-match` and readable font files |
| macOS | Core Text | macOS 12+, CocoaPods or Swift Package Manager |
| Windows | DirectWrite | Windows 10+ and the MSVC Flutter toolchain |

## Installation

Add DeskFonts to a Flutter project:

```sh
flutter pub add deskfonts
```

The plugin registers itself. It contains native code, so rebuild the application after adding it.

## Usage

List the families, then read one of them. Run this in an asynchronous callback once Flutter has initialized:

```dart
import 'dart:typed_data';

import 'package:deskfonts/deskfonts.dart';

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

An exact lookup returns `null` when the requested style is unavailable or when the face has no exportable outlines. This includes bitmap-only fonts and some versions of PingFang on macOS. Pass `text` to accept a substitute that covers it. Invalid font data still throws a `FormatException`.

A reconstructed face can occupy up to 64 MiB, and a source file read to extract it, including a collection, up to 128 MiB. Use the returned bytes only as the font's license permits.

## More documentation

- [Usage guide](docs/usage.md): selection rules, macOS system fonts, fallbacks, memory limits and existing font catalogues.
- [API reference](https://pub.dev/documentation/deskfonts/latest/)

## Example and development

The [example](example/lib/main.dart) browses the installed families and reads the selected face. Run it from a local checkout:

```sh
cd example
flutter pub get
flutter run -d linux
```

See the [contributing guidelines](CONTRIBUTING.md) for development setup and checks.

---

Built for **[Focale](https://focale-editor.app)**, an advanced local image editor. Discover what these packages make possible in a real creative workflow.
