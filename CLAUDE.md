# obd2_kit — project notes

## What this is
A minimal, dependency-light Dart/Flutter library for OBD-II over BLE with
ELM327-compatible adapters: BLE transport, ELM327 init, VIN (Mode 09), and
Mode 01 PID data. `example/` is a Flutter app that exercises the library.
License: MIT. Public repo: https://github.com/SlopSync-Labs/obd2_kit

## Layout
- `lib/obd2_kit.dart` — public entry point
- `lib/src/obd_client.dart` — client, ELM327 init, header and response parsing
- `lib/src/obd_device.dart` — BLE device handling
- `lib/src/obd_pid.dart` — Mode 01 PID definitions and decoding
- `test/obd_client_test.dart` — unit tests (no hardware needed)
- `example/` — Flutter demo app (`lib/main.dart`, `lib/nhtsa_service.dart`, `lib/settings.dart`)

## Commands
- Library tests: `flutter test` (from repo root)
- Analyze: `flutter analyze` (from repo root and from `example/`)
- Example debug build: `cd example && flutter build apk --debug`

## Conventions
- Keep the library dependency-light. Add a dependency only with a clear reason.
- Commits: no `Co-Authored-By` trailer (per Jason's global rule).
- Default branch is `main`. Merges into `main` need Jason's OK.

## Current state
- Repo published as public on GitHub, MIT licensed, default branch `main`.
- Example Android build: Gradle 9.3.1 and AGP 9.1.1 (Flutter 3.50.3 minimums are Gradle 9.3.1 and AGP 9.1.1).
- Known: Flutter warns Gradle 9.3.1 will soon be unsupported and recommends 9.5.0 or newer. Not yet upgraded.
- Known: `flutter analyze` reports 2 info-level deprecation notes for `package:flutter/material.dart` in `example/lib/`.
- `example/pubspec.lock` is committed (app, so pinned versions are kept). The root `pubspec.lock` stays ignored (package).
- Tests: 28 passing.

## Running log
- 2026-12-15: Initial commit (`obd2_kit` library and example app) pushed to `SlopSync-Labs/obd2_kit`. Gradle and AGP bumped to meet Flutter minimums. Added `/build/` ignore to `example/android/.gitignore`. Branch renamed `master` → `main`.
- Same day: added `CLAUDE.md` and committed `example/pubspec.lock`, pushed to `main`.
- Same day: started release `0.2.0` on `release/0.2.0` (renamed from `release/0.3.0`, which was never used). Version set to `0.2.0`.
- Feature work on `feature/raw-command-api` (PR 1 to `main`, open): `sendRaw` with a per-command timeout (`ObdTimeout`), `openSession`, a late-reply fix on timeout, and an adapter scan filter by name or OBD service (`lib/src/obd_adapter_filter.dart`). Not yet hardware-tested.
- Release `0.2.0` started on `release/0.2.0`, branched from `feature/raw-command-api`. `pubspec.yaml` version set to `0.2.0-dev` (pre-release; becomes `0.2.0` at release). Merging PR 1 to `main` and tagging `v0.2.0` still need Jason's OK.
- Branch `feature/raw-response-menu` (issue #3) off `release/0.2.0`: adds `Obd2Client.exchanges` (a stream of `ObdExchange` command and raw reply, emitted for every command including timeouts) and a "Show raw adapter response" setting in the example app. Analyze and library tests pass. Not yet run on hardware.
