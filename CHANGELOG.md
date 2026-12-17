## 0.2.0-dev (not released)

* Added `decodeVinOnline(vin)` (issue #28): opt-in VIN decode through NHTSA
  vPIC, returning a `VinDecode`. Sends the VIN and nothing else. Also added
  `isLookupVin(vin)` and `VinDecodeException`. Not run against the live API
  in tests.
* Added `Obd2Client.readBatteryVoltage({deviceId, timeout})` (issue #22). It
  sends `ATRV` and returns volts as a `double`, or `null` for `?`, `NO DATA`,
  an empty reply or a timeout (it does not throw for those). The parser is
  internal.
* Added the shared groundwork for the OBD-II modes (issue #2): a `Dtc` model
  (`P`/`C`/`B`/`U` codes in SAE J2012 form) and `decodeDtcPairs`, which skips
  `00 00` padding. Reply parsing handles CAN (ISO-TP), KWP and headers-off
  replies. No mode method is public yet.
* Added `Obd2Client.readStoredDtcs()` (Mode 03, issue #2). It returns the
  stored codes from every responding module, each code once. An empty list
  means no codes. It throws `StateError` if the vehicle is not reached or the
  adapter rejects the command, so "could not read" is not "no codes". A CAN
  reply is read with a count byte, which is not yet checked on a CAN vehicle.
  The example app has a "Read stored DTCs" card.
* Added `Obd2Client.readPendingDtcs()` (Mode 07, issue #2): pending codes from
  the last drive cycle. Same result and errors as `readStoredDtcs`. The two
  share one request path. The example app has a "Read pending DTCs" card.
* Added `Obd2Client.readPermanentDtcs()` (Mode 0A, issue #2): permanent codes,
  which a clear does not erase. Only CAN-era vehicles answer, so older cars
  give an empty list. The example app has a "Read permanent DTCs" card.
* Added `Obd2Client.clearDtcs({confirm})` (Mode 04, issue #2). It clears the
  codes, freeze frame data and readiness monitors on the vehicle, so it needs
  `confirm: true` or it throws `ArgumentError` before sending anything. It
  returns how many modules acknowledged the clear. The debug control server
  refuses it unless the request sets `allowDangerous`. It has no card in the
  example app.
* Added `Obd2Client.readFreezeFrame({pid, frame})` (Mode 02, issue #2). It
  returns a `FreezeFrame` (raw data, and the decoded value for PIDs in the
  Mode 01 registry), or null when no freeze frame is stored. It throws
  `RangeError` for a PID or frame outside 0-255. `readFreezeFrameDtc()` returns
  the code that set the frame (PID 02), or null. When several modules answer,
  the first match is used. Checked against CAN replies in tests only.
* Added `Obd2Client.readO2MonitorResults({tid})` (Mode 05, issue #2). It
  returns one `O2MonitorResult` per module with the raw reply bytes after the
  `45 <tid>` header. Values are not decoded: the layout and scaling depend on
  the test ID. CAN vehicles report this in Mode 06, so they usually return an
  empty list. Legacy protocols only, tested on fake replies.
* Added `Obd2Client.readTestResults({mid})` (Mode 06, issue #2). It returns
  `TestResult`s (CAN): TID, component ID, and the raw value with its min and
  max. `passed` compares the raw values, so no unit scaling is needed. Values
  are not scaled into units. Throws `RangeError` for a MID outside 0-255.
* Added `Obd2Client.controlComponent({tid, data, allowDangerous})` (Mode 08,
  issue #2). **It changes the vehicle**: a component may move or switch while
  the request is active. It throws `ArgumentError` unless `allowDangerous` is
  `true`, and it is never on a read path. It returns one
  `ComponentControlResult` per module (raw bytes after `48 <tid>`). Checked
  against fake replies only. The debug control server has `POST /control`,
  which refuses unless the request sets `allowDangerous`, and it refuses a raw
  `08` command the same way. The example app has no card for it.
* Added `AdapterProfile.parse(json)` (issue #14). It returns a `ProfileCheck`
  with the profile or a list of `ProfileProblem`s, each with a field path. It
  never throws. It checks the size (64 KB), the JSON syntax, the schema
  version, field types, UUID shapes, and privacy: a VIN, a Bluetooth address,
  or a device UUID is an error. Unknown fields are notes.
* Example app: the Adapter profile screen has a Copy JSON button. It copies the
  profile as indented JSON, after the privacy check passes.
* Added `adapterProfileFileName(profile, capturedAt)`, `isAdapterProfileFileName`,
  `profileFileNamePlatform`, and `profileSlug`. The name is
  `<name>_<model>_<platform>_<timestamp>.json`: the model part (from `STDI`)
  is left out when the adapter reports none, and the timestamp is UTC
  `YYYYMMDDTHHMMZ`. Nothing is typed by the tester.
* Example app: the Adapter profile screen has a Save to file button. It runs
  the privacy check, then opens the system save dialog with the suggested name.
  Adds the `file_picker` dependency.
* Added `dart run obd2_kit:check_profile <file>` for maintainers. It prints OK
  or the problems, and exits 0, 1, or 2.
* Added `Obd2Client.captureProfile({deviceId})` (issue #11). It returns an
  `AdapterProfile` with `toJson()` (carries `schemaVersion`) and `toText()`.
  It records the BLE layout, `ATI` / `AT@1` / `ATRV` (and `STDI` / `STI` where
  answered), the set-up replies, and the first `0100` outcome and timing. Only
  read-only commands are sent. The profile holds no device ID, VIN, or PID
  values. A failing command gives a null field. Nothing is sent by the library.
* Added `adapter_profiles/` for captured adapter profiles, checked by
  `test/adapter_profiles_test.dart`.
* Retries for the first requests after connect (issue #8). Each takes
  `attempts` (default 5) and `onAttempt(n)`, and waits `retryDelay` times the
  failed try number between tries (`retryDelay` defaults to 1 s):
  * `checkVehicle()` repeats `0100` while the state is `adapterOnly`, and stops
    at `vehicleOk`. A timeout is not retried.
  * `readVin()` retries on `UNABLE TO CONNECT` or no parseable VIN, in place of
    the single retry. A timeout is not retried.
  * `connect(device)` makes the BLE link and runs `openSession()` as one try.
    A failed try drops the link before the next try. After the last try it
    throws `ObdConnectError` with `stage` (`ObdConnectStage.link` or
    `ObdConnectStage.setup`).
* Behaviour change: `connect()` now also runs the ELM327 init. Calling
  `openSession()` after it is harmless.

* Added `Obd2Client.checkVehicle()`, which returns a `VehicleCheck` with a
  `VehicleState` (`vehicleOk`, `adapterOnly`, `unknown`) and the protocol the
  adapter settled on. It sends `0100` before `ATDPN`, because `ATDPN` sent
  first reports `A0` (auto).

* `readVin()` no longer depends on how the caller set the adapter. It sets
  headers and spaces on for its read, then restores the modes `sendRaw` last
  set. Before this, a caller's `ATS0` made the VIN come back `null`.
* Fixed VIN decoding for replies where each line repeats the `49 02` header.
* `readVin()` reads headers-on replies (CAN ISO-TP and KWP `48 6B 11`), and
  retries once on `UNABLE TO CONNECT`.
* Example app: raw command box with a command reference, and a debug log of
  every exchange.
* Added `Obd2Client.sendRaw(cmd, timeout:)` for raw ELM327 command lines,
  with a per-command timeout that throws `ObdTimeout`.
* Added `Obd2Client.openSession()` to run the ELM327 init at connect time.
* A command that times out no longer leaves its late reply in the buffer,
  where it could be read as the answer to the next command.
* `scan()` now filters adapters by name or advertised OBD serial service
  (`looksLikeObdAdapter`, `obdServiceUuids`). `onlyObd: false` lists every
  device. Unnamed devices are listed by address.
