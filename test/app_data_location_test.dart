import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shop_manager/core/config/app_data_location.dart';

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('mkd2_location_'));
  tearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {
      // Best effort on Windows file handles.
    }
  });

  test('saves, reads and clears the data location pointer', () async {
    final pointer = File(p.join(dir.path, 'data_location.json'));
    expect(await AppDataLocation.read(pointer: pointer), isNull);

    final target = Directory(p.join(dir.path, 'chosen'));
    await AppDataLocation.save(
      AppDataLocation(dataDirectory: target),
      pointer: pointer,
    );

    final read = await AppDataLocation.read(pointer: pointer);
    expect(read, isNotNull);
    expect(read!.dataDirectory.path, target.path);

    await AppDataLocation.clear(pointer: pointer);
    expect(await AppDataLocation.read(pointer: pointer), isNull);
  });

  test('a corrupt pointer is ignored instead of crashing', () async {
    final pointer = File(p.join(dir.path, 'data_location.json'));
    await pointer.writeAsString('{not json');
    expect(await AppDataLocation.read(pointer: pointer), isNull);
  });

  test('the pointer wins over the default folder', () async {
    final pointer = File(p.join(dir.path, 'data_location.json'));
    final target = Directory(p.join(dir.path, 'on_another_drive'));
    await AppDataLocation.save(
      AppDataLocation(dataDirectory: target),
      pointer: pointer,
    );
    final resolved = await AppDataLocation.resolve(pointer: pointer);
    expect(resolved!.dataDirectory.path, target.path);
  });
}
