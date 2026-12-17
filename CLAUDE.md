# obd2_kit — project notes

## What this is

A minimal, dependency-light Dart/Flutter library for OBD-II over BLE with
ELM327-compatible adapters. It covers the BLE link, ELM327 init, VIN (Mode 09),
Mode 01 PID data, stored/pending/permanent codes and related modes, battery
voltage, adapter profiles, and opt-in online VIN decode. `example/` is a
Flutter app that exercises the library.
License: MIT. Public repo: <https://github.com/SlopSync-Labs/obd2_kit>

## Layout

Library (`lib/`):

- `lib/obd2_kit.dart` — public entry point and exports.
- `lib/src/obd_client.dart` — `Obd2Client`: connect, ELM327 init, requests, retries, VIN and PID parsing.
- `lib/src/obd_device.dart` — `ObdDevice`.
- `lib/src/obd_pid.dart` — Mode 01 PID registry and decoding.
- `lib/src/obd_adapter_filter.dart` — scan filter by advertised name or OBD service.
- `lib/src/obd_retry.dart` — retry defaults, `retryPause`, `OnAttempt`.
- `lib/src/obd_isotp.dart` — ISO-TP reassembly for headers-on replies.
- `lib/src/obd_mode.dart` — splits a reply into one `ModeReply` per module (CAN, KWP, headers off).
- `lib/src/obd_dtc.dart` — `Dtc` and `decodeDtcPairs` (Modes 03, 07, 0A).
- `lib/src/obd_freeze_frame.dart` — `FreezeFrame` (Mode 02).
- `lib/src/obd_o2_monitor.dart` — `O2MonitorResult` (Mode 05, raw bytes).
- `lib/src/obd_test_results.dart` — `TestResult` (Mode 06, raw values, pass/fail from raw limits).
- `lib/src/obd_control.dart` — `ComponentControlResult` (Mode 08, changes the vehicle).
- `lib/src/obd_vehicle_check.dart` — `checkVehicle`, `VehicleState`, `VehicleCheck`.
- `lib/src/obd_battery.dart` — `parseBatteryVoltage` (`ATRV`).
- `lib/src/obd_vin_decode.dart` — `decodeVinOnline` (sends only the VIN to NHTSA).
- `lib/src/obd_adapter_profile.dart` — `AdapterProfile`, `toJson` / `fromJson` / `toText`.
- `lib/src/obd_profile_validator.dart` — `AdapterProfile.parse` checks. Pure Dart.
- `lib/src/obd_profile_filename.dart` — profile file name rule.

Other:

- `README.md` — pub.dev landing page. Method details belong in dartdoc.
- `doc/connection.md` — retries, defaults, `connect` stages, `readVin` and `checkVehicle` behaviour.
- `bin/check_profile.dart` — `dart run obd2_kit:check_profile <file>`. Declared under `executables:` in `pubspec.yaml`.
- `adapter_profiles/` — captured profiles, one `<name>_<model>_<platform>_<timestamp>.json` each. See its README and Open decisions.
- `test/` — library tests, no hardware. Fake adapters: `attachTestSession` (commands) and `connectStepsForTest` (connect steps).
- `example/` — Flutter tester app. `lib/main.dart` (home, function cards, raw box), `lib/raw_commands.dart` (raw command reference), `lib/profile_screen.dart`, `lib/profile_share.dart`, `lib/settings.dart`, `lib/nhtsa_service.dart`. Command docs in `example/README.md`. Tests in `example/test/`.
- `example/lib/debug_control.dart` — debug-only HTTP control server on `127.0.0.1:8765` (via `adb forward`). Refuses `ATZ`, Mode 04 and `controlComponent` unless `allowDangerous` is set. Pure helpers tested in `example/test/debug_control_test.dart`.

## Commands

- Library tests: `flutter test` (from repo root)
- Analyze: `flutter analyze` (from repo root and from `example/`)
- Example debug build: `cd example && flutter build apk --debug`

## Conventions

- Keep the library dependency-light. Add a dependency only with a clear reason.
- Commits: no `Co-Authored-By` trailer (per Jason's global rule).
- Default branch is `main`. Merges into `main` need Jason's OK.
- `CHANGELOG.md` changes only at release time, never on a feature branch. Feature PRs leave it alone. The release entry is written from the merged work when the release is cut.
- Docs: the README is the landing page. Per-method details go in dartdoc. Retry and timing rules go in `doc/connection.md`.
- Current state holds only facts that are true now. History goes in the running log, which is kept in date order.

## Current state

### Release 0.2.0

- `release/0.2.0` has all of the work listed in the running log. None of it is on `main`.
- Merging to `main` and tagging `v0.2.0` need Jason's OK.
- Dev tag `v0.2.0-dev` is at `ac8a159` (PR #37, the release head). Moved there from `a65a67b` on 2026-12-17.
- Issues closed by hand on `release/0.2.0`, since GitHub closes only on `main`: #2, #3, #5, #8, #11, #14, #22, #28. Issue #33 stays open until `main`.
- `CHANGELOG.md` still has the per-feature `## 0.2.0-dev (not released)` section, written before the release-time rule. At release it is replaced by one `0.2.0` entry from the merged work.

### Verification status

- Checked on hardware (Pixel, VEEPEAK adapter, KWP car): connect and `ATRV`, the VIN read with its retry, the car-on connect, Copy JSON, Save to file, and the landscape layout.
- Not yet on hardware: the `connect` retry path (it has only run on the first try) and the `checkVehicle` retry; Modes 02–08 and 0A, checked against fake adapters only; `decodeVinOnline` against the live NHTSA API. `readVin`'s retry was seen on the Pixel (12-16).
- Not yet confirmed: the on-screen VIN. The parsed VIN was checked against the phone log. The CAN reply count byte in Mode 03 is unverified on a CAN car. Mode 05 layout was not checked against a spec.
- Known: `/connect` on the debug server can report `connecting` for a moment after success (the state is read from an async stream).
- Known, unexplained: once, a failed `readVin` on the Pixel did not restore headers off (`ATH0`). It has not recurred.

### Analyze and build

- `flutter analyze` shows 4 info-level deprecation notes, all `package:flutter/material.dart` in `example/lib/`. Anything else is new.
- Example Android build: Gradle 9.3.1 and AGP 9.1.1, the Flutter 3.50.3 minimums. Flutter warns Gradle 9.3.1 will soon be unsupported and recommends 9.5.0 or newer. Not yet upgraded.
- `example/pubspec.lock` is committed (app). The root `pubspec.lock` stays ignored (package).
- `example/lib/main.dart` logs every exchange with `debugPrint` (`OBD "cmd" -> "reply"`). Remove or keep before merging to `main`.

### Open decisions

- Merge `release/0.2.0` into `main` and tag `v0.2.0`. Needs Jason's OK.
- `adapter_profiles/README.md` says the folder is not part of the published package. The running log records Jason's decision that it ships in the pub archive, and there is no `.pubignore`, so it does ship. One of these needs to change.
- Whether the `debugPrint` exchange log stays in `example/lib/main.dart`.
- Whether to upgrade Gradle to 9.5.0 or newer.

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
- 2026-12-16 (adapter profile screen): branch `feature/capture-profile-screen` off `release/0.2.0` (after PR #12). Adds the example profile screen (Go, result text, greyed-out Submit) and the app bar menu (Adapter profile, Settings). Analyze 4 known notes, example tests pass, debug APK builds. PR #13 merged into `release/0.2.0` as `2d90112`. Not on hardware.
- 2026-12-16 (dev tag): `v0.2.0-dev` moved from `4f53aad` to `2d90112` (current `release/0.2.0` head) and pushed. Earlier denial resolved on Jason's direct request.
- 2026-12-16 (PR #15 merged): issue #14 work, Copy JSON and the connect row fix merged into `release/0.2.0` as `eb9cedb` (merge commit, `feature/validate-profile`). Issue #14 closed by hand (`Refs #14` in PR; GitHub closes only on `main`). Copy JSON checked on the Pixel by Jason. Dev tag `v0.2.0-dev` moved from `6d5c4c0` to the docs commit that records this (`release/0.2.0` head). Not on `main`; merging to `main` and tagging `v0.2.0` still need Jason's OK.
- 2026-12-16 (issue #14, profile validation): branch `feature/validate-profile` off `release/0.2.0`. Adds `AdapterProfile.parse` (returns `ProfileCheck`, never throws), with path-specific errors and privacy checks, unknown fields as notes, a 64 KB limit, and `bin/check_profile.dart`. The CLI needs Flutter's bundled Dart (3.14) because the system `dart` is 3.11 and the pubspec needs ^3.12.2. 138 library tests pass. Analyze shows only the 4 known notes. Not committed, not on `main`; the tech3 #17 consumer is not changed.
- 2026-12-16 (profile Copy JSON): `example/lib/profile_share.dart` (`profileJsonText`, `checkForSharing`) and a Copy JSON button on `example/lib/profile_screen.dart`. The screen still shows `toText()`. Copy runs the #14 check on the JSON and refuses to copy on errors, listing them. Example tests 11 pass, analyze 4 known notes, debug APK builds. Not run on the Pixel yet. Same branch, not committed.
- 2026-12-16 (connect row layout): `example/lib/main.dart` connection row no longer overflows. The state and progress text sit in an `Expanded` column, so the Scan and Disconnect buttons stay on screen. Example analyze 4 known notes, example tests pass, debug APK builds. Not run on the Pixel yet. Same branch as issue #14, not committed.
- 2026-12-16 (issue #11 merge): PR #12 (`captureProfile` and the `adapter_profiles/` store, `Closes`-less since it targets `release/0.2.0`) merged into `release/0.2.0` as `45eb2dc`. Jason decided `adapter_profiles/` ships in the pub archive. Dev tag `v0.2.0-dev` still points at `079c2d7` on the remote: the push to move it to `45eb2dc` was denied by the permission classifier and is still to do. Issue #11 still open, not closed by hand.
- 2026-12-16 (issue #11, adapter profile): branch `feature/adapter-profile` off `release/0.2.0`. `captureProfile` and the profile model added; 21 new library tests (118 pass); analyze shows only the 3 known notes. `adapter_profiles/` folder with README and a check test created. Not committed, not on hardware. Capture of the VEEPEAK into `adapter_profiles/` is a follow-up on the Pixel.
- 2026-12-16 (release merge): PR #9 (issue #8 retries) merged into `release/0.2.0` as `15502ba`. PR #10 (debug control server and retries in the example Connect) merged as `d146de3`. Issue #8 closed by hand, since the PRs target `release/0.2.0` and GitHub only auto-closes on `main`. Dev tag `v0.2.0-dev` moved to the new release head and pushed. Merging `release/0.2.0` into `main` and tagging `v0.2.0` still need Jason's OK.
- 2026-12-17 (PR #17 merged): profile file names and Save to file merged into `release/0.2.0` as `aa638ce` (merge commit, `feature/profile-save-file`). Save to file checked on the Pixel by Jason. Dev tag `v0.2.0-dev` moved from `ce4cd89` to `aa638ce`. Not on `main`; merging to `main` and tagging `v0.2.0` still need Jason's OK.
- 2026-12-17 (profile file names and Save to file): branch `feature/profile-save-file` off `release/0.2.0`. File names are `<name>_<model>_<platform>_<timestamp>.json`; the model comes only from `STDI` and is left out when absent, so the tester types nothing. The timestamp is UTC `YYYYMMDDTHHMMZ` and is the last part. The profile screen gets a Save to file button (`file_picker` 13.6.3 added, builds with the current AGP and Gradle). Save runs the same privacy check as Copy. 158 library tests and 11 example tests pass, analyze shows only the 4 known notes, debug APK builds. Checked on the Pixel by Jason.
- 2026-12-17 (issue #2, modes foundation): branch `feature/modes-foundation` off `release/0.2.0`. Adds `lib/src/obd_mode.dart` (reply parser for CAN, KWP and headers-off), `lib/src/obd_dtc.dart` (`Dtc`, `decodeDtcPairs`). Library tests 180 pass, analyze shows only the 4 known notes. The client request helper is deferred to the Mode 03 branch, its first caller. Not on hardware.
- 2026-12-17 (issue #2, Mode 03): branch `feature/mode-03-stored-dtcs` off `release/0.2.0`. Adds `Obd2Client.readStoredDtcs()` with `_requestMode` (headers on, `UNABLE TO CONNECT` retried, modes restored, `?` and retry exhaustion throw `StateError`). CAN reply skips a count byte, unverified on a CAN car. Example card `Read stored DTCs`. 190 library and 11 example tests pass. Not on hardware.
- 2026-12-17 (issue #2, Mode 07): branch `feature/mode-07-pending-dtcs` off `release/0.2.0`. Adds `readPendingDtcs()` (`07`, `47`). The DTC read body is now `_readDtcMode`, shared with `readStoredDtcs`. Example card `Read pending DTCs`. Not on hardware.
- 2026-12-17 (issue #2, Mode 0A): branch `feature/mode-0a-permanent-dtcs` off `release/0.2.0`. Adds `readPermanentDtcs()` (`0A`, `4A`) on the shared `_readDtcMode`. Example card `Read permanent DTCs`. New tests in `test/obd_permanent_dtcs_test.dart`. 200 library and 11 example tests pass. Not on hardware.
- 2026-12-17 (issue #2, Mode 04): branch `feature/mode-04-clear-dtcs` off `release/0.2.0`. Adds `clearDtcs({confirm})` (`04`, `44`); refuses without `confirm: true` before sending. Returns the count of acknowledging modules. Debug-only op `Clear stored DTCs` (not on a card); `/run` refuses it unless `allowDangerous`. 208 library and 14 example tests pass. Not on hardware; the car has not been cleared.
- 2026-12-17 (issue #2, Mode 02): branch `feature/mode-02-freeze-frame` off `release/0.2.0`. Adds `lib/src/obd_freeze_frame.dart` (`FreezeFrame`, `freezeFrameFromReplies`), `readFreezeFrame({pid, frame})` (`02 PID FF`, `42`), `readFreezeFrameDtc()` (PID 02). Example card `Read freeze frame`. 222 library and 14 example tests pass. Not on hardware.
- 2026-12-17 (issue #2, Mode 05): branch `feature/mode-05-o2-monitor` off `release/0.2.0`. Adds `readO2MonitorResults({tid})` (`05 TID`, `45`) and `O2MonitorResult` (`lib/src/obd_o2_monitor.dart`); returns raw bytes, not decoded, since the layout and scaling were not checked against a spec in this repo. Example card `Read O2 monitor (TID 01)`. Not on hardware.
- 2026-12-17 (issue #2, Mode 06): branch `feature/mode-06-test-results` off `release/0.2.0`. Adds `readTestResults({mid})` (`06 MID`, `46`) and `TestResult` with the decoder `testResultsFromReplies` (`lib/src/obd_test_results.dart`). Records are 8 bytes (TID, CID, value, min, max); values are raw and unscaled, and `passed` compares the raw values. Example card `Read test results (MID 01)`. Not on hardware.
- 2026-12-17 (issue #2, Mode 08): branch `feature/mode-08-control` off `release/0.2.0`. Adds `controlComponent({tid, data, allowDangerous})` (`08 TID data`, `48`) and `ComponentControlResult` (`lib/src/obd_control.dart`). It throws without `allowDangerous: true`. Debug server: `POST /control` (`tid`, `data`, `allowDangerous`) and raw `08` both refused without `allowDangerous`. No app card. Checked against fake replies only; not run on a vehicle.
- 2026-12-17 (issue #2, docs): branch `docs/modes-scope-readme` off `release/0.2.0`. README Scope now lists the modes (03, 07, 0A, 04, 02, 06, 05, 08) with the caveats; a diagnostic codes usage example is added. Example README covers the new cards and the `/control` route with `allowDangerous`. CLAUDE.md layout lists the new files. 242 library and 18 example tests pass. Not on hardware.
- 2026-12-17 (issue #22, battery voltage): branch `feature/read-battery-voltage` off `release/0.2.0`. Adds `Obd2Client.readBatteryVoltage()` (`ATRV` via `sendRaw`, returns `double?`, null for `?`, `NO DATA`, empty or timeout; connection errors still throw). Parser `parseBatteryVoltage` in `lib/src/obd_battery.dart`. 256 library tests pass (14 new in `test/obd_battery_test.dart`), analyze shows only the 4 known notes. README and CHANGELOG updated. Merged into `release/0.2.0` via PR #34 (merge `8429576`); issue #22 closed by hand (PR targets `release/0.2.0`, so GitHub does not auto-close). Not on hardware; the VEEPEAK previously read `14.5V` for `ATRV` through the debug server. Not on `main`.
- 2026-12-17 (issue #28, online VIN decode): branch `feature/online-vin-decode` off `release/0.2.0`. Adds `decodeVinOnline(vin, {fetch})`, `isLookupVin`, `VinDecode` and `VinDecodeException` (`lib/src/obd_vin_decode.dart`). Malformed VIN throws `ArgumentError` before any request. 17 new tests in `test/obd_vin_decode_test.dart`, all with an injected fetch; library suite 273 pass, analyze shows only the 4 known notes. README section "Online VIN decode" says the call sends the VIN to NHTSA, and only the VIN. CHANGELOG updated. Not run against the live NHTSA API. Merged into `release/0.2.0` via PR #35 (merge `81849f5`) on Jason's OK. Issue #28 closed on 2026-12-17 (merged into `release/0.2.0`); the `v0.2.0-dev` tag is not moved yet.
- 2026-12-17 (issue #33, landscape insets): branch `fix/landscape-safe-area` off `release/0.2.0`, PR #36 merged into `release/0.2.0` as `e499b03` on Jason's OK. Issue #33 stays open until `main`. The example home page and the Adapter profile screen body is now wrapped in `SafeArea` (the bottom-only `MediaQuery` padding is replaced by a plain 16 inset), so controls and the debug log clear the navigation bar in landscape. Example analyze shows only the 4 known notes, example tests 18 pass. The Settings sheet (`example/lib/settings.dart`) overflowed in landscape (105 px); it now scrolls and opens with `isScrollControlled`. Checked on the Pixel by Jason: looks good.
- 2026-12-17 (README rewrite): README reorganised by task for pub.dev readers: install, quick start, API table by task, "Changes the vehicle" and "What leaves the phone" summaries, then one section per task. Retry and timing rules moved to `doc/connection.md`. No code changed. Not committed.
- 2026-12-17 (PR #19, VEEPEAK profile, backfilled): `feature/profile-veepeak` merged into `release/0.2.0` as `a65a67b` (PR #19). Adds `adapter_profiles/veepeak_android_20261217T2008Z.json`, captured on Android. Dev tag `v0.2.0-dev` moved to `a65a67b`. This entry was missing from the log, so the tag move was not recorded when it happened.
- 2026-12-17 (CLAUDE.md cleanup): this file's layout was reduced to the current files (per-issue history removed; it stays in the log). Current state now has the release status, verification status, analyze and build notes, and open decisions, in place of the old per-issue bullets. Stale claims fixed: the analyze note count (3 vs 4), the profile screen and debug server 'not yet on the Pixel' (both were checked on the Pixel), the dev tag position, and test counts (removed, see log). Log entries put in date order. Flagged, not changed: `adapter_profiles/README.md` says the folder is not published, which conflicts with the recorded decision that it ships.
