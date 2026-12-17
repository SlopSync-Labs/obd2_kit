# obd2_kit

A minimal, dependency-light OBD-II library for ELM327-compatible Bluetooth LE
adapters. It covers the BLE link, ELM327 init, VIN, live PID data, diagnostic
codes, and a raw command escape hatch.

## Install

```yaml
dependencies:
  obd2_kit:
    git:
      url: https://github.com/SlopSync-Labs/obd2_kit
```

## Quick start

```dart
import 'package:obd2_kit/obd2_kit.dart';

final client = Obd2Client();

final device = await client.scan().first;
await client.connect(device);

final vin = await client.readVin();
final rpm = await client.readPid(0x0C); // Engine RPM

await client.disconnect();
client.dispose();
```

`connect()` throws `ObdConnectError` if the adapter cannot be reached or set
up. See [Connection, retries and timing](doc/connection.md).

## API at a glance

Each row links to the section with details and examples.

- [**Connect**](#connect): `scan`, `connect`, `disconnect`, `openSession`,
  `connectionState`, `isDeviceConnected`, `deviceConnectedStream`
- [**Vehicle identity and check**](#vehicle-identity-and-check): `readVin`,
  `checkVehicle`, `readMileageKm`, `readBatteryVoltage`
- [**Live data**](#live-data): `readSupportedPids`, `readAllSupportedData`,
  `readPid`, `readPidRaw`, `watchPid`
- [**Diagnostic codes**](#diagnostic-codes): `readStoredDtcs`,
  `readPendingDtcs`, `readPermanentDtcs`, `readFreezeFrame`,
  `readFreezeFrameDtc`, `readTestResults`, `readO2MonitorResults`,
  `clearDtcs`
- [**Vehicle control and raw**](#vehicle-control-and-raw): `controlComponent`,
  `sendRaw`, `exchanges`
- [**Adapter profile and online lookup**](#adapter-profile-and-online-lookup):
  `captureProfile`, `AdapterProfile.parse`, `decodeVinOnline`

## Changes the vehicle

These operations write to the car. Each one refuses to run unless the caller
passes an explicit flag.

- `clearDtcs(confirm: true)` clears stored codes, freeze frame data and
  readiness monitors.
- `controlComponent(allowDangerous: true)` commands a component. It may move or
  switch while the request is active.

`sendRaw` is not guarded. It sends any command it is given, including `ATZ`,
Mode 04 and Mode 08. Only send those on purpose.

## What leaves the phone

The library talks to the adapter over Bluetooth. Only one call sends data
anywhere else.

- Every call except `decodeVinOnline` sends nothing off the phone. Commands go
  to the adapter only.
- `captureProfile` sends nothing off the phone. It runs read-only adapter
  commands, and the profile holds no VIN, PID values or device ID.
- `decodeVinOnline` sends the VIN to NHTSA's vPIC API, and nothing else. It is
  opt-in. The library never calls it, including from `readVin()`.

## Connect

```dart
final client = Obd2Client();

// Scan for OBD-looking adapters. Pass onlyObd: false to list every device.
final device = await client.scan(timeout: const Duration(seconds: 10)).first;

await client.connect(
  device,
  onAttempt: (n) => print('connecting, try $n'),
);
await client.openSession(); // optional: connect already ran the init

client.connectionState.listen(print); // disconnected, connecting, ...
```

- `scan()` lists adapters by advertised name or OBD serial service by default.
  `onlyObd: false` lists every device.
- `connect()` tries up to five times by default. If every try fails it throws
  `ObdConnectError`, with a `stage` of `link` or `setup`.
- `isDeviceConnected(deviceId)` and `deviceConnectedStream(deviceId)` report the
  BLE link state of a device.

Retry rules and timing are in [doc/connection.md](doc/connection.md).

## Vehicle identity and check

```dart
// Is a vehicle answering through the adapter?
final check = await client.checkVehicle();
switch (check.state) {
  case VehicleState.vehicleOk:   // a vehicle ECU answered
    break;
  case VehicleState.adapterOnly: // adapter answered, no vehicle (car off, etc.)
    break;
  case VehicleState.unknown:     // no answer in time
    break;
}
print(check.protocol); // raw ATDPN reply, for example "A3", or null

final vin = await client.readVin();              // 17 characters, or null
final km = await client.readMileageKm();         // double?, or null
final volts = await client.readBatteryVoltage(); // ATRV, e.g. 12.6, or null
```

- `readVin()` returns `null` when the reply cannot be parsed, or when modules
  report different VINs. It sets headers and spaces for its own read, then
  restores the settings the caller had.
- `readMileageKm()` uses PID A6 (odometer). It is a newer addition to the
  standard (SAE J1979-2 / WWH-OBD, about 2016 onwards). Older vehicles return
  `null`.
- `readBatteryVoltage()` returns `null` for a reply it cannot parse. It does not
  judge whether the battery is low. A low reading with the engine off usually
  means a weak battery or the ignition is off.

## Live data

```dart
final supported = await client.readSupportedPids(); // Set<int> of PIDs

// Every registered PID the vehicle supports, in one session.
final readings = await client.readAllSupportedData();
for (final r in readings) {
  print(r); // e.g. "Engine RPM: 1726 rpm (PID 0x0C)"
}

final rpm = await client.readPid(0x0C);    // ObdReading?
final raw = await client.readPidRaw(0x0C); // List<int>, undecoded data bytes

client.watchPid(0x0C, interval: const Duration(seconds: 1)).listen(print);
```

- `readPid` and `watchPid` throw `ArgumentError` for a PID with no registered
  decoder. Use `readPidRaw` to see what an unregistered PID reports.
- `watchPid` polls, because OBD-II has no push mechanism. Cancelling the
  subscription stops polling. If a poll fails, the stream emits the error and
  closes.
- The PID registry is in `lib/src/obd_pid.dart`. Adding a PID is one entry.

## Diagnostic codes

```dart
// Stored codes from every module that answers. An empty list means no codes.
final stored = await client.readStoredDtcs();
print(stored); // e.g. [P0133, P0300]

final pending = await client.readPendingDtcs();     // Mode 07
final permanent = await client.readPermanentDtcs(); // Mode 0A

// The freeze frame: RPM when the stored fault was set (null if none).
final frame = await client.readFreezeFrame(pid: 0x0C);
print(frame?.reading);
final frameCode = await client.readFreezeFrameDtc(); // the code that set it

final tests = await client.readTestResults(mid: 0x01); // raw values and limits
final o2 = await client.readO2MonitorResults(tid: 0x01); // raw bytes

// Changes the vehicle. confirm must be true, or it throws.
final acked = await client.clearDtcs(confirm: true);
```

- Codes are `Dtc` values with a `P`, `C`, `B` or `U` prefix.
- A failed request throws `StateError`. "Could not read" is never reported as
  "no codes".
- Mode 05 and Mode 06 values are **not** scaled into units. Mode 05 returns raw
  bytes for the caller to decode. Mode 06 (CAN) gives raw values and limits,
  and `passed` compares the raw values.

## Vehicle control and raw

```dart
// Changes the vehicle. allowDangerous must be true, or it throws.
final results = await client.controlComponent(
  tid: 0x01,
  data: const [],
  allowDangerous: true,
);

// One raw command line, with a per-command limit.
final reply = await client.sendRaw('ATRV', timeout: const Duration(seconds: 3));

// Every command and reply, in order, for logs and debugging.
client.exchanges.listen((e) => print('${e.command} -> ${e.response}'));
```

- `sendRaw` returns the adapter's text exactly as received. It throws
  `ObdTimeout` if the adapter does not answer in time.
- `exchanges` records each command and its reply, including timeouts.
- `sendRaw` tracks the `ATH` and `ATS` modes it sets, so `readVin()` can restore
  them afterwards.

## Adapter profile and online lookup

### Adapter profile

`captureProfile()` describes the connected adapter, for bug reports and for the
profile store in [`adapter_profiles/`](adapter_profiles/). It sends only
read-only commands: `ATI`, `AT@1`, `ATRV`, and `STDI` / `STI` on STN chips.

```dart
final profile = await client.captureProfile();
print(profile.toText()); // short form, for an issue
final json = profile.toJson();

final check = AdapterProfile.parse(jsonString);
if (check.ok) {
  // safe to share
} else {
  print(check.errors);
}
```

- The profile holds the BLE layout, identity replies, set-up replies, and the
  outcome and timing of the first `0100`. A rejected or timed-out command gives
  a `null` field, and the rest is kept.
- `AdapterProfile.parse` never throws. It returns a `ProfileCheck` with `errors`
  (with field paths) and `notes` (unknown fields).
- Maintainers can run the same check from the command line:
  `dart run obd2_kit:check_profile <file>`.

### Online VIN decode

```dart
final vin = await client.readVin();
if (vin != null && isLookupVin(vin)) {
  final decoded = await decodeVinOnline(vin);
  print('${decoded.make} ${decoded.model} ${decoded.modelYear}');
}
```

- `decodeVinOnline` sends the VIN to NHTSA's public vPIC API, and nothing else.
- vPIC covers US-market vehicles. Some European VINs return little or nothing.
- A malformed VIN throws `ArgumentError` before any request. Network failures
  and unusable replies throw `VinDecodeException`.

## Example app

[`example/`](example/) is an Android tester app. It has a card for each
function, a raw command box, and the adapter profile screen. The commands it
documents are listed in [`example/README.md`](example/README.md). A debug build
can also be driven from a terminal. See
[Driving the app from a terminal](example/README.md#driving-the-app-from-a-terminal-debug-builds).

## Limits

- Most methods are checked only against replies from a fake adapter, not
  against a vehicle. The dartdoc on each method says what it was checked
  against.
- The init uses `ATWS` (warm start), not `ATZ`. `ATZ` power-cycles the ELM327
  chip, which drops the BLE connection on many clone adapters during init.

## About this package

- **Why it exists.** The `obd2` package on pub.dev is pre-1.0, has no VIN
  retrieval, and marks DTC and telemetry as experimental. It also pins
  `flutter_blue_plus` 2.x, which requires declaring a License for commercial
  use. `obd2_kit` is a from-scratch alternative, ported from code checked
  against a Veepeak ELM327 BLE adapter.
- **`flutter_blue_plus` version.** This package pins `flutter_blue_plus` to the
  1.x line (`>=1.30.0 <2.0.0`). Moving to 2.x means taking on the License
  declaration, which is a deliberate tradeoff for now.
- **License.** MIT.
