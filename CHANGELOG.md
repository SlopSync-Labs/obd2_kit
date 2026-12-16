## Unreleased (planned 0.2.0)

* Added `Obd2Client.sendRaw(cmd, timeout:)` for raw ELM327 command lines,
  with a per-command timeout that throws `ObdTimeout`.
* Added `Obd2Client.openSession()` to run the ELM327 init at connect time.
* A command that times out no longer leaves its late reply in the buffer,
  where it could be read as the answer to the next command.
* `scan()` now filters adapters by name or advertised OBD serial service
  (`looksLikeObdAdapter`, `obdServiceUuids`). `onlyObd: false` lists every
  device. Unnamed devices are listed by address.
