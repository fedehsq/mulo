import 'dart:async';

import 'package:amule_lan/amule_lan.dart';
import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

import '../models/paired_phones.dart';
import '../repositories/paired_phone_repository.dart';
import 'silent_logger.dart';

// How long to wait for the phone to forget this computer (protocol, §7).
const Duration _forgetTimeout = Duration(seconds: 5);

/// A phone reached: its pinned client, at the address that answered. Whoever
/// receives it closes it with [close].
class PhoneConnection {
  PhoneConnection._(this._http, this.api);

  final PinnedHttpClient _http;
  final PhoneApiClient api;

  void close() => _http.close();
}

/// How the search for a paired phone went.
sealed class PhoneReach {
  const PhoneReach();
}

final class PhoneReached extends PhoneReach {
  const PhoneReached(this.connection);

  final PhoneConnection connection;
}

/// No address showed its certificate (§3, §11): off, on another network, or
/// reset.
final class PhoneUnreachable extends PhoneReach {
  const PhoneUnreachable();
}

/// The phone is there and has removed this computer from its own (`401`, §7).
final class PhoneRevokedUs extends PhoneReach {
  const PhoneRevokedUs();
}

/// The phones paired with this computer and the way to reach them
/// (docs/plans/home_streaming_protocol.md, §7, §11).
///
/// It owns the list «Sul telefono» shows, and every write goes through here:
/// a successful pairing reads it again ([reload]), discovery remembers the
/// new address, «Dimentica» removes it. It never re-pairs by itself: a phone
/// that does not answer with its certificate is "not found", one that answers
/// `401` "revoked".
class PairedPhonesService {
  PairedPhonesService({
    required this._repository,
    required this._discovery,
    required this._clients,
    Logger? logger,
  }) : _logger = logger ?? silentLogger();

  final PairedPhoneRepository _repository;
  final PhoneDiscoveryService _discovery;
  final PinnedHttpClientFactory _clients;
  final Logger _logger;

  final ValueNotifier<PairedPhones> _phones = ValueNotifier(
    const PairedPhones(status: PairedPhonesStatus.loading),
  );

  ValueListenable<PairedPhones> get phones => _phones;

  /// Reads the pairings from the keychain again. A keychain that does not
  /// answer (on macOS the person can deny access) is `failed`, not an empty
  /// list: "no phones" would be false.
  Future<void> reload() async {
    try {
      _phones.value = PairedPhones(
        status: PairedPhonesStatus.ready,
        phones: await _repository.list(),
      );
    } on Object catch (error, stackTrace) {
      _logger.w(
        'Reading the paired phones failed',
        error: error,
        stackTrace: stackTrace,
      );
      _phones.value = PairedPhones(
        status: PairedPhonesStatus.failed,
        phones: _phones.value.phones,
      );
    }
  }

  /// Looks for the phone with [pin]: the last address, then a search on the
  /// network. If it answers elsewhere, the new address becomes the last one.
  Future<PhoneReach> reach(String pin) async {
    final phone = await _repository.byPin(pin);
    if (phone == null) return const PhoneUnreachable();
    switch (await _discovery.locate(phone)) {
      case PhoneNotFound():
        return const PhoneUnreachable();
      case PhoneRevoked():
        return const PhoneRevokedUs();
      case PhoneFound(:final host, :final port):
        if (host != phone.lastHost || port != phone.lastPort) {
          await _rememberAddress(phone, host, port);
        }
        final http = _clients.create(phone.pin);
        return PhoneReached(
          PhoneConnection._(
            http,
            PhoneApiClient(
              http: http,
              host: host,
              port: port,
              token: phone.token,
            ),
          ),
        );
    }
  }

  /// The finished files of the phone with [pin].
  Future<PhoneFilesResult> files(String pin) async {
    switch (await reach(pin)) {
      case PhoneUnreachable():
        return const PhoneFilesNotFound();
      case PhoneRevokedUs():
        return const PhoneFilesRevoked();
      case PhoneReached(:final connection):
        try {
          return PhoneFilesLoaded(await connection.api.files());
        } on LanUnauthorizedException {
          return const PhoneFilesRevoked();
        } on LanException catch (error) {
          // Found a moment ago and already gone, or an answer that is not the
          // protocol: for the viewer it is "can't find it" anyway, and
          // «Riprova» searches again.
          _logger.w('The phone\'s file list was not read', error: error);
          return const PhoneFilesNotFound();
        } finally {
          connection.close();
        }
    }
  }

  /// «Dimentica»: asks the phone to forget this computer, best effort (§7:
  /// 5 s, a failure is ignored), and removes it from here anyway.
  Future<void> forget(String pin) async {
    final phone = await _repository.byPin(pin);
    if (phone == null) return;
    final http = _clients.create(phone.pin);
    try {
      await PhoneApiClient(
        http: http,
        host: phone.lastHost,
        port: phone.lastPort,
        token: phone.token,
      ).forget(timeout: _forgetTimeout);
    } on LanException {
      // Best effort: the person removes it from the phone's own list.
    } finally {
      http.close();
    }
    try {
      await _repository.remove(pin);
    } on Object catch (error, stackTrace) {
      // Rethrown for the screen to say so; logged here, where the cause is.
      _logger.w(
        'The paired phone was not removed',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
    await reload();
  }

  Future<void> _rememberAddress(
    PairedPhone phone,
    String host,
    int port,
  ) async {
    try {
      await _repository.save(
        PairedPhone(
          pin: phone.pin,
          token: phone.token,
          name: phone.name,
          lastHost: host,
          lastPort: port,
          pairedAtMs: phone.pairedAtMs,
        ),
      );
    } on Object catch (error, stackTrace) {
      // The phone is reached anyway: next time discovery finds it again.
      _logger.w(
        'The phone\'s new address was not saved',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }
}
