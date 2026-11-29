# Current hardware wiring

Supported controller: **standard ESP32 DevKit**, ESP32-D0WD family, 4 MB flash.
ESP32-S3-specific pin mappings are not used. This reference describes intended
connections; current acceptance status is in [the README](../README.md).
Power off before changing wiring. Keep SG90 disconnected during preflight.

## ESP32 environmental sensors

| Function | ESP32 connection | Electrical requirement |
|---|---|---|
| DHT22 data | GPIO4 | 3.3 V-compatible DATA and pull-up; a bare sensor needs the appropriate pull-up |
| DHT22 supply | 3V3 / GND for the current sensor setup | Follow the module labels, not assumed pin order |
| LDR analog signal | GPIO34 | ADC1 input only; signal within 0–3.3 V |
| MQ-2 analog signal | GPIO35 | ADC1 input only; preserve reviewed divider/conditioning to 0–3.3 V |
| UART RX | GPIO25 | UNO TX through divider below |
| UART TX | GPIO26 | To UNO D10 RX |

GPIO34/35 have no internal pull-up/down and cannot be outputs. The MQ-2 heater
needs its appropriate supply; do not power it from a GPIO or assume the ESP32
3V3 rail can supply its heater. A 5 V-powered module's analog output must be
conditioned before it reaches GPIO35. MQ-2 ADC values are uncalibrated, not ppm.

The UNO and ESP32 use separate positive supply rails for their sensor circuits.
Keep those positive rails separate and connect common signal ground. For isolation
checks, USB-only means all sensor/UART/external-power leads removed from ESP32.

## UNO gate inputs and display

| Function | UNO connection |
|---|---|
| U1 entrance HC-SR04 | TRIG D2 / ECHO D3 |
| U2 exit HC-SR04 | TRIG D4 / ECHO D5 |
| Ultrasonic supply | UNO-side 5 V / GND |
| KY-002 vibration | D6; preserve reviewed module supply/pull-up |
| I2C LCD | SDA A4 / SCL A5; detected address was 0x27, verify locally |
| UART RX / TX | D10 / D11 |
| SG90 control | D9 reserved; **servo remains disconnected** |

U1/U2 are approach lanes, not individual parking bays. Vibration reporting is a
sampled transition count; polarity/calibration is not established. See the
[build modes](autonomous-gate.md) and [physical contract](physical-inferred-contract.md)
for policy timing; do not infer physical readiness from an old G2/G3 build.

## Bidirectional UART

Both boards use **19200 baud, 8N1** between boards and **115200** for integrated
USB diagnostics. UNO D11 is a 5 V output and must not directly drive ESP32 RX.
The divider uses one upper 1 kΩ resistor and two lower series 1 kΩ resistors:

```text
UNO D11 TX -- 1 kΩ --+-- ESP32 GPIO25 RX
                    |
                   1 kΩ
                    |
                   1 kΩ
                    |
                 common GND

ESP32 GPIO26 TX -------- UNO D10 RX
UNO GND --------------- ESP32 GND
```

Nominal divider output is `5 V × 2 / (1 + 2) = 3.33 V`. Check resistor placement
and the actual signal voltage as part of supervised hardware acceptance. A valid
UART session/handshake and increasing valid frames establish more than the byte
counter alone. Never send OPEN/CLOSE/ARM/RESET just to check the serial connection.

## Board identification and power acceptance

Detect USB ports each time. The latest laptop enumeration used UNO CH340 on COM8
and ESP32 CP210x on COM9; those numbers are not configuration requirements.
The standalone diagnostic sketch's older 9600 baud is not the integrated firmware.

Confirm the ESP32 chip and flash read before upload. Require verified upload
hashes and stable USB-only operation, then reconnect circuits one at a time with
power off between changes. Stop on brownouts, repeated resets or supply instability.
Physical servo power, common-ground layout, unloaded linkage, conservative angles,
UART/sensor timing and emergency-stop behavior need separate supervised acceptance
before SG90 is connected. A software flag never measures barrier position.
