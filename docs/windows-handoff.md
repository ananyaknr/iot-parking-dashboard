# Set up on another Windows computer

This is the supported setup for the `feature/autonomous-gate` demonstration.
Use Windows PowerShell, native processes and a standard ESP32 DevKit with 4 MB
flash. No Docker, WSL, ESP32-S3 migration, shared Supabase writes or active parking
worker is required. Keep SG90 disconnected throughout preflight.

## 1. Clone the two repositories

Install Git and 64-bit **Python 3.12** first. This launcher checks for Python 3.12;
the existing installation was verified with 3.12.3. Install the relevant CH340 and
CP210x/board USB drivers if Windows does not enumerate the boards.

Choose a local directory without spaces, for example `C:\IoT`. The two checkouts
must be siblings unless `start-demo.ps1 -ReceiverRoot` is supplied explicitly.

```powershell
$Workspace = 'C:\IoT'
New-Item -ItemType Directory -Force $Workspace | Out-Null
Set-Location $Workspace
git clone --branch feature/autonomous-gate https://github.com/ananyaknr/iot-parking-dashboard.git sensor-monitoring
git clone https://github.com/vvryw/intelligence-parking-lot.git intelligence-parking-lot
git -C intelligence-parking-lot switch --detach 4e0ab75
$Sensor = Join-Path $Workspace 'sensor-monitoring'
$Receiver = Join-Path $Workspace 'intelligence-parking-lot'
```

The receiver is intentionally pinned to the compatible published baseline. Do not
substitute an older simulation-only API or merge these projects to run the demo.
On an existing checkout, preserve local changes before fetching or switching.

## 2. Prepare Python environments

These creation/install commands are for a **new computer**. Reuse healthy existing
environments on a configured computer; never copy another computer's `.venv`.
The environments are separate and activation is unnecessary.

```powershell
py -3.12 -m venv "$Sensor\.venv"
py -3.12 -m venv "$Receiver\.venv"
& "$Sensor\.venv\Scripts\python.exe" -m pip install -r "$Sensor\backend\requirements-lock.txt"
& "$Receiver\.venv\Scripts\python.exe" -m pip install -r "$Receiver\requirements.txt" 'Pillow==13.0.0'
& "$Sensor\.venv\Scripts\python.exe" -c 'import flask,waitress,paho.mqtt.client,influxdb_client'
& "$Receiver\.venv\Scripts\python.exe" -c 'import fastapi,httpx,uvicorn,dotenv,PIL,serial,cv2'
```

Pillow is needed by camera verification and is explicitly installed above at the
version present on the configured laptop, rather than relying on a transitive dependency.
Paho is only needed in the receiver venv for the later active worker, which this
guide does not start. It is already pinned in the sensor requirements.

For actual OCR on a new computer, provision the receiver's pinned models once:

```powershell
Push-Location $Receiver
& .\.venv\Scripts\python.exe scripts/setup_paddleocr.py
Pop-Location
```

The existing script checks SHA-256 against its pinned model manifest. Existing
matching model files are reused. A teammate can supply those exact model files
privately to the documented `models/paddleocr-v5-mobile` directory instead of
downloading them again. EasyOCR comparison is optional and is not needed for the
PaddleOCR demo. Do not run model setup on the configured laptop merely to restart.

## 3. Place native executables in the expected directories

Download software only from its official distribution and verify supplied
checksums/signatures. The launcher expects these paths:

```text
sensor-monitoring/
  .tools/
    arduino-cli/arduino-cli.exe
    native/mosquitto/mosquitto.exe
    native/mosquitto/mosquitto_passwd.exe
    native/influxdb/.../influxd.exe
```

Keep Mosquitto's supporting DLLs alongside its executables; copying only the EXE
is insufficient. Put the entire Windows distribution in the directory above,
or copy the complete installed distribution there. Do not register/start a second
system broker on port 1883. InfluxDB is located recursively below `influxdb/`.

| Tool | Verified local version | Official source |
|---|---|---|
| Mosquitto x64 | 2.0.22 | [Downloads and older releases](https://mosquitto.org/download/) |
| InfluxDB **OSS 2.x** Windows x64 | 2.10.1 | [Windows installation](https://docs.influxdata.com/influxdb/v2/install/) |
| Arduino CLI | Existing installed CLI | [Installation](https://docs.arduino.cc/arduino-cli/installation/) |

InfluxDB 3 and InfluxDB 1 are not drop-in substitutes for the v2 API used here.
All binaries, caches and data remain ignored local files. Installing them on a
new computer is a setup prerequisite; `start-demo.ps1` does not download tools.

## 4. Create local credentials and hotspot configuration

Use a 2.4 GHz hotspot/router that permits peer-to-peer traffic. The laptop,
ESP32 gateway and both cameras must all join it. The standard ESP32 does not
support a 5 GHz-only hotspot. Phone client isolation can prevent the demo even
when every device reports Wi-Fi connected.

On the **new computer**, join the intended network and determine its IPv4:

```powershell
netsh wlan show interfaces
Get-NetIPAddress -InterfaceAlias 'Wi-Fi' -AddressFamily IPv4
```

Use the actual interface alias if it differs from `Wi-Fi`. Generate the sensor
configuration before copying any example file over it:

```powershell
Set-Location $Sensor
& .\.venv\Scripts\python.exe scripts/setup-local.py --broker-ip YOUR_CURRENT_WIFI_IPV4
```

This creates ignored `.env` and `.secrets/mosquitto.passwd` with local random
credentials, preserving existing files. The native launcher hashes the MQTT
password file before starting Mosquitto. Keep the generated `.env`; consult
`.env.example` for optional settings rather than replacing real credentials.
MQTT username `parking` matches `infra/mosquitto/acl`.

If using **already flashed boards**, their MQTT credentials must match this
broker. Obtain the Wi-Fi/MQTT settings privately from the owner, then either use
matching local broker credentials or deliberately reconfigure/reflash the boards.
A fresh random MQTT password cannot authenticate existing firmware. Do not copy
another computer's Influx scoped tokens, bucket IDs, process ledgers or venvs.
If changing MQTT credentials in `.env`, regenerate the matching local password
file before starting the broker; do not leave the old generated password file:

```powershell
& .\.venv\Scripts\python.exe -c "from pathlib import Path; p=Path('.env'); v=dict(x.split('=',1) for x in p.read_text().splitlines() if x and not x.startswith('#') and '=' in x); Path('.secrets/mosquitto.passwd').write_text(v['MQTT_USERNAME']+':'+v['MQTT_PASSWORD']+'\n')"
```

Run that only while this project's broker is stopped. Never pass passwords as
shell arguments or commit them. The setup/configuration format is simple
`KEY=value`; keep generated sensor values unquoted.

Configure Wi-Fi locally through the existing hidden password prompt:

```powershell
& .\scripts\configure-wifi.ps1 -Ssid 'YOUR_DEMO_HOTSPOT'
# The helper writes the legacy gateway header. The integrated sketch needs its own copy.
Copy-Item .\firmware\esp32_gateway\secrets.h .\firmware\esp32_gate_sim\secrets.h
```

Do this initial copy only when intentionally configuring the integrated gateway;
back up any existing private header before changing it. The header holds Wi-Fi,
MQTT authentication and the initial broker fallback. The runtime broker responder
and the gateway must share the same MQTT password for HMAC discovery.

Initialize the companion app's local configuration without overwriting an
existing one:

```powershell
if (-not (Test-Path "$Receiver\.env")) {
    Copy-Item "$Receiver\.env.example" "$Receiver\.env"
}
```

Keep `PARKING_BACKEND=local`. Set `GEMINI_API_KEY` privately only if actual AI
classification is needed; startup/read-only previews do not require an AI call.
Leave Supabase credentials unset for this demonstration. `start-demo.ps1` supplies
verified camera URLs, local physical-mode storage and its passage key as process
environment variables. Do not manually hardcode old camera/laptop IPs.

## 5. Install the Arduino toolchain on the new computer

Use the project-local CLI executable placed above. Create a machine-local config
instead of copying a YAML file containing another user's absolute paths:

```powershell
Set-Location $Sensor
New-Item -ItemType Directory -Force .runtime | Out-Null
$Arduino = Join-Path $Sensor '.tools/arduino-cli/arduino-cli.exe'
$ArduinoConfig = Join-Path $Sensor '.runtime/arduino-gate.yaml'
$ArduinoData = Join-Path $env:LOCALAPPDATA 'Arduino15'
$ArduinoUser = Join-Path $Sensor '.tools/arduino-user'
@(
    'directories:'
    ('  data: ' + $ArduinoData.Replace('\','/'))
    ('  downloads: ' + (Join-Path $Sensor '.tools/arduino-downloads').Replace('\','/'))
    ('  user: ' + $ArduinoUser.Replace('\','/'))
) | Set-Content $ArduinoConfig -Encoding UTF8
& $Arduino core update-index --config-file $ArduinoConfig --additional-urls https://raw.githubusercontent.com/espressif/arduino-esp32/gh-pages/package_esp32_index.json
& $Arduino core install esp32:esp32@4.0.0 --config-file $ArduinoConfig --additional-urls https://raw.githubusercontent.com/espressif/arduino-esp32/gh-pages/package_esp32_index.json
& $Arduino core install arduino:avr@1.8.6 --config-file $ArduinoConfig
& $Arduino lib update-index --config-file $ArduinoConfig
& $Arduino lib install 'PubSubClient@2.8' 'DHT sensor library@1.4.6' 'Adafruit Unified Sensor@1.1.15' 'ArduinoJson@7.4.2' 'Servo@1.3.0' 'LiquidCrystal I2C@1.1.2' --config-file $ArduinoConfig
```

These are setup instructions, not a requirement to reinstall an existing working
toolchain. Arduino CLI's [configuration reference](https://docs.arduino.cc/arduino-cli/configuration/)
explains the local data/user paths. Camera firmware uses the same ESP32 platform.

## 6. Wire and identify the hardware

Power off before changing connections. The current wiring reference is
[wiring.md](wiring.md); its older section is explicitly historical.

| Board | Connection |
|---|---|
| ESP32 DHT22 | DATA GPIO4; 3.3 V-compatible signal/pull-up |
| ESP32 LDR | Analog GPIO34, ADC1 input only |
| ESP32 MQ-2 | Analog GPIO35, ADC1 input only; preserve conditioning to maximum 3.3 V |
| UNO U1 entrance | TRIG D2, ECHO D3 |
| UNO U2 exit | TRIG D4, ECHO D5 |
| UNO vibration / LCD | D6 / SDA A4, SCL A5 |
| UNO TX → ESP32 RX | D11 → 1 kΩ upper / 2 kΩ lower divider → GPIO25 |
| ESP32 TX → UNO RX | GPIO26 → D10 |
| Both boards | Common signal GND; separate positive supply rails |
| SG90 | **Disconnected throughout preflight** |

Inter-board UART is **19200 baud**; USB serial is **115200**. GPIO34/35 have no
internal pull-ups and cannot output signals. Do not connect a 5 V analog output
or UNO TX directly to the ESP32. MQ-2 heater power is not an ESP32 GPIO supply;
retain the reviewed supply/conditioning circuit and treat its ADC as uncalibrated.

Discover the ports on this computer, never assume COM8/COM9:

```powershell
& $Arduino board list --config-file $ArduinoConfig
& "$Receiver\.venv\Scripts\python.exe" -c 'from serial.tools.list_ports import comports; print([(p.device,p.description,p.vid,p.pid) for p in comports()])'
```

The existing laptop used UNO CH340/COM8 and ESP32 CP210x/COM9. The replacement
ESP32 chip was identified as ESP32-D0WD-V3 rev 3.1 with **4 MB** flash. USB bridge
identity alone does not establish processor or flash capacity. On new hardware,
use the installed esptool `chip-id`/`flash-id` with the confirmed port first.
Do not write flash if identification fails or a brownout is observed.

## 7. Build and upload only the intended gateway

The integrated gateway is `firmware/esp32_gate_sim`, including broker discovery.
The older `firmware/esp32_gateway` is not the current integrated sketch.
For the confirmed standard 4 MB ESP32, use **`esp32:esp32:esp32`**:

```powershell
Set-Location $Sensor
& $Arduino compile --config-file $ArduinoConfig --fqbn esp32:esp32:esp32 --library firmware/gate_common --build-path .tools/build-esp32-demo-discovery firmware/esp32_gate_sim
if ($LASTEXITCODE) { throw 'Compile failed; do not upload' }
# Replace with the actual verified ESP32 port; close all serial monitors first.
$Esp32Port = 'COM_REPLACE_ME'
& $Arduino upload --config-file $ArduinoConfig --fqbn esp32:esp32:esp32 --port $Esp32Port --input-dir .tools/build-esp32-demo-discovery firmware/esp32_gate_sim
```

Require successful write/hash verification and stable boot before reconnecting
peripherals. Observe USB-only first, then reconnect one sensor circuit at a time
with power off between changes. A missing DHT reading while unplugged is expected.
Stop immediately if brownouts, repeated resets or power instability appear.
Only one sensor ESP32 should run at a time to avoid duplicate MQTT identities.

Do **not** upload UNO firmware as part of computer setup. Its default build is
servo-disabled G3 simulation. Physical inferred-clearance P3 requires the three
explicit compiler definitions documented in [physical-inferred-contract.md](physical-inferred-contract.md)
and a separately authorized supervised hardware acceptance step. The API being
in physical mode does not make an old G3 UNO physically ready.

## 8. Prepare both cameras, then start

Use existing camera firmware whenever it already reports `/health` with
`status:ok`, `camera:ready`, `role:entrance|exit` and a unique `mac`. Power both
cameras and join the same hotspot. Startup discovers the DHCP addresses itself,
rejects duplicate/unknown roles, and requires a freshly decoded JPEG from each.

If provisioning a new camera, follow the receiver's
[camera guide](https://github.com/vvryw/intelligence-parking-lot/blob/4e0ab75/camera/README.md).
Its ignored `camera/parking_camera/wifi_secrets.h` needs the hotspot credentials
and a distinct `#define CAMERA_ROLE "entrance"` or `"exit"` for each board.
Existing cameras need a configuration update only if their hotspot/role changes;
they do not need an upload when their IP address changes.

Open **Administrator PowerShell** in the sensor checkout and run:

```powershell
Set-Location C:\IoT\sensor-monitoring
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/start-demo.ps1
```

Use your actual checkout path. For a non-sibling receiver, add
`-ReceiverRoot 'C:\path\intelligence-parking-lot'`. Startup fails on the wrong
hotspot, ambiguous/missing cameras, safety-stop files or unknown occupied ports.
If startup fails, fix that prerequisite and use the stop/restart procedure in
[demo-day-startup.md](demo-day-startup.md); do not launch overlapping copies.

## 9. Confirm readiness and preserve data

Open **http://127.0.0.1:8081/#/dashboard** and `#/gate`. With dashboard Basic auth
enabled, use `DASHBOARD_USERNAME/PASSWORD` if configured, otherwise the generated
`GRAFANA_USERNAME/PASSWORD` in the local sensor `.env`. Do not paste them into chat.

- Both role-correct camera previews and fresh snapshots must work.
- Environmental values must be fresh; MQ-2 is raw ADC, not calibrated ppm.
- UART must have increasing valid frames and a completed session handshake;
  receiving bytes alone does not prove bidirectional communication.
- `/api/integration/readiness` must report local physical-inferred API mode.
  Check sensor/storage/MQTT connection, freshness and `firmware_mode_matches_api`
  separately; `gate_cycle_ready:false` is expected for old G3 or missing P3.
- Startup prints `Passage API ready: isolated SQLite, physical_inferred_test`
  from **worker `--check`**, then `worker STOPPED`. No active worker is started.
- Missing/stale data must remain Unknown; no sample data proves hardware readiness.
- Physical completion is **inferred clearance**, not measured vehicle passage or
  measured servo position. Keep SG90 disconnected until supervised acceptance.

Local state is under the sensor checkout: `.runtime/demo-physical-inferred/`
(receiver SQLite/photos/private key), `.runtime/parking-v1-physical-inferred-test.sqlite3`
(sender ledger), and `.runtime/influxdb/` plus `.runtime/mqtt/`. Never delete these
to clear a hold or manufacture a passing preflight. For backups, stop processes
first and copy the complete relevant database directories, including SQLite
sidecars if present. Treat photos, plates and keys as private data. Runtime
process ledgers contain machine-specific PIDs and must not be transferred.

The setup is reproducible from these instructions, but a clean second-computer
installation has not yet been exercised. Receiver dependency ranges, drivers and
the actual hotspot remain environment-dependent. Current verified limits are
recorded in [README.md](../README.md), without a troubleshooting chronology.
