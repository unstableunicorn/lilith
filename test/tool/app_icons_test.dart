// The icon files each platform asks for: the sizes, and the properties a
// launcher, a browser or the status bar relies on.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';

/// A decoded picture: its size and straight RGBA bytes.
class _Picture {
  _Picture(this.width, this.height, this._rgba);

  final int width;
  final int height;
  final ByteData _rgba;

  ({int r, int g, int b, int a}) at(int x, int y) {
    final i = (y * width + x) * 4;
    return (
      r: _rgba.getUint8(i),
      g: _rgba.getUint8(i + 1),
      b: _rgba.getUint8(i + 2),
      a: _rgba.getUint8(i + 3),
    );
  }

  Iterable<({int x, int y, int r, int g, int b, int a})> get pixels sync* {
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final p = at(x, y);
        yield (x: x, y: y, r: p.r, g: p.g, b: p.b, a: p.a);
      }
    }
  }

  List<({int r, int g, int b, int a})> get corners => [
    at(0, 0),
    at(width - 1, 0),
    at(0, height - 1),
    at(width - 1, height - 1),
  ];

  /// How far ([x], [y]) is from the middle, as a share of the width.
  double fromCentre(int x, int y) {
    final dx = x + 0.5 - width / 2;
    final dy = y + 0.5 - height / 2;
    return math.sqrt(dx * dx + dy * dy) / width;
  }
}

Future<_Picture> _read(WidgetTester tester, String path) async {
  final picture = await tester.runAsync(() async {
    final codec = await ui.instantiateImageCodec(File(path).readAsBytesSync());
    final image = (await codec.getNextFrame()).image;
    final bytes = await image.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    return _Picture(image.width, image.height, bytes!);
  });
  return picture!;
}

// The icon's own background: dark, and never see-through.
bool _isBackground(({int r, int g, int b, int a}) p) =>
    p.a == 255 && p.r < 0x60 && p.g < 0x60 && p.b < 0x60;

bool _isLight(({int r, int g, int b, int a}) p) =>
    p.a == 255 && p.r > 0x90 && p.b > 0x90;

const _res = 'android/app/src/main/res';
const _densities = {
  'mdpi': 1.0,
  'hdpi': 1.5,
  'xhdpi': 2.0,
  'xxhdpi': 3.0,
  'xxxhdpi': 4.0,
};

void main() {
  group('Android launcher icon', () {
    for (final MapEntry(key: density, value: scale) in _densities.entries) {
      testWidgets('$density: the plain icon is the mark on its dark square', (
        tester,
      ) async {
        final icon = await _read(
          tester,
          '$_res/mipmap-$density/ic_launcher.png',
        );
        expect(icon.width, 48 * scale);
        expect(icon.height, 48 * scale);
        expect(icon.corners.every(_isBackground), isTrue);
        expect(
          icon.pixels.any((p) => _isLight((r: p.r, g: p.g, b: p.b, a: p.a))),
          isTrue,
        );
      });

      testWidgets('$density: the adaptive layer keeps the mark inside the '
          'part every launcher shape shows', (tester) async {
        final layer = await _read(
          tester,
          '$_res/mipmap-$density/ic_launcher_foreground.png',
        );
        expect(layer.width, 108 * scale);
        expect(layer.height, 108 * scale);
        final drawn = layer.pixels.where((p) => p.a > 0).toList();
        expect(drawn, isNotEmpty);
        // The safe zone is a circle 66 of the 108 across.
        final furthest = drawn
            .map((p) => layer.fromCentre(p.x, p.y))
            .reduce(math.max);
        expect(furthest, lessThanOrEqualTo(33 / 108 + 0.01));
        // And it is not shrunk to a dot in the middle.
        expect(furthest, greaterThan(0.24));
      });

      testWidgets('$density: the themed layer is one flat shape', (
        tester,
      ) async {
        final layer = await _read(
          tester,
          '$_res/mipmap-$density/ic_launcher_monochrome.png',
        );
        expect(layer.width, 108 * scale);
        final drawn = layer.pixels.where((p) => p.a > 0).toList();
        expect(drawn, isNotEmpty);
        expect(
          drawn.every((p) => p.r == 255 && p.g == 255 && p.b == 255),
          isTrue,
        );
        final furthest = drawn
            .map((p) => layer.fromCentre(p.x, p.y))
            .reduce(math.max);
        expect(furthest, lessThanOrEqualTo(33 / 108 + 0.01));
      });
    }

    test('Android 8 and later get the layers, on the icon background', () {
      final xml = File('$_res/mipmap-anydpi-v26/ic_launcher.xml')
          .readAsStringSync();
      expect(xml, contains('<adaptive-icon'));
      expect(
        xml,
        contains(
          '<background android:drawable="@color/ic_launcher_background"',
        ),
      );
      expect(
        xml,
        contains(
          '<foreground android:drawable="@mipmap/ic_launcher_foreground"',
        ),
      );
      expect(
        xml,
        contains(
          '<monochrome android:drawable="@mipmap/ic_launcher_monochrome"',
        ),
      );
      final colours = File('$_res/values/colors.xml').readAsStringSync();
      final hex = RegExp(
        '<color name="ic_launcher_background">#([0-9A-Fa-f]{6})</color>',
      ).firstMatch(colours)?.group(1);
      expect(hex, isNotNull);
      final value = int.parse(hex!, radix: 16);
      expect(
        _isBackground((
          r: value >> 16,
          g: (value >> 8) & 0xFF,
          b: value & 0xFF,
          a: 255,
        )),
        isTrue,
      );
    });
  });

  group('notification icon', () {
    for (final MapEntry(key: density, value: scale) in _densities.entries) {
      testWidgets('$density: white on nothing, as the status bar needs', (
        tester,
      ) async {
        final icon = await _read(
          tester,
          '$_res/drawable-$density/ic_notification.png',
        );
        expect(icon.width, 24 * scale);
        expect(icon.height, 24 * scale);
        final drawn = icon.pixels.where((p) => p.a > 0).toList();
        expect(drawn, isNotEmpty);
        expect(
          drawn.every((p) => p.r == 255 && p.g == 255 && p.b == 255),
          isTrue,
        );
        expect(icon.corners.every((p) => p.a == 0), isTrue);
        // A shape, not a filled square.
        expect(drawn.length, lessThan(icon.width * icon.height * 0.7));
      });
    }

    test('a release build keeps it, though only its name is used', () {
      final keep = File('$_res/raw/keep.xml').readAsStringSync();
      expect(keep, contains('tools:keep="@drawable/ic_notification"'));
    });
  });

  group('web icons', () {
    test('the tab icon has a name no browser holds an old copy of', () {
      // Browsers keep a tab icon by its address, whatever the server says:
      // under the old name they went on showing the Flutter logo.
      expect(File('web/favicon.png').existsSync(), isFalse);
      expect(
        File('web/index.html').readAsStringSync(),
        contains('<link rel="icon" type="image/png" href="lilith-mark.png"/>'),
      );
    });

    for (final (name, size) in [
      ('web/lilith-mark.png', 48),
      ('web/icons/Icon-192.png', 192),
      ('web/icons/Icon-512.png', 512),
    ]) {
      testWidgets('$name is the mark on its dark square', (tester) async {
        final icon = await _read(tester, name);
        expect(icon.width, size);
        expect(icon.height, size);
        expect(icon.corners.every(_isBackground), isTrue);
        expect(
          icon.pixels.any((p) => _isLight((r: p.r, g: p.g, b: p.b, a: p.a))),
          isTrue,
        );
      });
    }

    for (final size in [192, 512]) {
      testWidgets('the maskable $size keeps the mark inside the safe circle', (
        tester,
      ) async {
        final icon = await _read(tester, 'web/icons/Icon-maskable-$size.png');
        expect(icon.width, size);
        expect(icon.height, size);
        expect(icon.pixels.every((p) => p.a == 255), isTrue);
        // The safe zone is a circle of 80% of the width.
        final outside = icon.pixels.where(
          (p) => icon.fromCentre(p.x, p.y) > 0.4,
        );
        expect(
          outside.every((p) => _isBackground((r: p.r, g: p.g, b: p.b, a: p.a))),
          isTrue,
        );
        expect(
          icon.pixels.any((p) => _isLight((r: p.r, g: p.g, b: p.b, a: p.a))),
          isTrue,
        );
      });
    }
  });

  group('iOS icons', () {
    const folder = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
    final files = Directory(folder)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.png'))
        .toList();

    test('the set is there', () => expect(files, hasLength(15)));

    for (final file in files) {
      final name = file.uri.pathSegments.last;
      testWidgets('$name is the mark, the size its name says, with no '
          'see-through part', (tester) async {
        final m = RegExp(r'-([\d.]+)x[\d.]+@(\d)x\.png$').firstMatch(name)!;
        final side = (double.parse(m.group(1)!) * int.parse(m.group(2)!))
            .round();
        final icon = await _read(tester, file.path);
        expect(icon.width, side);
        expect(icon.height, side);
        expect(icon.pixels.every((p) => p.a == 255), isTrue);
        expect(icon.corners.every(_isBackground), isTrue);
      });
    }
  });
}
