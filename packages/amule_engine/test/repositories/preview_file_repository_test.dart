import 'dart:io';

import 'package:amule_api/models.dart';
import 'package:amule_engine/src/repositories/preview_file_repository.dart';
import 'package:flutter_test/flutter_test.dart';

DownloadDetail _detail({
  required String directory,
  String name = 'film.mkv',
  String? partFileName = '001.part',
}) => DownloadDetail(
  hash: '551520eb1d4c2b09462c20ac911b0e9e',
  name: name,
  sizeBytes: 1 << 20,
  status: partFileName == null
      ? DownloadStatus.completed
      : DownloadStatus.downloading,
  parts: const [],
  directory: directory,
  partFileName: partFileName,
);

void main() {
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('preview_repo'));
  tearDown(() => temp.deleteSync(recursive: true));

  test('reads a range of the sparse .part, at its final offset', () async {
    // As amuled writes it: the data in place, gaps in between.
    final file = File('${temp.path}/001.part').openSync(mode: FileMode.write)
      ..setPositionSync(500000)
      ..writeFromSync([1, 2, 3, 4])
      ..setPositionSync((1 << 20) - 1)
      ..writeFromSync([9]);
    file.closeSync();

    final reader = await const PreviewFileRepository().open(
      _detail(directory: temp.path),
    );
    try {
      expect(await reader.read(500000, 4), [1, 2, 3, 4]);
      // Past the end, fewer bytes are read.
      expect(await reader.read((1 << 20) - 1, 100), [9]);
    } finally {
      await reader.close();
    }
  });

  test('a finished file is read under its own name, in its folder', () {
    final file = const PreviewFileRepository().fileOf(
      _detail(directory: temp.path, partFileName: null),
    );
    expect(file.path, '${temp.path}${Platform.pathSeparator}film.mkv');
  });

  test('a name that is a path is not opened', () {
    for (final name in ['../amule.conf', 'a/b.part', r'a\b.part', '..', '']) {
      expect(
        () => const PreviewFileRepository().fileOf(
          _detail(directory: temp.path, partFileName: name),
        ),
        throwsA(isA<PreviewFileUnavailable>()),
        reason: name,
      );
    }
  });

  test('a missing file is a domain exception', () {
    expect(
      const PreviewFileRepository().open(_detail(directory: temp.path)),
      throwsA(isA<PreviewFileUnavailable>()),
    );
  });
}
