# OBD2 Kit example app

A small Android tester app. It lists the library's functions (Read VIN,
Read Mileage, the supported Mode 01 PIDs, and live watch) with a Run button
for each, and it has a raw command box for sending ELM327 commands directly.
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

A debug build runs a small HTTP server on the phone, at `127.0.0.1:8765`. It is
reachable from the Mac only through USB:

```sh
adb forward tcp:8765 tcp:8765
curl localhost:8765/state
curl -X POST localhost:8765/raw -d '{"cmd":"ATRV"}'
curl -N localhost:8765/events   # live exchanges, one JSON line each
```

Endpoints: `GET /state`, `GET /log?since=N`, `GET /events` (server-sent
events), `POST /scan {seconds}`, `POST /connect {id}`, `POST /disconnect`,
`POST /raw {cmd, timeoutMs}`, `POST /run {op}` (for example
`{"op":"Read VIN"}`).

`ATZ` and Mode 04 (clear codes) are refused unless the body has
`"allowDangerous": true`. The app's "Live traffic (debug)" card shows the same
exchanges, newest at the bottom. The server is not in release builds.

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

## Where the code is

- `lib/main.dart`: the home screen, functions, raw box and debug log.
- `lib/raw_commands.dart`: the command and reply reference, used by the info sheet. Edit the reference here.
- `lib/settings.dart`: persisted settings and the settings sheet.
- `lib/nhtsa_service.dart`: VIN decoding through the NHTSA API, used after Read VIN.
