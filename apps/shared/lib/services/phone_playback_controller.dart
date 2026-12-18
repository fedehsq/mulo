import 'dart:async';

import 'package:amule_lan/amule_lan.dart';
import 'package:amule_player/amule_player.dart';
import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

import '../models/phone_playback_state.dart';
import 'paired_phones_service.dart';
import 'silent_logger.dart';

/// Builds the playback of a phone's file, given the phone's pin and the
/// file's id. `bootstrap.dart` provides it, as it holds the real player.
typedef PhonePlaybackFactory =
    PhonePlaybackController Function(String pin, String fileId);

/// The extension of [name] as the phone reads it (`fileExtensionOf`,
/// protocol §9.1): trailing spaces and dots removed, after the last dot,
/// lowercase. Empty if there is none.
String phoneFileExtension(String name) {
  final trimmed = name.replaceFirst(RegExp(r'[ .]+$'), '');
  final dot = trimmed.lastIndexOf('.');
  if (dot < 0) return '';
  return trimmed.substring(dot + 1).toLowerCase();
}

/// The format for the player, from the file name (protocol, §9.1): it picks
/// the demuxer options (`mpvOptionsFor`).
PreviewFormat phoneFileFormat(String name) =>
    switch (phoneFileExtension(name)) {
      'mkv' || 'webm' || 'mka' => PreviewFormat.matroska,
      'mp4' || 'm4v' || 'mov' || 'm4a' => PreviewFormat.mp4,
      'mp3' => PreviewFormat.mp3,
      'avi' => PreviewFormat.avi,
      _ => PreviewFormat.other,
    };

/// A phone's file in the preview's player, through the proxy on the loopback
/// (protocol, §13): mpv speaks plain HTTP to the proxy, the proxy pinned
/// HTTPS to the phone.
///
/// It finds the phone, reads its list again to learn the file's name and
/// format, opens the proxy and the player. Whoever builds it closes it with
/// [dispose], which closes the player, the proxy and the pinned client.
class PhonePlaybackController {
  PhonePlaybackController({
    required this.pin,
    required this.fileId,
    required this._phones,
    required this.player,
    LanStreamProxy? proxy,
    Logger? logger,
  }) : _proxy = proxy ?? LanStreamProxy(),
       _logger = logger ?? silentLogger() {
    player.playback.addListener(_onPlayback);
    _proxy.stoppedByPhone.addListener(_onStoppedByPhone);
    unawaited(_start());
  }

  final String pin;
  final String fileId;
  final PairedPhonesService _phones;
  final PreviewPlayerGateway player;
  final LanStreamProxy _proxy;
  final Logger _logger;

  final ValueNotifier<PhonePlaybackState> _state = ValueNotifier(
    const PhonePlaybackState(phase: PhonePlaybackPhase.opening),
  );
  PhoneConnection? _connection;
  String? _loggedError;
  bool _disposed = false;
  Future<void>? _disposal;

  ValueListenable<PhonePlaybackState> get state => _state;

  Future<void> _start() async {
    try {
      final reach = await _phones.reach(pin);
      if (_disposed) {
        if (reach case PhoneReached(:final connection)) connection.close();
        return;
      }
      final PhoneConnection connection;
      switch (reach) {
        case PhoneReached(connection: final reached):
          connection = reached;
        case PhoneUnreachable():
          _state.value = const PhonePlaybackState(
            phase: PhonePlaybackPhase.notFound,
          );
          return;
        case PhoneRevokedUs():
          _state.value = const PhonePlaybackState(
            phase: PhonePlaybackPhase.revoked,
          );
          return;
      }
      _connection = connection;
      final files = await connection.api.files();
      if (_disposed) return;
      final file = files.where((file) => file.id == fileId).firstOrNull;
      if (file == null) {
        _state.value = const PhonePlaybackState(
          phase: PhonePlaybackPhase.fileGone,
        );
        return;
      }
      final extension = phoneFileExtension(file.name);
      final url = await _proxy.start(
        connection.api,
        fileId,
        extension: extension.isEmpty ? 'bin' : extension,
      );
      if (_disposed) {
        // The dispose stopped the proxy before this one started.
        await _proxy.stop();
        return;
      }
      _state.value = PhonePlaybackState(
        phase: PhonePlaybackPhase.playing,
        file: file,
      );
      await player.open(
        url,
        format: phoneFileFormat(file.name),
        // The phone's own word (protocol §9): a player that can refuse a
        // file must know a video from an audio file to tell a video track it
        // could not read.
        expectsVideo: file.kind == PhoneFileKind.video,
      );
    } on LanUnauthorizedException {
      if (!_disposed) {
        _state.value = const PhonePlaybackState(
          phase: PhonePlaybackPhase.revoked,
        );
      }
    } on LanException catch (error) {
      _logger.w('The phone\'s file was not opened', error: error);
      if (!_disposed) {
        _state.value = const PhonePlaybackState(
          phase: PhonePlaybackPhase.notFound,
        );
      }
    } on Object catch (error, stackTrace) {
      // A player already torn down when the screen goes away throws: that is
      // nobody's error. Before the dispose it goes to the log, and the screen
      // stops saying "opening": a proxy that does not bind, a keychain that
      // does not answer are not solved by waiting.
      if (!_disposed) {
        _logger.w(
          'Playback from the phone did not start',
          error: error,
          stackTrace: stackTrace,
        );
        _state.value = PhonePlaybackState(
          phase: PhonePlaybackPhase.failed,
          file: _state.value.file,
        );
      }
    }
  }

  // The UI shows its own text: the player's raw one goes to the log, once per
  // error.
  void _onPlayback() {
    final error = player.playback.value.error;
    if (error != null && error != _loggedError) {
      _logger.w('The player stopped on a phone\'s file: $error');
    }
    _loggedError = error;
  }

  // Someone pressed «Interrompi» on the phone: the player stops here, before
  // mpv uses up its memory and stops by itself with an error.
  void _onStoppedByPhone() {
    if (_disposed || !_proxy.stoppedByPhone.value) return;
    _logger.i('The phone stopped the playback');
    _state.value = PhonePlaybackState(
      phase: PhonePlaybackPhase.stoppedByPhone,
      file: _state.value.file,
    );
    unawaited(_stopPlayer());
  }

  Future<void> _stopPlayer() async {
    try {
      await player.stop();
    } on Object catch (error, stackTrace) {
      _logger.w(
        'Stopping the player failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  /// Once only, like `PreviewController.dispose`: the notifier calls it when
  /// the screen goes away, and `OpenPreview` when the app exits.
  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() async {
    _disposed = true;
    player.playback.removeListener(_onPlayback);
    _proxy.stoppedByPhone.removeListener(_onStoppedByPhone);
    // The proxy and the client close even if the player throws while being
    // torn down.
    try {
      await player.dispose();
    } on Object catch (error, stackTrace) {
      _logger.w(
        'Tearing down the player failed',
        error: error,
        stackTrace: stackTrace,
      );
    }
    await _proxy.stop();
    _connection?.close();
    _connection = null;
  }
}
