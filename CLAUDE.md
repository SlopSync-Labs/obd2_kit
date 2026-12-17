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
- `lib/src/obd_retry.dart` — retry defaults (`attempts`, `retryDelay`), `retryPause`, `OnAttempt`
- `test/obd_client_test.dart` — unit tests (no hardware needed)
- `test/obd_readvin_modes_test.dart` — readVin and sendRaw against a fake ELM327 (`attachTestSession`), no hardware
- `test/obd_connect_test.dart` — connect retry loop through `connectStepsForTest` (fake BLE link and set-up), no hardware
- `lib/src/obd_adapter_profile.dart` — `AdapterProfile` (issue #11): BLE layout, identity, set-up replies, first `0100`. `toJson()` / `fromJson()` / `toText()`. Captured by `Obd2Client.captureProfile()` in `obd_client.dart`.
- `test/obd_adapter_profile_test.dart` — captureProfile and output tests against a fake ELM327, no hardware
- `test/adapter_profiles_test.dart` — checks every file in `adapter_profiles/` (schema, no MAC/UUID device ID, no VIN, file name)
- `adapter_profiles/` — captured adapter profiles, one `<slug>.<platform>.json` per adapter (see its README). Not in the package scope: there is no `.pubignore`, so `.gitignore` rules still apply to publishing; this folder is included in the pub archive.
- `example/` — Flutter demo app (`lib/main.dart`, `lib/nhtsa_service.dart`, `lib/settings.dart`, `lib/raw_commands.dart` for the raw box command reference; command docs in `example/README.md`)
- `example/lib/debug_control.dart` — debug-only HTTP control server on `127.0.0.1:8765` (via `adb forward`), exchange log and SSE. Pure helpers are tested in `example/test/debug_control_test.dart`.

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
- Known: `flutter analyze` reports 3 info-level deprecation notes (the 2 in `lib/` plus 1 in `lib/raw_commands.dart`) for `package:flutter/material.dart` in `example/lib/`.
- `example/pubspec.lock` is committed (app, so pinned versions are kept). The root `pubspec.lock` stays ignored (package).
- Tests: 118 library tests and 6 example tests passing on `feature/adapter-profile` (uncommitted). Analyze: only the 3 known notes.
- Issue #11 (adapter profile, `feature/adapter-profile`, not committed): `Obd2Client.captureProfile({deviceId})` returns `AdapterProfile`. Sends only `ATI`, `AT@1`, `ATRV`, `STDI`, `STI`. Set-up replies and first `0100` (outcome class and ms, no PID bytes) are recorded as the session opens. Device ID is not stored (advertised name kept only if it differs from the ID). Not run on hardware. `adapter_profiles/` store added with its check test, empty except its README. Open for Jason: whether the store folder should ship in the pub archive (no `.pubignore` existed, so none was created).
- Issue #8 (retries): `checkVehicle`, `readVin` and `connect` retry on their own (`attempts` default 5, `retryDelay` times the failed try number, `onAttempt` callback). Merged into `release/0.2.0` via PR #9 (merge `15502ba`), issue #8 closed. Not on `main` yet. Not run on the car: the retry path has not been exercised on hardware. `connect()` now also runs the ELM327 init. `connect` throws `ObdConnectError` with a stage (`link` or `setup`) after the last try. Helper in `lib/src/obd_retry.dart`.
- `checkVehicle()` (issue #5, merged into `release/0.2.0` via PR #7, merge commit `c114147`; issue closed; not yet on `main`): sends `0100` then `ATDPN`, returns `VehicleCheck` (`VehicleState` + protocol). Order is fixed because `ATDPN` before any request reports `A0`. After a `0100` timeout the protocol is null and `ATDPN` is not sent, so a late prompt cannot be read as its reply. Classifier and tests in `lib/src/obd_vehicle_check.dart` and `test/obd_vehicle_check_test.dart`. Not yet run on the car with the final code.
- VIN parsing: multi-line replies repeat the `49 02 <frame no.>` header on every line. `parseVinResponse` now strips it from each line (it previously stripped only the first, so the repeated `49` leaked in as `I`). Checked against the reply captured from a real adapter (decodes to `YS3ED55E300000000`, confirmed by Jason); the car's replies were confirmed in the phone log, and the on-screen VIN has not been explicitly confirmed.
- VIN read sets `ATH1` and `ATS1` for the read, retries `0902` once on `UNABLE TO CONNECT`, then restores the modes `sendRaw` last set (tracked in `_headersOn`/`_spacesOn`; defaults headers off, spaces on). Restore is best effort. Whole operations are serialized through `_runExclusive`. `sendRaw` output is unchanged. Headers-on replies go through `reassembleIsoTp`. Modules reporting different VINs return null. KWP and headers-off replies use the legacy path.
- Example debug control server (`example/lib/debug_control.dart`, debug builds only) lets a terminal send raw commands, run functions and watch exchanges live over `adb forward tcp:8765`. Refuses `ATZ` and Mode 04 unless `allowDangerous` is set. Not yet run on the Pixel.
- `example/lib/main.dart` logs every exchange with `debugPrint` (`OBD "cmd" -> "reply"`) for debugging. Remove or keep before merging.

## Running log
- 2026-12-15: Initial commit (`obd2_kit` library and example app) pushed to `SlopSync-Labs/obd2_kit`. Gradle and AGP bumped to meet Flutter minimums. Added `/build/` ignore to `example/android/.gitignore`. Branch renamed `master` → `main`.
- Same day: added `CLAUDE.md` and committed `example/pubspec.lock`, pushed to `main`.
- Same day: started release `0.2.0` on `release/0.2.0` (renamed from `release/0.3.0`, which was never used). Version set to `0.2.0`.
- Feature work on `feature/raw-command-api` (PR 1 to `main`, open): `sendRaw` with a per-command timeout (`ObdTimeout`), `openSession`, a late-reply fix on timeout, and an adapter scan filter by name or OBD service (`lib/src/obd_adapter_filter.dart`). Not yet hardware-tested.
- Release `0.2.0` started on `release/0.2.0`, branched from `feature/raw-command-api`. `pubspec.yaml` version set to `0.2.0-dev` (pre-release; becomes `0.2.0` at release). Merging PR 1 to `main` and tagging `v0.2.0` still need Jason's OK.
- Branch `feature/raw-response-menu` (issue #3) off `release/0.2.0`: adds `Obd2Client.exchanges` (a stream of `ObdExchange` command and raw reply, emitted for every command including timeouts) and a "Show raw adapter response" setting in the example app. Analyze and library tests pass. Not yet run on hardware.
- 2026-12-16: Read VIN on a Pixel returned a correct reply but decoded wrong (wrong characters in the middle). Raw log showed `49 02 0N` on every frame. Fixed `parseVinResponse` (per-line header strip), added regression test with the captured reply. Unit test on the captured reply gives `YS3ED55E300000000`. Committed in `80d1f00` and merged via PR #4.
- 2026-12-16: Added `lib/src/obd_isotp.dart` (ISO-TP reassembly, no dependency) and headers-on VIN reading (`ATH1`/`ATH0`). 38 tests pass. Not yet run on the car. Committed and merged via PR #6.
- 2026-12-16 (later): Car test on Pixel. The headers-on reply (log) is captured as a unit test and parses to `YS3ED55E300000000` after adding KWP (`48 6B 11`) framing support. App display not yet confirmed on-phone. The car is KWP, not CAN, so ISO-TP is not needed for it. 39 tests pass. Committed and merged via PR #6.
- 2026-12-16 (later still): VIN check on Pixel, second run. The first `0902` after connect again returned `UNABLE TO CONNECT`; the second worked. `readVin` now retries once on `UNABLE TO CONNECT`. Open: the first run's log has no `ATH0` restore after the failed read, so headers may stay on after a failed read. Not yet explained. Committed and merged via PR #6.
- 2026-12-16 (VIN retry confirmed): Pixel run with retry. First `0902` returned `UNABLE TO CONNECT`, the automatic retry returned the headers-on KWP reply, and `ATH0` restored headers off. The earlier missing `ATH0` did not recur; still unexplained. Committed and merged via PR #6.
- 2026-12-16: PR #4 (`feature/raw-response-menu` into `release/0.2.0`) opened. Merged to `release/0.2.0` (merge commit) on 2026-12-16, after Jason asked for it. Not merged to `main`.
- 2026-12-16 (readVin mode independence): branch `feature/readvin-mode-independence` off `release/0.2.0`. readVin no longer depends on the caller's ATH/ATS state (fixes null when a caller sent `ATS0`). 62 tests pass (23 new, fake-adapter based). Merged via PR #6.
- 2026-12-16 (raw box): Correction: the example app had no raw command box. The earlier instruction to send `ATS0` "from the raw box" was wrong. Added it: `example/lib/main.dart` (`_sendRawCommand`, `_buildRawCommandCard`) and `example/lib/raw_commands.dart` (command reference, shown in an info sheet). Documented in `example/README.md`; the root README now points there. CHANGELOG updated. Hardware check of the spaces-off case still pending. Committed and merged via PR #6.
- 2026-12-16 (raw log fix): The raw box did not appear in `adb logcat` because the debug log was only attached to function runs. Moved the `OBD` debug log to one subscription in `initState`, so raw-box commands are logged too. Found when the user sent `ATS0` then `0902` from the box and no OBD lines appeared. Committed and merged via PR #6.
- 2026-12-16 (issue #5, `checkVehicle`): branch `feature/check-vehicle` off `release/0.2.0`. Raw box on a Pixel with the KWP car: `ATDPN` before traffic gave `A0`, `0100` (car on) gave `41 00 BE 3F B8 10`, `ATDPN` after gave `A3`. Car off, `0100` only timed out (`SEARCHING...`). The issue's order was changed to `0100` then `ATDPN`. 84 tests pass. Committed as `cfc9771`, PR #7 merged into `release/0.2.0` as `c114147`. Issue #5 commented on (order change) and closed. Still open: merge into `main` and tag `v0.2.0` (need Jason's OK). Confirm whether the car came on between the car-off timeout and the next `0100`.
- 2026-12-16 (release): PR #6 (`feature/readvin-mode-independence` into `release/0.2.0`) merged as `bc39fae`. Feature commit is `ce11a5f`. Dev tag `v0.2.0-dev` moved from `8680306` to `bc39fae` and pushed. Its annotation still has the earlier message. Merging to `main` and tagging `v0.2.0` still need Jason's OK.
- 2026-12-16 (dev tag): `v0.2.0-dev` moved from `bc39fae` to `fbb655c` (current `release/0.2.0` head) and pushed. Annotation message updated. Issues #3 and #5 closed as merged into `release/0.2.0`; neither is on `main` yet.
- 2026-12-16 (debug control): branch `feature/example-debug-control` off `release/0.2.0`, with PR #9's retry work merged in so the example app's connect retries. Adds `example/lib/debug_control.dart`: a debug-only HTTP server on loopback port 8765 (`adb forward`), with `/raw`, `/run`, `/scan`, `/connect`, `/log`, and a live SSE stream at `/events`. The example app gets a "Live traffic (debug)" card. 6 new example tests, library 84 pass, analyze shows only the 3 known notes, debug APK builds. Debug build installed on the Pixel (`67220DLKX0018Y`, `adb install -r`) on Jason's OK. Control server answers `/state` through `adb forward tcp:8765`. First `/scan` found no adapter (adapter not plugged in or powered at that point). Not yet run against the adapter.
- 2026-12-16 (issue #8, retries): branch `feature/retry-first-requests` off `release/0.2.0`. `checkVehicle` repeats `0100` on `adapterOnly` (timeout not retried, `ATDPN` after the last try). `readVin` retries on `UNABLE TO CONNECT` or no parseable VIN, replacing the single retry. `connect` runs link plus `openSession` as one try, drops the link between tries, and throws `ObdConnectError` (stage `link` or `setup`). Test seam: `connectStepsForTest`. 97 tests pass (13 new in `test/obd_connect_test.dart`, `readVin` and `checkVehicle` retry tests). Analyze: only the 3 known notes. Not hardware-tested, not on `main`. Example app not changed (progress UI via `onAttempt` left for later).
- 2026-12-16 (issue #8, PR): committed as `5d0d7d2`, pushed, PR #9 opened into `release/0.2.0` (`Closes #8`, which GitHub applies only when a merge reaches `main`). Merging PR #9 into `release/0.2.0` and merging to `main` still need Jason's OK.
- 2026-12-16 (connect retries in the app): merged PR #9's retry work into `feature/example-debug-control` (merge `9eff8be`). The example Connect now uses `connect(..., onAttempt)`, shows "Connecting, try n of 5", and names the failed stage. Reinstalled on the Pixel. Scan found `VEEPEAK` (66:1E:87:C6:28:78). Connect through the control server succeeded on the first try (init ran once), and `ATRV` returned `14.5V`. The retry path was not exercised on hardware. Known: `/connect` can report `connecting` for a moment after success, because the state is read from an async stream.
- 2026-12-16 (car on, connect test): disconnected, then connected through the debug server with the car running. Connect succeeded on the first try. `0100` returned `41 00 BE 3F B8 10` on the first request, and `ATDPN` gave `A3`, so no retry was needed. This is a car-on check of connect, not of the retry path.
- 2026-12-16 (issue #11, adapter profile): branch `feature/adapter-profile` off `release/0.2.0`. `captureProfile` and the profile model added; 21 new library tests (118 pass); analyze shows only the 3 known notes. `adapter_profiles/` folder with README and a check test created. Not committed, not on hardware. Capture of the VEEPEAK into `adapter_profiles/` is a follow-up on the Pixel.
- 2026-12-16 (release merge): PR #9 (issue #8 retries) merged into `release/0.2.0` as `15502ba`. PR #10 (debug control server and retries in the example Connect) merged as `d146de3`. Issue #8 closed by hand, since the PRs target `release/0.2.0` and GitHub only auto-closes on `main`. Dev tag `v0.2.0-dev` moved to the new release head and pushed. Merging `release/0.2.0` into `main` and tagging `v0.2.0` still need Jason's OK.
