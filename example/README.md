# OBD2 Kit example app

A small Android tester app. It lists the library's functions (Read VIN,
Read Mileage, the supported Mode 01 PIDs, the stored, pending and permanent
trouble codes, the freeze frame, the O2 monitor and test results, and live
watch) with a Run button for each, and it has a raw command box for sending ELM327 commands directly.
Use it to check a library change against a real adapter before using that
change in another app.

## Running it

```sh
cd example
flutter run -d <device-id>
```

Scan, pick the adapter, and connect. The functions and the raw box are enabled
once the adapter is connected.

Settings (the gear icon) include **Show raw adapter response**. When it is on,
each function card also shows the exact text the adapter sent for that run.

## Debug log

Every command and reply also goes to the debug log, one line each:

```text
OBD "0902" -> "SEARCHING...\r48 6B 11 49 02 01 ...\r\r>"
```

Quotes and escapes make hidden characters visible. To follow it:

```sh
adb logcat | grep "OBD "
```

## Driving the app from a terminal (debug builds)

A debug build of the example app runs a small HTTP server on the phone. You can
send commands from a computer and watch every exchange live, without typing in
the app. The server only runs in debug builds, and only while the app is open.
It listens on the phone's loopback address, so the only way in from your
computer is USB through `adb`.

### Setup

1. Turn on USB debugging on the phone and connect it to the computer.
2. Build and install the debug app from `example/`:

   ```sh
   flutter build apk --debug
   adb install -r build/app/outputs/flutter-apk/app-debug.apk
   ```

3. Open the app on the phone, then forward the port:

   ```sh
   adb forward tcp:8765 tcp:8765
   curl localhost:8765/state        # {"connection":"disconnected"}
   ```

If `curl` cannot connect, the app is not open or the forward was not set up.
To stop forwarding: `adb forward --remove tcp:8765`.

### Connect

Plug the adapter into the car's OBD port. Turn the ignition on if you want the
car to answer. Then:

```sh
curl -X POST localhost:8765/scan -d '{"seconds":5}'
# {"devices":[{"id":"66:1E:87:C6:28:78","name":"VEEPEAK"}]}

curl -X POST localhost:8765/connect -d '{"id":"66:1E:87:C6:28:78"}'
curl -X POST localhost:8765/disconnect
```

`/connect` retries the link and the ELM327 set-up, up to 5 tries, the same as
the app's Connect button. It returns once the tries finish. Use `/state` to
check the result. `/scan` lists only devices that look like OBD adapters.

### Send commands

Raw ELM327 commands go through `/raw`. The reply comes back exactly as the
adapter sent it, plus an escaped copy where `\r` and `\n` show:

```sh
curl -X POST localhost:8765/raw -d '{"cmd":"ATRV"}'
# {"reply":"14.5V\r\r>","escaped":"\"14.5V\\r\\r>\"","timedOut":false}

curl -X POST localhost:8765/raw -d '{"cmd":"0100","timeoutMs":15000}'
```

- `timeoutMs` is the per-command limit (default 3000). On a timeout the reply
  is empty and `timedOut` is true.
- Run a function card by its name, the same as tapping its button:

  ```sh
  curl -X POST localhost:8765/run -d '{"op":"Read VIN"}'
  ```

  `Clear stored DTCs` is debug-only (no card). It runs only with
  `"allowDangerous": true`:

  ```sh
  curl -X POST localhost:8765/run -d '{"op":"Clear stored DTCs","allowDangerous":true}'
  ```

- Mode 08 (component control) has its own route. It changes the car, so it
  is refused unless the body sets `"allowDangerous": true`:

  ```sh
  curl -X POST localhost:8765/control -d '{"tid":1,"data":[],"allowDangerous":true}'
  ```

- Commands that change the car are refused unless the body sets
  `"allowDangerous": true`. These are `ATZ` (resets the adapter), Mode 04
  (clears trouble codes), and Mode 08 (changes components):

  ```sh
  curl -X POST localhost:8765/raw -d '{"cmd":"04","allowDangerous":true}'
  ```

Errors come back as JSON with `{"error": "..."}`. A refused command gets HTTP
403, a missing field gets 400, an unknown route gets 404, and a failure inside
the app gets 500.

### Watch the traffic

Three ways to watch, from least to most immediate:

- **Live stream.** Keep this running in a terminal. Each exchange prints as
  one JSON line when it happens:

  ```sh
  curl -N localhost:8765/events
  ```

- **Debug log.** The app logs each exchange under the `flutter` tag:

  ```sh
  adb logcat -s flutter
  ```

- **Catch-up.** `/log` returns the last 500 exchanges with sequence numbers.
  Pass the last `seq` you saw to get only newer ones:

  ```sh
  curl "localhost:8765/log?since=42"
  ```

The app also has a "Live traffic (debug)" card under the raw box. It shows the
last 50 exchanges, with commands sent from the terminal and from the app's own
buttons.

### Troubleshooting

- **Scan finds nothing.** Check that the adapter is plugged in and powered (the
  car's ignition, or the adapter's own light). Some adapters advertise a name
  the filter does not recognise, so the scan may skip them.
- **Connect fails.** Watch `adb logcat -s flutter` while it retries. A link
  failure means the phone could not reach the adapter. A set-up failure means
  the adapter answered but would not start the ELM327 session.
- **`0100` times out or says `SEARCHING...`.** The adapter is connected but
  the car is not answering. Turn the ignition on and send it again.
- **Port 8765 is busy or the forward fails.** Remove the old forward with
  `adb forward --remove tcp:8765`, then forward again.

## Raw command box

The box sits between the connection card and the function list. It sends one
command line and shows the reply twice: as received, and escaped (`\r` and
missing spaces visible). Errors and timeouts are shown in the same place.

Quick chips fill the box without sending. Tap **Send** or press return to
send.

The info icon next to the box opens the same reference as the table below.

Changes made with `ATS`, `ATH` and `ATD` stay in effect until you send `ATD`
or reconnect. **Read VIN** restores the modes the box last set after it runs,
so a spaces-off or headers-on setting you chose is kept.

The box does not offer commands that clear trouble codes or otherwise change
the car, and the adapter is shared with the functions above, so commands run
from the box can affect the next function's result.

### Commands

| Command | What it does | Notes |
|---|---|---|
| `ATI` | Adapter identification | Reply like `ELM327 v2.2`. |
| `ATRV` | Battery voltage at the OBD port | Reply like `12.4V`. |
| `ATD` | Reset settings to defaults | Headers off, spaces on. |
| `ATWS` | Warm start (software reset) | The library runs this at connect. Keeps the BLE link. |
| `ATZ` | Full reset | Power-cycles the chip. On many clones this drops the BLE link. Avoid. |
| `ATE0` / `ATE1` | Command echo off / on | The library runs `ATE0` at connect. |
| `ATL0` / `ATL1` | Line feeds off / on | The library runs `ATL0` at connect. |
| `ATS0` / `ATS1` | Spaces between hex bytes off / on | With `ATS0` a reply looks like `410C1AF8`, not `41 0C 1A F8`. |
| `ATH0` / `ATH1` | Response headers off / on | With `ATH1` each line starts with the CAN ID (for example `7E8`) or the KWP header (`48 6B 11`). |
| `ATSP0` | Auto-detect the protocol | The library runs this at connect. `ATSPn` picks protocol `n`. |
| `ATDP` | Show the protocol in use | Tells you whether the car uses CAN or KWP. |
| `0100` | Mode 01: PIDs 01 to 20 supported | Reply is a bitmask of supported PIDs. |
| `010C` | Mode 01: engine RPM | Decode: `((A × 256) + B) / 4` rpm. |
| `010D` | Mode 01: vehicle speed | Decode: `A` km/h. |
| `0105` | Mode 01: coolant temperature | Decode: `A − 40` °C. |
| `0902` | Mode 09: VIN | Multi-line reply. The first read after connect can return `UNABLE TO CONNECT`; the app retries once. |

### Replies

| Reply | Meaning |
|---|---|
| `OK` | Command accepted. |
| `?` | The adapter did not understand the command. |
| `NO DATA` | The car did not answer. |
| `UNABLE TO CONNECT` | No protocol found yet. Often clears on a second try. |
| `SEARCHING...` | Protocol detection in progress. Followed by the reply, or an error. |

### Things to try

Check that spaces-off replies still decode:

1. Connect. Send `ATS0`, expect `OK`.
2. Send `010C`. The reply has no spaces.
3. Tap **Read VIN**. The VIN shows, and the log shows the modes being set and restored.
4. Send `010C` again. It is still spaceless.

Check that headers-on settings survive a read:

1. Send `ATH1`, then tap **Read VIN**.
2. Send `010C`. The reply still starts with the CAN ID or KWP header.

## Adapter profile

The menu's Adapter profile screen runs `captureProfile()` after Go. The result
is shown as text, with the suggested file name underneath.

- **Copy JSON** copies the profile as JSON, the form stored in
  `adapter_profiles/`.
- **Save to file** opens the system save dialog with that file name, and
  writes the same JSON. Cancel saves nothing.

Both run the privacy check (`AdapterProfile.parse`) on the JSON first. If it
finds a VIN, a Bluetooth address, or a device UUID, nothing is copied or saved,
and the problems are listed with their field paths. Check a saved file with
`dart run obd2_kit:check_profile <file>`.

## Where the code is

- `lib/main.dart`: the home screen, functions, raw box and debug log.
- `lib/raw_commands.dart`: the command and reply reference, used by the info sheet. Edit the reference here.
- `lib/settings.dart`: persisted settings and the settings sheet.
- `lib/nhtsa_service.dart`: VIN decoding through the NHTSA API, used after Read VIN.
