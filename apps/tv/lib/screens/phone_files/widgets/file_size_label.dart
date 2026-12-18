import 'dart:math' as math;

import '../../../l10n/l10n.dart';

const int _kib = 1024;
const int _mib = 1024 * _kib;
const int _gib = 1024 * _mib;

/// A file's size as the viewer reads it: the largest unit that keeps it
/// above 1.
String fileSizeLabel(AppLocalizations l10n, int bytes) {
  if (bytes >= _gib) return l10n.sizeGigabytes(bytes / _gib);
  if (bytes >= _mib) return l10n.sizeMegabytes(bytes / _mib);
  if (bytes >= _kib) return l10n.sizeKilobytes((bytes / _kib).round());
  return l10n.sizeBytes(math.max(bytes, 0));
}
