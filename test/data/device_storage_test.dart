import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/device_storage.dart';

void main() {
  late Directory folder;
  late AppFolderFiles files;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('lilith-files-');
    // A folder that is not there yet, as on a first start.
    files = AppFolderFiles(
      folder: () async => Directory('${folder.path}/support'),
    );
  });

  tearDown(() => folder.deleteSync(recursive: true));

  test('a name never written reads as nothing', () async {
    expect(await files.read('copy-1'), isNull);
  });

  test(
    'what is written is read back, and replaced by the next write',
    () async {
      await files.write('copy-1', 'first');
      expect(await files.read('copy-1'), 'first');
      await files.write('copy-1', 'second');
      expect(await files.read('copy-1'), 'second');
    },
  );

  test('a write leaves only the file itself behind', () async {
    await files.write('copy-1', 'first');
    await files.write('copy-1', 'second');
    final names = [
      for (final f in Directory('${folder.path}/support').listSync())
        f.uri.pathSegments.last,
    ];
    expect(names, ['copy-1']);
  });

  test('deleting removes it; deleting nothing is fine', () async {
    await files.write('copy-1', 'first');
    await files.delete('copy-1');
    expect(await files.read('copy-1'), isNull);
    await files.delete('copy-1');
  });

  test('names are kept apart', () async {
    await files.write('copy-1', 'one');
    await files.write('copy-2', 'two');
    await files.delete('copy-1');
    expect(await files.read('copy-2'), 'two');
  });
}
