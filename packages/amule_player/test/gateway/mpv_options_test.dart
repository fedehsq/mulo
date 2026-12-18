import 'package:amule_player/amule_player.dart';
import 'package:amule_player/src/gateway/mpv_options.dart';
import 'package:flutter_test/flutter_test.dart';

const _common = 'strict=experimental,protocol_whitelist=[http,tcp]';

void main() {
  test('the common options apply to every format', () {
    for (final format in PreviewFormat.values) {
      final options = mpvOptionsFor(format);
      expect(options['network-timeout'], '600', reason: '$format');
      expect(options['demuxer-max-bytes'], '32MiB', reason: '$format');
      expect(options['demuxer-max-back-bytes'], '8MiB', reason: '$format');
      // A file opens no other file, neither on the network nor on disk.
      expect(options['access-references'], 'no', reason: '$format');
      expect(options.keys, hasLength(7), reason: '$format');
    }
  });

  test('hwdec-codecs: mpv\'s list, without mpeg4 or mpeg2video', () {
    // media_kit on Android puts mpeg4 in its list: with XviD AVIs a Fire
    // TV's hardware decoder ran at 2 frames per second.
    for (final format in PreviewFormat.values) {
      final codecs = mpvOptionsFor(format)['hwdec-codecs']!;
      expect(codecs, 'h264,vc1,hevc,vp8,vp9,av1,prores', reason: '$format');
      expect(codecs.split(','), isNot(contains('mpeg4')), reason: '$format');
      expect(
        codecs.split(','),
        isNot(contains('mpeg2video')),
        reason: '$format',
      );
    }
  });

  test('hwdec: MediaCodec to the GPU first, then mpv\'s auto', () {
    // media_kit's `auto-safe` on Android picked `mediacodec-copy`: on a TCL
    // Google TV the copy kept up with 18 frames a second, and every H.264
    // file juddered.
    for (final format in PreviewFormat.values) {
      expect(
        mpvOptionsFor(format)['hwdec'],
        'mediacodec,auto',
        reason: '$format',
      );
    }
  });

  test('demuxer-lavf-o: only http and tcp, no open extensions, and the '
      'format\'s option', () {
    // Setting the property replaces media_kit's whole list: this is where
    // `file`, `https` and `allowed_extensions=ALL` go, with which a hostile
    // HLS playlist made FFmpeg open a file on disk.
    final expected = {
      PreviewFormat.mp4: '$_common,fflags=+ignidx',
      PreviewFormat.mp3: '$_common,usetoc=1',
      PreviewFormat.matroska: _common,
      PreviewFormat.avi: _common,
      PreviewFormat.other: _common,
    };
    for (final MapEntry(key: format, value: lavf) in expected.entries) {
      final options = mpvOptionsFor(format)['demuxer-lavf-o']!;
      expect(options, lavf, reason: '$format');
      expect(options, isNot(contains('file')), reason: '$format');
      expect(options, isNot(contains('allowed_extensions')), reason: '$format');
    }
  });

  group('mpvOptionsApplied', () {
    Map<String, String> readBack(String lavf, {String references = 'no'}) => {
      'access-references': references,
      'demuxer-lavf-o': lavf,
    };

    test('the options set pass, however mpv rewrites them', () {
      for (final format in PreviewFormat.values) {
        final options = mpvOptionsFor(format);
        expect(
          mpvOptionsApplied({
            for (final name in mpvGuardedProperties) name: options[name]!,
          }),
          isTrue,
          reason: '$format',
        );
      }
      // mpv may read the list back without the square brackets.
      expect(
        mpvOptionsApplied(
          readBack('strict=experimental,protocol_whitelist=http,tcp'),
        ),
        isTrue,
      );
      expect(
        mpvOptionsApplied(readBack('protocol_whitelist=http,tcp,usetoc=1')),
        isTrue,
      );
    });

    test('access-references not no: it does not open', () {
      expect(mpvOptionsApplied(readBack(_common, references: 'yes')), isFalse);
      expect(mpvOptionsApplied(readBack(_common, references: '')), isFalse);
      expect(mpvOptionsApplied({'demuxer-lavf-o': _common}), isFalse);
    });

    test('media_kit\'s defaults left in place: it does not open', () {
      // The list media_kit 1.2.6 sets on its own.
      expect(
        mpvOptionsApplied(
          readBack(
            'seg_max_retry=5,strict=experimental,allowed_extensions=ALL,'
            'protocol_whitelist=[udp,rtp,tcp,tls,data,file,http,https,crypto]',
          ),
        ),
        isFalse,
      );
      expect(
        mpvOptionsApplied(readBack('$_common,allowed_extensions=ALL')),
        isFalse,
      );
      expect(
        mpvOptionsApplied(readBack('protocol_whitelist=[file,http,tcp]')),
        isFalse,
      );
    });

    test(
      'a whitelist with protocols beyond http and tcp: it does not open',
      () {
        // No bad word among these: the list has to be read.
        for (final protocol in ['https', 'crypto', 'data', 'tls']) {
          expect(
            mpvOptionsApplied(
              readBack(
                'strict=experimental,protocol_whitelist=[http,tcp,$protocol]',
              ),
            ),
            isFalse,
            reason: protocol,
          );
          // Without brackets, the list ends at the first item with an `=`.
          expect(
            mpvOptionsApplied(
              readBack('protocol_whitelist=http,$protocol,fflags=+ignidx'),
            ),
            isFalse,
            reason: '$protocol without brackets',
          );
        }
        // A second, broad whitelist does not pass because of the first.
        expect(
          mpvOptionsApplied(readBack('$_common,protocol_whitelist=[https]')),
          isFalse,
        );
        // Empty or never closed is not a readable list.
        expect(mpvOptionsApplied(readBack('protocol_whitelist=[]')), isFalse);
        expect(
          mpvOptionsApplied(readBack('protocol_whitelist=[http')),
          isFalse,
        );
      },
    );

    test('no whitelist means every protocol: it does not open', () {
      expect(mpvOptionsApplied(readBack('strict=experimental')), isFalse);
      expect(mpvOptionsApplied(readBack('')), isFalse);
    });
  });
}
