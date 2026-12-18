import 'dart:convert';
import 'dart:io';

import 'package:amule_lan/amule_lan.dart' show LanProtocol;
import 'package:mule/config/env.dart';
import 'package:mule/config/third_party_licenses.dart';
import 'package:mule/l10n/l10n.dart';
import 'package:mule/router/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yaml/yaml.dart';
import 'package:mulo_shared/config/storage_keys.dart';

/// Guard tests for the architecture described in CLAUDE.md.
///
/// Architecture that is only written down drifts; with a test around it, it
/// changes by decision. When one of these goes red, either the code moves or
/// the rule changes **in both places** — here and in CLAUDE.md — in the same
/// commit. A guard quietly deleted to make a build pass is worth as much as
/// never having written the rule.
///
/// It grows with the project: a rule CLAUDE.md states and nobody checks here
/// is a rule that will be broken. Every new guard carries a comment saying
/// what it caught, or what it is there to prevent — that comment is what
/// stops the next person from deleting it.
void main() {
  // The list of «what is generated» lives in four places that do not look at
  // each other: this one, `tool/coverage.sh`, `tool/format.sh` and
  // `build.yaml` (`sources.exclude`). They had already started to diverge —
  // `lib/bridges/` was missing here and in `coverage.sh` — so a new generator
  // goes into all four. `analysis_options.yaml` is not among them: the
  // analyzer reads generated code too, on purpose.
  //
  // The engine packages (`packages/amule_api/lib/` and
  // `packages/amule_engine/lib/`) are read together with `lib/`: they are the
  // app's code moved out, not third-party libraries, and the layer rules
  // apply to them as before the move. One guard and one CLAUDE.md, instead of
  // three copies that drift. Likewise the preview player
  // (`packages/amule_player/lib/`): its widgets are UI, and the rules on
  // colours, measures and texts apply there too. And the MCP server
  // (`packages/amule_mcp/lib/`): another composition of the same engine, with
  // the same layers. Its `bin/` stays out, like the plugin's: an executable
  // has the console as its output, and its rules live in the MCP server's
  // guard. And the home sharing client (`packages/amule_lan/lib/`): pure Dart
  // like `amule_api`, with the same layers plus one of its own, `transport/`.
  // And the TV's player over Media3 (`packages/amule_player_media3/lib/`),
  // with the preview player's layers.
  final handwritten =
      [
            ..._dartFiles('lib'),
            ..._dartFiles(_packageLib),
            ..._dartFiles(_engineLib),
            ..._dartFiles(_playerLib),
            ..._dartFiles(_media3Lib),
            ..._dartFiles(_mcpLib),
            ..._dartFiles(_lanLib),
            ..._dartFiles(_sharedLib),
            ..._dartFiles(_tvLib),
          ]
          // Also covers `amule_api`'s `src/api/*.g.dart` and the plugin's pigeon
          // output (`src/bridges/engine_bridge.g.dart`). The rest of `src/api/`
          // — the retrofit interface and the DTOs — is hand-written (amuleapi
          // has no spec to generate it from), and the guards read it like
          // everything else.
          .where((file) => !file.path.endsWith('.g.dart'))
          // `flutter gen-l10n` output: generated like the `.g.dart` files, and
          // with the same status — it is regenerated from the .arb files, not
          // read to judge hand-written code.
          .where((file) => !file.path.startsWith('lib/l10n/generated/'))
          .where((file) => !file.path.startsWith('$_tvLib/l10n/generated/'))
          // The test helpers the package exports (`testing.dart`): they are
          // test support like `test/support/`, and they build on purpose what
          // the guards forbid to real code — a `Dio` on the fake transport, for
          // one.
          .where((file) => !file.path.startsWith(_packageTesting))
          .where((file) => !file.path.startsWith(_engineTesting))
          .where((file) => !file.path.startsWith(_playerTesting))
          .where((file) => !file.path.startsWith(_media3Testing))
          .where((file) => !file.path.startsWith(_lanTesting))
          .where((file) => !file.path.startsWith(_sharedTesting))
          .toList();

  // A file's layer is read from its path «as if it were in `lib/`»: see
  // `_asLayer`. So `under('lib/services/')` finds the package's services too.
  List<File> under(String directory) => handwritten
      .where((file) => _asLayer(file.path).startsWith(directory))
      .toList();

  // The part of a list that comes from a package. An `isNotEmpty` on the sum
  // of the trees stays green with the app's files alone: if a package stopped
  // matching `_asLayer` (a renamed layer, `src/` moved) the rules would stop
  // covering it without anything going red. That is why every layer populated
  // in more than one tree counts these too.
  List<File> inPackage(List<File> files) =>
      files.where((file) => file.path.startsWith(_packageLib)).toList();
  List<File> inEngine(List<File> files) =>
      files.where((file) => file.path.startsWith(_engineLib)).toList();
  List<File> inPlayer(List<File> files) =>
      files.where((file) => file.path.startsWith(_playerLib)).toList();
  List<File> inMedia3(List<File> files) =>
      files.where((file) => file.path.startsWith(_media3Lib)).toList();
  List<File> inMcp(List<File> files) =>
      files.where((file) => file.path.startsWith(_mcpLib)).toList();
  List<File> inLan(List<File> files) =>
      files.where((file) => file.path.startsWith(_lanLib)).toList();
  List<File> inShared(List<File> files) =>
      files.where((file) => file.path.startsWith(_sharedLib)).toList();
  List<File> inTv(List<File> files) =>
      files.where((file) => file.path.startsWith(_tvLib)).toList();
  List<File> inTvTree(List<File> files, String tree) =>
      files.where((file) => file.path.startsWith('$_tvRoot/$tree/')).toList();

  void expectNoImport(
    List<File> files,
    Pattern forbidden, {
    required String reason,
  }) {
    final offenders = [
      for (final file in files)
        if (_imports(file).any((line) => line.contains(forbidden))) file.path,
    ];
    expect(offenders, isEmpty, reason: reason);
  }

  // --- Dependency direction ------------------------------------------------
  //
  // Every guard on a populated layer ends with `expect(..., isNotEmpty)` on
  // the list of files read: without it, a guard that finds no files always
  // passes, and that is the quietest way to lose a rule. The layers still
  // empty (today `lib/utils`) have no `isNotEmpty` of their own — when they
  // are read together with a full layer, they pass through it: the test «the
  // layers still empty are declared» below keeps count. `lib/widgets` filled
  // up with the technical details, and has had its own since.

  // «Flutter UI types», per CLAUDE.md, is not just `material.dart`: a model
  // that imports `widgets.dart` or `painting.dart` depends on the UI exactly
  // the same way. One list for models, services and repositories: three
  // hand-written lists had already diverged, and two of three let
  // `package:flutter/widgets.dart` through. Since Flutter 3.50 Material and
  // Cupertino are separate packages, `material_ui` and `cupertino_ui`: they
  // are UI exactly like the framework libraries they replace. And `dart:ui`,
  // the graphics engine under all of them: a `Color` or a `Size` taken from
  // there ties a service to the binding as much as `widgets.dart`, and the
  // list did not see it.
  const uiImports = [
    'dart:ui',
    'package:flutter/material.dart',
    'package:material_ui/material_ui.dart',
    'package:cupertino_ui/cupertino_ui.dart',
    'package:flutter/widgets.dart',
    'package:flutter/cupertino.dart',
    'package:flutter/painting.dart',
    'package:flutter/rendering.dart',
  ];

  test('domain models know neither the DTOs nor the framework', () {
    final models = under('lib/models/');
    expect(models, isNotEmpty);
    expect(inPackage(models), isNotEmpty);
    expect(inEngine(models), isNotEmpty);
    expect(inLan(models), isNotEmpty);
    expectNoImport(
      models,
      '/api/',
      reason:
          'a model that builds itself from a DTO is coupled to the wire '
          'format: the conversion goes in lib/mappers/',
    );
    for (final forbidden in [
      'package:hooks_riverpod',
      'package:flutter_riverpod',
      'package:riverpod',
      ...uiImports,
      'package:go_router',
    ]) {
      expectNoImport(
        models,
        forbidden,
        reason: '$forbidden must not enter lib/models/',
      );
    }
  });

  test('services are pure Dart, with no Riverpod or widgets', () {
    final services = under('lib/services/');
    expect(services, isNotEmpty);
    expect(inPackage(services), isNotEmpty);
    expect(inEngine(services), isNotEmpty);
    expect(inMcp(services), isNotEmpty);
    expect(inLan(services), isNotEmpty);
    // `flutter_riverpod` next to the other two, here and in every similar
    // list: it is the same Riverpod under another package name, and
    // `package:riverpod` is not a substring of it — a break test let it
    // through.
    for (final forbidden in [
      'package:hooks_riverpod',
      'package:flutter_riverpod',
      'package:riverpod',
      ...uiImports,
      'package:go_router',
    ]) {
      expectNoImport(
        services,
        forbidden,
        reason:
            'a service must be constructible with no Flutter binding; '
            '$forbidden ties it to the UI',
      );
    }
  });

  test('repositories do not depend on Riverpod', () {
    // They stay constructible in a test with no container: that is what makes
    // the translation of transport errors testable.
    final dataAccess = under('lib/repositories/');
    expect(dataAccess, isNotEmpty);
    // The apps' one: the paired phones (`PairedPhoneRepository`), in
    // `mulo_shared` since the TV uses it too.
    expect(inShared(dataAccess), isNotEmpty);
    expect(inPackage(dataAccess), isNotEmpty);
    expect(inEngine(dataAccess), isNotEmpty);
    expect(inMcp(dataAccess), isNotEmpty);
    for (final forbidden in [
      'package:hooks_riverpod',
      'package:flutter_riverpod',
      'package:riverpod',
      ...uiImports,
    ]) {
      expectNoImport(
        dataAccess,
        forbidden,
        reason: '$forbidden in a repository',
      );
    }
  });

  test('the UI does not reach the DTOs, the repositories or the transport', () {
    // `lib/widgets/` together with `lib/screens/`: a promoted widget is still
    // UI, and a rule that names only `screens/` stops applying the moment
    // something moves out of it.
    final ui = [...under('lib/screens/'), ...under('lib/widgets/')];
    expect(ui, isNotEmpty);
    expect(under('lib/widgets/'), isNotEmpty);
    expect(inPlayer(under('lib/widgets/')), isNotEmpty);
    // `/services/` included: a screen imported a service just for an enum,
    // and the next step is calling it without going through the notifier.
    //
    // The transport and keychain packages by name: a widget that imports
    // `dio` builds its own call (or reads a `DioException`) skipping
    // repository and interceptor, and one that imports the keychain reads a
    // secret without going through the repository that keeps its key fixed.
    // The path lines above do not see it: these are package imports.
    for (final forbidden in [
      '/api/',
      '/repositories/',
      '/services/',
      'package:dio/',
      'package:retrofit/',
      'package:flutter_secure_storage/',
    ]) {
      expectNoImport(
        ui,
        forbidden,
        reason:
            'the UI goes through providers and domain models, not $forbidden',
      );
    }
  });

  test('neither the UI nor the providers touch storage', () {
    // CLAUDE.md, *Persistence*: «never read or write storage from screens,
    // widgets or providers». The rule had no guard. Storage is reached
    // through an import: `dart:io` (a `File` read or written on the spot),
    // the keychain, the preferences, the system folders. A provider that
    // reads a file by itself is a hidden repository, without the error
    // translation and without a test that builds it.
    final readers = [
      ...under('lib/screens/'),
      ...under('lib/widgets/'),
      ...under('lib/providers/'),
    ];
    expect(under('lib/providers/'), isNotEmpty);
    expect(inPlayer(under('lib/widgets/')), isNotEmpty);
    for (final forbidden in [
      'dart:io',
      'package:flutter_secure_storage/',
      'package:shared_preferences/',
      'package:path_provider/',
    ]) {
      expectNoImport(
        readers,
        forbidden,
        reason:
            '$forbidden in the UI or in a provider: storage goes through '
            'a repository',
      );
    }
  });

  test('the generated DTOs are touched only by whoever translates them', () {
    expect(_dartFiles('$_packageLib/src/api'), isNotEmpty);
    expect(inPackage(under('lib/mappers/')), isNotEmpty);
    expect(inPackage(under('lib/exceptions/')), isNotEmpty);
    final offenders = [
      for (final file in handwritten)
        if (!_asLayer(file.path).startsWith('lib/mappers/') &&
            !_asLayer(file.path).startsWith('lib/repositories/') &&
            file.path != '$_packageLib/amule_api.dart' &&
            _imports(file).any((line) => line.contains('/api/')))
          file.path,
    ];

    // The repositories and the mappers use them, the public barrel exports the
    // client's class: nobody else. The bootstrap and the providers were on the
    // list when they built the client themselves; today `AmuleEngine.start`
    // builds it, from the barrel, and an exception left open let a DTO reach a
    // provider without anything going red.
    expect(offenders, isEmpty);

    // The package's public barrel exports only the client's class, which
    // `AmuleEngine.start`, in the engine plugin, builds; the DTOs do not leave
    // the package. One more `export` would put them in the UI's hands with an
    // import that does not name `/api/`, and the line above would not see it.
    final apiExports = [
      for (final file in [
        File('$_packageLib/amule_api.dart'),
        File('$_packageLib/models.dart'),
      ])
        for (final line in _imports(file))
          if (line.contains('/api/')) line,
    ];
    expect(apiExports, [
      "export 'src/api/amule_api_client.dart' show AmuleApiClient;",
    ]);

    // `models.dart` is what the UI may import (the guard «see only
    // `models.dart` of the engine», further down): it counts only while it
    // holds models and exceptions. An `export 'src/services/…'` added there
    // would put the services in the screens' hands with an import that stays
    // compliant, and the import guard would not see it.
    for (final (barrel, allowed) in [
      (
        '$_packageLib/models.dart',
        RegExp(r"^export 'src/(?:models|exceptions)/"),
      ),
      ('$_engineLib/models.dart', RegExp(r"^export 'src/models/")),
      ('$_lanLib/models.dart', RegExp(r"^export 'src/(?:models|exceptions)/")),
    ]) {
      final exports = _imports(File(barrel));
      expect(exports, isNotEmpty, reason: '$barrel: zero exports read');
      expect(
        exports.where((line) => !allowed.hasMatch(line)),
        isEmpty,
        reason: '$barrel exports only models and exceptions',
      );
    }
  });

  test('the engine package is pure Dart, and does not know the app', () {
    // The engine moved into `packages/amule_api` to be reused outside this
    // app: a Flutter import would make it a Flutter package again, one of
    // `package:mule/` would tie it to the app that uses it — and the
    // dependency would become circular again.
    final package = handwritten
        .where((file) => file.path.startsWith(_packageLib))
        .toList();
    expect(package, isNotEmpty);
    for (final forbidden in [
      'package:flutter/',
      'package:flutter_test/',
      'package:hooks_riverpod',
      'package:flutter_riverpod',
      'package:riverpod',
      'package:go_router',
      'package:mule/',
      'dart:ui',
      // The project's other two packages sit above it: the plugin uses it,
      // the player is Flutter. Importing them would make it Flutter again,
      // and the dependency would become circular.
      'package:amule_engine',
      'package:amule_player',
    ]) {
      expectNoImport(
        package,
        forbidden,
        reason: '$forbidden inside packages/amule_api',
      );
    }

    // The list above says what does not get in, and lets everything else
    // through: a break test with `package:flutter_hooks` — Flutter under
    // another name — passed. In the workspace the analyzer resolves every
    // package any member declares, so the import compiles even if the
    // package's pubspec does not name it. Hence also the list of what gets
    // in: the Dart libraries (not `dart:ui`, already forbidden above), the
    // `dependencies` of its pubspec, itself and relative paths.
    final dependencies =
        ((loadYaml(File('$_packageRoot/pubspec.yaml').readAsStringSync())
                    as Map)['dependencies']
                as Map)
            .keys
            .cast<String>();
    expect(dependencies, isNotEmpty);
    final allowed = RegExp(
      "^(?:import|export) '(?:dart:(?!ui\\b)|"
      "package:(?:amule_api|${dependencies.join('|')})/|(?!\\w+:))",
    );
    expect(
      [
        for (final file in package)
          for (final line in _imports(file))
            if (!allowed.hasMatch(line)) '${file.path}: $line',
      ],
      isEmpty,
      reason: 'packages/amule_api imports only Dart and its dependencies',
    );
  });

  test('the engine plugin does not know the app', () {
    // The plugin is Flutter (a foreground service and a channel cannot be
    // done otherwise), but like `amule_api` it must be able to serve another
    // app: an import of `package:mule/` would tie it to this one, and the
    // dependency would become circular again. Riverpod and the router are the
    // app's choices, not the engine's.
    final engine = handwritten
        .where((file) => file.path.startsWith(_engineLib))
        .toList();
    expect(engine, isNotEmpty);
    for (final forbidden in [
      'package:mule/',
      'package:hooks_riverpod',
      'package:flutter_riverpod',
      'package:riverpod',
      'package:go_router',
      ...uiImports,
    ]) {
      expectNoImport(
        engine,
        forbidden,
        reason: '$forbidden inside packages/amule_engine',
      );
    }
  });

  test('the engine plugin does not carry the app\'s name', () {
    // What was there before the plugin: the app's Kotlin package in every
    // file, the wake locks' prefix, the name of the copies' folder, the UPnP
    // mappings' description, the Activity to reopen written by name. Each of
    // these is now a field of `AmuleEngineConfig` or a resource the app
    // overrides; a name written again in the plugin is another app that would
    // receive ours. Comments included: that is where the name gets copied
    // first, and from comment to code is a short step.
    // `\b` before `mulo`: «accumulo», «cumulo», «simulo» in an Italian
    // comment are not the name, and without it they went red; «Mulo.» is, and
    // stays.
    final identity = RegExp(
      r'\bmulo|mule4dummies|fedeveloper',
      caseSensitive: false,
    );
    final trees = {
      for (final tree in [
        '$_engineRoot/lib',
        '$_engineRoot/test',
        '$_engineRoot/pigeons',
        '$_engineRoot/android/src',
      ])
        tree: _textFiles(tree),
      // What the package carries besides the code: the executable the app's
      // Xcode build phase calls, the binaries script, the example and the
      // iOS side (a Swift package, read through git: its LocalEngine/ is
      // two frameworks on a developer's disk, not text we write). A host app
      // that takes the plugin from git gets them, like `lib/`. Not the `.md`
      // files: the docs may name the app the plugin comes from (see
      // CLAUDE.md), the code and the resources may not.
      for (final tree in ['bin', 'tool', 'example', 'ios'])
        '$_engineRoot/$tree': _publishedFiles(
          '$_engineRoot/$tree',
        ).where((file) => !file.path.endsWith('.md')).toList(),
    };
    for (final entry in trees.entries) {
      expect(entry.value, isNotEmpty, reason: '${entry.key}: zero files read');
    }
    final offenders = [
      for (final file in [
        File('$_engineRoot/pubspec.yaml'),
        File('$_engineRoot/android/build.gradle.kts'),
        // Carried with the plugin, and the one file naming the iOS
        // engine's release, on the public repository's URL.
        File('$_engineRoot/amule_release.properties'),
        for (final files in trees.values) ...files,
      ])
        if (identity.firstMatch(
              file.readAsStringSync().replaceAll(_publicRepository, ''),
            )
            case final match?)
          '${file.path}: ${match.group(0)}',
    ];
    expect(offenders, isEmpty);
  });

  test('the engine client does not carry the app\'s name', () {
    // The same ban as the plugin's and the player's, for the third reusable
    // package: `amule_api` is written to serve another app too, and our name
    // written inside would sit in someone else's house. The two twin guards
    // existed, this one did not — and this package is the one most suited to
    // being used on its own (the example is a command-line client).
    // `\b` before `mulo`: «accumulo», «cumulo», «simulo» in an Italian
    // comment are not the name, and without it they went red; «Mulo.» is, and
    // stays.
    final identity = RegExp(
      r'\bmulo|mule4dummies|fedeveloper',
      caseSensitive: false,
    );
    final trees = {
      for (final tree in ['lib', 'test'])
        '$_packageRoot/$tree': _textFiles('$_packageRoot/$tree'),
      '$_packageRoot/example': _publishedFiles(
        '$_packageRoot/example',
      ).where((file) => !file.path.endsWith('.md')).toList(),
    };
    for (final entry in trees.entries) {
      expect(entry.value, isNotEmpty, reason: '${entry.key}: zero files read');
    }
    final offenders = [
      for (final file in [
        File('$_packageRoot/pubspec.yaml'),
        for (final files in trees.values) ...files,
      ])
        if (identity.firstMatch(
              file.readAsStringSync().replaceAll(_publicRepository, ''),
            )
            case final match?)
          '${file.path}: ${match.group(0)}',
    ];
    expect(offenders, isEmpty);
  });

  test('the home sharing client is pure Dart, and does not know the app', () {
    // `packages/amule_lan` talks to the phone that shares the files: the
    // pairing listener, the client pinned to the certificate, the search
    // after an address change, the proxy for mpv. It is made to serve a
    // client that is not this app too (a TV, tomorrow), and the phone's
    // server is in the plugin: an import of the plugin, the player or the
    // engine client would tie it to them, one of Flutter or Riverpod would
    // make it a Flutter package again. The same rules as `amule_api`, with
    // the extra layer (`transport/`) counted like the others.
    final lan = handwritten
        .where((file) => file.path.startsWith(_lanLib))
        .toList();
    expect(lan, isNotEmpty);
    // A non-empty share for every populated layer: if `src/` moved or a
    // layer were renamed, the layer guards would stop reading it without
    // going red.
    for (final layer in [
      'lib/models/',
      'lib/services/',
      'lib/transport/',
      'lib/server/',
      'lib/exceptions/',
    ]) {
      expect(inLan(under(layer)), isNotEmpty, reason: '$_lanLib: $layer empty');
    }
    // `server/` is the phone's side served from Dart (the iPhone,
    // docs/plans/ios.md, phase 6): it sits above the others, and nothing
    // below calls it — a transport or a service that imported the server
    // would tie the client to the phone's state.
    expect(
      [
        for (final file in [
          ...inLan(under('lib/transport/')),
          ...inLan(under('lib/services/')),
          ...inLan(under('lib/models/')),
        ])
          for (final line in _imports(file))
            if (line.contains('/server/')) '${file.path}: $line',
      ],
      isEmpty,
      reason: 'packages/amule_lan: only the server imports the server',
    );
    // `transport/` sits below the services: it serves them, it does not
    // call them. The pinned client and the proxy imported the fingerprint
    // hash from `services/pairing_crypto.dart`, and a transport that imports
    // a service is one step from calling it — the dependency would go round
    // in a circle. What both layers need sits outside the layers
    // (`src/pairing_crypto.dart`, like `lan_protocol.dart`).
    expect(
      [
        for (final file in inLan(under('lib/transport/')))
          for (final line in _imports(file))
            if (line.contains('/services/')) '${file.path}: $line',
      ],
      isEmpty,
      reason: 'packages/amule_lan: the transport does not import services',
    );
    for (final forbidden in [
      'package:flutter/',
      'package:flutter_test/',
      'package:hooks_riverpod',
      'package:flutter_riverpod',
      'package:riverpod',
      'package:go_router',
      'package:mule/',
      'dart:ui',
      'package:amule_api',
      'package:amule_engine',
      'package:amule_player',
    ]) {
      expectNoImport(
        lan,
        forbidden,
        reason: '$forbidden inside packages/amule_lan',
      );
    }
    // And the list of what gets in, for the reason written in the
    // `amule_api` guard: in the workspace an import the pubspec does not
    // name compiles anyway.
    final dependencies =
        ((loadYaml(File('$_lanRoot/pubspec.yaml').readAsStringSync())
                    as Map)['dependencies']
                as Map)
            .keys
            .cast<String>();
    expect(dependencies, isNotEmpty);
    final allowed = RegExp(
      "^(?:import|export) '(?:dart:(?!ui\\b)|"
      "package:(?:amule_lan|${dependencies.join('|')})/|(?!\\w+:))",
    );
    expect(
      [
        for (final file in lan)
          for (final line in _imports(file))
            if (!allowed.hasMatch(line)) '${file.path}: $line',
      ],
      isEmpty,
      reason: 'packages/amule_lan imports only Dart and its dependencies',
    );

    // No app name, as in the other packages: the link's scheme, the port
    // and the DNS-SD type are passed by the app. The protocol fixtures
    // included (scheme `example`, names `Desktop` and `Phone`): the plugin's
    // Kotlin suite reads them too, and a name there would end up in its
    // tests. As for the examples, the files git does not ignore; the `.md`
    // files stay out, and may name it.
    final identity = RegExp(
      r'\bmulo|mule4dummies|fedeveloper',
      caseSensitive: false,
    );
    final trees = {
      for (final tree in ['lib', 'test', 'tool', 'example'])
        '$_lanRoot/$tree': _publishedFiles(
          '$_lanRoot/$tree',
        ).where((file) => !file.path.endsWith('.md')).toList(),
    };
    for (final entry in trees.entries) {
      expect(entry.value, isNotEmpty, reason: '${entry.key}: zero files read');
    }
    expect(
      trees['$_lanRoot/test']!.where((file) => file.path.endsWith('.json')),
      isNotEmpty,
      reason: '$_lanRoot/test: no fixture read',
    );
    expect([
      for (final file in [
        File('$_lanRoot/pubspec.yaml'),
        for (final files in trees.values) ...files,
      ])
        if (identity.firstMatch(
              file.readAsStringSync().replaceAll(_publicRepository, ''),
            )
            case final match?)
          '${file.path}: ${match.group(0)}',
    ], isEmpty);

    // The engine plugin does not depend on `amule_lan` (protocol, §1): it
    // does not know the sharing values, which it receives from the app in
    // `AmuleLanShareConfig`. An added dependency would tie it to a package
    // it does not need, and the import would pass the plugin guard, which
    // does not name `package:amule_lan`.
    final engineDependencies =
        (loadYaml(File('$_engineRoot/pubspec.yaml').readAsStringSync())
                as Map)['dependencies']
            as Map;
    expect(engineDependencies, isNotEmpty);
    expect(engineDependencies.containsKey('amule_lan'), isFalse);
    expectNoImport(
      handwritten.where((file) => file.path.startsWith(_engineLib)).toList(),
      'package:amule_lan',
      reason: 'the engine plugin does not depend on amule_lan',
    );
  });

  test('the preview player knows neither the app nor the engine', () {
    // A separate package, MIT-licensed, so that it can serve another app: it
    // receives a URL, the available ranges, the texts and the style, and does
    // not know where they come from. An import of the engine or the app would
    // tie it to them, and the product name written inside would be ours in
    // someone else's house.
    final player = handwritten
        .where((file) => file.path.startsWith(_playerLib))
        .toList();
    expect(player, isNotEmpty);
    for (final forbidden in [
      'package:mule/',
      'package:amule_api',
      'package:amule_engine',
      'package:hooks_riverpod',
      'package:flutter_riverpod',
      'package:riverpod',
      'package:go_router',
    ]) {
      expectNoImport(
        player,
        forbidden,
        reason: '$forbidden inside packages/amule_player',
      );
    }
    // `\b` before `mulo`: «accumulo», «cumulo», «simulo» in an Italian
    // comment are not the name, and without it they went red; «Mulo.» is, and
    // stays.
    final identity = RegExp(
      r'\bmulo|mule4dummies|fedeveloper',
      caseSensitive: false,
    );
    // Its Android side and the bridge's schema too, as the engine plugin's:
    // they go with the package to any app that takes it, and a Kotlin
    // package or a view type named after the app would be ours in every app
    // that plays with it.
    final android = _textFiles('$_playerRoot/android/src');
    final pigeons = _textFiles('$_playerRoot/pigeons');
    expect(android, isNotEmpty, reason: '$_playerRoot/android: zero files');
    expect(pigeons, isNotEmpty, reason: '$_playerRoot/pigeons: zero files');
    final trees = [
      ..._textFiles('$_playerRoot/lib'),
      ..._textFiles('$_playerRoot/test'),
      ...android,
      ...pigeons,
      File('$_playerRoot/pubspec.yaml'),
      File('$_playerRoot/android/build.gradle.kts'),
    ];
    // The example goes with the package, as for the engine plugin;
    // the `.md` files stay out for the same reason.
    final example = _publishedFiles(
      '$_playerRoot/example',
    ).where((file) => !file.path.endsWith('.md')).toList();
    expect(
      example,
      isNotEmpty,
      reason: '$_playerRoot/example: zero files read',
    );
    trees.addAll(example);
    final offenders = [
      for (final file in trees)
        if (identity.firstMatch(
              file.readAsStringSync().replaceAll(_publicRepository, ''),
            )
            case final match?)
          '${file.path}: ${match.group(0)}',
    ];
    expect(offenders, isEmpty);
  });

  test('the MCP server is pure Dart, and does not know the app', () {
    // The MCP server is another process that composes the same engine: pure
    // Dart like `amule_api`, compilable into an executable without Flutter.
    // Not the plugin (Flutter, GPL, and it starts the engine: the server finds
    // it running, or opens the app that starts it), and it reads the keychain
    // with `security`, not with `flutter_secure_storage`, which is a Flutter
    // plugin.
    final mcp = handwritten
        .where((file) => file.path.startsWith(_mcpLib))
        .toList();
    expect(mcp, isNotEmpty);
    for (final forbidden in [
      'package:flutter/',
      'package:hooks_riverpod',
      'package:flutter_riverpod',
      'package:riverpod',
      'package:go_router',
      'package:mule/',
      'dart:ui',
      'package:amule_engine',
      'package:amule_player',
      'package:flutter_secure_storage',
    ]) {
      expectNoImport(
        mcp,
        forbidden,
        reason: '$forbidden inside packages/amule_mcp',
      );
    }
    // Also the list of what gets in, for the reason written in the
    // `amule_api` guard: in the workspace an import the pubspec does not name
    // compiles anyway.
    final dependencies =
        ((loadYaml(File('$_mcpRoot/pubspec.yaml').readAsStringSync())
                    as Map)['dependencies']
                as Map)
            .keys
            .cast<String>();
    expect(dependencies, isNotEmpty);
    final allowed = RegExp(
      "^(?:import|export) '(?:dart:(?!ui\\b)|"
      "package:(?:amule_mcp|${dependencies.join('|')})/|(?!\\w+:))",
    );
    expect(
      [
        for (final file in mcp)
          for (final line in _imports(file))
            if (!allowed.hasMatch(line)) '${file.path}: $line',
      ],
      isEmpty,
      reason: 'packages/amule_mcp imports only Dart and its dependencies',
    );

    // No app name, as in the other packages: the keychain key and the app's
    // path come from the command line. The `.md` files stay out, and may name
    // it.
    final identity = RegExp(
      r'\bmulo|mule4dummies|fedeveloper',
      caseSensitive: false,
    );
    final trees = {
      for (final tree in ['lib', 'test', 'bin'])
        '$_mcpRoot/$tree': _textFiles('$_mcpRoot/$tree'),
    };
    for (final entry in trees.entries) {
      expect(entry.value, isNotEmpty, reason: '${entry.key}: zero files read');
    }
    expect([
      for (final file in [
        File('$_mcpRoot/pubspec.yaml'),
        for (final files in trees.values) ...files,
      ])
        if (identity.firstMatch(
              file.readAsStringSync().replaceAll(_publicRepository, ''),
            )
            case final match?)
          '${file.path}: ${match.group(0)}',
    ], isEmpty);
  });

  test('the MCP server: stdout is the protocol', () {
    // Only JSON-RPC lines go through stdout: one log line there and the
    // client closes the connection. The log guard already holds `lib/` (no
    // `print`, no `stdout`); `bin/` is outside `handwritten`, so here: no
    // `print` nor writes to `stdout`, and every `Logger` built with an
    // explicit output — `logger`'s default one writes to stdout.
    final bin = _dartFiles('$_mcpRoot/bin');
    expect(bin, isNotEmpty);
    expect(
      [
        for (final file in bin)
          if (RegExp(
            r'(?<![\w.])(?:print|debugPrint)\s*\(|'
            r'(?<![\w.])stdout\s*\.\s*(?:write|add)',
          ).hasMatch(_withoutComments(file)))
            file.path,
      ],
      isEmpty,
      reason: 'only the MCP protocol on stdout',
    );
    final loggers = [
      for (final file in bin)
        for (final match in RegExp(
          r'\bLogger\s*\(([^;]*)\)',
        ).allMatches(_withoutComments(file)))
          (file.path, match.group(1)!),
    ];
    expect(loggers, isNotEmpty);
    expect(
      [
        for (final (path, arguments) in loggers)
          if (!RegExp(r'\boutput\s*:').hasMatch(arguments)) path,
      ],
      isEmpty,
      reason: 'a Logger without `output:` writes to stdout',
    );
  });

  test(
    'the MCP server reads the app\'s secrets in one place, and does not write them',
    () {
      // The app keeps the engine's password; the server reads it with
      // `security find-generic-password` on macOS and with PowerShell's
      // `ProtectedData` on Windows, each from a single file, and only the
      // first starts processes, with `SystemCommands`, for the second and for
      // whoever opens the app too. An `add-generic-password` or a `delete-…`
      // would change the secrets under the app, which could no longer get into
      // its engine; the same for a file rewritten or deleted on Windows.
      final mcp = handwritten
          .where((file) => file.path.startsWith(_mcpLib))
          .toList();
      expect(mcp, isNotEmpty);
      const keychain =
          '$_mcpLib/src/repositories/macos_keychain_password_repository.dart';
      expect(
        [
          for (final file in mcp)
            if (_withoutComments(file).contains('generic-password')) file.path,
        ],
        [keychain],
      );
      expect(
        RegExp(
          r'(?:add|delete|set)-generic-password',
        ).hasMatch(_withoutComments(File(keychain))),
        isFalse,
      );
      const windows =
          '$_mcpLib/src/repositories/'
          'windows_secure_storage_password_repository.dart';
      expect(
        [
          for (final file in mcp)
            if (_withoutComments(file).contains('ProtectedData')) file.path,
        ],
        [windows],
      );
      // The file's Dart side does not write: no `File.write…`, `delete`,
      // `rename`.
      expect(
        RegExp(
          r'\.(?:write|delete|rename)',
          caseSensitive: false,
        ).hasMatch(_withoutComments(File(windows))),
        isFalse,
        reason: 'the secrets file on Windows is only read',
      );
      // And the PowerShell scripts, in every file that composes one: they are
      // read in the source's strings, without comments. No cmdlet or .NET
      // method that writes, moves, copies or deletes a file, no redirection
      // (`>`, `2>`), and no `Protect`: decrypting yes, encrypting again no.
      // Case-insensitive: PowerShell does not tell them apart.
      //
      // Every file that names PowerShell outside a comment, since the review
      // of 2026-11-28: the list was the files calling `powershellArguments`
      // or `powershellLiteral`, and a new one passing
      // `['-Command', 'Remove-Item …']` straight to `powershellPath(…)` was
      // never read. The composition root joins it, for its `powershellPath`.
      final scripts = [
        for (final file in mcp)
          if (RegExp(
            r'powershell',
            caseSensitive: false,
          ).hasMatch(_withoutComments(file)))
            file.path,
      ]..sort();
      expect(
        scripts,
        [
          '$_mcpLib/src/amule_mcp.dart',
          '$_mcpLib/src/powershell.dart',
          '$_mcpLib/src/services/engine_launcher.dart',
          windows,
        ]..sort(),
        reason: 'a new file that composes PowerShell joins this list',
      );
      // The second half was added at the project review of 2026-11-27: a
      // `[IO.File]::AppendAllText`, a `::Create(`/`::Open(` stream, a
      // `Tee-Object`, an `Export-Csv` or a `Set-ItemProperty` (the registry)
      // writes as well as the cmdlets above, and the list let them through.
      // `Get-ItemProperty` reads, and stays allowed. The instance methods
      // came after (a review of 2026-11-28): a `FileInfo` writes through
      // `.Delete(`, `.MoveTo(`, `.CopyTo(` or `.Create(`, and
      // `Invoke-WebRequest -OutFile` writes a download to disk.
      final writes = RegExp(
        r'::Protect\(|\b(?:Remove-Item|Set-Content|Add-Content|Clear-Content|'
        r'Out-File|Move-Item|Copy-Item|Rename-Item|New-Item)\b|'
        r'::(?:Move|Replace|Copy|Delete)\(|::Write|>|'
        r'::Append|::Create\(|::Open\(|\bTee-Object\b|\bExport-|'
        r'\b(?:Set|New|Remove|Rename|Copy|Move|Clear)-ItemProperty\b|'
        r'\.(?:Delete|MoveTo|CopyTo|Create)\(|-OutFile\b|'
        // The review of 2026-11-28: the aliases of the cmdlets above, which
        // PowerShell runs the same (`ri`, `del`, `sc`, `ni`, `cp`, `tee`…),
        // as whole words; an environment variable set for the user or the
        // machine; and an archive written with `-DestinationPath`.
        r'(?<![\w-])(?:ri|rm|rmdir|del|erase|rd|sc|ac|clc|ni|md|mkdir|mi|'
        r'move|mv|cp|copy|cpi|cpp|ren|rni|rnp|clp|sp|si|rp|mp|tee|epcsv|'
        r'epal|Set-Item|Set-Acl)(?![\w-])|'
        r'SetEnvironmentVariable|-DestinationPath\b',
        caseSensitive: false,
      );
      expect(
        [
          for (final path in scripts)
            for (final literal in _stringLiterals(_withoutComments(File(path))))
              if (writes.hasMatch(literal)) '$path: $literal',
        ],
        isEmpty,
        reason: 'the MCP server\'s PowerShell scripts only read',
      );
      // `SystemCommands` starts processes for everyone: the keychain, the
      // Windows file and whoever opens the app.
      expect(
        [
          for (final file in mcp)
            if (RegExp(r'\bProcess\s*\.').hasMatch(_withoutComments(file)))
              file.path,
        ],
        [keychain],
      );
    },
  );

  test('the MCP server layer sees only the engine\'s models', () {
    // The server translates between protocol and services: arguments in,
    // JSON out. An import of the repository or the transport there would be a
    // tool that skips the services — the space check, the anti-fake filter,
    // the copy before deleting.
    final server = handwritten
        .where((file) => file.path.startsWith('$_mcpLib/src/server/'))
        .toList();
    expect(server, isNotEmpty);
    final allowed = RegExp(
      r"^(?:import|export) '(?:dart:|package:amule_api/models\.dart'|"
      r"package:dart_mcp/|\.\./services/|(?!\w+:)(?!\.\./))",
    );
    expect([
      for (final file in server)
        for (final line in _imports(file))
          if (!allowed.hasMatch(line)) '${file.path}: $line',
    ], isEmpty);
  });

  test('the engine\'s secrets are read in the format they are written in', () {
    // The plugin writes a JSON into the keychain (`_serializeEngineSecrets`),
    // and the MCP server reads its password (`apiPasswordFromSecrets`): two
    // sides in two packages that do not import each other. A key renamed on
    // one side only would leave the server with «the item does not hold the
    // secrets».
    final writer = _withoutComments(
      File('$_engineLib/src/repositories/engine_secret_repository.dart'),
    );
    final reader = _withoutComments(
      File('$_mcpLib/src/repositories/macos_keychain_password_repository.dart'),
    );
    final written = RegExp(
      r"'api'\s*:\s*secrets\.apiPassword",
    ).hasMatch(writer);
    expect(written, isTrue, reason: 'the plugin writes the password in `api`');
    expect(
      RegExp(r"decoded\['api'\]").hasMatch(reader),
      isTrue,
      reason: 'the MCP server reads it from `api`',
    );
    // On Windows the same JSON sits inside `flutter_secure_storage`'s file: it
    // is read with the same function, not with a second copy of the key.
    expect(
      _withoutComments(
        File(
          '$_mcpLib/src/repositories/'
          'windows_secure_storage_password_repository.dart',
        ),
      ),
      contains('apiPasswordFromSecrets('),
      reason: 'on Windows the password is read with apiPasswordFromSecrets',
    );
  });

  test('the secrets folder on Windows does not move', () {
    // On Windows `flutter_secure_storage` keeps the engine's secrets in
    // `%APPDATA%\<CompanyName>\<ProductName>\flutter_secure_storage.dat`, and
    // the two names come from `Runner.rc`: they are part of the key, like
    // `secretsKey`. Changing `CompanyName` moves the file: the app starts
    // again with new secrets, and the MCP server's configuration
    // (`--secure-storage-file`) finds nothing anymore. The product-name guard
    // already holds `ProductName`. If one day it is changed on purpose, this
    // guard and CLAUDE.md (*Persistence*) change together.
    expect(
      RegExp(r'VALUE "CompanyName", "([^"]*)"')
          .firstMatch(File('windows/runner/Runner.rc').readAsStringSync())
          ?.group(1),
      'com.fedeveloper',
    );
  });

  test(
    'the Windows installer is the committed script, over the zip\'s folder',
    () {
      // Text checks, like the licences': the installer is built only on a
      // release tag. The workflow must compile this script and give it the
      // zip's own folder (zlib.dll gone, licences in), or the two Windows
      // downloads ship different files. The AppId is what lets a new version
      // replace the old one in place: a new one installs a second copy. Per
      // user, so no UAC; and no [UninstallDelete], so uninstalling never
      // touches the person's data (CLAUDE.md, Platforms).
      //
      // Hardened at the review of 2026-11-28. [InstallDelete] empties {app},
      // so {app} must never be a folder the person picked: `DisableDirPage`
      // is `yes` (at `auto` the folder page comes back on a fresh install),
      // and PrepareToInstall refuses a /DIR= that names a folder with files
      // in it — read from the uninstall key, never deleting. Deleting is
      // Inno's own job, from the sections: no DelTree, DeleteFile,
      // DelayDeleteFile or RemoveDir in [Code], nor an Exec of rd, del or
      // Remove-Item, where an uninstall hook could reach the data.
      // `PrivilegesRequiredOverridesAllowed` would let /ALLUSERS turn the
      // per-user install into an administrator's one. Inno's section names
      // and keys are case-insensitive, and a `;` line is a comment: a
      // commented-out `Source:` used to pass.
      final installer = [
        for (final step in _windowsReleaseSteps())
          if (step['name'] == 'Build the installer')
            for (final line in (step['run'] as String).split('\n')) line.trim(),
      ];
      expect(
        installer,
        contains(r"$stage = Join-Path $env:RUNNER_TEMP 'Mulo'"),
        reason: 'the installer step stages the zip\'s folder',
      );
      expect(installer.where((line) => line.startsWith('& \$env:ISCC ')), [
        allOf(
          contains(r'"/DStageDir=$stage"'),
          endsWith(' apps/mulo/windows/installer/mulo.iss'),
        ),
      ], reason: 'ISCC compiles the committed script over the zip\'s folder');

      final lines = [
        for (final line in File('windows/installer/mulo.iss').readAsLinesSync())
          if (!line.trimLeft().startsWith(';')) line.trim(),
      ];
      final iss = lines.join('\n');
      String? setting(String key) {
        final values = [
          for (final line in lines)
            if (RegExp(
                  '^$key\\s*=\\s*(.*)\$',
                  caseSensitive: false,
                ).firstMatch(line)
                case final match?)
              match.group(1)!,
        ];
        return values.length == 1 ? values.single : '$values';
      }

      expect(setting('AppId'), '{{BC0B9986-619E-4132-BB9B-A8DCBA27A30E}');
      expect(setting('PrivilegesRequired'), 'lowest');
      expect(setting('DefaultDirName'), r'{autopf}\Mulo');
      expect(setting('DisableDirPage'), 'yes');
      expect(
        RegExp(
          r'PrivilegesRequiredOverridesAllowed',
          caseSensitive: false,
        ).hasMatch(iss),
        isFalse,
        reason: 'per user, always',
      );
      expect(
        lines,
        contains(
          r'Source: "{#StageDir}\*"; DestDir: "{app}"; '
          'Flags: ignoreversion recursesubdirs createallsubdirs',
        ),
      );
      expect(
        RegExp(
          r'^\[UninstallDelete\]',
          caseSensitive: false,
          multiLine: true,
        ).hasMatch(iss),
        isFalse,
        reason: 'uninstalling removes only what was installed',
      );
      final code = RegExp(
        r'^\[Code\]$',
        caseSensitive: false,
        multiLine: true,
      ).firstMatch(iss);
      expect(code, isNotNull);
      final pascal = iss
          .substring(code!.end)
          .replaceAll(RegExp(r'//[^\n]*'), '');
      expect(
        RegExp(
          r'\b(?:DelTree|DeleteFile|DelayDeleteFile|RemoveDir)\b',
          caseSensitive: false,
        ).firstMatch(pascal)?.group(0),
        isNull,
        reason: '[Code] deletes nothing',
      );
      // Nor through a command: an Exec of `cmd /c rd /s /q …` deletes as
      // well as DelTree. Read up to the end of the statement, so a command
      // built from several strings is read whole.
      final execs = [
        for (final call in RegExp(r'\bExec\s*\(').allMatches(pascal))
          pascal.substring(call.end, pascal.indexOf(';', call.end)),
      ];
      expect(
        execs.where(
          RegExp(
            r'\b(?:rmdir|rd|del|erase|Remove-Item)\b',
            caseSensitive: false,
          ).hasMatch,
        ),
        isEmpty,
        reason: '[Code] runs no deleting command',
      );
      expect(
        pascal,
        allOf(
          contains(
            r"UninstallKey = 'Software\Microsoft\Windows\CurrentVersion"
            r"\Uninstall\{BC0B9986-619E-4132-BB9B-A8DCBA27A30E}_is1';",
          ),
          contains(r"ExpandConstant('{autopf}\Mulo')"),
          contains('if not IsOwnDir(Dir) and DirHoldsFiles(Dir) then'),
        ),
        reason: 'a /DIR= over a folder with files in it is refused',
      );
    },
  );

  test('the app pins the exact versions of media_kit', () {
    // The player, reusable, declares media_kit with a caret, as a package
    // other apps depend on must; it is the app that pins the exact versions
    // (CLAUDE.md, SECURITY.md): libmpv and ffmpeg decode strangers' files in
    // our process, and an upgrade is a decision. Without this guard a `^`
    // back in the app's pubspec would leave the choice to `pub upgrade`, and
    // the sentence in the two documents would stay true only on paper.
    // In every app: the TV ships the same libmpv, and pins it itself.
    for (final root in _appRoots) {
      final app =
          loadYaml(File(_inApp(root, 'pubspec.yaml')).readAsStringSync())
              as Map;
      final player =
          loadYaml(File('$_playerRoot/pubspec.yaml').readAsStringSync()) as Map;
      final exact = RegExp(r'^(\d+)\.(\d+)\.(\d+)$');
      for (final name in const [
        'media_kit',
        'media_kit_video',
        'media_kit_libs_video',
      ]) {
        final pinned = '${(app['dependencies'] as Map)[name]}';
        final range = '${(player['dependencies'] as Map)[name]}';
        final version = exact.firstMatch(pinned);
        expect(
          version,
          isNotNull,
          reason:
              '$root $name: the app does not pin its exact version ($pinned)',
        );
        final lower = exact.firstMatch(range.replaceFirst('^', ''));
        expect(
          range.startsWith('^') && lower != null,
          isTrue,
          reason: '$name: the player does not declare it with a caret ($range)',
        );
        List<int> parts(RegExpMatch match) => [
          for (var i = 1; i <= 3; i++) int.parse(match.group(i)!),
        ];
        int compare(List<int> a, List<int> b) {
          for (var i = 0; i < 3; i++) {
            if (a[i] != b[i]) return a[i].compareTo(b[i]);
          }
          return 0;
        }

        final v = parts(version!);
        final min = parts(lower!);
        // pub's caret: up to the next major, or to the next minor while the
        // major is 0.
        final max = min[0] > 0 ? [min[0] + 1, 0, 0] : [0, min[1] + 1, 0];
        expect(
          compare(v, min) >= 0 && compare(v, max) < 0,
          isTrue,
          reason: '$name $pinned outside the player\'s $range',
        );
      }

      // The native carriers of libmpv and FFmpeg: `media_kit_libs_video` takes
      // them with a caret, so without an exact version here the library that
      // actually decodes would move at every `pub upgrade`, with the three
      // above held still. The player does not declare them, and the half on
      // the caret is missing.
      //
      // The list is derived from the lock and the runner folders, not by hand:
      // it was written for Android and macOS, and on the day of `flutter
      // create --platforms=linux` the Linux carrier would have come in with
      // `media_kit_libs_video`'s caret without anything going red. A carrier
      // is named `media_kit_libs_<platform>[_video]`.
      final lock =
          (loadYaml(File('$_repoRoot/pubspec.lock').readAsStringSync())
                  as Map)['packages']
              as Map;
      final carriers = [
        for (final name in lock.keys.cast<String>())
          if (RegExp(
                r'^media_kit_libs_(android|ios|macos|linux|windows)(?:_video)?$',
              ).firstMatch(name)
              case final match?
              when Directory(_inApp(root, match.group(1)!)).existsSync())
            name,
      ];
      expect(
        carriers,
        containsAll([
          'media_kit_libs_android_video',
          if (root.isEmpty) ...[
            'media_kit_libs_ios_video',
            'media_kit_libs_macos_video',
            'media_kit_libs_windows_video',
          ],
        ]),
      );
      for (final name in carriers) {
        final pinned = '${(app['dependencies'] as Map)[name]}';
        expect(
          exact.hasMatch(pinned),
          isTrue,
          reason:
              '$root $name: the app does not pin its exact version ($pinned)',
        );
      }
    }
  });

  test('media_kit is imported only by the preview player', () {
    // The player decodes in-process files that came from strangers
    // (ffmpeg inside libmpv): a risk accepted and written in CLAUDE.md, which
    // stays such only if the player is one, behind its gateway, with the
    // versions pinned in its pubspec. A second `Player` built elsewhere would
    // skip the options that keep the player inside the downloaded ranges.
    final importers = [
      for (final file in handwritten)
        if (_imports(file).any((line) => line.contains('package:media_kit')))
          file.path,
    ];
    // The file, not the folder: `src/gateway/` also has the pure reducer and
    // mpv's options, which are tested without media_kit, and a break test
    // with the import in the reducer passed. The gateway is one.
    expect(importers.toSet(), {
      '$_playerLib/src/gateway/media_kit_preview_gateway.dart',
    });
  });

  test('media_kit\'s Android classes are named by one Kotlin file only', () {
    // The surface output reaches media_kit's native helper by reflection
    // (`MediaKitGlobalRefs.kt`): an internal of media_kit, held still only by
    // the pins. A second file naming `com.alexmercerind` would be a second
    // dependency on those internals that nobody tries when media_kit moves,
    // and a reference made outside the table that decides when it may be
    // deleted.
    final kotlin = [
      ..._appKotlin,
      ..._engineKotlin,
      ..._tvKotlin,
      ..._playerKotlin,
      ..._media3Kotlin,
    ];
    expect(_playerKotlin, isNotEmpty);
    expect(
      [
        for (final file in kotlin)
          if (file.readAsStringSync().contains('com.alexmercerind')) file.path,
      ],
      [
        '$_playerRoot/android/src/main/kotlin/amule/player/MediaKitGlobalRefs.kt',
      ],
    );
  });

  test('the surface output was tried with the versions the TV ships', () {
    // A broken reflection on media_kit's helper, or a changed order of its
    // properties, fails at run time with no picture, not at build time. So
    // the versions the surface output was last played with on a TV are
    // written next to the reflection, and an upgrade of the TV's pins goes
    // red here until someone has tried it and changed the line.
    final source = File(
      '$_playerRoot/android/src/main/kotlin/amule/player/MediaKitGlobalRefs.kt',
    ).readAsStringSync();
    final tried = RegExp(
      r'Tried with media_kit_video (\S+) and media_kit_libs_android_video (\S+)\.',
    ).firstMatch(source);
    expect(tried, isNotNull, reason: 'the «Tried with» line is missing');
    final tv =
        (loadYaml(File('$_tvRoot/pubspec.yaml').readAsStringSync())
                as Map)['dependencies']
            as Map;
    expect(
      {
        'media_kit_video': tried!.group(1),
        'media_kit_libs_android_video': tried.group(2),
      },
      {
        'media_kit_video': '${tv['media_kit_video']}',
        'media_kit_libs_android_video': '${tv['media_kit_libs_android_video']}',
      },
      reason:
          'the TV pins media_kit at versions the surface output was not '
          'tried with: play a file on a TV, then update the line',
    );
  });

  // --- The TV's player over Media3 ----------------------------------------

  test('the Media3 player knows neither the app nor mpv\'s internals', () {
    // Reusable like the preview player, MIT, and held to its rules: no app,
    // no engine, no Riverpod or router, no media_kit (it reaches mpv only
    // through amule_player's gateway), no app identity in what the package
    // carries.
    final media3 = inMedia3(handwritten);
    expect(media3, isNotEmpty);
    // Its one layer, populated: the gateway and its pure decisions.
    expect(inMedia3(under('lib/gateway/')), isNotEmpty);
    for (final forbidden in [
      'package:mule/',
      'package:amule_api',
      'package:amule_engine',
      'package:amule_lan',
      'package:hooks_riverpod',
      'package:flutter_riverpod',
      'package:riverpod',
      'package:go_router',
      'package:media_kit',
      'package:mulo_shared',
    ]) {
      expectNoImport(
        media3,
        forbidden,
        reason: '$forbidden inside packages/amule_player_media3',
      );
    }
    final identity = RegExp(
      r'\bmulo|mule4dummies|fedeveloper',
      caseSensitive: false,
    );
    final android = _textFiles('$_media3Root/android/src');
    final pigeons = _textFiles('$_media3Root/pigeons');
    final example = _publishedFiles(
      '$_media3Root/example',
    ).where((file) => !file.path.endsWith('.md')).toList();
    expect(android, isNotEmpty, reason: '$_media3Root/android: zero files');
    expect(pigeons, isNotEmpty, reason: '$_media3Root/pigeons: zero files');
    expect(example, isNotEmpty, reason: '$_media3Root/example: zero files');
    final offenders = [
      for (final file in [
        ..._textFiles('$_media3Root/lib'),
        ..._textFiles('$_media3Root/test'),
        ...android,
        ...pigeons,
        ...example,
        File('$_media3Root/pubspec.yaml'),
        File('$_media3Root/android/build.gradle.kts'),
      ])
        if (identity.firstMatch(
              file.readAsStringSync().replaceAll(_publicRepository, ''),
            )
            case final match?)
          '${file.path}: ${match.group(0)}',
    ];
    expect(offenders, isEmpty);
  });

  test('Media3 is the TV\'s alone', () {
    // The phone streams files still downloading, whose held reads Media3 does
    // not tolerate, and every app that takes a plugin registers it: R8 keeps
    // what the plugin class reaches, and the phone's APK would carry Media3
    // and Guava unused, with their licences and pins (the plan, section 11).
    final pubspecs = {
      for (final root in ['', _sharedRoot])
        root:
            loadYaml(File(_inApp(root, 'pubspec.yaml')).readAsStringSync())
                as Map,
    };
    pubspecs.forEach((root, pubspec) {
      for (final section in ['dependencies', 'dev_dependencies']) {
        expect(
          ((pubspec[section] as Map?)?.keys ?? const []).cast<String>(),
          isNot(contains('amule_player_media3')),
          reason: '${root.isEmpty ? 'apps/mulo' : root}, $section',
        );
      }
    });
    final tvPubspec =
        loadYaml(File('$_tvRoot/pubspec.yaml').readAsStringSync()) as Map;
    expect(
      (tvPubspec['dependencies'] as Map).keys,
      contains('amule_player_media3'),
      reason: 'the TV no longer takes it: the guard looks at nothing',
    );
    final importers = {
      for (final file in handwritten)
        if (!file.path.startsWith(_media3Lib) &&
            _imports(
              file,
            ).any((line) => line.contains('package:amule_player_media3')))
          file.path,
    };
    expect(importers, {'$_tvLib/bootstrap.dart'});

    // Built in the TV's composition root and nowhere else: a second one would
    // be a second player on the TV, outside the fallback's one decision.
    final builders = [
      for (final file in handwritten)
        if (!file.path.startsWith(_media3Lib) &&
            RegExp(
              r'\bMedia3PreviewGateway\s*(?:\(|\.new\b)',
            ).hasMatch(_withoutComments(file)))
          file.path,
    ];
    expect(builders, ['$_tvLib/bootstrap.dart']);

    // And `androidx.media3` in its Kotlin only: the TV's `MainActivity`, the
    // phone's, the engine's and the mpv surface's name none of it.
    expect(_media3Kotlin, isNotEmpty);
    expect([
      for (final file in [
        ..._appKotlin,
        ..._engineKotlin,
        ..._tvKotlin,
        ..._playerKotlin,
      ])
        if (_withoutComments(file).contains('androidx.media3')) file.path,
    ], isEmpty);
  });

  test('Media3 opens one progressive file over HTTP, and nothing else', () {
    // mpv is held to the one URL by `protocol_whitelist`; Media3 by what it is
    // built with. `DefaultDataSource` and `DefaultMediaSourceFactory` would
    // let a URL reach `file://`, `content://`, HLS or DASH; the streaming
    // modules would parse playlists that name other hosts; a cross-protocol
    // redirect would leave the loopback over `https`, where the network
    // config does not reach (CLAUDE.md, *The preview*, *Accepted risk*).
    expect(_media3Kotlin, isNotEmpty);
    final kotlin = _media3Kotlin.map(_withoutComments).join('\n');
    for (final forbidden in [
      'DefaultDataSource',
      'DefaultMediaSourceFactory',
      'HlsMediaSource',
      'DashMediaSource',
      'SsMediaSource',
      'RtspMediaSource',
    ]) {
      expect(
        RegExp('\\b$forbidden\\b').hasMatch(kotlin),
        isFalse,
        reason: 'the Media3 player names $forbidden',
      );
    }
    expect(
      RegExp(r'[aA]llowCrossProtocolRedirects\s*\(\s*true').hasMatch(kotlin),
      isFalse,
      reason: 'a cross-protocol redirect leaves the loopback',
    );
    expect(kotlin, contains('ProgressiveMediaSource'));
    expect(kotlin, contains('DefaultHttpDataSource'));

    // The modules it declares: `media3-exoplayer` alone, which brings what it
    // needs. A `-exoplayer-hls` here would be on the classpath whatever the
    // Kotlin says.
    final gradle = _withoutComments(
      File('$_media3Root/android/build.gradle.kts'),
    );
    final declared = {
      for (final match in RegExp(
        r'"androidx\.media3:([a-z0-9-]+):([^"]+)"',
      ).allMatches(gradle))
        match.group(1)!: match.group(2)!,
    };
    expect(declared.keys, ['media3-exoplayer']);
    final version = declared['media3-exoplayer']!;

    // The TV pins every module of its release classpath at that version,
    // with `strictly`: a plain constraint would resolve to the highest
    // version anything asked for. The modules were read from `./gradlew
    // :app:dependencies --configuration releaseRuntimeClasspath` on
    // 2026-12-06; a module Media3 adds in an upgrade shows there first.
    final tvGradle = _withoutComments(
      File('$_tvRoot/android/app/build.gradle.kts'),
    );
    final pins = {
      for (final match in RegExp(
        r'implementation\("androidx\.media3:([a-z0-9-]+)"\)\s*\{\s*'
        r'version\s*\{\s*strictly\("([^"]+)"\)\s*\}\s*\}',
      ).allMatches(tvGradle))
        match.group(1)!: match.group(2)!,
    };
    expect(pins.keys.toSet(), {
      'media3-common',
      'media3-container',
      'media3-database',
      'media3-datasource',
      'media3-decoder',
      'media3-exoplayer',
      'media3-extractor',
    });
    expect(pins.values.toSet(), {
      version,
    }, reason: 'the TV pins Media3 at another version than the player\'s');
    // And no other androidx.media3 line in the TV's Gradle file: a module
    // added there would bypass the player's allow-list.
    expect(
      RegExp(r'androidx\.media3:').allMatches(tvGradle).length,
      pins.length,
    );
  });

  test('the TV allows cleartext to the loopback proxy only', () {
    // Media3's HTTP stack asks the platform before a plain-HTTP request: the
    // proxy on 127.0.0.1 must be allowed, and nothing else — so a redirect
    // to another host over `http` is refused. `usesCleartextTraffic="true"`
    // anywhere would open every host, and a config not named by the manifest
    // would do nothing.
    String manifest(String variant) => File(
      '$_tvRoot/android/app/src/$variant/AndroidManifest.xml',
    ).readAsStringSync().replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
    expect(
      manifest('main'),
      contains('android:networkSecurityConfig="@xml/network_security_config"'),
    );
    for (final variant in ['main', 'debug', 'profile']) {
      expect(
        manifest(variant),
        isNot(contains('usesCleartextTraffic')),
        reason: '$variant manifest',
      );
      if (variant != 'main') {
        expect(
          manifest(variant),
          isNot(contains('networkSecurityConfig')),
          reason: '$variant manifest replaces the config',
        );
      }
    }
    final config = File(
      '$_tvRoot/android/app/src/main/res/xml/network_security_config.xml',
    ).readAsStringSync().replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
    expect(config, contains('<base-config cleartextTrafficPermitted="false"'));
    final domains = RegExp(
      r'<domain-config\b([^>]*)>(.*?)</domain-config>',
      dotAll: true,
    ).allMatches(config).toList();
    expect(domains, hasLength(1));
    expect(
      domains.single.group(1),
      contains('cleartextTrafficPermitted="true"'),
    );
    expect(
      [
        for (final domain in RegExp(
          r'<domain\b[^>]*>[^<]*</domain>',
        ).allMatches(domains.single.group(2)!))
          domain.group(0),
      ],
      ['<domain includeSubdomains="false">127.0.0.1</domain>'],
    );
    expect(config, isNot(contains('<debug-overrides')));
  });

  test('the UI and the app\'s models see only the engine\'s `models.dart`', () {
    // While the engine lived in `lib/`, «the UI does not reach the services»
    // was said by the import's path. With the packages that path is
    // `package:amule_api/amule_api.dart` or `package:amule_engine/
    // amule_engine.dart`, which bring services and repository with them: the
    // UI and the app's models import `models.dart`, which has only models and
    // exceptions.
    final readers = [
      ...under('lib/screens/'),
      ...under('lib/widgets/'),
      ...handwritten.where(
        (file) =>
            !file.path.startsWith(_packageLib) &&
            !file.path.startsWith(_engineLib) &&
            !file.path.startsWith(_lanLib) &&
            _asLayer(file.path).startsWith('lib/models/'),
      ),
    ];
    expect(readers, isNotEmpty);
    expect(inShared(readers), isNotEmpty);
    expect(inTv(readers), isNotEmpty);
    final offenders = [
      for (final file in readers)
        for (final line in _imports(file))
          if (RegExp(
            r'package:amule_(?:api|engine|lan)/(?!models\.dart)',
          ).hasMatch(line))
            '${file.path}: $line',
    ];
    expect(offenders, isEmpty);
  });

  test('the test helpers do not enter real code', () {
    // `package:amule_api/testing.dart` exports a fake repository and a fake
    // transport, `package:amule_engine/testing.dart` a fake gateway: imported
    // from `lib/`, the app would talk to an engine that does not exist and no
    // test would see it — the tests use exactly those.
    expect(handwritten, isNotEmpty);
    final offenders = [
      for (final file in handwritten)
        // `testing.dart` is the barrel that exports them: the only one that
        // names them.
        if (file.path != '$_packageLib/testing.dart' &&
            file.path != '$_engineLib/testing.dart' &&
            file.path != '$_playerLib/testing.dart' &&
            file.path != '$_media3Lib/testing.dart' &&
            file.path != '$_lanLib/testing.dart' &&
            file.path != '$_sharedLib/testing.dart' &&
            _imports(file).any(
              (line) =>
                  RegExp(
                    r'package:(?:amule_(?:api|engine|player|player_media3|lan)'
                    r'|mulo_shared)/'
                    r'testing\.dart',
                  ).hasMatch(line) ||
                  line.contains('/testing/') ||
                  RegExp(r'''['"/]testing\.dart['"]''').hasMatch(line),
            ))
          file.path,
    ];
    // The last form is the relative `export 'testing.dart';` inside a public
    // barrel (`amule_api.dart`, `models.dart`): it names neither the package
    // nor `/testing/`, and a break test let it through — with it the fake
    // repository would have reached the app from a production import.
    expect(offenders, isEmpty);
  });

  // --- One place only ------------------------------------------------------

  test('the HTTP client is built in one place only', () {
    final builders = [
      for (final file in handwritten)
        if (RegExp(
          r'\bDio\s*\(|\bDio\.new\b|\bDioForNative\s*\(|\.\s*clone\s*\(',
        ).hasMatch(file.readAsStringSync()))
          file.path,
    ];

    // A second Dio built on the spot would skip the interceptors, and so the
    // authentication and the log too. Also in the forms `Dio(` does not see:
    // the constructor as a tear-off, `Dio.new`, and the concrete class
    // `DioForNative(`, both of which a break test let through. And
    // `dio.clone(`, a second client with the first one's options and the
    // interceptors its caller decides to keep or not: no other `.clone(`
    // exists in the code, so the form is searched whole.
    //
    // Two compositions, one `Dio` each: the app (`bootstrap.dart`) and the MCP
    // server (`src/amule_mcp.dart`), which is another process with its own
    // interceptor. One per process, never a second next to it.
    expect(builders, ['lib/bootstrap.dart', '$_mcpLib/src/amule_mcp.dart']);

    // `dart:io`'s client is the other way out. It has a single exception,
    // written in CLAUDE.md: the desktop daemon checks whether an `amuleapi`
    // found running accepts today's password (it is the question that decides
    // whether to adopt it, and the app's interceptor, which would log in again
    // by itself on the `401`, would falsify it) and downloads `server.met` and
    // `nodes.dat` from public addresses, which are not `amuleapi` and do not
    // want its token.
    //
    // And the factory of home sharing's pinned clients
    // (`PinnedHttpClientFactory`, which `bootstrap()` passes to whoever talks
    // to the phone): the phone has a certificate of its own, self-signed, and
    // the client recognises it by its fingerprint. Outside there an
    // `HttpClient` talking to the phone skipped exactly that check, or redid
    // it its own way.
    const pinned = '$_lanLib/src/transport/pinned_http_client.dart';
    expect(
      [
        for (final file in handwritten)
          if (RegExp(r'\bHttpClient\s*\(').hasMatch(_withoutComments(file)))
            file.path,
      ]..sort(),
      ['$_engineLib/src/services/desktop_daemon_service.dart', pinned]..sort(),
    );
    // Without the system roots the verification always fails, and only
    // `badCertificateCallback`, which compares the fingerprint, decides. With
    // the roots a certificate signed by any authority would pass without the
    // callback seeing it.
    expect(
      _withoutComments(File(pinned)),
      contains('SecurityContext(withTrustedRoots: false)'),
      reason: 'the pinned client does not trust the system roots',
    );
  });

  test('only the pairing listener listens on the LAN', () {
    // The project listens on the loopback: amuleapi, the preview server, the
    // proxy for mpv. There are two exceptions, written in CLAUDE.md (*Home
    // sharing*): the phone's TLS server, in Kotlin (guard below), and the
    // client's pairing listener, plain HTTP on private addresses, one route
    // only, at most 120 s. A second server on the LAN, or one bound to an
    // address by mistake, would put another port in front of anyone on the
    // Wi-Fi.
    final bind = RegExp(
      r'\b(?:HttpServer|(?:Raw)?(?:Secure)?ServerSocket)\s*\.\s*'
      r'bind(?:Secure)?\s*\(\s*([^,]*),',
    );
    final loopback = RegExp(r'^InternetAddress\s*\.\s*loopbackIPv[46]$');
    const listener = '$_lanLib/src/services/pairing_listener_service.dart';
    final binds = [
      for (final file in handwritten)
        for (final match in bind.allMatches(_withoutComments(file)))
          (path: file.path, address: match.group(1)!.trim()),
    ];
    expect(binds, isNotEmpty);
    expect(
      binds.where((bind) => loopback.hasMatch(bind.address)),
      isNotEmpty,
      reason:
          'no server on the loopback read: the regex no longer sees anything',
    );
    expect(
      {
        for (final bind in binds)
          if (!loopback.hasMatch(bind.address)) bind.path,
      },
      {listener},
      reason: 'a server on the LAN outside the pairing listener',
    );
    // The listener's file is exempt as a whole: that it binds only private
    // addresses is said by its code (`pairingHosts`) and its tests, not by this
    // guard. Outside it, the tear-off too: `HttpServer.bind` passed as a
    // function has no address to read, and the regex above does not see it.
    final tearOff = RegExp(
      r'\b(?:HttpServer|(?:Raw)?(?:Secure)?ServerSocket)\s*\.\s*'
      r'bind(?:Secure)?\b(?!\s*[(<])',
    );
    expect(
      [
        for (final file in handwritten)
          if (file.path != listener && tearOff.hasMatch(_withoutComments(file)))
            file.path,
      ],
      isEmpty,
      reason: 'a bind passed as a function: the address cannot be read',
    );
  });

  test('the router is built in one place only', () {
    // The named constructor too: it is the same way out. And the forms a
    // break test let through: the space before the parenthesis
    // (`GoRouter (`), the tear-off `GoRouter.new` and `createRouter` passed
    // as a function, without parentheses.
    final builders = [
      for (final file in handwritten)
        if (RegExp(
          r'\bGoRouter\s*(?:\(|\.\s*(?:new|routingConfig)\b)',
        ).hasMatch(_withoutComments(file)))
          file.path,
    ];
    final callers = [
      for (final file in handwritten)
        if (!_asLayer(file.path).startsWith('lib/router/') &&
            RegExp(r'\bcreateRouter\b').hasMatch(_withoutComments(file)))
          file.path,
    ];

    // A provider that builds its own router makes two of them with two
    // navigation stacks, and puts the router back where the bootstrap does not
    // reach: the callback through which a service signals a route change would
    // no longer have a place to be wired. The tests build it on their own,
    // with stub destinations, and are not looked at here.
    //
    // The code is read without comments: a call and a tear-off are written
    // the same way as a name quoted in a comment, and only this way does the
    // comment not count as a caller.
    // One per app: this one and the TV, each with its own graph and bootstrap.
    expect(builders, ['lib/router/router.dart', '$_tvLib/router/router.dart']);
    expect(callers, ['lib/bootstrap.dart', '$_tvLib/bootstrap.dart']);

    // And with `onPairingLink`: it is the only way the QR's offer reaches
    // `PairingOfferService`. A call without it compiles (the parameter is
    // optional, because the tests do not pass it), and the link would open
    // the confirmation with nothing to confirm.
    final call = RegExp(
      r'\bcreateRouter\s*\(([^;]*)\)\s*;',
    ).firstMatch(_withoutComments(File('lib/bootstrap.dart')))?.group(1);
    expect(call, isNotNull, reason: 'bootstrap() does not call createRouter');
    expect(
      RegExp(r'\bonPairingLink\s*:').hasMatch(call!),
      isTrue,
      reason: 'bootstrap() does not hand over the pairing link',
    );
    // And `phoneClient`: the `/phones/…` routes open only where the device
    // acts as a home sharing client. An explicit intent from another app
    // reaches any route, and on the phone the client factories are not
    // built: without the parameter (false by default) the routes would
    // redirect home everywhere, desktop included — and written `true` by hand
    // they would open on the phone too, onto factories that throw.
    expect(
      RegExp(r'\bphoneClient\s*:\s*pairedPhones\s*!=\s*null\b').hasMatch(call),
      isTrue,
      reason: 'bootstrap() does not tell the router where it is a client',
    );
    // And the client is built where the gateway says this device is one,
    // `lanClientAvailable`, and by nothing else. It was built wherever
    // sharing was unavailable, and the iPhone, which does not serve yet,
    // would have become a client — «Sul telefono» on a phone, with a phone
    // discovery that wants an entitlement a free team cannot sign. bootstrap()
    // starts the real plugins and runs in no test: its condition is read here.
    final bootstrap = _withoutComments(File('lib/bootstrap.dart'));
    final branches = RegExp(
      r'\bif\s*\(([^)]*)\)\s*\{[^}]*?\bPairedPhonesService\s*\(',
    ).allMatches(bootstrap).map((match) => match.group(1)!.trim()).toList();
    expect(
      branches,
      ['engine.gateway.lanClientAvailable'],
      reason: 'bootstrap() builds the home sharing client on another condition',
    );
    // And the server, where the native side is only its TLS front (the
    // iPhone): `lanServer` is optional, so a start without it compiles, and
    // the iPhone would quietly show no «Condividi in casa» at all.
    expect(
      RegExp(
        r'\bAmuleEngine\.start\([^;]*\blanServer\s*:\s*\(context\)\s*=>\s*'
        r'buildLanShareHost\(',
      ).hasMatch(bootstrap),
      isTrue,
      reason: 'bootstrap() does not hand the plugin the home sharing server',
    );
  });

  test('the pairing link: one filter only, and nothing from Dart', () {
    // `/pair?…` carries the QR's secret in the query. The camera and the
    // browser get there through the Android manifest's `<intent-filter>` (an
    // explicit intent from another app reaches any route, which is why the
    // confirmation has no parameters), and its redirect hands over the offer
    // and goes to `/pair/confirm`: so the secret stays neither in the
    // location nor in the history.
    //
    // The manifest's scheme, host and path are the ones the app expects:
    // change one on one side only and the camera no longer opens the app,
    // without an error. And nothing broader: a `pathPrefix` or a second
    // scheme would give the pairing confirmation to links that are not ours.
    expect(Routes.pairLink, '/pair');
    // The `debug` and `profile` manifests too: Gradle merges them into the
    // main one in their builds, and one more `<data>` written there widens
    // the filter precisely in the builds that are tried on the phone.
    final manifests = [
      for (final variant in ['main', 'debug', 'profile'])
        File('android/app/src/$variant/AndroidManifest.xml'),
    ].where((file) => file.existsSync()).toList();
    expect(manifests, hasLength(3));
    final manifest = [
      for (final file in manifests)
        file.readAsStringSync().replaceAll(
          RegExp(r'<!--.*?-->', dotAll: true),
          '',
        ),
    ].join('\n');
    // Every `<data>` inside an `<intent-filter>`, one per filter: Android
    // merges a filter's `<data>` elements, and a `pathPrefix` written
    // separately would widen the real one. The one in Flutter's `<queries>`
    // (`text/plain`, for `PROCESS_TEXT`) is not in a filter, and does not open
    // the app.
    final filters = [
      for (final filter in RegExp(
        r'<intent-filter\b.*?</intent-filter>',
        dotAll: true,
      ).allMatches(manifest))
        if (filter.group(0)!.contains('<data'))
          [
            for (final match in RegExp(
              r'<data\b([^>]*)>',
            ).allMatches(filter.group(0)!))
              {
                for (final attribute in RegExp(
                  r'android:(\w+)="([^"]*)"',
                ).allMatches(match.group(1)!))
                  attribute.group(1)!: attribute.group(2)!,
              },
          ],
    ];
    expect(filters, [
      [
        {'scheme': Env.pairingScheme, 'host': 'lan', 'path': Routes.pairLink},
      ],
    ]);

    // Nobody navigates there from Dart: a `go(Routes.pairLink)` would make a
    // link with no secret, or with one written by hand. The constant is named
    // once only, as its route's `path:`.
    final appCode = handwritten
        .where((file) => file.path.startsWith('lib/'))
        .toList();
    expect(appCode, isNotEmpty);
    final mentions = [
      for (final file in appCode)
        for (final match in RegExp(
          r'(\w+\s*:\s*)?\bRoutes\s*\.\s*pairLink\b',
        ).allMatches(_withoutComments(file)))
          '${file.path}: ${match.group(0)}',
    ];
    expect(mentions, ['lib/router/router.dart: path: Routes.pairLink']);

    // And only that redirect reads the query, with the protocol's parser: it
    // is the only route that has one, and another reading by hand
    // (`queryParameters`) would decode with rules different from its own.
    expect(
      [
        for (final file in appCode)
          if (RegExp(
            r'\.\s*uri\s*\.\s*query\b|\bqueryParameters(?:All)?\b|'
            r'\bparsePairing(?:Query|Link)\b',
          ).hasMatch(_withoutComments(file)))
            file.path,
      ],
      ['lib/router/router.dart'],
    );
  });

  test('one place only opens the native channel', () {
    final importers = [
      for (final file in handwritten)
        if (_imports(file).any((line) => line.contains('/bridges/'))) file.path,
    ];

    // The generated bridge has the same status as the generated HTTP client:
    // external and replaceable. A screen that called it directly would tie
    // itself to the SDK's types and PlatformExceptions. One gateway per
    // bridge: the engine's, in the plugin, and the desktop shell's (the macOS
    // runner), in the app — each the only one importing its own. And the
    // player's surface bridge, in its media_kit gateway: the only one that
    // knows when mpv stops naming a surface, and so the only one that may
    // tell Kotlin to delete its reference. And the Media3 player's bridge,
    // in its gateway: the request it tags each call with is what drops a
    // stale event, and a second caller would not know it.
    expect(importers, [
      'lib/services/desktop_shell_gateway.dart',
      '$_engineLib/src/services/engine_gateway.dart',
      '$_playerLib/src/gateway/media_kit_preview_gateway.dart',
      '$_media3Lib/src/gateway/media3_preview_gateway.dart',
    ]);

    // And no channel written by hand next to the generated one: names and
    // codecs kept equal on both sides by the memory of whoever writes them are
    // exactly what pigeon exists to remove, and such a channel does not go
    // through the gateway. Importing the bridge is not needed to open one:
    // `package:flutter/services.dart` is enough, which the line above does not
    // see.
    final handChannels = [
      for (final file in handwritten)
        if (RegExp(
          r'\b(?:Method|Event|BasicMessage|OptionalMethod)Channel\s*(?:<[^>]*>)?\s*\(',
        ).hasMatch(file.readAsStringSync()))
          file.path,
    ];
    expect(
      handChannels,
      isEmpty,
      reason: 'a native channel is generated with pigeon',
    );

    // And on the other side of the bridge: a channel written by hand in Kotlin
    // needs no Dart import to exist, and the Dart that opens it is already
    // seen by the line above — but the native side is not. pigeon's output
    // (`*.g.kt`) stays out: it is the only one that opens channels, on
    // purpose.
    expect(_engineKotlin, isNotEmpty);
    expect(_tvKotlin, isNotEmpty);
    expect(_playerKotlin, isNotEmpty);
    expect(_media3Kotlin, isNotEmpty);
    expect(
      [
        for (final file in [
          ..._appKotlin,
          ..._engineKotlin,
          ..._tvKotlin,
          ..._playerKotlin,
          ..._media3Kotlin,
        ])
          if (RegExp(
            r'\b(?:Method|Event|BasicMessage)Channel\s*(?:<[^>]*>)?\s*\(',
          ).hasMatch(_withoutComments(file)))
            file.path,
      ],
      isEmpty,
      reason:
          'a native channel is generated with pigeon, on the Kotlin side too',
    );
  });

  test('one question only about the platform for the engine', () {
    // `defaultTargetPlatform` and `Theme.of(context).platform` are the same
    // question asked in Flutter's words, and they are the ones a screen has
    // at hand: searching only for `Platform.is` the guard did not see them.
    //
    // `Platform.operatingSystem` is the same question with a string for an
    // answer, and `.platform` of a `ThemeData` held in a variable
    // (`theme.platform`) is `Theme.of(context)`'s asked in two lines: a break
    // test let both through.
    final question = RegExp(
      r'\bPlatform\s*\.\s*(?:is|operatingSystem\b)|\bdefaultTargetPlatform\b|'
      r'Theme\.of\([^)]*\)\s*\.platform\b|\b\w*[tT]heme\w*\s*\.\s*platform\b',
    );
    expect(handwritten, isNotEmpty);
    final offenders = [
      for (final file in handwritten)
        if (file.path != '$_engineLib/src/amule_engine.dart' &&
            file.path !=
                '$_engineLib/src/services/desktop_daemon_service.dart' &&
            file.path != '$_mcpLib/src/amule_mcp.dart' &&
            question.hasMatch(file.readAsStringSync()))
          file.path,
    ];

    // The desktop has no foreground service, copies or Wi-Fi: the neutral
    // gateway hides it from everyone. An `if (Platform.isAndroid)` in a screen
    // is the first of those that choice exists to avoid. `AmuleEngine.start`,
    // in the plugin, asks the question, and picks the gateway: the app's
    // bootstrap no longer asks it. The desktop service has one of its own: it
    // is the only one that must know which desktop it is on. The MCP server
    // asks it in its composition: where to read the password from and who
    // opens the app.
    expect(offenders, isEmpty);
  });

  test('the old fixed password does not come back, on Android or in Dart', () {
    // On the Android loopback any app talks to the engine's ports: a secret
    // equal for every install, written in the APK, protects nothing. Today
    // the secret is per install — on Android `AmuleSecretStore.kt` keeps it,
    // on the desktop `EngineSecretRepository` — and the old
    // `Env.amuleApiPassword` is gone.
    //
    // The search is for the **bare literal** — `'mule4dummies'` or
    // `"mule4dummies"`, the quotes around that word and nothing else — and not
    // for the assigned password: the previous form searched for
    // `password… = 'mule4dummies'` and did not see exactly the code this
    // change removed (`String.fromEnvironment('AMULE_API_PASSWORD',
    // defaultValue: …)`, `const kApiSecret = …`, `password: () async => …`).
    // And the MD5 of the same word, which is the form `ECPassword` wanted it
    // in. The Kotlin tests stay out: the migration from that value is tested
    // precisely by writing it.
    final password = RegExp(
      r'''(["'])mule4dummies\1|63a9f0ea7bb98050796b649e85481845''',
      caseSensitive: false,
    );
    // If the Kotlin files move the scan reads zero files and the guard passes
    // without having looked at anything.
    expect(_appKotlin, isNotEmpty);
    expect(_engineKotlin, isNotEmpty);
    final offenders = [
      for (final file in [..._appKotlin, ..._engineKotlin, ...handwritten])
        for (final line in file.readAsLinesSync())
          if (password.hasMatch(line)) '${file.path}: ${line.trim()}',
    ];

    expect(offenders, isEmpty);

    // The old word is only one of the possible fixed passwords: a break test
    // with `apiPassword() async => 'x'` in the gateway passed. So the form
    // too: a literal returned by `apiPassword`, or assigned to it (in Dart and
    // in Kotlin) or to `ECPassword`'s digest (in Kotlin, which writes it into
    // `amule.conf`). The tests' fake gateway returns one, but it lives in
    // `src/testing/`, which `handwritten` does not read.
    final fixed = RegExp(
      r'''\bapiPassword\s*\([^)]*\)\s*(?:async\s*)?'''
      r'''(?:=>|\{\s*return\b)\s*(?:Future\s*\.\s*value\s*\(\s*)?['"]|'''
      r'''\b(?:apiPassword|ecPasswordDigest)\s*(?::\s*String\s*)?[:=]\s*['"]''',
    );
    expect(
      [
        for (final file in [..._appKotlin, ..._engineKotlin, ...handwritten])
          if (fixed.firstMatch(_withoutComments(file)) case final match?)
            '${file.path}: ${match.group(0)}',
      ],
      isEmpty,
      reason:
          'the password is per install: it comes from '
          'EngineGateway.apiPassword(), never from a literal',
    );
  });

  test('the engine\'s ports are written in one place only', () {
    // amuleapi's origin lived in `Env`, the ports and the loopback in the
    // configuration and in the desktop daemon's constructor, each as a
    // number: a port changed in one of the three left the app calling a port
    // where nobody answers. Now they live in `AmuleEndpoints`. Outside
    // comments, which may name them.
    //
    // Digit separators (`4_713`, Dart 3.6 and Kotlin) are removed before
    // searching: `\b4713\b` does not see `4_713`, and it is the same port.
    //
    // `localhost` is the same loopback written by name, and 4665 the servers'
    // UDP port (`tcpPort` + 3, which `AmuleEngineConfig` computes): a break
    // test let both through. A comparison, which recognises the loopback
    // without choosing it, stays allowed in every form:
    // `host == 'localhost'`, `!=`, `'localhost' == host`, `case 'localhost':`.
    // Before, only the first passed, and the others would have been flagged.
    final literal = RegExp(
      r'''127\.0\.0\.1|'''
      r'''(?<![=!]=\s*)(?<!\bcase\s+)(['"])(?:\w+://)?localhost\b'''
      r'''(?![^'"\n]*\1\s*[=!]=)|'''
      r'\b(?:4662|4665|4672|4712|4713)\b',
    );
    expect(handwritten, isNotEmpty);
    final offenders = [
      for (final file in handwritten)
        if (file.path != '$_packageLib/src/amule_endpoints.dart' &&
            literal.hasMatch(_withoutDigitSeparators(_withoutComments(file))))
          file.path,
    ];
    expect(offenders, isEmpty, reason: 'use AmuleEndpoints');

    // The phone's port is not an engine port: it lives in
    // `LanProtocol.defaultPort`, in `amule_lan`, and the app passes it to the
    // plugin (`AmuleLanShareConfig.port`), which has no default of its own.
    // Written as a number elsewhere, a change on one side would leave the
    // client looking for the phone where it does not listen.
    final lanPort = RegExp(r'\b4714\b');
    expect(
      [
        for (final file in handwritten)
          if (lanPort.hasMatch(_withoutDigitSeparators(_withoutComments(file))))
            file.path,
      ],
      ['$_lanLib/src/lan_protocol.dart'],
      reason: 'use LanProtocol.defaultPort',
    );

    // The Kotlin side had its own copies — `amule.conf`, the ports to map,
    // amuleapi's — and now reads them from the configuration Dart hands it
    // (`AmuleEngineConfig`, with `AmuleEndpoints`'s defaults). Only the ports
    // here: the loopback is not the app's choice, it is what keeps the engine
    // away from the network, and it stays written where it is used. The
    // Kotlin tests stay out: they write the ports to test them.
    expect(_engineKotlin, isNotEmpty);
    final kotlinOffenders = [
      for (final file in _engineKotlin)
        if (RegExp(
          r'\b(?:4662|4665|4672|4712|4713|4714)\b',
        ).hasMatch(_withoutDigitSeparators(_withoutComments(file))))
          file.path,
    ];
    expect(kotlinOffenders, isEmpty, reason: 'the ports come from the config');
  });

  test('the phone\'s server is one, on the Wi-Fi address, in TLS 1.3', () {
    // The other exception to listening only on the loopback, next to the
    // pairing listener: the file server on the phone (`AmuleLanServer.kt`).
    // It is the only listening socket in the Kotlin, bound to the Wi-Fi's
    // IPv4 and never to the wildcard (which would put it on the mobile
    // network and on VPNs too), and TLS 1.3 only: Conscrypt, with
    // `SSLContext.getInstance("TLSv1.3")`, enables 1.2 too, and without
    // `enabledProtocols` it would be accepted.
    expect(_engineKotlin, isNotEmpty);
    const serverFile =
        '$_engineRoot/android/src/main/kotlin/amule/engine/'
        'AmuleLanServer.kt';
    expect(
      [
        for (final file in _engineKotlin)
          if (RegExp(
            r'\b(?:SSL)?ServerSocket(?:Factory)?\b|\bserverSocketFactory\b',
          ).hasMatch(_withoutComments(file)))
            file.path,
      ],
      [serverFile],
      reason: 'a listening socket outside the sharing server',
    );
    final server = _withoutComments(File(serverFile));
    final protocols = [
      for (final match in RegExp(
        r'\benabledProtocols\s*=\s*([^\n]+)',
      ).allMatches(server))
        match.group(1)!.trim(),
    ];
    expect(protocols, ['arrayOf("TLSv1.3")']);
    // The wildcard, in each of its forms: the written address, Java's, and
    // an `InetSocketAddress` with the port alone.
    expect(
      RegExp(
        r'0\.0\.0\.0|anyLocalAddress|InetSocketAddress\s*\(\s*[^,()]*\)',
      ).hasMatch(server),
      isFalse,
      reason: 'the server binds to the Wi-Fi address, never to the wildcard',
    );
  });

  test('the iPhone\'s TLS front is one, on the Wi-Fi address, in TLS 1.3', () {
    // The Kotlin guard's twin for the iPhone (docs/plans/ios.md, phase 6):
    // the Swift side terminates TLS and relays every connection to the Dart
    // server on the loopback. The front is the only listener in the Swift,
    // TLS 1.3 as both minimum and maximum (a maximum alone would let 1.2 in,
    // as Conscrypt's default did on Android), on the Wi-Fi interface and on
    // its address: an `NWListener` without a local endpoint listens on every
    // interface, cellular and VPNs included.
    expect(_engineSwift, isNotEmpty);
    const frontFile = 'AmuleLanFront.swift';
    expect(
      [
        for (final file in _engineSwift)
          if (RegExp(
            r'\bNWListener\b|\bbind\s*\(|\blisten\s*\(|\bCFSocketCreate\b',
          ).hasMatch(_withoutComments(file)))
            file.path.split('/').last,
      ],
      [frontFile],
      reason: 'a listening socket outside the sharing front',
    );
    final front = _withoutComments(
      _engineSwift.firstWhere((file) => file.path.endsWith('/$frontFile')),
    );
    for (final bound in ['min', 'max']) {
      expect(
        RegExp(
          'sec_protocol_options_set_${bound}_tls_protocol_version'
          r'\([^)]*\.(\w+)\)',
        ).allMatches(front).map((match) => match.group(1)).toList(),
        ['TLSv13'],
        reason: 'the $bound TLS version is not 1.3, once',
      );
    }
    expect(front, contains('requiredInterfaceType = .wifi'));
    expect(
      RegExp(
        r'requiredLocalEndpoint\s*=\s*\.hostPort\(\s*host:\s*NWEndpoint\.Host\(address\)',
      ).hasMatch(front),
      isTrue,
      reason: 'the front does not bind the Wi-Fi address',
    );
    expect(
      RegExp(r'0\.0\.0\.0|\bNWListener\s*\([^)]*\bon:').hasMatch(front),
      isFalse,
      reason: 'the front binds to the Wi-Fi address, never to the wildcard',
    );
  });

  test('test-only parameters are not passed by real code', () {
    // `AmuleEngine.start`'s `testGateway` takes the place of the question
    // about the platform and does not start the daemon;
    // `PairingListenerService`'s `testPhoneHost` sends the `claim` to an
    // address other than the announced one. Passed from `lib/`, the first
    // would leave the app with no engine, the second would send the token
    // where the phone did not say it was. `PreviewRangeBar`'s `testSeekClock`
    // measures held keys with the test's clock: passed from `lib/`, the
    // acceleration would run on a time that does not move. They are declared
    // with the name that says what they are for, and only the tests pass
    // them. `Media3PreviewGateway`'s `testBridge` replaces the Kotlin player
    // with a fake: passed from `lib/`, the TV would play nothing.
    final testOnly = [
      'testGateway',
      'testPhoneHost',
      'testSeekClock',
      'testBridge',
    ];
    final sources = {
      for (final file in handwritten) file.path: _withoutComments(file),
    };
    for (final name in testOnly) {
      expect(
        sources.values.where(
          (source) => RegExp('\\b_?$name\\b').hasMatch(source),
        ),
        isNotEmpty,
        reason: '$name is no longer declared: the guard looks at nothing',
      );
    }
    expect(
      [
        for (final entry in sources.entries)
          if (RegExp(
                '\\b(?:${testOnly.join('|')})\\s*:(?!:)',
              ).firstMatch(entry.value)
              case final match?)
            '${entry.key}: ${match.group(0)}',
      ],
      isEmpty,
      reason: 'a test-only parameter passed by real code',
    );
  });

  test('the keychain is touched only by its two repositories', () {
    // The keys' strings must not change, and they stay fixed only if they
    // live in one place: a screen or a service that writes to the keychain on
    // its own invents a key of its own, and the desktop daemon's secrets split
    // in two — the old one stays configured in `amuleapi`, the new one is the
    // only one the app knows, and the login fails.
    //
    // Two items, two repositories: the engine's secrets
    // (`EngineSecretRepository`, in the plugin) and the paired phones
    // (`PairedPhoneRepository`, in `mulo_shared`, for both apps), the pin and
    // token of each.
    expect(handwritten, isNotEmpty);
    final importers = [
      for (final file in handwritten)
        if (_imports(
          file,
        ).any((line) => line.contains('package:flutter_secure_storage/')))
          file.path,
    ];
    expect(
      importers..sort(),
      [
        '$_sharedLib/repositories/paired_phone_repository.dart',
        '$_engineLib/src/repositories/engine_secret_repository.dart',
      ]..sort(),
    );

    // And the paired phones' key does not change (CLAUDE.md,
    // *Persistence*): a new key is an empty list, and every phone is paired
    // again with the QR — while the old pairings stay on the phone, to revoke
    // by hand.
    expect(pairedPhonesKey, 'mule.paired_phones');

    // And both in macOS's «login» keychain, not in the «data protection» one
    // `flutter_secure_storage` uses by default: that one wants the
    // `keychain-access-groups` entitlement, which signs only with a team and
    // a profile, and the project is signed ad hoc (CI and a fresh clone
    // included). Without the option the write fails on the Mac, and the
    // engine has no password or the paired phones vanish at restart.
    for (final path in importers) {
      expect(
        _withoutComments(File(path)),
        contains('usesDataProtectionKeychain: false'),
        reason: '$path: the «login» keychain, not «data protection»',
      );
    }
  });

  test('no singleton with a static getter', () {
    // Two questions, because a singleton is recognised in two ways.
    //
    // By **name**: a static field or getter called `instance`, `shared` or
    // `_instance`, followed by `;`, `=`, `=>` or `{` — that is, the name of
    // the declared member, not any word after `static`. Without stopping at
    // the line and at the first `(` the search stepped over a static method's
    // signature and found a parameter or a local variable `shared`. The form
    // before that searched only for the word `instance`, and `\binstance`
    // does not see `_instance` — the private field behind the getter, which is
    // the most common form.
    //
    // By **type**: a class that holds in a static field, or returns from a
    // static getter, an instance of itself — `static final I = Foo._()`,
    // `static Foo get current`. The name says nothing there, the type does.
    //
    // `static const` stays out of both: a constant has no state or
    // lifecycle, and `static const Foo empty = Foo()` is a default value,
    // not a global collaborator.
    final byName = RegExp(
      r'static\s+(?!const\b)[^;=(\n]*\b_?(?:instance|shared)\s*[;={]',
    );
    final offenders = <String>[];
    for (final file in handwritten) {
      final source = file.readAsStringSync();
      if (byName.hasMatch(source)) offenders.add(file.path);
      for (final match in RegExp(r'\bclass\s+(\w+)').allMatches(source)) {
        final type = match.group(1)!;
        final self = RegExp(
          '\\bstatic\\s+(?:late\\s+)?(?:final\\s+)?$type\\??\\s+\\w+\\s*[;=]|'
          '\\bstatic\\s+$type\\??\\s+get\\s+\\w+|'
          '\\bstatic\\s+(?:late\\s+)?final\\s+\\w+\\s*=\\s*$type\\s*[.(]',
        );
        if (self.hasMatch(source)) offenders.add('${file.path}: $type');
      }
    }

    expect(offenders, isEmpty);

    // And the singleton with no class: a global variable holding a
    // collaborator (`final engine = EngineSyncService(...)` at the top of a
    // file). It has no `static`, and the two questions above did not see it.
    // It is recognised by the name of the type built, which in the project
    // says the role; constants (`const`) stay out for the same reason as
    // above.
    final global = RegExp(
      r'^(?:late\s+)?(?:final|var)\s+(?:\w+\??\s+)?\w+\s*=\s*'
      r'\w*(?:Service|Repository|Gateway|Client|Interceptor|Controller|Dio)'
      r'\s*[.(]',
      multiLine: true,
    );
    expect(
      [
        for (final file in handwritten)
          if (global.firstMatch(_withoutComments(file)) case final match?)
            '${file.path}: ${match.group(0)}',
      ],
      isEmpty,
      reason: 'a collaborator is built in bootstrap() and injected',
    );
  });

  test('every DI stub throws, and the bootstrap overrides it', () {
    // The list of stubs is no longer written by hand: it was, and when two
    // providers were deleted the guard died of `PathNotFoundException` instead
    // of saying something. It is derived from `lib/providers/`: a stub is a
    // provider whose body is the `throw`.
    //
    // Three checks, because a stub can disappear in three ways:
    // - every provider that throws, whatever the type, throws the
    //   `UnimplementedError` with the agreed message
    //   (`'overridden in bootstrap.dart'`), so a stub with a different
    //   message or error does not drop off the list without anyone noticing;
    // - every stub has its `<name>Provider.overrideWithValue` in
    //   `bootstrap()` — before, it was a rule «held by review», and a stub
    //   with no override blows up only at the first read, at runtime;
    // - every override in the bootstrap points to a stub that throws: a stub
    //   rewritten to build the object itself would stop being on the list,
    //   and its override gives it away.
    const message = "UnimplementedError('overridden in bootstrap.dart')";
    final stub = RegExp(
      r'(\w+)\(\s*Ref\s+ref\s*\)\s*=>\s*throw\s+' + RegExp.escape(message),
    );
    // In every app: the TV's providers and its bootstrap, like ours.
    for (final app in _appRoots) {
      final providers = under(
        'lib/providers/',
      ).where((file) => file.path.startsWith(_inApp(app, 'lib/'))).toList();
      expect(providers, isNotEmpty);

      final stubs = <String>{};
      for (final file in providers) {
        final source = file.readAsStringSync();
        final found = stub.allMatches(source).map((m) => m.group(1)!).toList();
        // A stub is recognised by its **shape** — a provider whose body is a
        // `throw` — and not by the type it throws: counting only the
        // `throw UnimplementedError(`, a stub that threw `StateError` or
        // `UnsupportedError` dropped off the list, and with it the check that
        // the bootstrap overrides it.
        final shaped = RegExp(
          r'\(\s*Ref\s+ref\s*\)\s*(?:=>|\{)\s*throw\b',
        ).allMatches(source).length;
        for (final count in [
          shaped,
          'throw UnimplementedError('.allMatches(source).length,
        ]) {
          expect(
            count,
            found.length,
            reason:
                '${file.path}: a stub without the agreed message '
                '(\'overridden in bootstrap.dart\')',
          );
        }
        stubs.addAll(found);
      }
      expect(stubs, isNotEmpty);

      final bootstrap = File(
        _inApp(app, 'lib/bootstrap.dart'),
      ).readAsStringSync();
      final overridden = {
        for (final match in RegExp(
          r'(\w+)Provider\.overrideWithValue\(',
        ).allMatches(bootstrap))
          match.group(1)!,
      };
      expect(
        stubs.difference(overridden),
        isEmpty,
        reason:
            '$app: stubs with no override in bootstrap(): they blow up at the '
            'first read',
      );
      expect(
        overridden.difference(stubs),
        isEmpty,
        reason:
            '$app: override of a provider that is no longer a stub that '
            'throws',
      );
    }
  });

  test('only a service opens the engine stream', () {
    // The SSE stream was opened by a provider: it started only with the first
    // widget watching it, died silently and nobody reopened it. The state froze
    // and the screen kept saying all was well.
    expect(handwritten, isNotEmpty);
    final offenders = [
      for (final file in handwritten)
        if (!_asLayer(file.path).startsWith('lib/services/') &&
            !_asLayer(file.path).startsWith('lib/repositories/') &&
            RegExp(r'\.\s*watchEvents\b').hasMatch(file.readAsStringSync()))
          file.path,
    ];
    // `\.watchEvents\b` and not `.watchEvents(`: the tear-off
    // (`repository.watchEvents` passed as a function) and `.watchEvents (`
    // with a space opened the same stream, and the previous form did not see
    // them.

    expect(
      offenders,
      isEmpty,
      reason: 'CLAUDE.md, «External Event Sources»: a service subscribes to it',
    );
  });

  test('no timer in the UI or in the providers', () {
    // The polling lived in `home_screen.dart` and stopped as soon as the
    // engine was ready: from then on, if the stream dropped, nothing refreshed
    // anything anymore. Then the search policy ended up in a notifier, with 6
    // seconds of waiting against Kad's 45. The same holds on both sides: time
    // belongs to a service.
    //
    // Before, it searched only for `Timer.`, and `Timer(`, `Future.delayed`
    // and all of `lib/providers/` were not seen.
    final timePattern = RegExp(
      r'\bTimer\s*[.(]|\bFuture\s*(?:<[^>]*>)?\s*\.delayed\b|'
      r'\bStream\s*(?:<[^>]*>)?\s*\.periodic\b',
    );
    final files = [
      ...under('lib/screens/'),
      ...under('lib/widgets/'),
      ...under('lib/providers/'),
    ];
    expect(files, isNotEmpty);
    expect(under('lib/widgets/'), isNotEmpty);
    expect(inPlayer(under('lib/widgets/')), isNotEmpty);
    // The TV too: its screens, its widgets and its providers.
    expect(inTv(files), isNotEmpty);
    final offenders = [
      for (final file in files)
        for (final line in file.readAsLinesSync())
          if (!line.trimLeft().startsWith('//') && timePattern.hasMatch(line))
            '${file.path}: ${line.trim()}',
    ];

    expect(offenders, isEmpty, reason: 'time belongs to a service');
  });

  // --- Riverpod ------------------------------------------------------------

  test('a provider does not drive another', () {
    // CLAUDE.md: «if two pieces of state change together, they belong to the
    // same service». From the UI, instead, `ref.read(x.notifier).refresh()` is
    // the right form — it is a user action — so the check looks only at
    // `lib/providers/`.
    final providers = under('lib/providers/');
    expect(providers, isNotEmpty);
    final offenders = [
      for (final file in providers)
        if (RegExp(r'\.notifier\)\s*\.\s*\w').hasMatch(file.readAsStringSync()))
          file.path,
    ];

    expect(
      offenders,
      isEmpty,
      reason:
          'a provider that commands another hides a dependency nobody '
          'sees: the coordination goes in a service',
    );
  });

  test('no screen awaits a provider with `ref.read(.future)`', () {
    // CLAUDE.md forbids it as the **main loading flow**: an `await` inside
    // the UI is a loading with neither state nor error, and the screen stays
    // still without being able to say why.
    final ui = [...under('lib/screens/'), ...under('lib/widgets/')];
    expect(ui, isNotEmpty);
    expect(under('lib/widgets/'), isNotEmpty);
    expect(inPlayer(under('lib/widgets/')), isNotEmpty);
    final offenders = [
      for (final file in ui)
        // `[^;]` and not `[^)]`: the provider to await is almost always a
        // family one — `fooProvider(id).future` — and stopping at the first
        // closing parenthesis would let through precisely the most common form.
        //
        // Three forms of the same hidden loading: `await ref.read(...)`,
        // `await ref.watch(...)` — which does not make it reactive, it just
        // waits — and `ref.read(...).then(`, which is the `await` written
        // without the word.
        if (RegExp(
          r'await\s+ref\s*\.\s*(?:read|watch)\([^;]*\.future\s*\)|'
          r'ref\s*\.\s*(?:read|watch)\([^;]*\.future\s*\)\s*\.\s*then\s*\(',
        ).hasMatch(file.readAsStringSync()))
          file.path,
    ];

    expect(
      offenders,
      isEmpty,
      reason: 'loading is observed, not awaited inside the UI',
    );
  });

  test('every container receives the retry policy', () {
    // Riverpod 3 retries on its own, and between one attempt and the next the
    // state goes back to `loading`: a screen that handles the error would show
    // a spinner forever. The policy belongs **to the container**, not to the
    // providers, so every place that builds one must pass it — the tests
    // included.
    //
    // **Occurrences are counted**, not files: looking only at whether the
    // file named the policy, a second bare container next to a compliant one
    // went unnoticed. Whoever uses the suite's `createContainer` helper builds
    // nothing of their own, so counts zero and needs no exception.
    // `UncontrolledProviderScope` stays out: it receives a container already
    // made, and that one took the policy.
    //
    // `ProviderContainer.test(` is a container like the others: the named
    // constructor escaped the parenthesis right after the type. And the
    // occurrences are counted **outside comments**: a comment naming the
    // policy evened out a bare container, and the guard kept quiet.
    final container = RegExp(
      r'(?<!Uncontrolled)Provider(?:Scope|Container(?:\.test)?)\(',
    );
    final files = [
      ...handwritten,
      ..._dartFiles('test'),
      ..._dartFiles('$_packageRoot/test'),
      ..._dartFiles('$_engineRoot/test'),
      ..._dartFiles('$_tvRoot/test'),
    ];
    expect(files, isNotEmpty);
    for (final root in [
      'lib',
      _packageLib,
      _engineLib,
      _playerLib,
      _tvLib,
      '$_tvRoot/test',
      'test',
      '$_packageRoot/test',
      '$_engineRoot/test',
    ]) {
      expect(
        files.where((file) => file.path.startsWith('$root/')),
        isNotEmpty,
        reason: '$root: zero files read',
      );
    }

    final scopes = [
      for (final file in files)
        if (_withoutComments(file) case final code
            when container.allMatches(code).length >
                'noAutomaticRetry'.allMatches(code).length)
          file.path,
    ];

    expect(scopes, isEmpty, reason: '`retry: noAutomaticRetry` is missing');
  });

  // --- Routes --------------------------------------------------------------

  test('route parameters travel in the path, not in `extra`', () {
    // An object passed through `extra` makes the route useless from a deep
    // link and crashes the app after the process has been killed — anything
    // but rare in an app woken by a notification.
    //
    // `extra` is written in two places and in two forms: whoever **navigates**
    // passes it as a named argument (`context.push(Routes.x, extra: item)`),
    // from a screen, a widget or a provider; the router **reads** it as
    // `state.extra`, without the colon. Until 17/09/2026 the guard searched
    // for the first form in the router alone, that is where almost nobody
    // writes it, and the rule in effect had no guard.
    final router = under('lib/router/');
    // And the app's services: a service that signals a route change does it
    // with a callback, and an `extra:` written there would reach the router
    // as much as from a screen. Only the app's: in the packages `extra`
    // belongs to Dio's `Options`, and the packages do not navigate.
    final navigators = [
      ...under('lib/screens/'),
      ...under('lib/widgets/'),
      ...under('lib/providers/'),
      ...handwritten.where(
        (file) =>
            (file.path.startsWith('lib/') ||
                file.path.startsWith(_tvLib) ||
                file.path.startsWith(_sharedLib)) &&
            _asLayer(file.path).startsWith('lib/services/'),
      ),
    ];
    expect(router, isNotEmpty);
    expect(inTv(router), isNotEmpty);
    expect(inTv(navigators), isNotEmpty);
    expect(navigators, isNotEmpty);
    expect(under('lib/widgets/'), isNotEmpty);
    expect(inPlayer(under('lib/widgets/')), isNotEmpty);

    // And the reading happens from a screen too: `GoRouterState.of(context)
    // .extra`, or `state.extra` in a widget's builder. Searching for it only
    // in the router left out the place where it is written in a hurry.
    //
    // The reading was searched as `state.extra`: a router state held in a
    // variable with another name (`routerState.extra`, `s.extra`) passed.
    // Now any `.extra` in a file that imports go_router, wherever it is:
    // whoever reads the router state imports it. Dio's `options.extra` is
    // another thing, and lives in files that do not import go_router.
    final passed = RegExp(r'\bextra\s*:');
    final read = RegExp(r'\.\s*extra\b');
    final routerUsers = [
      for (final file in handwritten)
        if (_imports(file).any((line) => line.contains('package:go_router/')))
          file,
    ];
    expect(routerUsers, isNotEmpty);
    final offenders = [
      for (final file in [...navigators, ...router])
        if (passed.hasMatch(_withoutComments(file))) file.path,
      for (final file in routerUsers)
        if (read.hasMatch(_withoutComments(file))) file.path,
    ];

    expect(
      offenders,
      isEmpty,
      reason:
          'a screen takes identifiers from the path and loads what it '
          'needs; see lib/router/args/ for routes with more parameters',
    );
  });

  test('routes are not strings scattered in the UI', () {
    // `lib/widgets/` included: a navigation bar or a drawer promoted there
    // are the two parts of the app that navigate the most.
    //
    // A literal that starts with `/` and continues with a letter **or closes
    // at once**: the easiest route to write by hand is `'/'`, and a check
    // that required a letter would not see it. Leaving the rest out is not
    // laziness: `'/$total'` is the «/4» of a counter, not a route.
    //
    // With double quotes as much as with single ones, with a capital
    // (`'/Home'`) and with a parameter at the head (`'/:id'`): they were three
    // ways of writing a route that the previous form, only `'/` and
    // lowercase, did not see.
    //
    // And the app's `lib/providers/` and `lib/services/`: CLAUDE.md says
    // «never a route written by hand», not «never in the UI», and a provider
    // or a service that navigates (or builds a link) writes it as much as a
    // screen. Only the app's: the packages' services talk about HTTP paths
    // (`/api/v1/…`), which are not routes.
    final ui = [...under('lib/screens/'), ...under('lib/widgets/')];
    // The apps are this one, the TV and `mulo_shared`, their common part.
    final appLogic = handwritten
        .where(
          (file) =>
              (file.path.startsWith('lib/') ||
                  file.path.startsWith(_tvLib) ||
                  file.path.startsWith(_sharedLib)) &&
              (_asLayer(file.path).startsWith('lib/providers/') ||
                  _asLayer(file.path).startsWith('lib/services/')),
        )
        .toList();
    expect(ui, isNotEmpty);
    expect(under('lib/widgets/'), isNotEmpty);
    expect(inPlayer(under('lib/widgets/')), isNotEmpty);
    expect(
      appLogic.where((file) => file.path.startsWith('lib/providers/')),
      isNotEmpty,
    );
    expect(
      appLogic.where((file) => file.path.startsWith('lib/services/')),
      isNotEmpty,
    );
    expect(inTv(ui), isNotEmpty);
    expect(inTv(appLogic), isNotEmpty);
    expect(inShared(appLogic), isNotEmpty);
    final offenders = [
      for (final file in [...ui, ...appLogic])
        if (RegExp(
          r'''(['"])/(?:[a-zA-Z:]|\1)''',
        ).hasMatch(file.readAsStringSync()))
          file.path,
    ];

    expect(offenders, isEmpty, reason: 'routes live in lib/router/routes.dart');

    // And a route built by hand on top of a constant: `'${Routes.home}x'` or
    // `Routes.home + 'x'` have no literal starting with `/`, and a break test
    // let them through. A path with a parameter is composed in `routes.dart`,
    // next to the constant (`Routes.previewOf`): that is where whoever
    // renames the route sees it.
    final composed = RegExp(
      r'''\$\{\s*Routes\s*\.[^}]*\}|\bRoutes\s*\.\s*\w+\s*\+''',
    );
    expect(
      [
        for (final file in [...ui, ...appLogic])
          if (composed.firstMatch(_withoutComments(file)) case final match?)
            '${file.path}: ${match.group(0)}',
      ],
      isEmpty,
      reason: 'a path with parameters is composed in lib/router/routes.dart',
    );
  });

  // --- Logging -------------------------------------------------------------

  test('the log is off outside debug', () {
    // Request and response bodies go through here: in release they would end
    // up in `logcat`, readable by anyone with a cable and `adb`.
    // `DevelopmentFilter` writes only when `assert`s are on.
    //
    // Outside comments: a `DevelopmentFilter()` left in a comment, next to a
    // real `ProductionFilter()`, kept the guard green.
    // In every app: the TV has its own `buildAppLogger`, with the same rule.
    for (final app in _appRoots) {
      final logger = _withoutComments(
        File(_inApp(app, 'lib/services/app_logger.dart')),
      );
      expect(
        logger,
        contains('DevelopmentFilter()'),
        reason: '$app: buildAppLogger must stay filtered to debug only',
      );
      // And no swap: `kReleaseMode ? ProductionFilter() :
      // DevelopmentFilter()` contains the line searched above, and a break
      // test with the ternary passed. In release it would write everything.
      expect(
        RegExp(
          r'\b(?:ProductionFilter|kReleaseMode|kProfileMode|kDebugMode)\b',
        ).hasMatch(logger),
        isFalse,
        reason:
            'the filter does not depend on the build mode: it is always '
            'DevelopmentFilter',
      );
    }

    // And nobody writes to the console skipping the logger: `print` and
    // `debugPrint` end up in `logcat` even in release, where the filter does
    // not reach. The executables in `bin/` and the packages' examples stay
    // out — they are not in `handwritten` — because for a command-line tool
    // the console is the output.
    expect(handwritten, isNotEmpty);
    expect(
      [
        for (final file in handwritten)
          if (RegExp(
            r'(?<![\w.])(?:print|debugPrint)\s*\(',
          ).hasMatch(_withoutComments(file)))
            file.path,
      ],
      isEmpty,
      reason: 'write with the injected Logger, not with print',
    );
    // The other doors to the console, which the filter does not see either:
    // `dart:io`'s `stdout`/`stderr` and `dart:developer`'s `log(`. A break
    // test with `stderr.writeln` passed. A child process's `stdout`
    // (`process.stdout`) is read, and stays out: the global ones are
    // searched. Of `dart:developer` the whole import is forbidden: `log` is
    // also the name of a `LogPrinter`'s method, and searching for the call
    // would confuse the two; no other use of it has reason to be in the code
    // that is published.
    expect(
      [
        for (final file in handwritten)
          if (RegExp(
                r'(?<![\w.])(?:stdout|stderr)\s*\.\s*(?:write|add)',
              ).hasMatch(_withoutComments(file)) ||
              _imports(file).any((line) => line.contains("'dart:developer'")))
            file.path,
      ],
      isEmpty,
      reason: 'write with the injected Logger, not on the console',
    );

    // And nobody else should build a Logger of their own, bypassing it.
    final builders = [
      for (final file in handwritten)
        if (RegExp(r'\bLogger\(').hasMatch(file.readAsStringSync())) file.path,
    ];
    // The packages' silent loggers are the others: the default for whoever
    // does not receive one, and they write nothing. `mulo_shared`'s is its
    // own, so as not to import `amule_api` for one line.
    expect(
      builders,
      unorderedEquals([
        'lib/services/app_logger.dart',
        '$_tvLib/services/app_logger.dart',
        '$_packageLib/src/services/silent_logger.dart',
        '$_sharedLib/services/silent_logger.dart',
      ]),
    );
  });

  // --- Theme ---------------------------------------------------------------

  // The TV's theme and `mulo_shared`'s tokens too: they are their folders'
  // `lib/theme/`.
  final outsideTheme = handwritten
      .where((file) => !_asLayer(file.path).startsWith('lib/theme/'))
      .toList();

  test('colours come from the tokens, they are not written in screens', () {
    expect(outsideTheme, isNotEmpty);

    // Any number as the first argument: `0xFF…`, `0XFF…` and the decimal
    // `Color(4278190080)` are the same colour written by hand, and the
    // previous form searched only for the lowercase `x`.
    final literal = RegExp(r'\bColor\(\s*\d');
    // `Color.fromARGB(...)` and `Color.fromRGBO(...)`: the same colour written
    // by hand, with another constructor.
    final composed = RegExp(r'\bColor\.from');
    // `Colors.transparent` is the only one allowed: it is not a colour of the
    // design, it is the absence of one.
    final material = RegExp(r'\bColors\.(?!transparent\b)[a-zA-Z]');
    // iOS's palette: another library of fixed colours, as far outside the
    // tokens as `Colors.*`.
    final cupertino = RegExp(r'\bCupertinoColors\.');
    // A token with an opacity written as a number (`AppTokens.accent
    // .withValues(alpha: .4)`, `withOpacity(0.4)`, `withAlpha(100)`) is a new
    // tint invented in the screen: the variant goes in the tokens, with its
    // own name. A break test let it through.
    //
    // Also with the opacity in a constant (`withValues(alpha: _faded)`): it
    // is the same new tint, with a name that is not in the tokens. So any
    // argument, not only a number.
    final alpha = RegExp(
      r'\.(?:withValues\([^)]*\balpha\s*:|withOpacity\s*\(|withAlpha\s*\()',
    );
    // `HSLColor` and `HSVColor`: a colour written by hand in another space,
    // which `Color(` and `Color.from` do not see.
    final otherSpace = RegExp(r'\bHS[LV]Color\b');
    // A second palette: a `ColorScheme` built or derived from a seed outside
    // the theme (`ColorScheme.of(context)` reads it, and stays allowed), or
    // the theme copied and retouched on the spot
    // (`Theme.of(context).copyWith(`). It is not a second `ThemeData(` — the
    // guard below does not see them — but the colours diverge the same way.
    final palette = RegExp(
      r'\bColorScheme\s*(?:\(|\.\s*(?!of\b)\w+\s*\()|'
      r'Theme\s*\.\s*of\s*\([^)]*\)\s*\.\s*copyWith\s*\(',
    );

    for (final entry in {
      'Color(<number>)': literal,
      'Color.from...(...)': composed,
      'Colors.*': material,
      'CupertinoColors.*': cupertino,
      'withValues(alpha:)/withOpacity/withAlpha': alpha,
      'HSLColor/HSVColor': otherSpace,
      'ColorScheme(...)/Theme.of(...).copyWith(': palette,
    }.entries) {
      final offenders = [
        for (final file in outsideTheme)
          if (entry.value.hasMatch(file.readAsStringSync())) file.path,
      ];
      expect(
        offenders,
        isEmpty,
        reason:
            '${entry.key} outside lib/theme/: every colour comes from '
            'AppTokens, or the design system is no longer the only source',
      );
    }
  });

  test('typography comes from the textTheme, it is not composed by hand', () {
    for (final property in ['fontSize', 'fontWeight', 'fontFamily']) {
      final offenders = [
        for (final file in outsideTheme)
          if (file.readAsStringSync().contains('$property:')) file.path,
      ];
      expect(
        offenders,
        isEmpty,
        reason:
            '$property outside lib/theme/: a text style comes from a '
            'slot of Theme.of(context).textTheme',
      );
    }
  });

  test('measures come from the metrics, they are not written in the UI', () {
    // Only `lib/screens/` and `lib/widgets/`: a `maxWidth: 2048` inside a
    // service is the limit an image is resized to, not a measure of the
    // design, and it does not go in the metrics.
    final ui = [...under('lib/screens/'), ...under('lib/widgets/')];
    expect(ui, isNotEmpty);
    expect(under('lib/widgets/'), isNotEmpty);
    expect(inPlayer(under('lib/widgets/')), isNotEmpty);

    // `iconSize`, the shadow (`blurRadius`, `spreadRadius`) and
    // `letterSpacing` were off the list, and they were exactly the measures
    // that get retouched by eye in a screen.
    //
    // And the sides of a `Positioned` (`top`, `left`, `right`, `bottom`) and
    // of a `Divider` (`thickness`, `indent`, `endIndent`): a break test let
    // them all through, like a number written without the leading zero
    // (`.5`), which `\d` right after the colon did not see.
    const properties =
        'width|height|size|dimension|strokeWidth|elevation|'
        'minHeight|maxHeight|minWidth|maxWidth|spacing|runSpacing|radius|'
        'iconSize|blurRadius|spreadRadius|letterSpacing|'
        'top|left|right|bottom|thickness|indent|endIndent';
    // Zero stays allowed, in both forms: it is not a measure, it is its
    // reset — `EdgeInsets.fromLTRB(spaceLg, 0, ...)` says «nothing on top»,
    // and no constant would say it better.
    final property = RegExp(
      '\\b(?:$properties):\\s*(?:(?!0[,)\\s])\\d|\\.\\d)',
    );
    // A measure passed by position to a constructor: the insets, also in the
    // `EdgeInsetsDirectional` form (which escaped with `start`/`end`),
    // `Size(...)`, `Size.fromHeight(...)` and `Size`'s other constructors, a
    // shadow's `Offset(...)`, `Radius.elliptical(...)`.
    final insets = RegExp(
      r'\b(?:EdgeInsets(?:Directional)?\.\w+|Size(?:\.\w+)?|Offset|'
      r'Radius\.elliptical)\([^)]*?(?<![\w.])(?:(?!0[,)\s])\d|\.\d)',
      dotAll: true,
    );
    // `BorderRadius.circular(8)` and `Radius.circular(8)`: the most common
    // way of writing a radius has no named property, and escaped the list
    // above.
    final circular = RegExp(r'\.circular\(\s*(?:(?!0[,)])\d|\.\d)');

    final offenders = [
      for (final file in ui)
        for (final pattern in [property, insets, circular])
          if (pattern.firstMatch(file.readAsStringSync()) case final match?)
            '${file.path}: ${match.group(0)}',
    ];

    expect(
      offenders,
      isEmpty,
      reason:
          'measure written as a number inside the UI: it goes in AppMetrics '
          'with the comment that says where it comes from, or the design '
          'system stops being the only source of the spacings',
    );
  });

  test('there is only one ThemeData', () {
    // `[.(]` and not the parenthesis alone: `ThemeData.dark()`,
    // `ThemeData.light()` and `ThemeData.from(...)` are a second theme as much
    // as `ThemeData(...)`.
    final builders = [
      for (final file in handwritten)
        if (RegExp(r'ThemeData[.(]').hasMatch(file.readAsStringSync()))
          file.path,
    ];

    // A second theme is the quickest way to have two apps inside one: the
    // colours diverge without anything going red. One per app: the TV has its
    // own, with its measures and the same tokens.
    expect(builders, [
      'lib/theme/app_theme.dart',
      '$_tvLib/theme/app_theme.dart',
    ]);
  });

  test('a single icon set', () {
    // The mockups use Material Symbols, and the app renders them with
    // `Icons.*`. A `CupertinoIcons` next to them is a second drawing —
    // different weights, corners, proportions — in the same bar, and no
    // behaviour test sees it.
    expect(handwritten, isNotEmpty);
    final offenders = [
      for (final file in handwritten)
        if (file.readAsStringSync().contains(RegExp(r'\bCupertinoIcons\.')))
          file.path,
    ];
    expect(offenders, isEmpty, reason: 'the icons come from Icons.*');

    // And the library that brings them: with `cupertino.dart` imported the
    // step to `CupertinoIcons` is one word, and the library serves nothing
    // else in an app that draws Material. The tests stay out, as for
    // `material.dart`.
    for (final forbidden in [
      'package:flutter/cupertino.dart',
      'package:cupertino_ui/',
    ]) {
      expectNoImport(
        handwritten,
        forbidden,
        reason: '$forbidden outside the tests: a single icon set',
      );
    }
  });

  test(
    'Material comes from `material_ui`, not from `flutter/material.dart`',
    () {
      // Flutter 3.50 deprecates `package:flutter/material.dart` in favour of
      // `material_ui`, and the stack prescribes it (CLAUDE.md, «Stack»). The two
      // libraries have classes with the same name but different localizations:
      // a file that imports the old one next to the new one mixes two
      // Materials, and its widgets look for delegates the `MaterialApp` does
      // not register. The tests stay out: alchemist still declares the old one
      // (TECH-STACK.md).
      expect(handwritten, isNotEmpty);
      expect(inPlayer(handwritten), isNotEmpty);
      expectNoImport(
        handwritten,
        'package:flutter/material.dart',
        reason:
            'Material is imported from package:material_ui/material_ui.dart',
      );
    },
  );

  test('every textTheme slot is defined', () {
    // A slot left to its default inherits Material's base theme, and the
    // first screen that uses it changes typeface without any test noticing.
    // In every app.
    for (final app in _appRoots) {
      final path = _inApp(app, 'lib/theme/app_theme.dart');
      final theme = File(path).readAsStringSync();
      for (final slot in _textThemeSlots) {
        expect(theme, contains('$slot:'), reason: '$path: slot $slot');
      }
    }
  });

  test('every asset declared in the pubspec exists', () {
    // What really happens, tried on 17/09/2026. If a declared **file** is
    // missing, the tool is the first to stop: `flutter test` does not even
    // start («No file or variants found for asset … Failed to build asset
    // bundle»), and this guard is never the one that goes red. If a declared
    // **folder** is missing (`assets/icone/`) the tool says nothing, the
    // bundle is built empty, and the only thing going red is this test: it is
    // for that form that it stays here.
    // The app's pubspec and `mulo_shared`'s, which declares the licence texts
    // both APKs carry: a licence folder missing would ship nothing silently.
    for (final root in ['', _sharedRoot]) {
      final pubspecPath = _inApp(root, 'pubspec.yaml');
      final pubspec = loadYaml(File(pubspecPath).readAsStringSync()) as Map;
      final flutter = pubspec['flutter'] as Map?;
      final assets = flutter?['assets'] as YamlList?;
      expect(
        assets,
        isNotEmpty,
        reason: '$pubspecPath: no asset declared: the guard looks at nothing',
      );

      for (final entry in assets ?? const []) {
        final path = _inApp(root, entry as String);
        final exists = path.endsWith('/')
            ? Directory(path).existsSync()
            : File(path).existsSync();
        expect(exists, isTrue, reason: '$path declared but missing');
      }
    }
  });

  group('licence texts', () {
    // No release artifact carried a licence text (found on 2026-11-28): the
    // APKs, the DMG and the Windows zip shipped GPL, LGPL and permissive code
    // whose licences ask for their text, or a notice, next to the binaries.
    // They live in one folder, and these guards keep every way out of it open.
    const folder = '$_sharedRoot/assets/licenses';

    test('the licence page lists every file of the folder, and only those', () {
      // A file added to the folder and not to the table ships in the bundle
      // but never reaches the page; one in the table and not in the folder
      // fails only when someone opens the page.
      final listed = {
        for (final licence in thirdPartyLicenses) ...licence.files,
      };
      final present = {
        for (final file in Directory(folder).listSync(recursive: true))
          if (file is File) file.path.substring(folder.length + 1),
      }..remove('README.md');
      expect(present, isNotEmpty, reason: '$folder: nothing to look at');
      expect(listed, present);
    });

    test('the copies in the folder equal their originals', () {
      // Copies because a Flutter asset cannot sit outside its package, and
      // the DMG and the zip take the folder whole: an original changed alone
      // would ship the old text.
      const copies = {
        '$folder/texts/GPL-3.0.txt': '$_repoRoot/LICENSE',
        '$folder/player/NOTICE': '$_playerRoot/NOTICE',
        '$folder/font/OFL.txt': '$_sharedRoot/assets/fonts/OFL.txt',
      };
      copies.forEach((copy, original) {
        expect(
          File(copy).readAsStringSync(),
          File(original).readAsStringSync(),
          reason: '$copy differs from $original',
        );
      });
    });

    test('the DMG and the Windows zip carry them', () {
      // Text checks: the scripts run only on a release, where a step that
      // stopped copying would go unnoticed until someone opened the archive.
      //
      // Each command is a whole line of the script, trimmed, since the
      // review of 2026-11-28: a `contains` let a commented-out copy (`# cp
      // …`), an `echo rm "$dll"` and a zip made from the build folder
      // instead of `$stage` through. The workflow's commands are read from
      // the run scripts of the steps named here, so the same line elsewhere
      // in the file does not count.
      List<String> lines(String script) => [
        for (final line in script.split('\n')) line.trim(),
      ];
      final dmg = lines(
        File('$_repoRoot/tool/macos_dmg.sh').readAsStringSync(),
      );
      for (final command in [
        r'cp LICENSE NOTICE "${stage}/Licenses/"',
        r'cp -R apps/shared/assets/licenses/. "${stage}/Licenses/"',
        r'rm "${stage}/Licenses/README.md"',
        r'cp -R "${res}/amule-licenses/." "${stage}/Licenses/amule/macos/"',
      ]) {
        expect(dmg, contains(command), reason: 'tool/macos_dmg.sh');
      }
      expect(dmg.where((line) => line.startsWith('if hdiutil create ')), [
        contains(r'-srcfolder "${stage}"'),
      ], reason: 'the DMG is made from the staged folder');
      // The folder's README.md is for developers: removed after the folder
      // is copied in, or there is nothing yet to remove, and before the
      // archive is made, or it ships. Each line alone was already required.
      final dmgCopy = dmg.indexOf(
        r'cp -R apps/shared/assets/licenses/. "${stage}/Licenses/"',
      );
      final dmgRemove = dmg.indexOf(r'rm "${stage}/Licenses/README.md"');
      final dmgCreate = dmg.indexWhere(
        (line) => line.startsWith('if hdiutil create '),
      );
      expect(
        dmgCopy < dmgRemove && dmgRemove < dmgCreate,
        isTrue,
        reason:
            'tool/macos_dmg.sh: the README goes after the cp, before hdiutil',
      );

      final steps = {
        for (final step in _windowsReleaseSteps())
          if (step['name'] case final String name) name: step['run'] as String?,
      };
      final zip = lines(steps['Zip the build folder'] ?? '');
      for (final command in [
        r"$stage = Join-Path $env:RUNNER_TEMP 'Mulo'",
        r'Copy-Item -Recurse apps/mulo/build/windows/x64/runner/Release $stage',
        r'Copy-Item LICENSE, NOTICE $stage',
        "Copy-Item -Recurse apps/shared/assets/licenses (Join-Path \$stage 'licenses')",
        r"Remove-Item (Join-Path $stage 'licenses/README.md')",
      ]) {
        expect(zip, contains(command), reason: 'release.yml, the zip step');
      }
      expect(zip.where((line) => line.startsWith('Compress-Archive ')), [
        startsWith(r'Compress-Archive -Path $stage -DestinationPath '),
      ], reason: 'the zip is made from the staged folder');
      final zipCopy = zip.indexOf(
        "Copy-Item -Recurse apps/shared/assets/licenses (Join-Path \$stage 'licenses')",
      );
      final zipRemove = zip.indexOf(
        r"Remove-Item (Join-Path $stage 'licenses/README.md')",
      );
      final zipCreate = zip.indexWhere(
        (line) => line.startsWith('Compress-Archive '),
      );
      expect(
        zipCopy < zipRemove && zipRemove < zipCreate,
        isTrue,
        reason:
            'release.yml: the README goes after the Copy-Item, before the zip',
      );
      // zlib.dll imports Microsoft's debug C runtime, which may not be
      // redistributed, and nothing loads it (packages/amule_player/NOTICE).
      // Removed before the zip and the installer are made from the folder.
      final zlib = lines(steps['Remove zlib.dll'] ?? '');
      expect(
        zlib,
        containsAll([
          'dll=apps/mulo/build/windows/x64/runner/Release/zlib.dll',
          r'rm "$dll"',
        ]),
        reason: 'release.yml, the zlib.dll step',
      );
      final names = steps.keys.toList();
      expect(
        names.indexOf('Remove zlib.dll'),
        allOf(
          greaterThanOrEqualTo(0),
          lessThan(names.indexOf('Zip the build folder')),
        ),
        reason: 'zlib.dll goes before the zip is made',
      );
    });
  });

  test('the theme\'s fonts are the ones declared in the pubspec', () {
    // A `fontFamily` the pubspec does not declare raises nothing: Flutter
    // draws with the fallback font and you find out by looking at the
    // screen. And a declared font the theme does not name is weight in the
    // package for nothing.
    //
    // `app_theme.dart`, the pubspec and TECH-STACK.md had said for a long
    // time that this guard existed, and it did not: written on 17/09/2026.
    //
    // `mulo_shared` declares the font, for both apps: an app names it
    // `packages/mulo_shared/<family>`, the name Flutter actually looks for
    // (what `TextStyle(package: …)` composes). A family written without the
    // prefix is a font that does not exist, and this guard sees it.
    // In every app, each with its own theme.
    Set<String> familiesIn(String pubspecPath, {String? package}) {
      final pubspec = loadYaml(File(pubspecPath).readAsStringSync()) as Map;
      final flutter = pubspec['flutter'] as Map?;
      return {
        for (final font
            in (flutter?['fonts'] as YamlList?) ?? const <dynamic>[])
          package == null
              ? (font as Map)['family'] as String
              : 'packages/$package/${(font as Map)['family']}',
      };
    }

    for (final app in _appRoots) {
      final declared = {
        ...familiesIn(_inApp(app, 'pubspec.yaml')),
        ...familiesIn('$_sharedRoot/pubspec.yaml', package: 'mulo_shared'),
      };

      final theme = handwritten
          .where((file) => file.path.startsWith(_inApp(app, 'lib/theme/')))
          .toList();
      expect(theme, isNotEmpty);

      final used = <String>{};
      var assignments = 0;
      for (final file in theme) {
        final source = file.readAsStringSync();
        // The value is a literal, or the name of a constant in the same file
        // (`_sans`), which is resolved here: `null` means the system font.
        //
        // With double quotes as much as with single ones, and
        // `fontFamilyFallback` too: a break test with `fontFamily: "Inter"`
        // and one with `fontFamilyFallback: ['Inter']` passed, and an
        // undeclared fallback is the same font that does not exist.
        String? valueOf(String? singleQuoted, String? doubleQuoted) =>
            singleQuoted ?? doubleQuoted;
        for (final match in RegExp(
          r'''\bfontFamily:\s*(?:'([^']*)'|"([^"]*)"|(\w+))''',
        ).allMatches(source)) {
          assignments++;
          final literal = valueOf(match.group(1), match.group(2));
          if (literal != null) {
            used.add(literal);
            continue;
          }
          final constant = RegExp(
            '\\b${match.group(3)}\\s*=\\s*(?:\'([^\']*)\'|"([^"]*)"|null\\b)',
          ).firstMatch(source);
          expect(
            constant,
            isNotNull,
            reason:
                '${file.path}: `fontFamily: ${match.group(3)}` is not a '
                'constant of this file, and the guard does not know its value',
          );
          final value = valueOf(constant?.group(1), constant?.group(2));
          if (value != null) used.add(value);
        }
        for (final match in RegExp(
          r'\bfontFamilyFallback:\s*(?:const\s*)?\[([^\]]*)\]',
        ).allMatches(source)) {
          for (final name in RegExp(
            r'''(?:'([^']*)'|"([^"]*)")''',
          ).allMatches(match.group(1)!)) {
            used.add(valueOf(name.group(1), name.group(2))!);
          }
        }
      }

      // Without even one `fontFamily:` read, the two empty sets would be
      // equal for the wrong reason.
      expect(assignments, greaterThan(0));
      expect(
        used,
        declared,
        reason:
            '$app: `fontFamily` in lib/theme/ and `flutter.fonts` in the '
            'pubspecs (the app\'s and `mulo_shared`\'s)',
      );
    }
  });

  // --- Texts ---------------------------------------------------------------

  test('every language translates all the template\'s messages', () {
    // `gen-l10n` fills a missing translation with the template's text: a
    // forgotten sentence renders an Italian line inside an English screen,
    // and nothing goes red. In every app, with its `.arb` files.
    for (final app in _appRoots) {
      final template = _arb('app_it.arb', app: app);
      final keys = template.keys.where((key) => !key.startsWith('@')).toSet();
      expect(keys, isNotEmpty);
      final translations = _arbFilesOf(
        app,
      ).where((name) => name != 'app_it.arb');
      expect(
        translations,
        isNotEmpty,
        reason: '$app lib/l10n: no translation besides the template',
      );

      for (final name in translations) {
        final translated = _arb(name, app: app);
        expect(
          keys.difference(translated.keys.toSet()),
          isEmpty,
          reason: '$app $name does not translate all the messages',
        );
        // And no message that exists only in the translation: gen-l10n
        // generates the class from the template and silently drops it, so the
        // text written there never reaches the screen.
        expect(
          translated.keys
              .where((key) => !key.startsWith('@'))
              .toSet()
              .difference(keys),
          isEmpty,
          reason: '$app $name has messages the template does not declare',
        );
      }
    }
  });

  test('every .arb message has a reader', () {
    // A message nobody reads is translated, proofread and corrected for
    // nothing — and makes it look as if a text were on screen when it is not.
    // `appTitle` was like that: only a guard read it, while the real title
    // came from `Env.appName`. Per app: a TV message read by another app is
    // not read.
    for (final app in _appRoots) {
      final keys = _arb(
        'app_it.arb',
        app: app,
      ).keys.where((key) => !key.startsWith('@')).toList();
      expect(keys, isNotEmpty);
      // Outside comments: a `// context.l10n.foo` left by a deleted widget
      // kept the message alive, and the guard counted it as read.
      final sources = handwritten
          .where(
            (file) =>
                file.path.startsWith(_inApp(app, 'lib/')) &&
                !file.path.startsWith(_inApp(app, 'lib/l10n/')),
          )
          .map(_withoutComments)
          .join('\n');
      // Read means `l10n.<key>` — `context.l10n.x` or an
      // `AppLocalizations l10n` passed as a parameter, the two forms the code
      // uses — and not any `.<key>`: a key named like a field (`.title`,
      // `.retry`) came out as read by code that had nothing to do with it.
      final unread = [
        for (final key in keys)
          if (!RegExp('\\bl10n\\s*\\.\\s*$key\\b').hasMatch(sources)) key,
      ];
      expect(unread, isEmpty, reason: '$app: .arb messages nobody reads');
    }
  });

  test('native strings have the same keys in every language', () {
    // The foreground service's notifications do not go through the .arb
    // files: Android writes them from `res/values*/strings.xml`. A key
    // missing in one language gives no error — Android falls back to
    // `values/`, and an English notification shows on an Italian phone. It is
    // the same trap as `gen-l10n`, on the other side of the bridge.
    //
    // With the plugin the trap has one more floor: the plugin declares the
    // texts, in English and without a name, and the app overrides them with
    // its own. A new key in the plugin that the app does not override shows
    // in English, and without the app's voice, on every phone. That is why
    // the reference is the plugin's `values/`.
    expect(_nativeStringFiles.length, greaterThan(1));
    final reference = _nativeStrings(
      File('$_engineRoot/android/src/main/res/values/strings.xml'),
    ).keys.toSet();
    expect(reference, isNotEmpty);
    // All the app's files, none excluded: the reference is no longer one of
    // them. (`values-en/` comes before `values/` in path order.)
    for (final file in _nativeStringFiles) {
      expect(
        _nativeStrings(file).keys.toSet(),
        reference,
        reason: '${file.path} against the plugin\'s values/',
      );
    }
  });

  test('translated texts do not go below the UI', () {
    // Those layers return domain values, and the UI writes them down.
    // A domain exception carries a stable `message` for the log and for the
    // offline queue; it is the UI that translates its **type**.
    final domain = [
      ...under('lib/services/'),
      ...under('lib/repositories/'),
      ...under('lib/models/'),
    ];
    expect(domain, isNotEmpty);
    expect(
      domain.where((file) => file.path.startsWith('lib/')),
      isNotEmpty,
      reason: 'lib: zero files read',
    );
    expect(inPackage(domain), isNotEmpty);
    expect(inEngine(domain), isNotEmpty);
    expect(inPlayer(domain), isNotEmpty);
    expectNoImport(
      domain,
      '/l10n/',
      reason: 'texts are translated in the UI, not in the domain',
    );
  });

  test('Italian texts carry accents, not apostrophes', () {
    // In comments the apostrophe in place of the accent was an accepted ASCII
    // convention; in what a person reads on screen it is a spelling mistake.
    // The two are told apart by position: an elision apostrophe is always
    // followed by a letter, one that stands in for an accent sits at the end
    // of the word.
    // `\p{L}` with `unicode: true`, and not `[a-zA-Z]`: after the elision
    // apostrophe of «c'è» comes an accented letter, which with the ASCII
    // class does not count as a letter — and the most common phrase in
    // Italian ended up flagged as a spelling mistake.
    //
    // The typographic apostrophe (U+2019) too: a keyboard or a spell checker
    // puts it in place of the straight one, and `perche’` is the same mistake
    // as `perche'` — which the `'` class alone did not see.
    //
    // «po'» is the only exception: it is a truncation of «poco», not a missed
    // accent, and in Italian it is written with the apostrophe («un po'»);
    // «pò» is the mistake. Excluded as a whole word, not as a suffix:
    // «tempo'» stays a mistake.
    final surrogate = RegExp(
      r"(?<=\p{L})(?<!(?<!\p{L})[Pp]o)['\u2019](?!\p{L})",
      unicode: true,
    );
    // The exception is narrow: these examples say so, before the real texts.
    expect(surrogate.hasMatch("un po' di tempo"), isFalse);
    expect(surrogate.hasMatch('Un po\u2019.'), isFalse);
    expect(surrogate.hasMatch("c'\u00e8"), isFalse);
    expect(surrogate.hasMatch("perche'"), isTrue);
    expect(surrogate.hasMatch("tempo'"), isTrue);
    expect(surrogate.hasMatch("Spo'"), isTrue);
    final offenders = <String>[];
    // In every app: the TV's texts are read as much as the phone's.
    for (final app in _appRoots) {
      final entries = _arb('app_it.arb', app: app).entries;
      expect(entries, isNotEmpty, reason: '$app app_it.arb: zero messages');
      offenders.addAll([
        for (final entry in entries)
          if (!entry.key.startsWith('@') &&
              entry.value is String &&
              surrogate.hasMatch(entry.value as String))
            '$app ${entry.key}: ${entry.value}',
      ]);
    }

    expect(
      offenders,
      isEmpty,
      reason: 'write the real accent: attivita\' -> attività',
    );
  });

  test('no enum carries a `label`', () {
    // An enum value is a `const`, and a `const` cannot depend on the app's
    // language: a `label` inside the enum is a text that stays in one
    // language only. The switch goes next to it, and takes an
    // `AppLocalizations`.
    final enumBody = RegExp(
      r'^enum\s+\w+[^{]*\{(.*?)^\}',
      multiLine: true,
      dotAll: true,
    );
    final label = RegExp(r'(?:\w+\??\s+|\bget\s+)label\b');
    expect(handwritten, isNotEmpty);
    final enums = [
      for (final file in handwritten)
        for (final match in enumBody.allMatches(file.readAsStringSync()))
          (path: file.path, body: match.group(1)!),
    ];
    expect(
      enums,
      isNotEmpty,
      reason: 'no enum found: the guard looks at nothing',
    );
    final offenders = [
      for (final e in enums)
        if (label.hasMatch(e.body)) e.path,
    ];
    expect(offenders, isEmpty);

    // The same `label` written outside the enum, in an extension: it is not a
    // `const`, but it receives no `AppLocalizations`, so the text is in one
    // language only as before. A break test let it through.
    final names = {
      for (final file in handwritten)
        for (final match in RegExp(
          r'^enum\s+(\w+)',
          multiLine: true,
        ).allMatches(file.readAsStringSync()))
          match.group(1)!,
    };
    final extension = RegExp(
      r'^extension\s+\w*\s*on\s+(\w+)\s*\{(.*?)^\}',
      multiLine: true,
      dotAll: true,
    );
    expect([
      for (final file in handwritten)
        for (final match in extension.allMatches(file.readAsStringSync()))
          if (names.contains(match.group(1)) &&
              RegExp(r'\bget\s+label\b').hasMatch(match.group(2)!))
            '${file.path}: ${match.group(1)}',
    ], isEmpty);
  });

  test('appLocales lists the languages that exist, Italian first', () {
    // The order matters: a phone set to a third language falls back to the
    // **first** in the list. Written by hand and not taken from
    // `AppLocalizations.supportedLocales`, which the generator sorts
    // alphabetically and which would put `en` first.
    expect(appLocales.first.languageCode, 'it');

    final onDisk = _arbFiles
        .map((name) => name.replaceAll(RegExp(r'^app_|\.arb$'), ''))
        .toSet();
    expect(appLocales.map((locale) => locale.languageCode).toSet(), onDisk);

    // And the TV, which this suite cannot import: its list is read from the
    // source, with the same rule.
    final tvLocales = RegExp(r"Locale\('(\w+)'\)")
        .allMatches(
          RegExp(r'appLocales\s*=\s*\[([^\]]*)\]')
                  .firstMatch(_withoutComments(File('$_tvLib/l10n/l10n.dart')))
                  ?.group(1) ??
              '',
        )
        .map((match) => match.group(1)!)
        .toList();
    expect(tvLocales.firstOrNull, 'it', reason: 'TV: Italian first');
    expect(
      tvLocales.toSet(),
      _arbFilesOf(
        _tvRoot,
      ).map((name) => name.replaceAll(RegExp(r'^app_|\.arb$'), '')).toSet(),
    );
  });

  test('nobody uses the delegates generated by gen-l10n', () {
    // `AppLocalizations.localizationsDelegates`, as Flutter 3.50's gen-l10n
    // generates it, lists `flutter_localizations`' delegates; `material_ui`'s
    // widgets look for their own, and on a phone in Italian the MaterialApp
    // would fall back on Material's English texts without anything going red.
    // The right ones are `appLocalizationsDelegates` (`lib/l10n/l10n.dart`).
    // This file stays out: it names it to forbid it.
    final files = [
      for (final app in _appRoots) ...[
        ..._dartFiles(_inApp(app, 'lib')).where(
          (file) => !file.path.startsWith(_inApp(app, 'lib/l10n/generated/')),
        ),
        ..._dartFiles(
          _inApp(app, 'test'),
        ).where((file) => !file.path.endsWith('architecture_test.dart')),
      ],
    ];
    expect(files.where((file) => file.path.startsWith('lib/')), isNotEmpty);
    expect(files.where((file) => file.path.startsWith('test/')), isNotEmpty);
    expect(inTvTree(files, 'lib'), isNotEmpty);
    expect(inTvTree(files, 'test'), isNotEmpty);
    final offenders = [
      for (final file in files)
        if (_withoutComments(
          file,
        ).contains('AppLocalizations.localizationsDelegates'))
          file.path,
    ];
    expect(offenders, isEmpty);
  });

  // --- Platform and toolchain ----------------------------------------------

  test('while there is `dio`, the main manifest asks for INTERNET', () {
    // What it caught, on 17/09/2026: `flutter create` puts the permission only
    // in the `debug` and `profile` manifests, and no plugin of the project
    // brings it along. The app worked in debug and in release did not open a
    // socket — and the log, off in release by rule, told nobody.
    final pubspec = loadYaml(File('pubspec.yaml').readAsStringSync()) as Map;
    if (!(pubspec['dependencies'] as Map).containsKey('dio')) return;

    // Without the XML comments: a permission commented out stays written in
    // the file, and the guard counted it as requested.
    expect(
      File(
        'android/app/src/main/AndroidManifest.xml',
      ).readAsStringSync().replaceAll(RegExp(r'<!--.*?-->', dotAll: true), ''),
      contains('<uses-permission android:name="android.permission.INTERNET"'),
      reason: 'a release build with no network, and no log to say so',
    );
  });

  test('the phone\'s Gradle file: Android 10, arm64 only, signed releases', () {
    // Added at the project review of 2026-11-27: CLAUDE.md, *Platforms*, says
    // none of these is a default left alone, and only the TV's file had a
    // guard. Below API 29 `Process.isAlive`/`waitFor(timeout)` crash the
    // runner and `MediaStore.Downloads` does not exist; an ABI beside arm64
    // installs an APK with no engine to start; without legacy packaging the
    // binaries are not extracted as executables; and a release that does not
    // go through `checkReleaseSigning` falls back to no key, unnoticed until
    // the store refuses it.
    final gradle = _withoutComments(File('android/app/build.gradle.kts'));
    expect(gradle, isNotEmpty);
    // `minSdkVersion(24)` is the same setting under its old name, and an
    // `abiFilters.add("x86_64")` beside the `+=` adds an ABI as well as a
    // second `+=` does: both passed the first version of this guard.
    expect(
      [
        for (final match in RegExp(
          r'\bminSdk(?:Version)?\s*(?:=|\()\s*(\w+)',
        ).allMatches(gradle))
          match.group(1),
      ],
      ['29'],
      reason: 'minSdk is 29, written once',
    );
    expect(_abiFilterStatements(gradle), [
      {'arm64-v8a'},
    ], reason: 'arm64-v8a, and only that');
    expect(
      RegExp(
        r'\buseLegacyPackaging\s*=\s*(\w+)',
      ).allMatches(gradle).map((match) => match.group(1)).toList(),
      ['true'],
      reason: 'the engine binaries extracted as executables',
    );
    // The same hook in both apps: the TV's release fails without its own key
    // like the phone's (CLAUDE.md, *The TV app*).
    for (final file in [
      'android/app/build.gradle.kts',
      '$_tvRoot/android/app/build.gradle.kts',
    ]) {
      final source = _withoutComments(File(file));
      expect(
        source,
        contains('tasks.register("checkReleaseSigning")'),
        reason: '$file: the check exists',
      );
      expect(
        RegExp(
          r'tasks\.matching\s*\{\s*it\.name\s*==\s*"preReleaseBuild"\s*\}\s*'
          r'\.configureEach\s*\{\s*dependsOn\(checkReleaseSigning\)\s*\}',
        ).hasMatch(source),
        isTrue,
        reason: '$file: every release build goes through checkReleaseSigning',
      );
      // The fallback to the debug key has many spellings, and the first
      // version of this guard knew one: `findByName("release") ?:
      // signingConfigs["debug"]`, `getByName( "debug" )` passed. So the
      // release's `signingConfig` is that one expression, written once, and
      // no `"debug"` string is named anywhere in the file.
      expect(
        [
          for (final match in RegExp(
            r'\bsigningConfig\s*=\s*([^\n]*)',
          ).allMatches(source))
            match.group(1)!.trim(),
        ],
        ['signingConfigs.findByName("release")'],
        reason: '$file: the release key or none, and no fallback',
      );
      expect(
        RegExp(r'"debug"').hasMatch(source),
        isFalse,
        reason: '$file: no fallback to the debug key',
      );
      // A check that cannot fail is no check: an early `return@doLast` in
      // its body passed. It throws, and nothing in the file returns from a
      // lambda.
      final check = source.substring(
        source.indexOf('tasks.register("checkReleaseSigning")'),
      );
      expect(
        check.substring(0, check.indexOf('\n}')),
        contains('throw GradleException('),
        reason: '$file: checkReleaseSigning stops the build',
      );
      expect(
        source,
        isNot(contains('return@')),
        reason: '$file: no early return out of checkReleaseSigning',
      );
    }
  });

  test('every workflow job has a timeout, every action a pinned commit', () {
    // Added at the project review of 2026-11-27, for two rules CLAUDE.md
    // (*CI*) states and nothing held. A job without `timeout-minutes` that
    // hangs holds a runner for GitHub's default six hours. An action named
    // by a tag (`@v7`) runs whatever the tag points to today: moved, it
    // changes what CI and the release run — the release with the signing
    // keys in its environment — with no diff in this repository. The
    // version goes in a comment, so an update is read as one.
    //
    // Read from the parsed YAML since the review of 2026-11-28: a line scan
    // missed a flow mapping (`- { uses: x@v4 }`), a job-level `container:`
    // and `services:` (images are tags too, so they are pinned by digest,
    // `docker://` steps included, which the scan exempted), a reusable
    // workflow called at job level, and the composite actions under
    // `.github/actions/`. A reusable-workflow job takes no `timeout-minutes`
    // of its own: the jobs of the workflow it calls carry theirs.
    List<File> yamlFiles(String path, {required bool actions}) {
      final directory = Directory(path);
      if (!directory.existsSync()) return [];
      return directory
          .listSync(recursive: actions)
          .whereType<File>()
          .where(
            (file) => RegExp(
              actions ? r'[/\\]action\.ya?ml$' : r'\.ya?ml$',
            ).hasMatch(file.path),
          )
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
    }

    final workflows = yamlFiles('$_repoRoot/.github/workflows', actions: false);
    expect(workflows, isNotEmpty);
    final composites = yamlFiles('$_repoRoot/.github/actions', actions: true);

    final untimed = <String>[];
    final unpinned = <String>[];
    var actions = 0;
    void image(String file, String where, Object? value) {
      final name = value is Map ? value['image'] : value;
      if (name is! String || !RegExp(r'@sha256:[0-9a-f]{64}$').hasMatch(name)) {
        unpinned.add('$file: $where: $name');
      }
    }

    for (final file in [...workflows, ...composites]) {
      final text = file.readAsStringSync();
      final yaml = loadYaml(text) as Map;
      final uses = <String>[];
      void stepsOf(Object? steps) {
        for (final step in (steps as List?) ?? const []) {
          if ((step as Map)['uses'] case final String used) uses.add(used);
        }
      }

      if (workflows.contains(file)) {
        final jobs = yaml['jobs'] as Map;
        expect(jobs, isNotEmpty, reason: file.path);
        for (final job in jobs.entries) {
          final body = job.value as Map;
          if (body['uses'] case final String called) {
            uses.add(called);
          } else if (body['timeout-minutes'] is! int) {
            untimed.add('${file.path}: ${job.key}');
          }
          if (body.containsKey('container')) {
            image(file.path, '${job.key}.container', body['container']);
          }
          for (final service
              in ((body['services'] as Map?) ?? const {}).entries) {
            image(
              file.path,
              '${job.key}.services.${service.key}',
              service.value,
            );
          }
          stepsOf(body['steps']);
        }
      } else {
        final runs = yaml['runs'] as Map;
        // A `Dockerfile` beside the action is built from this repository.
        if (runs['image'] case final String built when built != 'Dockerfile') {
          image(file.path, 'runs.image', built);
        }
        stepsOf(runs['steps']);
      }
      // The version comment is read from the text: the parser drops it.
      // Counted, so one commented line does not vouch for a second one.
      final commented = <String, int>{};
      for (final match in RegExp(
        r'''\buses:\s*['"]?([^\s'"#]+)['"]?\s+#\s*v\d''',
      ).allMatches(text)) {
        commented.update(match.group(1)!, (n) => n + 1, ifAbsent: () => 1);
      }
      for (final target in uses) {
        // A local action or workflow is this repository's own code.
        if (target.startsWith('./')) continue;
        actions++;
        if (target.startsWith('docker://')) {
          image(file.path, 'uses', target);
          continue;
        }
        final left = commented[target] ?? 0;
        if (!RegExp(r'^[\w.-]+/[\w./-]+@[0-9a-f]{40}$').hasMatch(target) ||
            left == 0) {
          unpinned.add('${file.path}: $target');
        } else {
          commented[target] = left - 1;
        }
      }
    }
    expect(actions, greaterThan(0));
    expect(untimed, isEmpty, reason: 'jobs without timeout-minutes');
    expect(
      unpinned,
      isEmpty,
      reason:
          'actions not pinned to a 40-hex commit with a `# v…` comment, '
          'images not pinned to a sha256 digest',
    );
  });

  test('nothing leaves an Android device by backup or by transfer', () {
    // Found at the project review of 2026-11-27: from Android 12 (target
    // 31+) `allowBackup="false"` no longer stops a device-to-device
    // transfer, and neither app declared `dataExtractionRules`. A new phone
    // would have received the engine's folder (the amuleapi password, the
    // eD2k identity, gigabytes of Temp) and the keychain's ciphertext without
    // the Keystore key that reads it. Every domain, the device-protected ones
    // included: a domain left out is copied as soon as anything writes there.
    const domains = {
      'root',
      'file',
      'database',
      'sharedpref',
      'external',
      'device_root',
      'device_file',
      'device_database',
      'device_sharedpref',
    };
    String withoutXmlComments(String path) => File(
      path,
    ).readAsStringSync().replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
    for (final app in ['.', _tvRoot]) {
      final res = '$app/android/app/src/main';
      final manifest = withoutXmlComments('$res/AndroidManifest.xml');
      expect(
        manifest,
        contains('android:allowBackup="false"'),
        reason: '$app: no backup on Android 11 and older',
      );
      final rules = RegExp(
        r'android:dataExtractionRules="@xml/(\w+)"',
      ).firstMatch(manifest);
      expect(rules, isNotNull, reason: '$app: dataExtractionRules declared');
      final xml = withoutXmlComments('$res/res/xml/${rules!.group(1)}.xml');
      expect(
        xml,
        isNot(contains('<include')),
        reason: '$app: nothing included',
      );
      for (final section in ['cloud-backup', 'device-transfer']) {
        final body = RegExp(
          '<$section\\b[^>]*>(.*?)</$section>',
          dotAll: true,
        ).firstMatch(xml);
        expect(body, isNotNull, reason: '$app: <$section> present');
        final excluded = {
          for (final exclude in RegExp(
            r'<exclude\s+domain="(\w+)"\s+path="\."\s*/>',
          ).allMatches(body!.group(1)!))
            exclude.group(1),
        };
        expect(
          domains.difference(excluded),
          isEmpty,
          reason: '$app: <$section> excludes every domain',
        );
      }
      // The manifests of the other source sets (`debug`, `profile`) are
      // merged over the main one: one of them setting the backup back on, or
      // a `tools:replace`/`tools:node` on its <application>, would ship a
      // debug or profile build that copies everything above (review of
      // 2026-11-28).
      final variants = [
        for (final dir in Directory(
          '$app/android/app/src',
        ).listSync().whereType<Directory>())
          if (!dir.path.endsWith('${Platform.pathSeparator}main') &&
              File('${dir.path}/AndroidManifest.xml').existsSync())
            '${dir.path}/AndroidManifest.xml',
      ];
      expect(variants, isNotEmpty, reason: '$app: no debug manifest read');
      for (final variant in variants) {
        expect(
          RegExp(
            r'allowBackup|dataExtractionRules|fullBackupContent|'
            r'tools:(?:replace|node|remove)',
          ).firstMatch(withoutXmlComments(variant))?.group(0),
          isNull,
          reason: '$variant: the backup is set by the main manifest alone',
        );
      }
    }
  });

  test(
    'the macOS runner starts the engine: no sandbox, binaries in the bundle',
    () {
      // The desktop engine is a child process read from Contents/
      // Resources/bin that writes into ~/Library/Application Support: with the
      // sandbox on (`flutter create`'s default) the folder ends up in the
      // container and the children inherit limits amuled does not know. And
      // without the phase that downloads the engine and copies its bin/ and
      // libs/ into the bundle, the app starts and the engine does not, with no
      // error on screen. The phase is the line the plugin's README gives the
      // apps that take it from git: so this app's build is also the proof
      // that that line works.
      for (final file in [
        'macos/Runner/DebugProfile.entitlements',
        'macos/Runner/Release.entitlements',
      ]) {
        // One key only, and false: with a second `app-sandbox` set to `<true/>`
        // further down the file still contained the line searched for, and the
        // guard stayed green with the sandbox on.
        final values = [
          for (final match in RegExp(
            r'<key>com\.apple\.security\.app-sandbox</key>\s*<(\w+)/>',
          ).allMatches(File(file).readAsStringSync()))
            match.group(1),
        ];
        expect(values, [
          'false',
        ], reason: '$file: the sandbox is on, and the engine does not start');
      }
      // The line is compared whole with the README's: if one changed without
      // the other, this app's build would test a line no other app pastes.
      final readmeLines = [
        for (final block in RegExp(
          r'```sh\n([^`]*?)\n\s*```',
        ).allMatches(File('$_engineRoot/README.md').readAsStringSync()))
          if (block.group(1)!.contains('run amule_engine:bundle_macos'))
            block.group(1)!.trim(),
      ];
      expect(
        readmeLines,
        hasLength(1),
        reason: 'the plugin\'s README no longer gives a single line to paste',
      );
      final phase =
          RegExp(
            r'/\* Bundle aMule engine \*/ = \{[^}]*?shellScript = "((?:[^"\\]|\\.)*)";',
          ).firstMatch(
            File('macos/Runner.xcodeproj/project.pbxproj').readAsStringSync(),
          );
      expect(
        phase,
        isNotNull,
        reason: 'the macOS bundle no longer copies the engine',
      );
      expect(
        phase!.group(1)!.replaceAll(r'\"', '"').replaceAll(r'\n', '\n').trim(),
        readmeLines.single,
        reason: 'the build phase is not the line in the plugin\'s README',
      );
    },
  );

  test('the macOS runner declares the local network for sharing', () {
    // Since macOS 15 an app that searches the LAN goes through the «Local
    // Network» permission: without `NSLocalNetworkUsageDescription` it does
    // not ask for it, and without the DNS-SD type in `NSBonjourServices` the
    // phone search (`multicast_dns`) sees nothing. The type is the one the
    // phone announces itself with, `LanProtocol.serviceType`: change only one
    // and the computer no longer finds the phone after an address change.
    final plist = File('macos/Runner/Info.plist').readAsStringSync();
    final services = RegExp(
      r'<key>NSBonjourServices</key>\s*<array>(.*?)</array>',
      dotAll: true,
    ).firstMatch(plist)?.group(1);
    expect(services, isNotNull, reason: 'Info.plist without NSBonjourServices');
    expect(
      [
        for (final match in RegExp(
          r'<string>([^<]*)</string>',
        ).allMatches(services!))
          match.group(1),
      ],
      [LanProtocol.serviceType],
    );
    // And the sentence that explains the permission, in every runner
    // language: Info.plist's is the Italian, and a Mac in English would read
    // that one.
    expect(plist, contains('<key>NSLocalNetworkUsageDescription</key>'));
    for (final language in ['en', 'it']) {
      expect(
        File(
          'macos/Runner/$language.lproj/InfoPlist.strings',
        ).readAsStringSync(),
        contains('"NSLocalNetworkUsageDescription" ='),
        reason: '$language.lproj/InfoPlist.strings without the local network',
      );
    }
  });

  test('the iOS runner: iOS 26, arm64 Simulator, scenes, no team', () {
    // docs/plans/ios.md, section 9. The engine's frameworks are built for
    // iOS 26 and have no x86_64 Simulator slice: a lower deployment target
    // links frameworks that refuse to load, and an x86_64 Simulator build
    // fails at the link (phase 2). The target is written once, in
    // AppInfo.xcconfig: `flutter create` wrote 15.0 three times in the project
    // file, and a value left there would win over nothing and confuse
    // everyone. The Podfile's platform says the same, or CocoaPods builds
    // media_kit's pods for another one.
    // An xcconfig's comments are `//`, like Dart's.
    final appInfo = _withoutComments(File('ios/Flutter/AppInfo.xcconfig'));
    final project = File(
      'ios/Runner.xcodeproj/project.pbxproj',
    ).readAsStringSync();
    expect(
      RegExp(
        r'^IPHONEOS_DEPLOYMENT_TARGET\s*=\s*(\S+)',
        multiLine: true,
      ).allMatches(appInfo).map((match) => match.group(1)).toList(),
      ['26.0'],
      reason: 'AppInfo.xcconfig: the deployment target is 26.0, written once',
    );
    expect(
      project,
      isNot(contains('IPHONEOS_DEPLOYMENT_TARGET')),
      reason: 'the project file has a deployment target of its own',
    );
    expect(
      RegExp(
        r"^platform :ios, '([^']*)'",
        multiLine: true,
      ).firstMatch(File('ios/Podfile').readAsStringSync())?.group(1),
      '26.0',
      reason: 'the Podfile\'s platform is not the deployment target',
    );
    expect(
      appInfo,
      matches(
        RegExp(
          r'^EXCLUDED_ARCHS\[sdk=iphonesimulator\*\]\s*=\s*x86_64$',
          multiLine: true,
        ),
      ),
      reason: 'the x86_64 Simulator is not excluded',
    );
    // The bundle id is Android's and macOS's. It lives in AppInfo.xcconfig, so
    // that Signing.local.xcconfig can replace it for a free team with no App
    // ID left: a value in the project file would win over both.
    expect(
      appInfo,
      matches(
        RegExp(
          r'^PRODUCT_BUNDLE_IDENTIFIER\s*=\s*com\.fedeveloper\.mule4dummies$',
          multiLine: true,
        ),
      ),
    );
    expect(
      [
        for (final match in RegExp(
          r'PRODUCT_BUNDLE_IDENTIFIER = ([^;]*);',
        ).allMatches(project))
          match.group(1),
      ].where((id) => !id!.endsWith('.RunnerTests')),
      isEmpty,
      reason: 'the project file sets the app\'s bundle id over AppInfo',
    );
    for (final config in ['Debug', 'Release']) {
      expect(
        File('ios/Flutter/$config.xcconfig').readAsStringSync(),
        contains('#include "AppInfo.xcconfig"'),
        reason: 'ios/Flutter/$config.xcconfig does not include AppInfo',
      );
    }
    // The UIScene lifecycle: without it phase 0's host app trapped at launch
    // on iOS 27.2 (`_UIApplicationEvaluateRuntimeIssueForNoSceneLifecycle
    // Adoption`).
    expect(
      File('ios/Runner/Info.plist').readAsStringSync(),
      matches(
        RegExp(
          r'<key>UIApplicationSceneManifest</key>.*'
          r'<key>UISceneDelegateClassName</key>\s*'
          r'<string>\$\(PRODUCT_MODULE_NAME\)\.SceneDelegate</string>',
          dotAll: true,
        ),
      ),
      reason: 'Info.plist without the scene lifecycle',
    );
    // No team in what is committed: `flutter create` wrote the first one it
    // found in the keychain, and a team in the repository signs everyone's
    // builds with someone else's. Each developer's is in the git-ignored
    // Signing.local.xcconfig, which AppInfo includes last.
    final committed = _publishedFiles('ios');
    expect(committed, isNotEmpty, reason: 'ios/: zero files read');
    expect(
      [
        for (final file in committed)
          // An assignment, in the project file or an xcconfig, not a comment
          // that names the setting.
          if (RegExp(
            r'^\s*"?DEVELOPMENT_TEAM\b[^=\n]*=',
            multiLine: true,
          ).hasMatch(file.readAsStringSync()))
            file.path,
      ],
      isEmpty,
      reason: 'a signing team committed in ios/',
    );
    expect(
      appInfo.trimRight(),
      endsWith('#include? "Signing.local.xcconfig"'),
      reason: 'AppInfo.xcconfig does not end with the local signature',
    );
    expect(
      Process.runSync('git', [
        'check-ignore',
        '-q',
        'ios/Flutter/Signing.local.xcconfig',
      ]).exitCode,
      0,
      reason: 'ios/Flutter/Signing.local.xcconfig is not git-ignored',
    );
  });

  test('the iOS runner asks for nothing a free team cannot sign', () {
    // The app is installed by its owner with a free team, and by others with
    // SideStore (docs/plans/ios.md, section 7): neither signs App Groups,
    // push, keychain access groups, network extensions or the multicast
    // entitlement, and a build that asks for one does not install. Read in
    // the project file (Xcode writes capabilities there too) and in every
    // entitlements file, today none.
    final sources = [
      File('ios/Runner.xcodeproj/project.pbxproj'),
      ..._publishedFiles(
        'ios',
      ).where((file) => file.path.endsWith('.entitlements')),
    ];
    final forbidden = RegExp(
      r'com\.apple\.security\.application-groups|aps-environment|'
      r'keychain-access-groups|com\.apple\.developer\.networking\.'
      r'(?:networkextension|multicast)|com\.apple\.developer\.associated-domains',
    );
    expect([
      for (final file in sources)
        for (final match in forbidden.allMatches(file.readAsStringSync()))
          '${file.path}: ${match.group(0)}',
    ], isEmpty);

    // Deep links: Android's pairing filter's twin. iOS hands the app every
    // URL of a scheme it registers, so the one registered is the pairing
    // link's, and nothing else: the iPhone serves (phase 6), and the Camera
    // hands it the QR's link through it.
    final schemes = [
      for (final match in RegExp(
        r'<key>CFBundleURLSchemes</key>\s*<array>(.*?)</array>',
        dotAll: true,
      ).allMatches(File('ios/Runner/Info.plist').readAsStringSync()))
        for (final scheme in RegExp(
          r'<string>([^<]*)</string>',
        ).allMatches(match.group(1)!))
          scheme.group(1),
    ];
    expect(schemes, [
      Env.pairingScheme,
    ], reason: 'Info.plist registers a URL scheme that is not the pairing one');
  });

  test('the iOS runner\'s one background mode is the keep-alive\'s audio', () {
    // The opt-in keep-alive is a silent audio session (docs/plans/ios.md,
    // section 17): without `audio` iOS suspends the app ~30 s after it is
    // left, switch or no switch. Nothing else: `processing` only if a
    // BGProcessingTask is ever kept (phase 4 kept none), `location` drains
    // more and shows a permanent indicator, `voip` needs push a free team
    // cannot sign, `fetch` gives seconds a P2P engine cannot use.
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    final modes = [
      for (final match in RegExp(
        r'<key>UIBackgroundModes</key>\s*<array>(.*?)</array>',
        dotAll: true,
      ).allMatches(plist))
        for (final mode in RegExp(
          r'<string>([^<]*)</string>',
        ).allMatches(match.group(1)!))
          mode.group(1),
    ];
    expect(modes, ['audio']);
  });

  test('the iOS runner explains the local network in both languages', () {
    // The engine asks the router to open its ports (NAT-PMP, PCP): the first
    // UDP packet to the router raises iOS's Local Network prompt, and phase 0
    // saw the send made while it was up fail. The sentence that explains it
    // is in Info.plist (the Italian, the development region) and in every
    // runner language; with Italian as the development region an iPhone in a
    // third language reads the Italian, as on macOS and as `appLocales`
    // falls back.
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    expect(plist, contains('<key>NSLocalNetworkUsageDescription</key>'));
    expect(
      File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync(),
      contains('developmentRegion = it;'),
    );
    // A key at the start of a line, as the product-name guard reads the
    // strings: one named in the file's comment would satisfy a `contains`.
    for (final language in ['en', 'it']) {
      expect(
        File('ios/Runner/$language.lproj/InfoPlist.strings').readAsStringSync(),
        matches(
          RegExp(r'^"NSLocalNetworkUsageDescription"\s*=', multiLine: true),
        ),
        reason: '$language.lproj/InfoPlist.strings without the local network',
      );
    }
    // The iPhone announces itself (phase 6) with the type the clients look
    // for, as the macOS client's plist says: without it in
    // `NSBonjourServices` iOS refuses the record, and a client that lost the
    // phone's address finds it no more.
    final services = RegExp(
      r'<key>NSBonjourServices</key>\s*<array>(.*?)</array>',
      dotAll: true,
    ).firstMatch(plist)?.group(1);
    expect(services, isNotNull, reason: 'Info.plist without NSBonjourServices');
    expect(
      [
        for (final match in RegExp(
          r'<string>([^<]*)</string>',
        ).allMatches(services!))
          match.group(1),
      ],
      [LanProtocol.serviceType],
    );
  });

  test('the Windows runner copies the engine next to the executable', () {
    // Without the install step that copies amuled, amuleapi and their DLLs
    // into bin/, the Windows app started and the engine did not («binari
    // mancanti»). The step is the block the plugin's README gives the apps
    // that take it from git, like the Xcode phase on macOS: it is
    // compared whole, so this app's build tests the block the others paste.
    final readmeBlocks = [
      for (final block in RegExp(
        r'```cmake\n([^`]*?)\n\s*```',
      ).allMatches(File('$_engineRoot/README.md').readAsStringSync()))
        if (block.group(1)!.contains('run amule_engine:bundle_windows'))
          block.group(1)!,
    ];
    expect(
      readmeBlocks,
      hasLength(1),
      reason: 'the plugin\'s README no longer gives a single block to paste',
    );
    // The README indents it by two spaces, inside a bulleted list.
    final block = readmeBlocks.single
        .split('\n')
        .map((line) => line.startsWith('  ') ? line.substring(2) : line)
        .join('\n')
        .trim();
    expect(
      File('windows/CMakeLists.txt').readAsStringSync(),
      contains(block),
      reason:
          'windows/CMakeLists.txt does not have the plugin README\'s block: '
          'the engine does not land next to Mulo.exe',
    );
  });

  test('the Windows tray menu says what the macOS menu bar item says', () {
    // The notification-area menu's texts are C++ literals in
    // windows/runner/tray_icon.cpp, out of reach of the .arb guards: a
    // wording changed on one side would show two apps where there is one.
    // The Italian and the English pair are compared with `statusMenu.*` in
    // the macOS runner's Localizable.strings, which the product-name guard
    // already reads.
    final source = _withoutComments(File('windows/runner/tray_icon.cpp'));
    for (final (constant, lproj) in [
      ('kItalianTexts', 'it'),
      ('kEnglishTexts', 'en'),
    ]) {
      final match = RegExp(
        '$constant\\{L"([^"]*)",\\s*L"([^"]*)"\\}',
      ).firstMatch(source);
      expect(
        match,
        isNotNull,
        reason: 'windows/runner/tray_icon.cpp: $constant not found',
      );
      final strings = File(
        'macos/Runner/$lproj.lproj/Localizable.strings',
      ).readAsStringSync();
      String macos(String key) => RegExp(
        '^"$key"\\s*=\\s*"([^"]*)";',
        multiLine: true,
      ).firstMatch(strings)!.group(1)!;
      expect(
        [match!.group(1), match.group(2)],
        [macos('statusMenu\\.showWindow'), macos('statusMenu\\.quit')],
        reason: 'the $lproj tray menu differs from the macOS menu bar item',
      );
    }
  });

  test('aMule binaries\' version and hashes live in one place only', () {
    // The plugin does not carry the binaries: the Gradle build (Android) and
    // tool/engine_binaries.sh (desktop) download them, and both read version
    // and SHA-256 from amule_release.properties. A hash copied into one of
    // the two falls behind at the first version change, and that platform
    // would download the old release, or none, without the other noticing.
    // The iOS build (tool/engine_ios.sh) and its workflow read the same file:
    // the sources it builds from are pinned there too.
    const props = '$_engineRoot/amule_release.properties';
    final readers = [
      '$_engineRoot/android/build.gradle.kts',
      '$_engineRoot/tool/engine_binaries.sh',
      '$_engineRoot/tool/engine_ios.sh',
      '$_repoRoot/.github/workflows/engine-ios.yml',
      '$_repoRoot/.github/workflows/release.yml',
    ];
    final hash = RegExp(r'\b[0-9a-f]{64}\b');
    expect(
      hash.allMatches(File(props).readAsStringSync()),
      isNotEmpty,
      reason: '$props without hashes: the guard looks at nothing',
    );
    for (final reader in readers) {
      final source = File(reader).readAsStringSync();
      expect(
        source,
        contains('amule_release.properties'),
        reason: '$reader does not read $props',
      );
      expect(
        hash.hasMatch(source),
        isFalse,
        reason: '$reader has a hash of its own: it goes in $props',
      );
    }

    // The version, which is not a hash, has two more readers: the Kotlin,
    // which writes it into the first `amule.conf` and into the bootstrap's
    // User-Agent, and the desktop daemon, which does the same. The Kotlin
    // receives it from Gradle (`BuildConfig.AMULE_VERSION`) and writes none of
    // its own; the Dart does not read the file at runtime, so its constant is
    // compared here. A version changed in the file and not in the constant
    // would send the servers an `AppVersion` that is not the binaries'.
    final version = RegExp(
      r'^version=(\S+)$',
      multiLine: true,
    ).firstMatch(File(props).readAsStringSync())?.group(1);
    expect(version, isNotNull, reason: '$props without `version=`');
    final dartVersion = RegExp(r"\bamuleVersion\s*=\s*'([^']*)'")
        .firstMatch(
          File(
            '$_engineLib/src/services/desktop_daemon_service.dart',
          ).readAsStringSync(),
        )
        ?.group(1);
    expect(dartVersion, version, reason: '`amuleVersion` against $props');
    expect(_engineKotlin, isNotEmpty);
    expect(
      [
        for (final file in _engineKotlin)
          if (RegExp(
            // Three numbers and not four: an IP address is not a version.
            r'(?<![\d.])\d+\.\d+\.\d+(?![\d.])',
          ).hasMatch(_withoutComments(file)))
            file.path,
      ],
      isEmpty,
      reason:
          'aMule\'s version in the Kotlin comes from BuildConfig.AMULE_VERSION',
    );
  });

  test('the iOS engine is built from pinned sources and published by us', () {
    // aMule publishes no iOS artefact: tool/engine_ios.sh builds one from
    // aMule's source release, and the release workflow publishes it on this
    // repository, where SwiftPM downloads it by URL and checksum. What this
    // holds: every archive the build downloads is pinned (a source taken
    // unpinned is a binary nobody can rebuild, or one built from whatever the
    // network served); the frameworks are pinned like every other platform's
    // artefact; the URL is this repository's release of the properties'
    // version and revision, which is the tag the workflow accepts — a release
    // under another name, or upstream's URL, is one the plugin never finds.
    final source = File(
      '$_engineRoot/amule_release.properties',
    ).readAsStringSync();
    String? prop(String key) => RegExp(
      '^${RegExp.escape(key)}=(.*)\$',
      multiLine: true,
    ).firstMatch(source)?.group(1);
    final sha256 = RegExp(r'^[0-9a-f]{64}$');
    for (final key in [
      'ios-src.amule',
      'ios-src.wxwidgets',
      'ios-src.cryptopp',
      'ios-src.boost',
      'ios-daemon',
      'ios-api',
    ]) {
      expect(
        prop('$key.sha256'),
        matches(sha256),
        reason: '$key.sha256 in amule_release.properties',
      );
    }
    expect(prop('ios-src.amule.file'), 'aMule-{version}-src.tar.gz');
    expect(prop('ios.revision'), matches(RegExp(r'^[1-9]\d*$')));
    expect(
      prop('ios.url'),
      '$_publicRepository/releases/download/'
      'amule-ios-{version}-{revision}/{file}',
    );
    // Each zip holds one XCFramework named like its SwiftPM binary target,
    // which is what SwiftPM looks for in it.
    expect(prop('ios-daemon.file'), 'AmuleDaemon.xcframework.zip');
    expect(prop('ios-api.file'), 'AmuleApi.xcframework.zip');

    final workflow = File(
      '$_repoRoot/.github/workflows/engine-ios.yml',
    ).readAsStringSync();
    final parsed = loadYaml(workflow) as Map;
    final on = parsed['on'] as Map;
    expect(((on['push'] as Map)['tags'] as List).cast<String>(), [
      'amule-ios-*',
    ], reason: 'engine-ios.yml publishes on the tag ios.url names');
    // Publishing only what the properties already pin: a release whose zips
    // differ would fail SwiftPM's checksum on every machine. Read from the
    // parsed jobs, not the text: the file's header comment names the same
    // command, and with the step deleted a text search stayed green.
    final jobs = parsed['jobs'] as Map;
    final buildSteps = ((jobs['build'] as Map)['steps'] as List)
        .cast<Map<dynamic, dynamic>>();
    expect(
      buildSteps.any(
        (step) => (step['run'] as String? ?? '').trim().startsWith(
          'packages/amule_engine/tool/engine_ios.sh check',
        ),
      ),
      isTrue,
      reason: 'engine-ios.yml publishes without checking the pinned hashes',
    );
    final releaseNeeds = (jobs['release'] as Map)['needs'];
    expect(
      releaseNeeds is List ? releaseNeeds : [releaseNeeds],
      contains('build'),
      reason: 'engine-ios.yml releases without waiting for the checked build',
    );

    // The patches the script applies are what the source archive carries:
    // a patch outside the folder would be in the binary and not in its
    // corresponding source.
    final patches = Directory(
      '$_engineRoot/tool/ios_patches',
    ).listSync().whereType<File>().toList();
    expect(patches, isNotEmpty, reason: 'tool/ios_patches/: zero files read');
    expect(
      [
        for (final file in patches)
          if (!file.path.endsWith('.patch')) file.path,
      ],
      isEmpty,
      reason:
          'tool/ios_patches/ holds patches only: the script applies *.patch',
    );
  });

  test('the plugin\'s iOS package takes the pinned engine, and ships none', () {
    // The XCFrameworks come in through SwiftPM, which downloads each zip from
    // this repository's release and checks it against the binary target's
    // checksum. A checksum different from the properties' fails on every
    // machine (or, worse, matches a zip the properties no longer pin), and a
    // URL with another version or revision fetches an engine the rest of the
    // plugin does not describe. Compared here, as `amuleVersion` is with the
    // same file.
    final properties = File(
      '$_engineRoot/amule_release.properties',
    ).readAsStringSync();
    String prop(String key) => RegExp(
      '^${RegExp.escape(key)}=(.*)\$',
      multiLine: true,
    ).firstMatch(properties)!.group(1)!;
    final manifest = _withoutComments(File(_iosPackageManifest));
    for (final (target, key) in [
      ('AmuleDaemon', 'ios-daemon'),
      ('AmuleApi', 'ios-api'),
    ]) {
      expect(
        RegExp(
          '"$target",\\s*checksum:\\s*"([0-9a-f]{64})"',
        ).firstMatch(manifest)?.group(1),
        prop('$key.sha256'),
        reason: 'Package.swift\'s $target checksum against $key.sha256',
      );
    }
    final url = prop('ios.url')
        .replaceAll('{version}', prop('version'))
        .replaceAll('{revision}', prop('ios.revision'))
        .replaceAll('{file}', r'\(name).xcframework.zip');
    expect(
      manifest,
      contains('url: "$url"'),
      reason: 'Package.swift downloads from another release than ios.url',
    );

    // No binary in the plugin, on any platform it carries: the engine is
    // fetched and verified at build time, never published inside the
    // package. `install-local` puts two frameworks in LocalEngine/ on a
    // developer's disk: it must stay ignored, and nothing git would take may
    // be a framework or a library. Read through git, not the folder, for
    // that reason.
    final shipped = _publishedFiles('$_engineRoot/ios');
    expect(shipped, isNotEmpty, reason: 'ios/: zero files read');
    expect(
      [
        for (final file in shipped)
          if (RegExp(
            r'\.(?:xcframework|framework|dylib|a|zip)(?:/|$)',
          ).hasMatch(file.path))
            file.path,
      ],
      isEmpty,
      reason: 'a binary in the plugin\'s ios/',
    );
    final ignored = Process.runSync('git', [
      'check-ignore',
      '-q',
      '$_engineRoot/ios/amule_engine/LocalEngine/AmuleDaemon.xcframework',
    ]);
    expect(ignored.exitCode, 0, reason: 'LocalEngine/ is not git-ignored');
  });

  test('release.yml builds the iPhone\'s IPA from the published engine', () {
    // The release's `ios` job (docs/plans/ios.md, Phase 7) runs only on a
    // tag, where a step that stopped checking goes unnoticed until someone
    // opens the IPA. Read from the parsed jobs, each command a whole line of
    // its step, as the Windows zip's guard does.
    final workflow = File(
      '$_repoRoot/.github/workflows/release.yml',
    ).readAsStringSync();
    final jobs = (loadYaml(workflow) as Map)['jobs'] as Map;
    final ios = jobs['ios'] as Map?;
    expect(ios, isNotNull, reason: 'release.yml has no ios job');
    List<String> needs(Map<dynamic, dynamic> job) => [
      for (final need
          in job['needs'] is List
              ? job['needs'] as List<dynamic>
              : [job['needs']])
        need as String,
    ];
    // The tag's version is checked against the pubspecs by the `version`
    // job: the IPA takes its name and its source's version from it.
    expect(needs(ios!), contains('version'), reason: 'ios without version');
    expect(
      (ios['env'] as Map)['VERSION'],
      r'${{ needs.version.outputs.version }}',
    );
    expect(
      [
        for (final line
            in ((jobs['version'] as Map)['steps'] as List)
                .map((step) => (step as Map)['run'] as String? ?? '')
                .expand((run) => run.split('\n')))
          line.trim(),
      ],
      contains('for file in apps/mulo/pubspec.yaml apps/tv/pubspec.yaml; do'),
      reason: 'the version job no longer reads apps/mulo/pubspec.yaml',
    );
    expect(
      needs(jobs['release'] as Map),
      contains('ios'),
      reason: 'the draft release does not wait for the IPA',
    );

    final steps = (ios['steps'] as List).cast<Map<dynamic, dynamic>>();
    List<String> lines(String name) => [
      for (final step in steps)
        if (step['name'] == name)
          for (final line in (step['run'] as String).split('\n')) line.trim(),
    ];
    // The Xcode the published frameworks are built with: the same line as
    // engine-ios.yml's. 26.6, the newest the macos-26 runner carries: a
    // 27.2 pin failed the tag run, the runner having no such Xcode.
    const xcode = 'xcode=/Applications/Xcode_26.6.app';
    expect(lines('Xcode'), contains(xcode));
    expect(
      File('$_repoRoot/.github/workflows/engine-ios.yml').readAsStringSync(),
      contains(xcode),
      reason: 'release.yml and engine-ios.yml pin different Xcodes',
    );
    // The engine is the published release Package.swift names, asked for
    // before the build so that its absence is said plainly — never a local
    // build, whose frameworks would ship without the source archive that
    // the engine's release carries next to them.
    final runs = [
      for (final step in steps) (step['run'] as String? ?? '').trim(),
    ];
    final check = runs.indexWhere(
      (run) => run.contains('the iOS engine\'s release \$tag is missing'),
    );
    final build = runs.indexOf('flutter build ios --release --no-codesign');
    expect(check, greaterThanOrEqualTo(0), reason: 'no engine release check');
    expect(build, greaterThan(check), reason: 'the build, after the check');
    // The check really asks for both zips, at the URL the properties
    // compose: the error text alone would stay green with the request gone.
    expect(
      lines('The engine\'s release'),
      containsAll([
        'for key in ios-daemon ios-api; do',
        r'url="$(prop ios.url)"',
        r'url="${url//\{version\}/$(prop version)}"',
        r'url="${url//\{revision\}/$(prop ios.revision)}"',
        r'url="${url//\{file\}/$(prop "$key.file")}"',
        'if ! curl -fsSL --max-time 60 --retry 3 -r 0-0 -o /dev/null '
            '"\$url"; then',
      ]),
      reason: 'release.yml, the engine release check',
    );
    for (final local in ['AMULE_ENGINE_IOS_LOCAL', 'engine_ios.sh']) {
      expect(
        workflow,
        isNot(contains(local)),
        reason: 'release.yml must take the published engine, not $local',
      );
    }
    // The IPA is checked in the archive: the version, the engine's two
    // frameworks, and every licence file the APKs carry too.
    final pack = lines('Pack the IPA');
    for (final command in [
      r'if [[ "$shipped" != "$VERSION" ]]; then',
      r'(cd "$stage" && zip -qry "$ipa" Payload)',
      r'listing="$(unzip -Z1 "$ipa")"',
      'licences=Payload/Mulo.app/Frameworks/App.framework/flutter_assets/'
          'packages/mulo_shared/assets/licenses',
      'Payload/Mulo.app/Frameworks/AmuleDaemon.framework/AmuleDaemon',
      'Payload/Mulo.app/Frameworks/AmuleApi.framework/AmuleApi',
      "done < <(cd apps/shared/assets/licenses && find . -type f ! -name "
          "README.md | sed 's|^\\./||' | sort)",
      r'if ! grep -qxF "$path" <<<"$listing"; then',
    ]) {
      expect(pack, contains(command), reason: 'release.yml, Pack the IPA');
    }
    expect(
      lines('SideStore source'),
      contains('}\' > dist/sidestore-source.json'),
      reason: 'release.yml no longer writes the SideStore source',
    );
  });

  test('pigeon\'s engine bridge outputs are where CLAUDE.md says', () {
    // Three generated files for one schema (Dart, Kotlin, Swift): a generator
    // writing somewhere new leaves the old file behind, still compiled, and
    // the guards that skip `*.g.*` files by name skip the new one only if
    // its name says so. Each output the schema names exists, is generated
    // (`.g.`), and is named in CLAUDE.md's *Stack*, the list a reader checks
    // before touching the bridge.
    final schema = File(
      '$_engineRoot/pigeons/engine_bridge.dart',
    ).readAsStringSync();
    final outputs = [
      for (final match in RegExp(
        r"\b(?:dart|kotlin|swift)Out:\s*'([^']+)'",
      ).allMatches(schema))
        match.group(1)!,
    ];
    expect(outputs, hasLength(3), reason: 'the schema names three outputs');
    final claude = File('$_repoRoot/CLAUDE.md').readAsStringSync();
    for (final output in outputs) {
      expect(
        output,
        contains('.g.'),
        reason: '$output is not named as generated',
      );
      expect(
        File('$_engineRoot/$output').existsSync(),
        isTrue,
        reason: '$output was not generated',
      );
      expect(
        claude,
        contains('packages/amule_engine/$output'),
        reason: 'CLAUDE.md *Stack* does not name $output',
      );
    }
  });

  test('the iOS engine listens on the loopback only', () {
    // The other platforms put amuleapi's address back on the loopback at
    // every start (`withApiBindAddress`, the desktop's `withPorts`): a file
    // changed later could expose the API beyond it, where the password is the
    // only defence. On iOS nobody starts amuleapi with its own configuration,
    // so the Swift side writes `amuleapi.conf`; it must do the same, and so
    // for amuled's EC. The loopback is one constant, and every
    // `BindAddress`/`ECAddress`/`Host` the Swift writes is that constant.
    expect(_engineSwift, isNotEmpty);
    final sources = {
      for (final file in _engineSwift) file.path: _withoutComments(file),
    };
    final all = sources.values.join('\n');
    expect(
      RegExp(
        r'\blet\s+engineLoopbackHost\s*=\s*"([^"]*)"',
      ).firstMatch(all)?.group(1),
      '127.0.0.1',
    );
    // Three forms: the template's `Key=\(…)`, a `key:`/`value:` call, and a
    // `("Key", value)` pair of a list the rewrite walks — the form the
    // review found unread, where a `("ECAddress", "0.0.0.0")` passed.
    final written = RegExp(
      r'(?:\b(BindAddress|ECAddress|Host)=([^\n"]*)|'
      r'key:\s*"(BindAddress|ECAddress|Host)",\s*value:\s*([^)\n]*)|'
      r'\("(BindAddress|ECAddress|Host)",\s*([^)]*)\))',
    );
    final bindings = [
      for (final match in written.allMatches(all))
        (match.group(2) ?? match.group(4) ?? match.group(6)!).trim(),
    ];
    // The template and the rewrite, for both files: at least the four.
    expect(bindings.length, greaterThanOrEqualTo(4));
    expect(
      bindings.where(
        (value) =>
            value != r'\(engineLoopbackHost)' && value != 'engineLoopbackHost',
      ),
      isEmpty,
      reason: 'an engine address that is not the loopback constant',
    );
    // At every start, not only in the first file: the runner rewrites both.
    final runner = sources.entries
        .firstWhere((entry) => entry.key.endsWith('/AmuleEngineRunner.swift'))
        .value;
    expect(runner, contains('amuleConfAtStart('));
    expect(runner, contains('amuleApiConfAtStart('));
    expect(
      RegExp(
        r'\bamuleApiConfAtStart\b[\s\S]*?\[Server\][\s\S]*?BindAddress',
      ).hasMatch(all),
      isTrue,
      reason: 'amuleApiConfAtStart does not put BindAddress back',
    );
  });

  test('nothing leaves an iOS device by backup or by transfer', () {
    // The iOS twin of the Android rule above, decided in docs/plans/ios.md
    // (section 5): one attribute on one folder. The engine's folder (the
    // passwords file, the eD2k identity, gigabytes of Temp) is excluded from
    // backups at every start — the attribute is not carried by a restored
    // copy — and the keychain item that holds the secrets never migrates.
    // `Documents/` is left to iOS's backup on purpose: the copies there are
    // the person's files.
    expect(_engineSwift, isNotEmpty);
    final runner = _withoutComments(
      _engineSwift.firstWhere(
        (file) => file.path.endsWith('/AmuleEngineRunner.swift'),
      ),
    );
    expect(
      RegExp(r'\.isExcludedFromBackup\s*=\s*true').hasMatch(runner),
      isTrue,
      reason: 'the engine\'s folder is not excluded from backups',
    );
    final accessibility = [
      for (final file in _engineSwift)
        for (final match in RegExp(
          r'\bkSecAttrAccessible\w*',
        ).allMatches(_withoutComments(file)))
          match.group(0)!,
    ].where((name) => name != 'kSecAttrAccessible').toSet();
    expect(accessibility, {'kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly'});
  });

  test('the iOS engine\'s folder and the copies say their data protection', () {
    // The engine writes with the screen locked (the keep-alive, phase 4). The
    // default class allows it today, but a Data Protection capability added
    // later would make `complete` the default for new files, and the engine
    // would fail on its first write behind the lock. So the class is set on
    // the engine's folder and on `Documents/`, and no other class appears.
    expect(_engineSwift, isNotEmpty);
    final setting = [
      for (final file in _engineSwift)
        if (RegExp(
          r'\.protectionKey\s*:\s*FileProtectionType'
          r'\.completeUntilFirstUserAuthentication\b',
        ).hasMatch(_withoutComments(file)))
          file.path.split('/').last,
    ];
    expect(setting.toSet(), {'AmuleEngineRunner.swift', 'AmuleExporter.swift'});
    final others = [
      for (final file in _engineSwift)
        for (final match in RegExp(
          r'\bFileProtectionType\.(\w+)|\bNSFileProtection\w*|'
          r'\.fileProtection\b',
        ).allMatches(_withoutComments(file)))
          if (match.group(1) != 'completeUntilFirstUserAuthentication')
            '${file.path.split('/').last}: ${match.group(0)}',
    ];
    expect(others, isEmpty);
  });

  test('on iOS the copies go to Documents/, and only the copies', () {
    // Phase 5 of docs/plans/ios.md: the finished files are copied into the
    // app's `Documents/`, which Files shows. Two things must never happen.
    // `Incoming` in `Documents/`: aMule shares its IncomingDir, and what the
    // person drops in through Files would be published on eD2k and Kad (the
    // desktop's reason) — so only the exporter names `.documentDirectory`.
    // The copies excluded from backups: they are the person's files (section
    // 13, decision 6) — so only the runner, which excludes the engine's
    // folder, sets the attribute.
    expect(_engineSwift, isNotEmpty);
    List<String> filesMatching(RegExp pattern) => [
      for (final file in _engineSwift)
        if (pattern.hasMatch(_withoutComments(file))) file.path.split('/').last,
    ];
    expect(filesMatching(RegExp(r'\.documentDirectory\b')), [
      'AmuleExporter.swift',
    ]);
    expect(filesMatching(RegExp(r'\bisExcludedFromBackup\b')), [
      'AmuleEngineRunner.swift',
    ]);
    // And Files shows the folder only with both keys: without them the
    // copies are made where nobody can reach them.
    final plist = File('ios/Runner/Info.plist').readAsStringSync();
    for (final key in [
      'UIFileSharingEnabled',
      'LSSupportsOpeningDocumentsInPlace',
    ]) {
      expect(
        RegExp('<key>$key</key>\\s*<true/>').hasMatch(plist),
        isTrue,
        reason: 'Info.plist: $key is not true',
      );
    }
  });

  test('`.fvmrc` and the editor pin the same Flutter version', () {
    // The version is written in two places: `.fvmrc`, which fvm and the
    // scripts in `tool/` read, and `.vscode/settings.json`, which the editor
    // reads. If they diverge, the analysis and the tests started from the
    // editor run on one SDK and the command line on another: the goldens
    // depend on the engine, and the lock gets rewritten by whichever of the
    // two comes second.
    final pinned =
        (jsonDecode(File('$_repoRoot/.fvmrc').readAsStringSync())
                as Map<String, dynamic>)['flutter']
            as String;
    final editor =
        RegExp(r'"dart\.flutterSdkPath":\s*"\.fvm/versions/([^"/]+)"')
            .firstMatch(
              File('$_repoRoot/.vscode/settings.json').readAsStringSync(),
            )
            ?.group(1);

    expect(editor, pinned, reason: '.vscode/settings.json against .fvmrc');
  });

  test('no test uses `pumpAndSettle`', () {
    // On a screen with a spinner `pumpAndSettle` never settles: the test
    // times out after ten minutes, or — worse — passes today because the
    // spinner is not there yet, and breaks the day it arrives. Frames are
    // counted with the helper in `test/support/pump.dart`. This file stays
    // out: it names the method to forbid it.
    final tests = [
      ..._dartFiles('test'),
      ..._dartFiles('$_packageRoot/test'),
      ..._dartFiles('$_engineRoot/test'),
      // The player is the one that draws the most among the packages, and its
      // widget tests were outside the scan.
      ..._dartFiles('$_playerRoot/test'),
      ..._dartFiles('$_lanRoot/test'),
      ..._dartFiles('$_sharedRoot/test'),
      ..._dartFiles('$_tvRoot/test'),
    ].where((file) => !file.path.endsWith('architecture_test.dart')).toList();
    expect(tests, isNotEmpty);
    expect(
      tests.where((file) => file.path.startsWith('test/')),
      isNotEmpty,
      reason: 'test: zero files read',
    );
    for (final root in [
      _packageRoot,
      _engineRoot,
      _playerRoot,
      _lanRoot,
      _sharedRoot,
      _tvRoot,
    ]) {
      expect(
        tests.where((file) => file.path.startsWith('$root/test')),
        isNotEmpty,
        reason: '$root/test: zero files read',
      );
    }
    final offenders = [
      for (final file in tests)
        if (RegExp(r'\.pumpAndSettle\s*\(').hasMatch(_withoutComments(file)))
          file.path,
    ];
    expect(offenders, isEmpty);
  });

  // --- Names and consistency of the documents ------------------------------

  test('the product name is spelled one way only', () {
    // A name is written in places that do not look at each other — the label
    // under the icon, the title the system shows among open apps
    // (`Env.appName`, which `main.dart` passes to `MaterialApp`), the header,
    // the translated texts and the native notifications — and rewritten from
    // memory it comes back wrong.
    //
    // It used to compare the manifest with an `.arb` key, `appTitle`, that no
    // screen read: the real title comes from `Env.appName`, and the key
    // existed only for this guard. Now the reference is the constant, and the
    // key is gone.
    const name = Env.appName;

    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    final label = RegExp(
      r'android:label="([^"]*)"',
    ).firstMatch(manifest)?.group(1);
    expect(label, name, reason: 'the launcher label and the app title diverge');

    // The label's macOS twin: the name in the menu bar and in the Dock. It
    // does not come from PRODUCT_NAME, which is the file's name (Mulo.app).
    final plist = File('macos/Runner/Info.plist').readAsStringSync();
    for (final key in ['CFBundleName', 'CFBundleDisplayName']) {
      expect(
        RegExp(
          '<key>$key</key>\\s*<string>([^<]*)</string>',
        ).firstMatch(plist)?.group(1),
        name,
        reason: 'macos/Runner/Info.plist: $key is not the product name',
      );
    }

    // The iPhone's: the name under the icon (CFBundleDisplayName) and the
    // bundle's (CFBundleName). The file's name, PRODUCT_NAME, stays `Mulo`
    // with no dot, as on macOS: «Mulo..app» reads as a mistake.
    final iosPlist = File('ios/Runner/Info.plist').readAsStringSync();
    for (final key in ['CFBundleName', 'CFBundleDisplayName']) {
      expect(
        RegExp(
          '<key>$key</key>\\s*<string>([^<]*)</string>',
        ).firstMatch(iosPlist)?.group(1),
        name,
        reason: 'ios/Runner/Info.plist: $key is not the product name',
      );
    }
    expect(
      RegExp(r'^PRODUCT_NAME\s*=\s*(.*)$', multiLine: true)
          .firstMatch(_withoutComments(File('ios/Flutter/AppInfo.xcconfig')))
          ?.group(1),
      'Mulo',
      reason: 'ios/Flutter/AppInfo.xcconfig: PRODUCT_NAME is not Mulo',
    );

    // The Windows twin: the executable's description and product (the name
    // in Task Manager and in the file's properties) and the window title,
    // which on Windows does not come from `MaterialApp` but from `main.cpp`.
    // The file's name, `BINARY_NAME`, stays `Mulo` with no dot.
    final rc = File('windows/runner/Runner.rc').readAsStringSync();
    for (final key in ['FileDescription', 'ProductName']) {
      expect(
        RegExp('VALUE "$key", "([^"]*)"').firstMatch(rc)?.group(1),
        name,
        reason: 'windows/runner/Runner.rc: $key is not the product name',
      );
    }
    expect(
      RegExp(r'window\.Create\(L"([^"]*)"')
          .firstMatch(File('windows/runner/main.cpp').readAsStringSync())
          ?.group(1),
      name,
      reason:
          'windows/runner/main.cpp: the window title is not the '
          'product name',
    );

    // The macOS menu: the xib's titles (the English) and the translations in
    // `*.lproj/MainMenu.strings`. They were «About Mulo.», «Hide Mulo.», «Quit
    // Mulo.» — the name inside the sentence, where the dot looks like a typo.
    // An item that names the product is the name and nothing else (the app
    // menu's title, the window): the comparison further down checks the
    // spelling.
    final menuTexts = <String, String>{
      for (final match in RegExp(r'title="([^"]*)"').allMatches(
        File('macos/Runner/Base.lproj/MainMenu.xib').readAsStringSync(),
      ))
        'MainMenu.xib ${match.start}': match.group(1)!,
      for (final file in [..._macosMenuStrings, ..._iosRunnerStrings])
        for (final match in RegExp(
          r'^"([^"]+)"\s*=\s*"((?:[^"\\]|\\.)*)";',
          multiLine: true,
        ).allMatches(file.readAsStringSync()))
          '${file.path} ${match.group(1)}': match.group(2)!,
    };
    expect(
      menuTexts.keys.where((key) => key.contains('/it.lproj/')),
      isNotEmpty,
    );
    expect(
      menuTexts.keys.where((key) => key.startsWith('ios/')),
      isNotEmpty,
      reason: 'the iOS runner\'s texts: zero read',
    );
    expect(
      [
        for (final entry in menuTexts.entries)
          if (entry.value.toLowerCase().contains('mulo') && entry.value != name)
            '${entry.key}: ${entry.value}',
      ],
      isEmpty,
      reason: 'a macOS menu item puts the name mid-sentence',
    );

    // A proper name is not translated: it stays identical in every .arb.
    for (final file in _arbFiles) {
      expect(
        _arb(file)['brandName'],
        name,
        reason: '$file: brandName is not the product name',
      );
    }

    // Every time an on-screen text names the product — .arb and the native
    // notifications' `strings.xml` — it names it with this spelling, dot
    // included. The dot is part of the name (the owner's decision: the brand
    // is «Mulo.»), and that is why the texts do not put it mid-sentence,
    // where it would look like a typo: they say «il motore», «l'app» or speak
    // in the first person.
    //
    // What it catches, with `\b` on both sides (`aMule`, `eMule`, `amuled` and
    // `mulo_logo` are other words, and stay out on their own):
    // - the old name, `Mule`, in any spelling: before 2026-11 the product
    //   was called that, and a text copied from an old version would bring it
    //   back on screen;
    // - `Mulo` without the dot, or with another spelling (`MULO`, `mulo`). The
    //   only exception is the folder's name, `Download > Mulo` or
    //   `Download/Mulo`: it is a real folder on the phone, and the folder has
    //   no dot. The same `> ` lets iOS's `File > Su iPhone > Mulo.` through:
    //   the app's folder as Files labels it, a path step and not a sentence.
    final oldName = RegExp(r'\bmule\b', caseSensitive: false);
    final newName = RegExp(r'(?<!/)(?<!> )\bmulo\b', caseSensitive: false);
    final texts = <String, String>{
      for (final file in _arbFiles)
        for (final entry in _arb(file).entries)
          if (!entry.key.startsWith('@') && entry.value is String)
            '$file ${entry.key}': entry.value as String,
      for (final file in _nativeStringFiles)
        for (final entry in _nativeStrings(file).entries)
          '${file.path} ${entry.key}': entry.value,
      ...menuTexts,
    };
    expect(_nativeStringFiles, isNotEmpty);
    final misspelled = [
      for (final entry in texts.entries) ...[
        for (final match in oldName.allMatches(entry.value))
          '${entry.key}: ${match.group(0)}',
        for (final match in newName.allMatches(entry.value))
          if (!entry.value.startsWith(name, match.start))
            '${entry.key}: ${match.group(0)}'
          // Spelled right, but inside a sentence: the name's dot looks like a
          // typo. The name appears alone, as the whole value; the folder
          // (`Download > Mulo`) is already outside `newName`. Before, only the
          // macOS menu checked it, and an .arb text like «Benvenuto in
          // Mulo.!» passed.
          else if (entry.value.trim() != name)
            '${entry.key}: the name mid-sentence',
      ],
    ];
    expect(misspelled, isEmpty, reason: 'the name is spelled $name');

    // In the sources lowercase `mule` and `mulo` are legitimate — the package
    // `com.fedeveloper.mule4dummies`, the `mule.` prefix of the stored keys,
    // `mulo_logo.png`, the files in `tool/brand/` — and so is `Mulo` in the
    // folder's path (`Download/Mulo`). But not `MULE`, `MuLe`, `MULO` or
    // `MuLo`: it is the product name in the wrong spelling, which from a
    // comment or a log sooner or later reaches a screen.
    final wrongCase = RegExp(
      r'\b(?!mule\b|Mule\b|mulo\b|Mulo\b)[mM][uU][lL][eEoO]\b',
    );
    // And outside comments the old name no longer appears, not even in a
    // path: the app was never released under that name, so there is no
    // folder with the old name to find again, and a `'Mule'` written in the
    // code would be the old name on a screen, or in a window title.
    final oldNameInCode = RegExp(r'\bMule\b');
    expect(_appKotlin, isNotEmpty);
    expect(_engineKotlin, isNotEmpty);
    final leftovers = [
      for (final file in [
        ...handwritten,
        ..._appKotlin,
        ..._engineKotlin,
        ..._tvKotlin,
      ]) ...[
        if (wrongCase.firstMatch(file.readAsStringSync()) case final match?)
          '${file.path}: ${match.group(0)}',
        if (oldNameInCode.firstMatch(_withoutComments(file)) case final match?)
          '${file.path}: ${match.group(0)}',
      ],
    ];
    expect(leftovers, isEmpty);
  });

  test('the gallery draws every token', () {
    // It is the sentence the gallery exists for: «a token no screen uses yet
    // shows up wrong there, and nowhere else». Without this comparison a tint
    // added and never drawn would stay invisible exactly as before there was
    // a gallery.
    //
    // Written by reading the source and not by reflection: Dart does not
    // offer it on a class of constants, so the map in `gallery_test.dart` is
    // filled in by hand and this line is what keeps it complete.
    Set<String> namesIn(String path, String pattern) => RegExp(pattern)
        .allMatches(File(path).readAsStringSync())
        .map((match) => match.group(1)!)
        .toSet();

    const gallery = 'test/theme/gallery_test.dart';

    for (final entry in {
      // The colours: `static const Color <name>` in the tokens, `'<name>':` in
      // the gallery.
      // Also without the type written (`static const accent = Color(...)`):
      // the previous form wanted `Color` before the name, and a token declared
      // that way did not count as declared — so not as missing either.
      '$_sharedLib/theme/app_tokens.dart': (
        r'static const (?:Color\s+)?(\w+)\s*=\s*(?:const\s+)?Color\b',
        namesIn(gallery, r"'(\w+)': AppTokens\."),
      ),
      // The spacings, the same way. Only `space*`: a radius or a threshold is
      // not looked at as a strip.
      'lib/theme/app_metrics.dart': (
        r'static const double (space\w+)',
        namesIn(gallery, r"'(space\w+)': AppMetrics\."),
      ),
    }.entries) {
      final declared = namesIn(entry.key, entry.value.$1);
      expect(declared, isNotEmpty);
      expect(
        declared.difference(entry.value.$2),
        isEmpty,
        reason: 'tokens declared and never drawn in the gallery',
      );
      expect(
        entry.value.$2.difference(declared),
        isEmpty,
        reason: 'the gallery names tokens that do not exist',
      );
    }

    // And every textTheme slot, **by name**: counting them (`length == 15`)
    // let through a slot drawn twice in place of another.
    final slots = namesIn(gallery, r"'(\w+)': \(theme\) => theme\.");
    expect(slots, _textThemeSlots.toSet());
  });

  test('TECH-STACK.md names exactly the pubspec\'s dependencies', () {
    // A document that lists the libraries diverges from the manifest within a
    // month, and nobody notices: nobody rereads it, because it is read only
    // once at the start. Hooking it here is the only thing that keeps it true.
    //
    // `flutter` stays out: it is the SDK, not a choice to justify. The engine
    // packages' pubspecs count like the app's: retrofit, json_serializable
    // and pigeon are the project's choices even if they declare them. The
    // packages themselves (`amule_api`, `amule_engine`) are our code, not
    // libraries, and so is `mulo_shared`. The TV and `mulo_shared` count like
    // this app.
    final declared =
        <String>{
          for (final path in [
            'pubspec.yaml',
            '$_packageRoot/pubspec.yaml',
            '$_engineRoot/pubspec.yaml',
            '$_playerRoot/pubspec.yaml',
            '$_media3Root/pubspec.yaml',
            '$_mcpRoot/pubspec.yaml',
            '$_lanRoot/pubspec.yaml',
            '$_sharedRoot/pubspec.yaml',
            '$_tvRoot/pubspec.yaml',
          ])
            for (final section in ['dependencies', 'dev_dependencies'])
              ...(((loadYaml(File(path).readAsStringSync()) as Map)[section]
                          as Map?)
                      ?.keys
                      .cast<String>() ??
                  const []),
        }..removeAll([
          'flutter',
          'amule_api',
          'amule_engine',
          'amule_player',
          'amule_player_media3',
          'amule_mcp',
          'amule_lan',
          'mulo_shared',
        ]);
    // Media3 is no pub package: the Media3 player's Gradle file declares it,
    // and it is a choice like the others. Its coordinates, without the
    // version (`androidx.media3:media3-exoplayer`).
    final gradleDeclared = {
      for (final match
          in RegExp(r'''"(androidx\.media3:[a-z0-9-]+):[^"]+"''').allMatches(
            _withoutComments(File('$_media3Root/android/build.gradle.kts')),
          ))
        match.group(1)!,
    };
    expect(
      gradleDeclared,
      isNotEmpty,
      reason: 'the Media3 player\'s Gradle file: no androidx.media3 read',
    );
    declared.addAll(gradleDeclared);

    // The names in backticks inside a level-three heading. A heading carries
    // more than one when the libraries are used together and explained
    // together — the generator next to what it generates.
    final documented = <String>{
      for (final line in File('$_repoRoot/TECH-STACK.md').readAsLinesSync())
        if (line.startsWith('### '))
          ...RegExp(
            r'`([a-z_0-9]+|androidx\.media3:[a-z0-9-]+)`',
          ).allMatches(line).map((match) => match.group(1)!),
    };

    expect(
      declared.difference(documented),
      isEmpty,
      reason: 'dependencies without a line in TECH-STACK.md',
    );
    expect(
      documented.difference(declared),
      isEmpty,
      reason: 'TECH-STACK.md names packages the pubspec does not declare',
    );
  });

  // --- The TV app and what it shares --------------------------------------

  test('the TV does not start an engine, and `mulo_shared` knows no app', () {
    // The TV is a home sharing client and nothing else. The engine plugin
    // would bring into the APK the foreground service, its permissions and
    // aMule's binaries; `amule_api` and `dio` talk to `amuleapi`, which is not
    // on the TV. Only `amule_lan`'s pinned client talks to phones.
    const engine = ['amule_engine', 'amule_api', 'amule_mcp', 'dio'];
    final tvPubspec =
        loadYaml(File('$_tvRoot/pubspec.yaml').readAsStringSync()) as Map;
    for (final section in ['dependencies', 'dev_dependencies']) {
      final declared = ((tvPubspec[section] as Map?)?.keys ?? const [])
          .cast<String>()
          .toSet();
      expect(
        declared.intersection(engine.toSet()),
        isEmpty,
        reason: 'apps/tv/pubspec.yaml, $section: no engine on the TV',
      );
    }
    final tv = inTv(handwritten);
    expect(tv, isNotEmpty);
    for (final forbidden in [
      for (final name in engine) 'package:$name/',
      'package:mule/',
    ]) {
      expectNoImport(tv, forbidden, reason: '$forbidden in the TV');
    }

    // `mulo_shared` sits below the two apps: it knows neither, and does not
    // bring along the engine, which the TV does not have.
    final shared = inShared(handwritten);
    expect(shared, isNotEmpty);
    for (final forbidden in [
      for (final name in engine) 'package:$name/',
      'package:mule/',
      'package:mulo_tv/',
    ]) {
      expectNoImport(shared, forbidden, reason: '$forbidden in mulo_shared');
    }

    // And the packages know neither it nor the TV, as they do not know the
    // app: they are reusable, and the code with the apps' identity lives
    // in `apps/`.
    final packages = handwritten
        .where((file) => file.path.startsWith('$_repoRoot/packages/'))
        .toList();
    expect(packages, isNotEmpty);
    for (final forbidden in ['package:mulo_shared/', 'package:mulo_tv/']) {
      expectNoImport(packages, forbidden, reason: '$forbidden in a package');
    }

    // Neither goes to pub.dev: they carry the apps' name and key.
    for (final root in [_sharedRoot, _tvRoot]) {
      expect(
        (loadYaml(File('$root/pubspec.yaml').readAsStringSync())
            as Map)['publish_to'],
        'none',
        reason: '$root/pubspec.yaml: publish_to none',
      );
    }
  });

  test('no package can be published to pub.dev', () {
    // The packages live in this repository only and are taken from git (the
    // owner's decision, 2026-12-18): `publish_to: none` makes an accidental
    // `dart pub publish` fail instead of putting them on pub.dev, where a
    // version cannot be taken back. Their examples too. Every package found
    // under `packages/`, so a new one is held from the day it appears.
    final pubspecs = [
      for (final dir in Directory('$_repoRoot/packages').listSync())
        if (dir is Directory)
          for (final path in [
            '${dir.path}/pubspec.yaml',
            '${dir.path}/example/pubspec.yaml',
          ])
            if (File(path).existsSync()) File(path),
    ];
    expect(
      pubspecs.where((file) => !file.path.contains('/example/')),
      hasLength(greaterThanOrEqualTo(6)),
      reason: 'packages/: fewer pubspecs than the six packages',
    );
    for (final pubspec in pubspecs) {
      expect(
        (loadYaml(pubspec.readAsStringSync()) as Map)['publish_to'],
        'none',
        reason: '${pubspec.path}: publish_to none',
      );
    }
  });

  test('the TV manifest: remote, two ABIs, the multicast lock', () {
    // Without the XML comments: a permission commented out stays written in
    // the file.
    String manifest(String variant) => File(
      '$_tvRoot/android/app/src/$variant/AndroidManifest.xml',
    ).readAsStringSync().replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
    final main = manifest('main');
    for (final required in [
      // `flutter create` puts it only in debug and profile: a release with no
      // network does not talk to the phones, and the log, off, does not say
      // so.
      '<uses-permission android:name="android.permission.INTERNET"',
      // `MainActivity`'s MulticastLock: without the permission `acquire`
      // throws, and without the lock the mDNS search sees nothing.
      '<uses-permission '
          'android:name="android.permission.CHANGE_WIFI_MULTICAST_STATE"',
      // Fire TV does not declare Leanback and has no touch: if they were
      // required, the APK would not install.
      '<uses-feature android:name="android.hardware.touchscreen" '
          'android:required="false"',
      '<uses-feature android:name="android.software.leanback" '
          'android:required="false"',
      // Implied, and required, by the lock's permission: a TV on a cable
      // would not be offered the app.
      '<uses-feature android:name="android.hardware.wifi" '
          'android:required="false"',
      // Android TV's app row wants this category and the banner.
      'android.intent.category.LEANBACK_LAUNCHER',
      'android:banner="@drawable/',
      // A keychain restored without its Keystore key cannot be read.
      'android:allowBackup="false"',
    ]) {
      expect(main, contains(required), reason: 'TV manifest: $required');
    }
    // No incoming link: the TV shows the pairing link, it does not receive
    // it, and an exported activity with a `<data>` would open a route to any
    // app.
    for (final variant in ['main', 'debug', 'profile']) {
      expect(
        [
          for (final filter in RegExp(
            r'<intent-filter\b.*?</intent-filter>',
            dotAll: true,
          ).allMatches(manifest(variant)))
            if (filter.group(0)!.contains('<data')) filter.group(0),
        ],
        isEmpty,
        reason: '$variant: the TV does not receive links',
      );
    }

    // Two ABIs, and only those: old Fire TVs are 32-bit, new ones 64-bit,
    // and no TV is x86. Without `disable-abi-filtering` the Flutter plugin
    // clears the list and packages x86_64 too.
    final gradle = _withoutComments(
      File('$_tvRoot/android/app/build.gradle.kts'),
    );
    expect(_abiFilterStatements(gradle), [
      {'armeabi-v7a', 'arm64-v8a'},
    ]);
    expect(
      File('$_tvRoot/android/gradle.properties').readAsLinesSync(),
      contains('disable-abi-filtering=true'),
    );

    // The lock is taken in the foreground and released in the background:
    // held always, the Wi-Fi would receive multicast even with the app closed.
    expect(_tvKotlin, isNotEmpty);
    final activity = _tvKotlin.map(_withoutComments).join('\n');
    for (final call in ['createMulticastLock(', 'acquire()', 'release()']) {
      expect(activity, contains(call), reason: 'the TV\'s MainActivity: $call');
    }
    expect(
      RegExp(
        r'override fun onStart\(\)[^}]*acquire\(\)',
        dotAll: true,
      ).hasMatch(activity),
      isTrue,
      reason: 'the lock is taken in onStart',
    );
    expect(
      RegExp(
        r'override fun onStop\(\)\s*\{[^}]*release\(\)',
      ).hasMatch(activity),
      isTrue,
      reason: 'the lock is released in onStop',
    );
  });

  test('the TV\'s name is spelled one way only', () {
    // «Mulo. TV»: the product name, dot included, and «TV». The suite cannot
    // import the TV's `Env`, so it reads it from the source.
    final tvName = RegExp(
      r"appName\s*=\s*'([^']*)'",
    ).firstMatch(_withoutComments(File('$_tvLib/config/env.dart')))?.group(1);
    expect(tvName, '${Env.appName} TV');

    // And the link scheme its QR carries is the one the phone app listens to
    // (its `Env.pairingScheme`, in its manifest): a different one and the
    // phone's camera opens nothing.
    expect(
      RegExp(
        r"pairingScheme\s*=\s*'([^']*)'",
      ).firstMatch(_withoutComments(File('$_tvLib/config/env.dart')))?.group(1),
      Env.pairingScheme,
    );

    // The label under the icon, as for the phone.
    expect(
      RegExp(r'android:label="([^"]*)"')
          .firstMatch(
            File(
              '$_tvRoot/android/app/src/main/AndroidManifest.xml',
            ).readAsStringSync(),
          )
          ?.group(1),
      tvName,
    );

    // In the TV's texts the name does not appear mid-sentence, and the old
    // name does not appear at all: the same rules as the phone's texts. The
    // texts say «la TV», «il telefono», or speak in the first person.
    final oldName = RegExp(r'\bmule\b', caseSensitive: false);
    final newName = RegExp(r'\bmulo\b', caseSensitive: false);
    final files = _arbFilesOf(_tvRoot);
    expect(files, isNotEmpty);
    final misspelled = [
      for (final file in files)
        for (final entry in _arb(file, app: _tvRoot).entries)
          if (!entry.key.startsWith('@') &&
              entry.value is String &&
              (oldName.hasMatch(entry.value as String) ||
                  (newName.hasMatch(entry.value as String) &&
                      (entry.value as String).trim() != tvName)))
            '$file ${entry.key}: ${entry.value}',
    ];
    expect(misspelled, isEmpty, reason: 'the name is spelled $tvName, alone');
  });

  test('the layers still empty are declared', () {
    // The skeleton starts with a few empty layers, and the guards above run on
    // zero files without saying anything. This test makes that emptiness
    // **visible**: when a layer fills up it goes red, and whoever reads it
    // knows the `expect(..., isNotEmpty)` must be added to the matching guard.
    // `lib/repositories` emptied when the secrets repository moved to the
    // plugin, and filled up again with the paired phones
    // (`PairedPhoneRepository`): since then its guard has its own
    // `isNotEmpty`. Then it emptied again when that repository moved to
    // `mulo_shared` for the TV, where the guard counts it.
    const stillEmpty = ['lib/utils', 'lib/repositories'];

    final populated = [
      for (final path in stillEmpty)
        if (_dartFiles(path).isNotEmpty) path,
    ];

    expect(
      populated,
      isEmpty,
      reason:
          'these layers are no longer empty: remove the name from `stillEmpty` '
          'and add `expect(..., isNotEmpty)` to the guard that covers them',
    );
  });

  group('_stripComments, which every guard that ignores comments rests on', () {
    // A string read wrongly makes code pass for a comment, or a comment for
    // code: and the guard that counts occurrences gets it wrong silently.
    test('Dart strings stay, comments do not', () {
      expect(_stripComments(r"x('a\'b//c');"), r"x('a\'b//c');");
      expect(_stripComments(r"x(r'\'); // c"), r"x(r'\'); ");
      expect(_stripComments("x('''x//'''); // c"), "x('''x//'''); ");
      expect(_stripComments(r'''x("${'//'}"); // c'''), r'''x("${'//'}"); ''');
      expect(_stripComments("x('https://x');"), "x('https://x');");
      expect(_stripComments('foo(); // x\nbar();'), 'foo(); \nbar();');
    });

    test('block comments nest', () {
      expect(_stripComments('a /* a /* b */ c */ b'), 'a  b');
    });

    test('in Kotlin triple-quoted strings have no escapes', () {
      expect(
        _stripComments(
          r'val s = """\"""; // c'
          '\nval t = 1',
          kotlin: true,
        ),
        r'val s = """\"""; '
        '\nval t = 1',
      );
      expect(
        _stripComments(r'val s = "\"//"; // c', kotlin: true),
        r'val s = "\"//"; ',
      );
    });
  });
}

/// The repository's root, seen from the app's folder, where `flutter test`
/// starts: the app's paths are relative to it (`lib/`, `android/`,
/// `pubspec.yaml`), the repository's — the packages, the workspace's lock,
/// `.fvmrc`, the documents — go through here.
const String _repoRoot = '../..';

/// The engine client, and its parts the guards treat separately.
const String _packageRoot = '$_repoRoot/packages/amule_api';
const String _packageLib = '$_packageRoot/lib';
const String _packageTesting = '$_packageLib/src/testing/';

/// The engine plugin, the same way.
const String _engineRoot = '$_repoRoot/packages/amule_engine';
const String _engineLib = '$_engineRoot/lib';
const String _engineTesting = '$_engineLib/src/testing/';

/// The preview player, the same way.
const String _playerRoot = '$_repoRoot/packages/amule_player';
const String _playerLib = '$_playerRoot/lib';
const String _playerTesting = '$_playerLib/src/testing/';

/// The TV's player over Media3, the same way.
const String _media3Root = '$_repoRoot/packages/amule_player_media3';
const String _media3Lib = '$_media3Root/lib';
const String _media3Testing = '$_media3Lib/src/testing/';

/// The MCP server, the same way. It exports no test helpers.
const String _mcpRoot = '$_repoRoot/packages/amule_mcp';
const String _mcpLib = '$_mcpRoot/lib';

/// The home sharing client, the same way.
const String _lanRoot = '$_repoRoot/packages/amule_lan';
const String _lanLib = '$_lanRoot/lib';
const String _lanTesting = '$_lanLib/src/testing/';

/// The apps, each from its root as seen from here: this one (`''`, the paths
/// stay `lib/…`) and the TV. The rules that read a specific file of an app —
/// the bootstrap, the theme, the texts, the manifest — run on each.
const List<String> _appRoots = ['', _tvRoot];

/// [path], relative to the folder of the app [app], seen from here.
String _inApp(String app, String path) => app.isEmpty ? path : '$app/$path';

/// What the two apps share, `mulo_shared`: the app's code moved out, with its
/// identity. The layers sit directly under `lib/`, as in an app, and its test
/// helpers in `lib/testing/`.
const String _sharedRoot = '$_repoRoot/apps/shared';
const String _sharedLib = '$_sharedRoot/lib';
const String _sharedTesting = '$_sharedLib/testing/';

/// The TV app, seen from here: its rules are this app's.
const String _tvRoot = '$_repoRoot/apps/tv';
const String _tvLib = '$_tvRoot/lib';

/// The public repository, named like the product: the packages' pubspecs
/// name it in `repository`, `homepage` and `issue_tracker`. It is the
/// sources' address, not a name the package carries into someone else's
/// house: the identity guards remove it before
/// searching, and only it — a `mulo` written elsewhere stays red.
const String _publicRepository = 'https://github.com/fedehsq/mulo';

/// A file's path as an architecture layer: inside a package, `src/` repeats
/// the layers of `lib/` (`src/services/` is `lib/services/`). The guards that
/// talk about layers compare this, not the real path.
String _asLayer(String path) {
  for (final lib in [
    _packageLib,
    _engineLib,
    _playerLib,
    _media3Lib,
    _mcpLib,
    _lanLib,
  ]) {
    if (path.startsWith('$lib/src/')) {
      return 'lib/${path.substring('$lib/src/'.length)}';
    }
  }
  // `mulo_shared` and the TV app have no `src/`: their layers sit under
  // `lib/`, as in this app.
  for (final lib in [_sharedLib, _tvLib]) {
    if (path.startsWith('$lib/')) {
      return 'lib/${path.substring('$lib/'.length)}';
    }
  }
  return path;
}

/// The app's Kotlin (today `MainActivity` alone) and the plugin's, tests
/// excluded. Two lists, because each has its own `isNotEmpty`: with the sum,
/// one of the two could move and the guard would read the other alone.
final List<File> _appKotlin = _kotlinFiles('android/app/src/main/kotlin');
final List<File> _engineKotlin = _kotlinFiles(
  '$_engineRoot/android/src/main/kotlin',
);

/// The plugin's hand-written Swift, its tests excluded: the iOS side.
/// pigeon's output (`*.g.swift`) stays out, as `*.g.kt` does from the
/// Kotlin. Read through git, like everything published under `ios/`.
final List<File> _engineSwift =
    _publishedFiles('$_engineRoot/ios/amule_engine/Sources')
        .where(
          (file) =>
              file.path.endsWith('.swift') && !file.path.endsWith('.g.swift'),
        )
        .toList();

/// The plugin's Swift package manifest.
const String _iosPackageManifest =
    '$_engineRoot/ios/amule_engine/Package.swift';

/// The player's Kotlin: the surface output (the platform view, the vote, the
/// surface references).
final List<File> _playerKotlin = _kotlinFiles(
  '$_playerRoot/android/src/main/kotlin',
);

/// The Media3 player's Kotlin: the holder, the view, the plugin, the
/// decisions.
final List<File> _media3Kotlin = _kotlinFiles(
  '$_media3Root/android/src/main/kotlin',
);

/// The TV's Kotlin: `MainActivity` alone, with the MulticastLock.
final List<File> _tvKotlin = _kotlinFiles(
  '$_tvRoot/android/app/src/main/kotlin',
);

/// A tree's `.kt` files. pigeon's output (`*.g.kt`) stays out, like the
/// `.g.dart` files from `handwritten`: it is generated, and opens on purpose
/// the channels the Kotlin-side guard forbids by hand.
List<File> _kotlinFiles(String directory) => _textFiles(directory)
    .where((file) => file.path.endsWith('.kt') && !file.path.endsWith('.g.kt'))
    .toList();

/// A tree's text files: code, manifests, resources. The engine's binaries
/// (`.so`, `server.met`, `nodes.dat`) stay out: they are not read as text,
/// and we do not write them.
List<File> _textFiles(String directory) {
  final dir = Directory(directory);
  if (!dir.existsSync()) return [];
  return dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => RegExp(r'\.(?:dart|kt|kts|xml)$').hasMatch(file.path))
      .toList();
}

/// A tree's files that the public repository carries, and with it a git
/// dependency: those git does not ignore, tracked or not (an untracked file
/// is one commit away). Reading the whole folder would also take the
/// example's builds (`build/`, `.dart_tool/`, `Flutter/ephemeral/`,
/// `.gradle/`), which write the checkout's absolute path and are ignored.
/// Images and jars stay out: they are not text.
List<File> _publishedFiles(String directory) {
  final result = Process.runSync('git', [
    'ls-files',
    '--cached',
    '--others',
    '--exclude-standard',
    '-z',
    '--',
    directory,
  ]);
  if (result.exitCode != 0) {
    throw StateError('git ls-files $directory: ${result.stderr}');
  }
  return [
    for (final path in (result.stdout as String).split('\x00'))
      if (path.isNotEmpty && !RegExp(r'\.(?:png|jpg|jar)$').hasMatch(path))
        File(path),
  ].where((file) => file.existsSync()).toList();
}

List<File> _dartFiles(String directory) {
  final dir = Directory(directory);
  if (!dir.existsSync()) return [];
  return dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'))
      .toList();
}

List<String> _imports(File file) => file
    .readAsLinesSync()
    .where((line) => line.startsWith('import ') || line.startsWith('export '))
    .toList();

/// An app's text files, as its `lib/l10n/` lists them.
List<String> _arbFilesOf(String app) =>
    Directory(_inApp(app, 'lib/l10n'))
        .listSync()
        .whereType<File>()
        .map((file) => file.uri.pathSegments.last)
        .where((name) => name.endsWith('.arb'))
        .toList()
      ..sort();

/// This app's.
final List<String> _arbFiles = _arbFilesOf('');

Map<String, dynamic> _arb(String name, {String app = ''}) =>
    jsonDecode(File(_inApp(app, 'lib/l10n/$name')).readAsStringSync())
        as Map<String, dynamic>;

/// The source without comments: for the guards that count occurrences, where
/// a comment naming a thing must not count as the thing.
///
/// The comment at the end of a code line too (`foo(); // …`): the previous
/// form removed only the lines starting with `//`, and a
/// `ProviderScope(...) // retry: noAutomaticRetry` counted as a compliant
/// container. That is why it is read character by character, taking strings
/// into account: the `//` of `'https://…'` is not a comment. It works for
/// Dart and for Kotlin, which have the same comments and the same quotes (the
/// `${…}` interpolations included, which can contain other strings). One
/// difference only: in Kotlin `"""` strings have no escape sequences
/// (interpolations yes), and `"""\"""` is a string with a backslash inside;
/// read as Dart, the backslash ate the quotes and the rest of the file passed
/// for a string.
String _withoutComments(File file) => _stripComments(
  file.readAsStringSync(),
  kotlin: file.path.endsWith('.kt') || file.path.endsWith('.kts'),
);

String _stripComments(String source, {bool kotlin = false}) {
  final out = StringBuffer();
  // The stack of open contexts: the strings (the delimiter, whether they
  // have escape sequences, whether they have interpolations) and, for every
  // interpolation open inside one of them, the open braces. We are inside a
  // string when the strings outnumber the interpolations.
  final strings = <({String quote, bool escapes, bool interpolates})>[];
  final braces = <int>[];
  final opening = RegExp('r?(?:\'\'\'|"""|\'|")');
  var i = 0;
  bool at(String token) => source.startsWith(token, i);
  while (i < source.length) {
    if (strings.length > braces.length) {
      final current = strings.last;
      if (current.escapes && at(r'\')) {
        final end = i + 2 > source.length ? source.length : i + 2;
        out.write(source.substring(i, end));
        i = end;
      } else if (current.interpolates && at(r'${')) {
        out.write(r'${');
        braces.add(0);
        i += 2;
      } else if (at(current.quote)) {
        out.write(current.quote);
        strings.removeLast();
        i += current.quote.length;
      } else {
        out.write(source[i]);
        i++;
      }
      continue;
    }
    final quote = opening.matchAsPrefix(source, i)?.group(0);
    if (at('//')) {
      while (i < source.length && source[i] != '\n') {
        i++;
      }
    } else if (at('/*')) {
      // Nested, as in Dart and in Kotlin.
      var depth = 0;
      do {
        if (at('/*')) {
          depth++;
          i += 2;
        } else if (at('*/')) {
          depth--;
          i += 2;
        } else {
          i++;
        }
      } while (depth > 0 && i < source.length);
    } else if (quote != null &&
        // The `r` of a raw string, not the last letter of a name written
        // right before a string.
        (!quote.startsWith('r') ||
            i == 0 ||
            !RegExp(r'\w').hasMatch(source[i - 1]))) {
      final raw = quote.startsWith('r');
      final delimiter = raw ? quote.substring(1) : quote;
      strings.add((
        quote: delimiter,
        escapes: !raw && !(kotlin && delimiter == '"""'),
        interpolates: !raw,
      ));
      out.write(quote);
      i += quote.length;
    } else {
      if (braces.isNotEmpty) {
        if (source[i] == '{') braces.last++;
        if (source[i] == '}') {
          if (braces.last == 0) {
            braces.removeLast();
          } else {
            braces.last--;
          }
        }
      }
      out.write(source[i]);
      i++;
    }
  }
  return out.toString();
}

/// The ABIs of every `abiFilters` statement in a Gradle file, one set per
/// line that names it, however it adds them: `+=`, `=`, `.add(`, `.addAll(`.
/// A guard that read only `+=` let an `abiFilters.add("x86_64")` through.
List<Set<String>> _abiFilterStatements(String gradle) => [
  for (final match in RegExp(r'\babiFilters\b([^\n]*)').allMatches(gradle))
    {
      for (final abi in RegExp(r'"([^"]+)"').allMatches(match.group(1)!))
        abi.group(1)!,
    },
];

/// The contents of the string literals of a Dart source without comments,
/// with adjacent ones (`'a' 'b'`, or joined by `+`) read as one: a script
/// split across two literals is still one script. Triple-quoted ones span
/// lines. The single-line pattern this replaced (review of 2026-11-28)
/// missed `'''…'''`, and read `'Remove-' 'Item'` as two harmless halves.
List<String> _stringLiterals(String source) {
  final literal = RegExp(
    [
      "r?'''[\\s\\S]*?'''",
      'r?"""[\\s\\S]*?"""',
      r"r?'(?:[^'\\\n]|\\.)*'",
      r'r?"(?:[^"\\\n]|\\.)*"',
    ].join('|'),
  );
  final contents = <String>[];
  var end = -1;
  for (final match in literal.allMatches(source)) {
    final text = match.group(0)!.replaceFirst(RegExp('^r'), '');
    final quote = text.startsWith("'''") || text.startsWith('"""') ? 3 : 1;
    final body = text.substring(quote, text.length - quote);
    if (end >= 0 &&
        RegExp(r'^[\s+]*$').hasMatch(source.substring(end, match.start))) {
      contents.last += body;
    } else {
      contents.add(body);
    }
    end = match.end;
  }
  return contents;
}

/// The steps of `release.yml`'s `windows` job, parsed: the guards on the
/// zip and the installer read the commands of the steps they name.
List<Map<dynamic, dynamic>> _windowsReleaseSteps() {
  final release =
      loadYaml(
            File('$_repoRoot/.github/workflows/release.yml').readAsStringSync(),
          )
          as Map<dynamic, dynamic>;
  final jobs = release['jobs'] as Map<dynamic, dynamic>;
  final windows = jobs['windows'] as Map<dynamic, dynamic>;
  return (windows['steps'] as List<dynamic>).cast<Map<dynamic, dynamic>>();
}

/// The source with digit separators removed (`4_713` -> `4713`), so that a
/// search for a number sees it in both spellings.
String _withoutDigitSeparators(String source) =>
    source.replaceAll(RegExp(r'(?<=\d)_+(?=\d)'), '');

/// Material 3's `textTheme` slots, by name.
const List<String> _textThemeSlots = [
  'displayLarge',
  'displayMedium',
  'displaySmall',
  'headlineLarge',
  'headlineMedium',
  'headlineSmall',
  'titleLarge',
  'titleMedium',
  'titleSmall',
  'bodyLarge',
  'bodyMedium',
  'bodySmall',
  'labelLarge',
  'labelMedium',
  'labelSmall',
];

/// The Android side's `strings.xml` files, `values/` first.
final List<File> _nativeStringFiles =
    Directory('android/app/src/main/res')
        .listSync()
        .whereType<Directory>()
        .map((dir) => File('${dir.path}/strings.xml'))
        .where((file) => file.existsSync())
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

/// The macOS menu's translations, `*.lproj/MainMenu.strings`, and the
/// runner's other texts, `*.lproj/Localizable.strings` (the menu bar item, a
/// finished file's notification) and `*.lproj/InfoPlist.strings` (the reason
/// for the local network permission): the name is spelled the same way.
final List<File> _macosMenuStrings =
    Directory('macos/Runner')
        .listSync()
        .whereType<Directory>()
        .where((dir) => dir.path.endsWith('.lproj'))
        .expand(
          (dir) => [
            File('${dir.path}/MainMenu.strings'),
            File('${dir.path}/Localizable.strings'),
            File('${dir.path}/InfoPlist.strings'),
          ],
        )
        .where((file) => file.existsSync())
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

/// The iOS runner's texts, `*.lproj/InfoPlist.strings` (the reason for the
/// local network permission): the product-name guard reads them with the
/// macOS ones.
final List<File> _iosRunnerStrings =
    Directory('ios/Runner')
        .listSync()
        .whereType<Directory>()
        .where((dir) => dir.path.endsWith('.lproj'))
        .map((dir) => File('${dir.path}/InfoPlist.strings'))
        .where((file) => file.existsSync())
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));

/// A `strings.xml`'s strings, by name.
Map<String, String> _nativeStrings(File file) => {
  for (final match in RegExp(
    r'<string\s+name="([^"]+)"[^>]*>(.*?)</string>',
    dotAll: true,
  ).allMatches(file.readAsStringSync()))
    match.group(1)!: match.group(2)!,
};
