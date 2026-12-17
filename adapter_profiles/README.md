# Adapter profiles

One file per adapter, captured with `Obd2Client.captureProfile()`. Together
they show what to expect from an adapter when it connects: which set-up
commands it accepts, how its first `0100` behaves, and how its BLE table is
laid out. This folder is not part of the published package.

## Capturing a profile

Connect and open the session first, then capture:

```dart
await client.connect(device);
await client.openSession(deviceId: device.id);
final profile = await client.captureProfile(deviceId: device.id);
print(profile.toText());          // short form, for an issue
print(jsonEncode(profile.toJson())); // the file contents
```

Send the first `0100` from your app before capturing, so the profile can
record how the adapter answered its first request.

## Submitting a profile

The app's **Save to file** button suggests the name. Names have the form
`<name>_<model>_<platform>_<timestamp>.json`, with `_` between parts and no
other underscores or dots before `.json`:

- `<name>`: the advertised BLE name, lower case, hyphens (for example
  `veepeak`).
- `<model>`: only when the adapter answers `STDI` (STN chips), lower case,
  hyphens. It is left out otherwise. The name never needs typed input.
- `<platform>`: the `platform` value in the file (`android`, `iOS`,
  `macOS`, `windows`, `linux`), or `unknown`.
- `<timestamp>`: capture time in UTC as `YYYYMMDDTHHMMZ`, for example
  `20261217T0215Z`.

Examples: `veepeak_android_20261217T0215Z.json`, and with a model
`obdlink_obdlink-mx-r1-2_android_20261217T0215Z.json`. The rule is
`isAdapterProfileFileName` in the library, and `test/adapter_profiles_test.dart`
checks every file here against it.

Open a PR, or paste the JSON into an issue and we will add it.

## What a profile holds

- `schemaVersion`, `libraryVersion`.
- `ble`: advertised name and services, the GATT table with each
  characteristic's properties, the characteristics used, the write mode, and
  the MTU.
- `identity`: `ATI`, `AT@1`, `ATRV`, and `STDI` / `STI` on STN chips.
- `setUp`: the reply to each set-up command the library runs.
- `firstRequest`: outcome and time of the first `0100`.

## What a profile must not hold

- No device ID. On Android it is the unit's Bluetooth address. The test in
  `test/adapter_profiles_test.dart` fails if a MAC-style address appears.
- No VIN and no PID values. A `0100` that returned data is recorded as
  `data`, with no bytes.

Check the file before you submit it:

```sh
dart run obd2_kit:check_profile adapter_profiles/<file>.json
```

It prints `OK`, or each problem with its field path (for example
`ble.services[2].characteristics[0].uuid`). It exits 0 when the profile is
OK and 1 when it has problems. The check flags a VIN, a Bluetooth address, or a
device UUID anywhere in the file, and rejects a size over 64 KB. The test
reads every file in this folder with the same check.
