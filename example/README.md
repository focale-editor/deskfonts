# DeskFonts example

Find installed font families and read individual font faces with Fontconfig, Core Text and DirectWrite in Flutter desktop apps.

Family names use the interface font so that symbol fonts remain identifiable. The sample on the right uses each installed family.

Run the app on a desktop target from this directory.

```sh
flutter pub get
flutter run -d linux
```

Use `windows` or `macos` on those hosts.

## Desktop integration test

Run the command for your host from this directory. The test starts the native plugin and uses installed fonts.

```sh
flutter test -d linux integration_test/system_fonts_test.dart
flutter test -d macos integration_test/system_fonts_test.dart
flutter test -d windows integration_test/system_fonts_test.dart
```

By default the test prefers a CJK family and falls back to a common desktop font. To measure a specific regular face, add `--dart-define="DESKFONTS_TEST_FAMILY=Noto Serif CJK SC"`. When Arial and a supported CJK family are installed, a separate test checks that the system supplies an outline for `日` if Arial lacks it. On macOS, the suite also checks direct and fallback lookups for each installed PingFang variant. A face that only exposes `hvgl` glyphs is unavailable for direct extraction. Choose a regular face with standard outlines for the memory test, such as Songti SC when installed. The bitmap test skips itself if GB18030 Bitmap is unavailable.

The log reports the face size and process memory in MiB before lookup, after lookup and after shaping. Peak RSS covers the entire process lifetime, including Flutter. Compare fresh runs on the same host and in the same build mode. The test does not write or export font files.
