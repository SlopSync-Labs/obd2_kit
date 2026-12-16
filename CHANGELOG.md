## 0.2.0-dev (not released)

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
