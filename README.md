# obd2_kit

A minimal, dependency-light OBD-II BLE library for ELM327-compatible
adapters — BLE transport, ELM327 init, VIN, and live PID data.

## Why this exists

The pub.dev `obd2` package is the only existing Flutter/Dart OBD-II SDK, but
it's pre-1.0, doesn't support VIN retrieval, and marks DTC/telemetry as
experimental. It also forces `flutter_blue_plus ^2.1.0`, which requires
declaring a `License` as of version 2.0.0 (nonprofit or paid, for
commercial use).

`obd2_kit` is a from-scratch alternative covering BLE transport + ELM327
AT-command init + VIN (Mode 09) + Mode 01 PID data, ported from code
already confirmed working against real hardware (a Veepeak ELM327 BLE
adapter).

## `flutter_blue_plus` version

This package pins `flutter_blue_plus` to the 1.x line
(`>=1.30.0 <2.0.0`), which doesn't require declaring a `License`. If a
future need requires 2.x-only functionality, that'll mean taking on the
license declaration at that point — a deliberate tradeoff for now.

## Scope

- BLE transport: scan / connect / disconnect / connection-state streams.
- ELM327 AT-command init (`ATWS` warm start, not `ATZ` — see note below).
- VIN read (Mode 09 PID 02).
- Mode 01 PID data: a registry of common PIDs (RPM, speed, coolant temp,
  fuel trims, throttle position, odometer, and more — see
  `lib/src/obd_pid.dart`) that's meant to grow over time as more PIDs are
  needed. Adding a new PID is a single entry in that registry — no other
  code changes required.
- `readSupportedPids()` to discover which Mode 01 PIDs a given vehicle's
  ECU actually supports, and `readAllSupportedData()` to read every
  registered PID the vehicle supports in one connection session.

- Diagnostic trouble codes: `readStoredDtcs()` (Mode 03), `readPendingDtcs()`
  (Mode 07), `readPermanentDtcs()` (Mode 0A), each returning `Dtc` codes
  (`P`/`C`/`B`/`U`). `clearDtcs(confirm: true)` (Mode 04) clears codes, freeze
  frame data and readiness monitors. **It changes the vehicle**, and it throws
  unless `confirm` is `true`.
- Freeze frame: `readFreezeFrame(pid:, frame:)` (Mode 02) and
  `readFreezeFrameDtc()` for the code that set the frame (PID 02).
- On-board test results: `readTestResults(mid:)` (Mode 06, CAN) with raw
  values and limits, and `readO2MonitorResults(tid:)` (Mode 05, legacy) with
  raw bytes that the caller decodes.
- Component control: `controlComponent(tid:, data:, allowDangerous: true)`
  (Mode 08). **It changes the vehicle** (a component may move or switch while
  the request is active). It is never on a read path, and it throws unless
  `allowDangerous` is `true`.

Each method documents the protocols it was checked against. Most are
checked only with replies from a fake adapter, not on a vehicle. Mode 05
and Mode 06 values are not scaled into units. A vehicle with no data returns
an empty list or null. A failed request throws `StateError`, so "could not
read" is never reported as "no codes".

Notes:
- Odometer (PID A6) is a newer addition to the OBD-II standard (SAE
  J1979-2 / WWH-OBD, ~2016+) — older vehicles' ECUs won't support it.
- The init sequence uses `ATWS` (warm start) rather than `ATZ` (full
  reset) — `ATZ` power-cycles the ELM327 chip, which drops the BLE
  connection itself on many clone adapters mid-init.

## Usage

```dart
import 'package:obd2_kit/obd2_kit.dart';

final client = Obd2Client();

// Scan for nearby OBD-II adapters.
final device = await client.scan().first;
await client.connect(device);

// VIN and mileage.
final vin = await client.readVin();
final mileageKm = await client.readMileageKm();

// A single registered PID.
final rpm = await client.readPid(0x0C); // Engine RPM

// Every registered PID the vehicle supports, in one session.
final readings = await client.readAllSupportedData();
for (final r in readings) {
  print(r); // e.g. "Engine RPM: 1726 rpm (PID 0x0C)"
}

await client.disconnect();
client.dispose();
```

## Diagnostic codes

```dart
// Stored codes from every module that answers. An empty list means no codes.
final stored = await client.readStoredDtcs();
print(stored); // e.g. [P0133, P0300]

// The freeze frame: RPM as it was when the stored fault was set (null if none).
final frame = await client.readFreezeFrame(pid: 0x0C);
print(frame?.reading); // e.g. "Engine RPM: 1726 rpm (PID 0x0C)"

// Clearing changes the vehicle. confirm must be true, or it throws.
final acked = await client.clearDtcs(confirm: true);
```

## Raw commands and session control

For callers that run their own parsing (or proxy commands from another
layer), the client exposes the raw ELM327 exchange:

```dart
// Run the ELM327 init now, so a failure shows at connect time.
await client.connect(device);
await client.openSession();

// One raw command line, with a per-command limit. Throws ObdTimeout if the
// adapter does not answer in time.
final reply = await client.sendRaw('ATRV', timeout: const Duration(seconds: 3));
```

`sendRaw` returns the adapter's text exactly as received. It is never
reformatted.

`readBatteryVoltage()` sends `ATRV` and returns the battery voltage in volts
(for example `12.6`), or `null` if the reply cannot be parsed or the adapter
does not answer in time. It does not throw for those cases; connection errors
are still thrown. A low reading with the engine off usually means a weak
battery or the ignition is off. The library does not judge that; the app does.

```dart
final volts = await client.readBatteryVoltage();
```

`readVin()` does not depend on how the caller configured the adapter. For its
own read it sets headers on (`ATH1`) and spaces on (`ATS1`), then restores the
headers and spaces that `sendRaw` last set. The adapter ends up as the caller
left it. `readVin()` returns the 17-character VIN, or `null` if the reply cannot
be parsed or is ambiguous (for example, several modules report different
VINs). The raw adapter text is on the `exchanges` stream.

`checkVehicle()` tells whether a vehicle answers through the adapter. It sends
`0100`, then `ATDPN`, so the protocol it returns is the one the adapter settled
on:

```dart
final check = await client.checkVehicle(
  onAttempt: (n) => print('vehicle check, try $n'),
);
switch (check.state) {
  case VehicleState.vehicleOk:      // a vehicle ECU answered
  case VehicleState.adapterOnly:    // adapter answered, no vehicle (car off, etc.)
  case VehicleState.unknown:        // no answer in time
}
print(check.protocol); // raw ATDPN reply, for example "A3", or null
```

It does not throw for "no vehicle". It throws only if the link drops. After a
timeout the protocol is `null`, because a late reply to `0100` could otherwise
be read as the `ATDPN` answer.

The first requests after connect often fail while the adapter searches for a
protocol. So `checkVehicle()` and `readVin()` retry on their own, and `connect()`
retries the link and set-up:

- `checkVehicle()` sends `0100` again while the state is `adapterOnly`, up to
  `attempts` tries (default 5). It stops at the first `vehicleOk`. A timeout is
  not retried.
- `readVin()` retries when the reply is `UNABLE TO CONNECT` or has no parseable
  VIN, up to `attempts` tries (default 5). A timeout is not retried. An
  ambiguous VIN (several modules disagree) also gives no parseable VIN, so it is
  retried too.
- `connect()` makes the BLE link and runs `openSession()` as one try, up to
  `attempts` tries (default 5). After a failed try it drops the link before the
  next try. If every try fails it throws `ObdConnectError`, whose `stage` is
  `ObdConnectStage.link` or `ObdConnectStage.setup`, so the app can choose its
  message.

Between tries the pause is `retryDelay` times the number of the try that
failed (default 1 s, so 1 s, 2 s, 3 s, ...). Each call takes an `onAttempt`
callback that gets each try number, starting at 1, for progress:

```dart
await client.connect(
  device,
  attempts: 5,
  onAttempt: (n) => print('connecting, try $n'),
);
```

`connect()` now runs the ELM327 init too, so calling `openSession()` right
after it does nothing new.

`scan()` lists only OBD-looking adapters by default (name, or an advertised
OBD serial service). Pass `onlyObd: false` to list every device.

### Adapter profile

`captureProfile()` describes the connected adapter, for bug reports and for
the adapter profile store in `adapter_profiles/`. It sends only read-only
commands (`ATI`, `AT@1`, `ATRV`, and `STDI` / `STI` on STN chips). The library
does not send the profile anywhere.

```dart
final profile = await client.captureProfile(deviceId: device.id);
print(profile.toText());             // short form, for pasting into an issue
final json = profile.toJson();       // map with schemaVersion
```

The profile holds the BLE layout, the identity replies, the set-up replies
(`ATWS`, `ATE0`, `ATL0`, `ATSP0`), and the outcome and timing of the first
`0100`. A command that is rejected or times out gives a null field, and the
rest of the profile is kept. It holds no device ID, no VIN, and no PID values.

Before a profile is shared, check it with `AdapterProfile.parse(json)`. It
returns a `ProfileCheck`: the profile when it is valid, otherwise a list of
`errors` with field paths. Unknown fields come back as `notes`, not errors.
Maintainers can run the same check from the command line:
`dart run obd2_kit:check_profile <file>`.

### Online VIN decode

`decodeVinOnline(vin)` looks up a VIN on NHTSA's public vPIC API and returns
make, model, model year, trim, body class, engine, fuel type and plant
country. It is opt-in and never runs on its own: nothing in the library calls
it, including `readVin()`.

**The call sends the VIN to NHTSA, and only the VIN.** No device ID, adapter
details or other data is sent. vPIC covers US-market vehicles, so some
European VINs return little or nothing.

```dart
final vin = await client.readVin();
if (vin != null && isLookupVin(vin)) {
  final decoded = await decodeVinOnline(vin);
  print('${decoded.make} ${decoded.model} ${decoded.modelYear}');
}
```

A malformed VIN throws `ArgumentError` before any request. Network failures,
timeouts and unusable replies throw `VinDecodeException` with a short message.

## Example app

`example/` is a small Android tester app — a list of every supported
function with a button to run it and see its result, useful for verifying
a change against real hardware before consuming it from another app. It also
has a raw command box for sending ELM327 commands directly. The commands it
documents are listed in [`example/README.md`](example/README.md).

A debug build of the example app can also be driven from a terminal: send commands, run functions, and watch every exchange live. See [Driving the app from a terminal](example/README.md#driving-the-app-from-a-terminal-debug-builds).
