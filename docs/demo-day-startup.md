# Native Windows demo startup

From an **Administrator PowerShell**, run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File C:\CEDT\Iot\sensor-monitoring\scripts\start-demo.ps1
```

Python access must be authorized for the owner installation. The existing Python
3.12.3 and both venvs work outside the restricted agent sandbox; the previous
"missing Python" diagnosis was an access failure. No reinstallation is needed.

The intended SSID comes from the existing private ESP32 `secrets.h`, or an explicit
`DEMO_WIFI_SSID` environment variable. It is saved in ignored
`.runtime/demo-network.json`. A mismatching SSID fails before service startup.
The active physical Wi-Fi IPv4 and prefix determine scanning and broker binding.
Subnets larger than 1024 addresses are rejected to avoid an unbounded scan.

The launcher maintains native Mosquitto authentication/ACLs, scopes TCP 1883 and
UDP 1884 firewall rules to the selected interface/address/local subnet and exact
executables, starts native InfluxDB, verifies both cameras, starts the isolated
physical sender and API, runs **only** worker `--check`, and starts the gateway.
It has no active-worker switch. Explicit owner authorization and a separately
coordinated hardware acceptance step are required to start the real worker.
Existing safety-stop files and unknown port owners are never cleared/replaced.

Camera discovery scans `/health` on the selected subnet, requires distinct
`entrance`/`exit` identities, rejects duplicate roles/MACs, and decodes a newly
requested JPEG per role. URLs go into the receiver process environment, not its
private `.env`. No recognition, identification flash, capture storage or parking
write is invoked by discovery. Cameras require no new firmware.

The receiver uses `.runtime/demo-physical-inferred/parking.sqlite3`, `photos/`
and a private persistent `key.txt`. The sender retains its physical-inferred
ledger, isolated `sensor_test` bucket and `parking/test` topics. Cloud writes are
disabled in physical mode. Existing production data and old simulation ledgers
remain separate. Startup never uploads firmware or opens a serial port.

Open `http://127.0.0.1:8081/#/dashboard`. Readiness distinguishes the physical API
from matching fresh P3 firmware; old simulation firmware cannot satisfy physical
readiness. A capability flag/commanded angle is not measured servo position, and
inferred clearance is not measured vehicle passage.

## Broker discovery and reconnection

mDNS was considered: ESP32 supports it, but this Windows installation has no
assumed DNS-SD advertiser and phone hotspots may filter multicast. See
[Espressif mDNS](https://docs.espressif.com/projects/esp-idf/en/release-v4.4/esp32/api-reference/mdns.html).
The implementation instead uses **unicast** UDP discovery on port 1884 across
the ESP32's DHCP subnet, before MQTT reconnect. Requests carry a random nonce;
responses bind nonce, source IP and broker port using HMAC-SHA256 with the existing
private MQTT password. MQTT still authenticates normally. No password is sent in
the discovery datagram. Multiple authenticated responders are rejected.

The new ESP32 build needs **one initial supervised upload after the cable arrives**.
It then discovers changing broker addresses without recompiling. The network task
owns all discovery/MQTT work; UART sampling stays in its existing task. Existing
five-second reconnect/backoff and connection-generation protections remain.
Compile-only artifact: `.tools/build-esp32-demo-discovery/esp32_gate_sim.ino.bin`.

If UDP is filtered but normal client-to-client TCP works, the local USB-only
configuration line `BROKER|<current-laptop-IPv4>` sets a persistent NVS fallback
using the built-in [Preferences API](https://docs.espressif.com/projects/arduino-esp32/en/latest/api/preferences.html).
It accepts only an IPv4 address, never sends anything to UNO, and does not require
recompilation. It is not sent by startup. Discovery is preferred, then saved NVS
fallback, then the existing private `MQTT_HOST`. Hotspot client isolation blocking
all peer traffic cannot be fixed by discovery; use a hotspot permitting peer TCP.

Re-run the same startup command after changing the laptop network or when camera
DHCP addresses change. It rediscovers cameras and gracefully restarts only its
own sender, preserving pending feedback and storage. Ordinary ESP32 Wi-Fi/MQTT
reconnections are automatic. This version does not continuously supervise Windows
interface changes or rewrite receiver camera URLs while it is running.

## Verification on 2026-11-29

- PASS: both existing Python 3.12.3 environments; no reinstall/model downloads.
- PASS: intended `jm` hotspot detected as `172.20.10.12/28`.
- PASS: native MQTT listener on that address and Influx health/setup HTTP 200;
  localhost bootstrap now explicitly bypasses system proxies.
- PASS: authenticated read-only MQTT connection and both subscription grants;
  no gateway or gate-v3 telemetry arrived during the six-second observation.
- PASS: focused synthetic changed-subnet, wrong-network, duplicate/missing-role,
  authenticated UDP/rejected unauthenticated UDP tests.
- PASS: ESP32 compile with installed core 4.0.0; no upload or serial writes.
- PASS: single gateway physical-readiness test rejects old firmware and accepts
  matching synthetic P3 telemetry; dashboard JavaScript and PowerShell syntax.
- BLOCKED: live camera scan did not find both healthy roles; no fresh camera
  identity/JPEG success is claimed.
- BLOCKED: this agent's execution token cannot create firewall rules. Final
  startup correctly stops with an Administrator PowerShell instruction. Full
  end-to-end startup, worker API check and physical hardware acceptance therefore
  remain unverified on the current hardware.

No active worker, firmware upload, servo actuation, shared Supabase write or merge.
Unrelated local `dashboard/static/style.css` changes are excluded from this work.
