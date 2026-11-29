# IoT Parking — Sensor Gateway and Unified Dashboard

Windows-native demonstration using Arduino UNO, a **standard ESP32 DevKit**,
two ESP32-CAMs, authenticated Mosquitto, InfluxDB, and an isolated parking API.
The ESP32-S3 migration is cancelled. Keep SG90 disconnected during preflight.

**Start here: [Set up on another Windows computer](docs/windows-handoff.md).**
The guide covers both repositories, dependencies, local credentials, wiring,
firmware, startup, stopping, and the acceptance checklist. No existing laptop
installation, fixed IP, COM number, downloaded model, or private file is included
in a clone.

## Source versions

- Sensor/gateway: this repository, **`feature/autonomous-gate`**.
- Camera/parking receiver: [vvryw/intelligence-parking-lot](https://github.com/vvryw/intelligence-parking-lot), compatible baseline **`4e0ab75`**.
- Demo startup and authenticated broker discovery were introduced in **`547b789`**;
  the physical inferred-clearance sender contract is based on **`c049cdf`**.
- Neither feature-branch availability nor software tests establish physical gate acceptance.

## Start an already configured computer

From **Administrator PowerShell** in this checkout:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start-demo.ps1
```

Open **http://127.0.0.1:8081/#/dashboard**. Startup checks the configured hotspot,
binds native services to its current IPv4, verifies camera roles and fresh JPEGs,
starts isolated services, and runs the receiver with **`--check` only**.
The active command-producing worker stays stopped. See
[normal operation and network recovery](docs/demo-day-startup.md).

| Component | Address / role |
|---|---|
| Unified dashboard | `127.0.0.1:8081` |
| Isolated sensor backend | `127.0.0.1:5001` |
| Physical-inferred parking API | `127.0.0.1:8001`, local SQLite/photos |
| InfluxDB OSS 2.x | `127.0.0.1:8086`, isolated `sensor_test` bucket |
| Mosquitto | Detected Wi-Fi IPv4, TCP 1883; existing authentication/ACLs |
| Broker discovery | Same interface, authenticated unicast UDP 1884 |

The original sensor backend on 5000 is separate and is not started by this demo.
Do not use the older simulation-only `start-unified-dashboard.ps1` launcher for
physical-inferred mode. Camera recognition, parking reservations and sessions
belong to the receiver; ultrasonic readings are not a bay allocator.

## Hardware and current readiness

| Function | Connection |
|---|---|
| ESP32 DHT22 | GPIO4 |
| ESP32 LDR / MQ-2 ADC | GPIO34 / GPIO35, input only, maximum 3.3 V at GPIO |
| ESP32 UART RX / TX | GPIO25 / GPIO26, 19200 baud |
| UNO UART RX / TX | D10 / D11; D11 requires the documented divider |
| USB serial | 115200 baud on both boards; discover COM ports locally |

Use the [current wiring reference](docs/wiring.md). Do not share positive power
rails between the two boards; retain common signal ground. Never connect a 5 V
UNO TX or sensor output directly to an ESP32 input.

**Verified as of 2026-11-29:** the replacement standard ESP32-D0WD-V3 rev 3.1 has
4 MB flash; the integrated discovery firmware compiled and uploaded with all
segment hashes verified. A subsequent USB-only observation ran for 15 seconds
without a brownout or reset. Full wired operation is **not yet accepted**:
DHT22 reconnection, sensor values, bidirectional UART, live MQTT, both cameras and
supervised physical gate behavior require current hardware checks. Keep SG90
disconnected; do not upload physical UNO firmware or start the active worker
until separately authorized.

## Technical references

- [Windows clone-and-run guide](docs/windows-handoff.md)
- [Demo startup, network recovery and stopping](docs/demo-day-startup.md)
- [Physical inferred-clearance contract and acceptance](docs/physical-inferred-contract.md)
- [UNO build modes](docs/autonomous-gate.md)
- [Current wiring](docs/wiring.md)
- [MQTT v1 contract](docs/parking-v1-confirmed.md)
- [Gateway routes and write boundaries](docs/dashboard-migration-handoff.md)
- [Optional sensor cloud archive](docs/sensor-cloud-setup.md)

Private `.env`, firmware headers, `.secrets`, `.tools`, `.venv`, `.runtime`,
models and parking photos/databases must stay local. Share necessary credentials
privately, never through GitHub. Historical evidence documents retain their own
dates and scope; use the handoff guide above for current setup.
