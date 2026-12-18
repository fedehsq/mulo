# Shared fixtures

`downloads_in_progress.json`: `GET /api/v1/downloads` bodies, each with
whether something in it is worth keeping the engine awake for. Two
implementations decide it and must agree:

- `amule_api`'s `downloadsInProgress` (Dart), read by
  `test/services/download_activity_test.dart`, through the DTOs and the
  mapper;
- the engine plugin's `downloadsWorthKeepingAlive` (Swift, the iOS
  keep-alive), read by
  `packages/amule_engine/ios/amule_engine/Tests/AmuleEngineCoreTests/KeepAliveDecisionsTests.swift`,
  by relative path.

A change to the rule changes a case here first, and both suites read it.
