import 'dart:typed_data';

import 'package:amule_api/models.dart';
import 'package:amule_engine/src/models/preview.dart';
import 'package:amule_engine/src/services/preview_readiness.dart';
import 'package:flutter_test/flutter_test.dart';

const int _p = ed2kPartSize;

/// One letter per part: `#` complete, `.` arriving, `_` offered by no one.
List<DownloadPartState> _parts(String letters) => [
  for (final letter in letters.split(''))
    switch (letter) {
      '#' => DownloadPartState.complete,
      '.' => DownloadPartState.pending,
      _ => DownloadPartState.unavailable,
    },
];

/// A top-level MP4 atom: 4 bytes of size, 4 of type.
List<int> _atom(String type, int size) {
  final header = ByteData(8)..setUint32(0, size);
  return [...header.buffer.asUint8List(0, 4), ...type.codeUnits];
}

Uint8List _head(List<List<int>> atoms, {int length = 4096}) {
  final bytes = Uint8List(length);
  var offset = 0;
  for (final atom in atoms) {
    bytes.setAll(offset, atom);
    offset += ByteData.sublistView(Uint8List.fromList(atom)).getUint32(0);
  }
  return bytes;
}

void main() {
  test('parts are 9 728 000 bytes, the last one short', () {
    expect(partRange(0, 3 * _p + 10), const ByteRange(0, _p));
    expect(partRange(3, 3 * _p + 10), const ByteRange(3 * _p, 3 * _p + 10));
    expect(partCountOf(3 * _p + 10), 4);
    expect(partCountOf(_p), 1);
  });

  test('the container is read from the extension', () {
    expect(previewContainerOf('a.MKV'), PreviewContainer.matroska);
    expect(previewContainerOf('a.webm'), PreviewContainer.matroska);
    expect(previewContainerOf('a.mp4'), PreviewContainer.mp4);
    expect(previewContainerOf('a.mov'), PreviewContainer.mp4);
    expect(previewContainerOf('a.mp3'), PreviewContainer.mp3);
    expect(previewContainerOf('a.avi'), PreviewContainer.avi);
    expect(previewContainerOf('a.iso'), isNull);
    expect(previewContainerOf('senza_estensione'), isNull);
  });

  test('the available ranges merge contiguous parts', () {
    expect(availableRanges(_parts('##.#'), 3 * _p + 10), [
      const ByteRange(0, 2 * _p),
      const ByteRange(3 * _p, 3 * _p + 10),
    ]);
    expect(availableRanges(_parts('...'), 3 * _p), isEmpty);
  });

  group('which parts are needed, per container', () {
    const size = 4 * _p + 10; // five parts
    PreviewReadiness readiness(
      String name,
      String parts, {
      Mp4Layout? mp4Layout,
    }) => previewReadiness(
      fileName: name,
      sizeBytes: size,
      parts: _parts(parts),
      mp4Layout: mp4Layout,
    );

    List<int>? missing(PreviewReadiness readiness) => switch (readiness) {
      PreviewWaiting(:final missingParts) => missingParts,
      _ => null,
    };

    test('MKV and MP3: the first is enough', () {
      expect(readiness('a.mkv', '#....'), isA<PreviewReady>());
      expect(readiness('a.mp3', '#....'), isA<PreviewReady>());
      // The last arrives first, but alone it is not enough.
      expect(missing(readiness('a.mkv', '....#')), [0]);
    });

    test('AVI: the first and the last, where idx1 is', () {
      expect(missing(readiness('a.avi', '#....')), [4]);
      expect(missing(readiness('a.avi', '....#')), [0]);
      expect(readiness('a.avi', '#...#'), isA<PreviewReady>());
    });

    test('MP4 without the first part: wait for the first', () {
      expect(missing(readiness('a.mp4', '.###.')), [0]);
    });

    test('MP4 with moov at the head: the first is enough', () {
      expect(
        readiness('a.mp4', '#....', mp4Layout: const Mp4MoovAt(5000)),
        isA<PreviewReady>(),
      );
    });

    test('MP4 with a large moov: every part it covers', () {
      expect(
        missing(
          readiness('a.mp4', '#....', mp4Layout: const Mp4MoovAt(_p + 1)),
        ),
        [1],
      );
    });

    test('MP4 with moov at the tail: from its part to the end', () {
      const layout = Mp4MoovAfter(3 * _p + 5);
      expect(missing(readiness('a.mp4', '#....', mp4Layout: layout)), [3, 4]);
      expect(
        readiness('a.mp4', '#..##', mp4Layout: layout),
        isA<PreviewReady>(),
      );
    });

    test('MP4 with the first part complete and no layout: an error', () {
      expect(() => readiness('a.mp4', '#....'), throwsArgumentError);
    });

    test('an unreadable MP4, an unknown format: never', () {
      expect(
        readiness('a.mp4', '#....', mp4Layout: const Mp4Unreadable()),
        isA<PreviewUnsupported>(),
      );
      expect(readiness('a.iso', '#####'), isA<PreviewUnsupported>());
    });

    test('parts that do not match the size: never', () {
      // Guessing which part is which would mean serving the wrong bytes.
      expect(readiness('a.mkv', '#'), isA<PreviewUnsupported>());
    });

    test('ready: the present ranges and the contiguous prefix', () {
      final ready = readiness('a.mkv', '##.#.') as PreviewReady;
      expect(ready.contiguousPrefix, 2 * _p);
      expect(ready.available, [
        const ByteRange(0, 2 * _p),
        const ByteRange(3 * _p, 4 * _p),
      ]);
    });

    test('a finished file is all ready, whatever the parts say', () {
      final ready =
          previewReadiness(
                fileName: 'a.avi',
                sizeBytes: size,
                parts: const [],
                completed: true,
              )
              as PreviewReady;
      expect(ready.available, [const ByteRange(0, size)]);
    });
  });

  group('the atoms of an MP4', () {
    const size = 50 * 1000 * 1000;

    test('faststart: ftyp, moov', () {
      final layout = probeMp4(
        _head([_atom('ftyp', 32), _atom('moov', 2000)]),
        size,
      );
      expect(layout, isA<Mp4MoovAt>());
      expect((layout as Mp4MoovAt).end, 2032);
    });

    test('faststart with free before moov', () {
      final layout = probeMp4(
        _head([_atom('ftyp', 32), _atom('free', 8), _atom('moov', 100)]),
        size,
      );
      expect((layout as Mp4MoovAt).end, 140);
    });

    test('moov at the tail: after mdat, beyond the head', () {
      final layout = probeMp4(
        _head([_atom('ftyp', 32), _atom('mdat', 40 * 1000 * 1000)]),
        size,
      );
      expect((layout as Mp4MoovAfter).offset, 32 + 40 * 1000 * 1000);
    });

    test('mdat with a 64-bit size', () {
      final large = ByteData(16)
        ..setUint32(0, 1)
        ..setUint64(8, 45 * 1000 * 1000);
      final head = _head([_atom('ftyp', 32)]);
      head.setAll(32, [
        ...large.buffer.asUint8List(0, 4),
        ...'mdat'.codeUnits,
        ...large.buffer.asUint8List(8, 8),
      ]);
      expect((probeMp4(head, size) as Mp4MoovAfter).offset, 32 + 45000000);
    });

    test('bytes that are not atoms: unreadable', () {
      expect(probeMp4(Uint8List(4096), size), isA<Mp4Unreadable>());
      final garbage = Uint8List.fromList(List.filled(64, 0xff));
      expect(probeMp4(garbage, size), isA<Mp4Unreadable>());
    });

    test('an atom past the end of the file: unreadable', () {
      // A huge 64-bit size made the offset overflow: RangeError.
      final huge = ByteData(16)
        ..setUint32(0, 1)
        ..setUint64(8, 0x7FFFFFFFFFFFFFF0);
      final head = _head([_atom('ftyp', 32)]);
      head.setAll(32, [
        ...huge.buffer.asUint8List(0, 4),
        ...'mdat'.codeUnits,
        ...huge.buffer.asUint8List(8, 8),
      ]);
      expect(probeMp4(head, size), isA<Mp4Unreadable>());
      // A 32-bit moov ending past the file: parts that do not exist.
      expect(
        probeMp4(_head([_atom('ftyp', 32), _atom('moov', size)]), size),
        isA<Mp4Unreadable>(),
      );
    });

    test('mdat up to the end with no moov: unreadable', () {
      expect(
        probeMp4(_head([_atom('ftyp', 32), _atom('mdat', 0)]), size),
        isA<Mp4Unreadable>(),
      );
    });
  });
}
