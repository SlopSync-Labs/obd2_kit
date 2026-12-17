# Connection, retries and timing

This guide covers how `obd2_kit` opens the adapter, what it retries, and how
long it waits. The method reference is in the
[README](../README.md#api-at-a-glance).

## Why retries exist

The first requests after connect often fail while the adapter searches for
the vehicle's protocol. The same request can succeed a few seconds later.
So the calls that depend on that search retry on their own. Nothing is
retried silently in a way that hides a real failure: each call either returns
a result or throws, as described below.

## Defaults

| Setting | Default | Meaning |
| --- | --- | --- |
| `attempts` | 5 | Total tries, including the first. |
| `retryDelay` | 1 s | Pause before try n+1 is `retryDelay × n`: 1 s, 2 s, 3 s. |
| `timeout` | per method | Limit for one command. `sendRaw` uses 3 s. |

Every retrying call takes an `onAttempt` callback that receives each try
number, starting at 1. Use it for progress UI.

```dart
await client.connect(
  device,
  attempts: 5,
  onAttempt: (n) => print('connecting, try $n'),
);
```

## `connect()`

`connect()` makes the BLE link and runs the ELM327 init
([`openSession()`](../README.md#connect)) as one try.

- A failed try drops the BLE link before the next try, so a half-open link is
  not reused.
- If every try fails, it throws `ObdConnectError`. Its `stage` tells the app
  which step failed:
  - `ObdConnectStage.link`: the BLE link could not be made.
  - `ObdConnectStage.setup`: the link was made, but the ELM327 init failed.
- After a successful `connect()`, calling `openSession()` does nothing new,
  because the init has already run.

```dart
try {
  await client.connect(device);
} on ObdConnectError catch (e) {
  final message = switch (e.stage) {
    ObdConnectStage.link => 'Could not reach the adapter.',
    ObdConnectStage.setup => 'Adapter connected, but its set-up failed.',
  };
  print('$message (${e.attempts} tries)');
}
```

## `checkVehicle()`

Sends `0100`, then `ATDPN`, so the returned protocol is the one the adapter
settled on. Sending `ATDPN` before any traffic reports `A0`, which is why the
order is fixed.

- While the state is `VehicleState.adapterOnly`, `0100` is sent again, up to
  `attempts` tries. It stops at the first `vehicleOk`.
- A timeout is **not** retried. The state becomes `VehicleState.unknown`.
- `ATDPN` is sent once, after the last `0100`.
- After a timeout the protocol is `null` and `ATDPN` is not sent. A late reply
  to `0100` could otherwise be read as the `ATDPN` answer.
- No vehicle is not an error: it gives `adapterOnly`. Only a dropped link
  throws.

## `readVin()`

- Sets headers on (`ATH1`) and spaces on (`ATS1`) for its own read. Afterwards
  it restores the headers and spaces that `sendRaw` last set, so the adapter
  ends up as the caller left it. The restore is best effort.
- A try is retried when the reply is `UNABLE TO CONNECT` or has no parseable
  VIN, up to `attempts` tries.
- A timeout is **not** retried.
- An ambiguous VIN (several modules report different VINs) returns `null`. It
  has no single parseable VIN, so it is retried too.
- Whole operations are serialized, so a `readVin()` never interleaves with
  another call on the same adapter.

## `sendRaw()` and mode tracking

`sendRaw()` returns the adapter's reply exactly as received. It tracks the
`ATH` and `ATS` modes it sets, so `readVin()` can restore them.

`sendRaw()` sends whatever command it is given. The library does not block
Mode 04 (clear codes), Mode 08 (component control) or `ATZ`. Only the caller
can decide whether those are safe to send. See
[Vehicle control](../README.md#vehicle-control-and-raw).

## Serialization

Each public call runs as one session on the adapter. Calls are serialized, so
two operations do not interleave their commands. The `exchanges` stream shows
every command and reply, in order, for logs and debugging.
