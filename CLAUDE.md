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
- `lib/src/obd_isotp.dart` — ISO-TP (ISO 15765-2) reassembly for headers-on (`ATH1`) replies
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
- Tests: 39 passing.
- VIN parsing: multi-line replies repeat the `49 02 <frame no.>` header on every line. `parseVinResponse` now strips it from each line (it previously stripped only the first, so the repeated `49` leaked in as `I`). Checked against the reply captured from a real adapter (decodes to `YS3ED55E300000000`, confirmed by Jason); on-phone re-run pending.
- VIN read sends `ATH1`, then `0902`, then `ATH0` to restore headers off (best effort). Headers-on replies go through `reassembleIsoTp`. Modules reporting different VINs return null. Headers-off replies use the legacy parser. Hardware finding (2026-12-16): the test car answers with KWP/ISO 9141 frames (`48 6B 11` header, checksum last), not CAN. The legacy headers-on path strips that framing. ISO-TP reassembly is for CAN vehicles and isn't exercised by this car. The first `0902` after connect returned `UNABLE TO CONNECT`; the retry worked.
- `example/lib/main.dart` logs every exchange with `debugPrint` (`OBD "cmd" -> "reply"`) for debugging. Remove or keep before merging.

## Running log
- 2026-12-15: Initial commit (`obd2_kit` library and example app) pushed to `SlopSync-Labs/obd2_kit`. Gradle and AGP bumped to meet Flutter minimums. Added `/build/` ignore to `example/android/.gitignore`. Branch renamed `master` → `main`.
- Same day: added `CLAUDE.md` and committed `example/pubspec.lock`, pushed to `main`.
- Same day: started release `0.2.0` on `release/0.2.0` (renamed from `release/0.3.0`, which was never used). Version set to `0.2.0`.
- Feature work on `feature/raw-command-api` (PR 1 to `main`, open): `sendRaw` with a per-command timeout (`ObdTimeout`), `openSession`, a late-reply fix on timeout, and an adapter scan filter by name or OBD service (`lib/src/obd_adapter_filter.dart`). Not yet hardware-tested.
- Release `0.2.0` started on `release/0.2.0`, branched from `feature/raw-command-api`. `pubspec.yaml` version set to `0.2.0-dev` (pre-release; becomes `0.2.0` at release). Merging PR 1 to `main` and tagging `v0.2.0` still need Jason's OK.
- Branch `feature/raw-response-menu` (issue #3) off `release/0.2.0`: adds `Obd2Client.exchanges` (a stream of `ObdExchange` command and raw reply, emitted for every command including timeouts) and a "Show raw adapter response" setting in the example app. Analyze and library tests pass. Not yet run on hardware.
- 2026-12-16: Read VIN on a Pixel returned a correct reply but decoded wrong (wrong characters in the middle). Raw log showed `49 02 0N` on every frame. Fixed `parseVinResponse` (per-line header strip), added regression test with the captured reply. Unit test on the captured reply gives `YS3ED55E300000000`; on-phone re-run pending. Not committed; awaiting Jason's OK to commit.
- 2026-12-16: Added `lib/src/obd_isotp.dart` (ISO-TP reassembly, no dependency) and headers-on VIN reading (`ATH1`/`ATH0`). 38 tests pass. Not yet run on the car. Not committed.
- 2026-12-16 (later): Car test on Pixel. The headers-on reply (log) is captured as a unit test and parses to `YS3ED55E300000000` after adding KWP (`48 6B 11`) framing support. App display not yet confirmed on-phone. The car is KWP, not CAN, so ISO-TP is not needed for it. 39 tests pass. Not committed.
- 2026-12-16 (later still): VIN check on Pixel, second run. The first `0902` after connect again returned `UNABLE TO CONNECT`; the second worked. `readVin` now retries once on `UNABLE TO CONNECT`. Open: the first run's log has no `ATH0` restore after the failed read, so headers may stay on after a failed read. Not yet explained. Not committed.
- 2026-12-16 (VIN retry confirmed): Pixel run with retry. First `0902` returned `UNABLE TO CONNECT`, the automatic retry returned the headers-on KWP reply, and `ATH0` restored headers off. The earlier missing `ATH0` did not recur; still unexplained. Not committed.
- 2026-12-16: PR #4 (`feature/raw-response-menu` into `release/0.2.0`) opened. Merged to `release/0.2.0` (merge commit) on 2026-12-16, after Jason asked for it. Not merged to `main`.
