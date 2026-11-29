# Demo operation and network recovery

Complete [the Windows setup guide](windows-handoff.md) once per computer. These
commands assume Python environments, native executables, private configuration,
reviewed wiring and healthy hardware are already present. Keep SG90 disconnected
and the command-producing worker stopped during preflight.

## Start

From Administrator PowerShell in the sensor checkout:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start-demo.ps1
```

Open **http://127.0.0.1:8081/#/dashboard**. The `#/gate` route shows both cameras.
Supply `-ReceiverRoot 'C:\path\intelligence-parking-lot'` if the receiver is not in
the default sibling directory.

Startup performs these checks/actions in order:

1. Verify both existing Python 3.12 environments and receiver imports.
2. Check the configured hotspot SSID, active physical Wi-Fi interface, IPv4/prefix
   and bounded subnet size (at most 1024 addresses).
3. Refuse known active command publishers; stop/restart only verified
   launcher-owned processes. Existing safety-stop files are never silently cleared.
4. Scope TCP 1883 and UDP 1884 firewall rules to the detected interface/address,
   local subnet and the relevant executable. Administrator rights are required.
5. Start native authenticated Mosquitto and local InfluxDB using existing data.
6. Discover both cameras by `/health` role/MAC and decode a newly requested JPEG
   from each; reject duplicate, unknown or missing roles.
7. Start the isolated physical-inferred sender and receiver API.
8. Run the receiver **`--gate-mode physical_inferred_test --check` only**.
9. Start the unified gateway and print freshness/mode readiness and its URL.

The SSID is read from the private integrated gateway `secrets.h` and saved in
`.runtime/demo-network.json`. An explicit `DEMO_WIFI_SSID` environment value
selects a deliberately changed hotspot; all devices must also be configured to
join it. IP changes alone do not require changing Wi-Fi credentials or firmware.

The original production sensor backend on 5000 is separate. Do not use the older
`start-unified-dashboard.ps1`: it requires a simulation API and is not the
physical-inferred startup path. `start-demo.ps1` has no active-worker switch.

## Data, authentication and readiness

| Service / state | Location |
|---|---|
| Unified read gateway | `127.0.0.1:8081` |
| Isolated sensor backend | `127.0.0.1:5001`, bucket `sensor_test` |
| Local receiver | `127.0.0.1:8001`, mode `physical_inferred_test`, workflow `passage` |
| Receiver data and private passage key | `.runtime/demo-physical-inferred/` |
| Sender durable ledger | `.runtime/parking-v1-physical-inferred-test.sqlite3` |
| Native process ledger | `.runtime/processes.json` |
| Demo process ledger | `.runtime/demo-processes.json` |
| Demo logs | `.runtime/demo-*.stdout.log` / `.stderr.log` |
| MQTT control/event topics | Isolated `parking/test/*`, including `parking/test/v1/*` |

Environment telemetry retains `parking/gateway/telemetry` for compatibility.
Gate wire telemetry uses `parking/test/gate/v3/telemetry`. MQTT authentication and
`infra/mosquitto/acl` remain enforced. Physical mode disables test-cloud writes;
parking storage is local, with no shared Supabase writes. Runtime directories and
keys are not shipped through GitHub or copied to another computer as process state.

Dashboard Basic authentication uses the existing local sensor configuration.
Readiness at `/api/integration/readiness` separates API/storage/MQTT availability,
environment freshness, gate freshness and `firmware_mode_matches_api`. Old G3/A3
or missing telemetry cannot make the physical API gate-ready. A latched hold can
coexist with fresh telemetry. Do not reset it simply to make readiness green.
Inferred clearance is not measured vehicle passage; a servo build flag or angle
is not a position measurement. Hardware acceptance remains separately supervised.

## Stop and restart

From the same checkout, close any ongoing analysis request, then:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/stop-demo.ps1
```

This verifies executable path and process start time, gracefully requests sender
shutdown and stops only the launcher-owned process trees. It preserves existing
safety-stop files, SQLite/photos, MQTT/Influx data and the native broker/InfluxDB.
It never stops an unrelated listener. Stop failures leave the ledger for inspection.

To stop this project's native services as well, after stopping the demo:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/stop-native.ps1
```

For a normal restart, run `start-demo.ps1` again. After a network change, first
stop the demo, join the intended hotspot and rerun startup. The broker rebinds to
the current IPv4, firewall scope is refreshed and cameras are rediscovered. The
launcher can restart its owned processes, but an explicit stop first makes a
partially failed startup easier to diagnose. Unknown port owners are not replaced.

If `.runtime/gate-demo.stop` exists before startup, inspect its reason and the
hardware condition. Remove it only deliberately after resolving that condition.
Never delete a database or ledger to bypass a safety stop or mode binding.

## Broker discovery and fallback

The integrated standard-ESP32 firmware discovers the current broker before MQTT
reconnection using **unicast UDP 1884** across its DHCP subnet. Requests contain a
random nonce; HMAC-SHA256 authenticates the request and the response's nonce,
source address and broker port with the existing private MQTT password. MQTT
continues to authenticate normally. No password is carried in discovery packets.
Multiple authenticated responders are rejected.

This avoids requiring an mDNS/DNS-SD advertiser on Windows or multicast forwarding
on a phone hotspot. ESP32's [mDNS implementation](https://docs.espressif.com/projects/esp-idf/en/release-v4.4/esp32/api-reference/mdns.html)
is available, but no claim is made that every hotspot forwards multicast.
Hotspots blocking all peer traffic still cannot support camera/MQTT connections.

The discovery firmware needs one initial board upload, already completed with
hash verification on the current replacement ESP32. New machines/boards use the
[setup guide](windows-handoff.md). Once installed with matching credentials, IP
changes do not require recompilation.

If UDP is filtered but peer TCP is available, use the ESP32's USB serial terminal
at 115200 baud and send `BROKER|<current-laptop-IPv4>` followed by a newline. This
configuration-only command updates a persistent NVS fallback; it sends no command
to UNO. Startup never sends it. Resolution order is discovery, saved NVS IPv4,
then private compiled `MQTT_HOST`. Wi-Fi/MQTT credential changes still require
matching board configuration; discovery does not change authentication settings.

Ordinary ESP32 Wi-Fi/MQTT reconnection is automatic. Windows interface changes
and changed camera DHCP addresses require rerunning startup; this version has no
continuous Windows network supervisor. Network work remains in the existing
ESP32 network task, separate from UART/environment sampling.

## Diagnose a failed prerequisite

| Result | Action |
|---|---|
| Wrong hotspot / no Wi-Fi address | Join the configured 2.4 GHz network; do not scan a campus `/16` |
| Missing or duplicate camera | Check power and hotspot membership; confirm each `/health` role/MAC; do not swap roles by guessing IP |
| Missing Python | Execute each venv directly; distinguish permission denial from a missing base interpreter |
| Missing native tool | Complete the local tool layout in the setup guide; do not introduce Docker/WSL |
| Occupied port | Inspect the owner and stop only a confirmed obsolete project process; avoid duplicate services |
| MQTT connected, no telemetry | Check board boot, matching secrets, current broker path and UART; a subscription grant is not sensor data |
| UART bytes, no valid frames | Check crossed RX/TX, common ground, 19200 baud and UNO-TX voltage divider |
| Physical mode mismatch | Keep worker stopped; verify actual UNO build instead of relabeling simulation data |
| Brownout / repeated reset | Stop hardware acceptance; isolate USB-only and reconnect circuits one at a time with power off |

Current acceptance scope is summarized in the [README](../README.md). No camera,
sensor or gate success should be inferred from a previous laptop's saved IP,
old logs, synthetic software checks or a successful application startup.
