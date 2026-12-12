# Using DeskFonts

## Platform contract

| Host | Backend | Requirements |
| --- | --- | --- |
| Linux | Fontconfig | `fc-list`, `fc-match` and readable font files |
| macOS | Core Text | macOS 12+, CocoaPods or Swift Package Manager |
| Windows | DirectWrite | Windows 10+ and the MSVC Flutter toolchain |

The plugin registers automatically. Rebuild the app after adding it. Linux runs Fontconfig without a shell and bounds its output to one MiB per command with a five-second timeout. The native channels use a private engine messenger. Enumeration accepts at most 65,536 family names.

## Selection

Use CSS weights 100 through 900 in steps of 100. Set `italic: true` for a slanted face. With `text`, the system may choose another family covering the cluster. Pass up to 128 UTF-16 units. This lookup cannot predict every substitution made by a separate renderer.

A missing or mismatched face returns `null`. Bitmap-only families can appear in the system inventory even though they have no outlines for the shaper. A lookup returns `null` for these families too. Faces that contain both outlines and embedded bitmaps remain eligible. Invalid arguments, malformed files, unreadable files and channel failures are errors.

### System fonts on macOS

Some versions of PingFang expose glyph data in an `hvgl` table without standard TrueType or CFF outlines. These families still appear in `families()`. Reading one by name returns `null` when its outlines cannot be exported. A request with `text` can continue through the Core Text fallback list in system order. The returned program must match the requested weight and slant and cover the entire text.

```dart
final DeskFonts fonts = DeskFonts();
final Uint8List? exact = await fonts.read('PingFang SC');
final Uint8List? forRendering = await fonts.read('Arial', text: '日');
```

Use `DeskFonts(allowAlternateFallbacks: false)` to stop at the system's first fallback. This is useful for matching an existing layout because another family may have different advances or contours. The default continues searching for exportable outlines.

Keep the original family name when persisting a document. The fallback can vary across machines.

## Memory and format limits

| Resource | Maximum |
| --- | ---: |
| Complete source file read into memory, including collections | 128 MiB |
| Standalone face with directory and four-byte padding | 64 MiB |
| Tables in a face | 256 |

DirectWrite reads the selected table ranges and Core Text supplies individual face tables. The Linux backend reads a bounded file and selects the requested face from the collection. The 64 MiB limit applies to the complete repacked face on all platforms. Individual source files and repacked programs can coexist in memory. Avoid requesting many different large faces concurrently.

`SfntFontProgram.fromSystemTables` returns `null` for recognized bitmap-only or `hvgl`-only table sets. `SfntFontProgram.fromTables` and `extract` require standalone outlines and throw `FormatException` when they are missing. Rebuilding an SFNT drops the old digital signature. Variable instances and synthesized styles can be rejected. Use the returned immutable bytes only as permitted by the font's license.

## Existing font catalogues

If your desktop catalogue already selected a file and collection index, use `DeskFonts.readFile(path, faceIndex: index)` to extract that face under the same size limits. This lower-level call leaves style and glyph verification to the caller.
