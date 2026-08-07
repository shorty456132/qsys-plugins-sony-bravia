# Sony BRAVIA Professional Display — Q-SYS Plugin

Control and feedback for Sony BRAVIA Professional Displays. One plugin, three
interchangeable transports selected at design time:

| Control Method | Transport | Default port |
|---|---|---|
| `RS-232` | Serial pin → Core / I/O Frame serial port, 9600 8-N-1 | — |
| `TCP/IP (Simple IP)` | TCP, fixed 24-byte ASCII messages | 20060 |
| `HTTP (REST API)` | JSON-RPC over HTTP POST to `/sony/<service>` | 80 |

SIRCS/IRCC codes are deliberately not used — every function is a discrete
command with a matching query for feedback.

---

## Properties

| Property | Type | Default | Purpose |
|---|---|---|---|
| **Control Method** | enum | `TCP/IP (Simple IP)` | Selects the transport. Changes which pins the block exposes and which Setup controls exist. |
| **HDMI Input Count** | integer 1–4 | `4` | Number of discrete HDMI select buttons generated. |
| **Model** | enum | `Generic BRAVIA` | Model variant label (`Generic BRAVIA`, `BZ Series`, `EZ Series`, `X Series`). |

Changing **Control Method** re-generates the block. On `RS-232` the plugin grows a
**Serial Port** pin and drops the IP/Port controls; on `HTTP (REST API)` it gains a
Pre-Shared Key field. Connection settings are runtime controls, not properties, so
they can be changed on a running system without editing the design.

---

## Pages

### Control

| Control | Type | Notes |
|---|---|---|
| `PowerOn` / `PowerOff` | Trigger | Discrete power commands. |
| `PowerToggle` | Toggle | Also the power-state **feedback**. Tracks the polled state, so it reads correctly after a front-panel or IR change. |
| `PowerStatus` | LED | Lit when the display is on. |
| `PowerStatusText` | Text indicator | `On` / `Standby` / `Unknown`. |
| `InputHDMI1`…`InputHDMI4` | Toggle | Radio-group select with feedback. Count set by **HDMI Input Count**. |
| `InputComposite`, `InputComponent` | Toggle | Same. |
| `CurrentInput` | Text indicator | Name of the input the display reports. |
| `Volume` | Knob 0–100 | Direct set, with feedback from polling. |
| `VolumeUp` / `VolumeDown` | Trigger | Relative step. |
| `AudioMute` | Toggle | With feedback. |
| `PictureMute` | Toggle | **Simple IP only** — see limitations below. |
| `Status` | Status indicator | Connection state. |

### Setup

| Control | Type | Notes |
|---|---|---|
| `IPAddress` | Text | Simple IP / REST only. |
| `Port` | Text | Defaults to `20060` (Simple IP) or `80` (REST). |
| `Password` | Text | REST only — the Pre-Shared Key sent as `X-Auth-PSK`. |
| `BaudRate` | ComboBox | RS-232 only. `9600` (Sony spec) / `19200` / `38400` / `115200`. |
| `Connect` | Toggle | Opens/closes the transport. Nothing is sent while off. |
| `Status` | Status indicator | Same control as on the Control page. |
| `PollEnable` | Toggle | Enables the status poll and the comms heartbeat. |
| `PollInterval` | Knob 1–60 s | Poll period. The heartbeat window is 3× this, minimum 15 s. |
| `DebugPrint` | ComboBox | `None` / `Tx/Rx` / `All`. Errors always print. |

### Debug

`TxCommand` + `SendCommand` send a raw command on the active transport, and `RxLog`
shows the last 14 received messages. The expected format is shown on the page and
differs per transport:

- **RS-232** — hex bytes including the checksum: `8C 00 00 02 01 8F`
- **Simple IP** — the 23-character message without the trailing LF: `*SEPOWR################`
- **REST** — `service|method|version|paramsJSON`, e.g. `system|getPowerStatus|1.0|[]`

---

## Setup

### RS-232

1. Set **Control Method** to `RS-232`.
2. Wire the plugin's **Serial Port** pin to a serial port on a Core or I/O Frame.
3. Connect the display with Sony's 3.5 mm stereo mini-jack serial cable.
4. Leave **Baud Rate** at `9600` unless the display is configured otherwise.
5. Set **Connect** on.

> Serial does not function in Q-SYS Designer emulation — the plugin reports
> `Serial is unavailable in emulation` and does not attempt to open the port.

### Simple IP Control

1. On the display: **Network → IP Control → Simple IP Control = Enable** (naming varies
   by model/firmware).
2. Set **Control Method** to `TCP/IP (Simple IP)`, enter the **IPAddress**, leave **Port**
   at `20060`.
3. Set **Connect** on.

The display pushes unsolicited `Notify` messages on power, input, volume, mute, and
picture-mute changes, so feedback updates near-instantly even between polls.

### REST API

1. On the display: **Network → IP Control**, enable the REST API and set an
   **Authentication / Pre-Shared Key**.
2. Set **Control Method** to `HTTP (REST API)`, enter the **IPAddress**, port `80`, and
   the same PSK in **Password**.
3. Set **Connect** on.

HTTP is stateless, so `Connect` here simply gates whether the plugin talks to the
display; status is derived from the responses.

---

## Protocol notes

### RS-232 (9600 8-N-1, no flow control)

```
Control  0x8C 0x00 <fn> <len> <data…> <checksum>
Query    0x83 0x00 <fn> 0xFF 0xFF <checksum>
```

`len` counts the data bytes plus the checksum; `checksum` is the low byte of the sum
from the header onward. Functions used: `0x00` power, `0x02` input select
(type + port), `0x05` volume, `0x06` mute.

Answers are `0x70 <status> …`. A control ACK is three bytes (`0x70 0x00 0x70`); a
successful query answer inserts a size byte and payload before the checksum.
**Answers do not echo the function code**, so the plugin keeps a FIFO of pending
requests and matches each answer to the request that produced it.

### Simple IP Control (TCP 20060)

Fixed 24-byte messages: `*S` + type (`C`/`E`/`A`/`N`) + 4-character command +
16-character parameter + `LF`. Commands used: `POWR`, `INPT`, `VOLU`, `AMUT`, `PMUT`.
`INPT` parameters are 8 digits of input type followed by 8 digits of port number
(`00000001` + `00000002` = HDMI 2). Enquiry parameters are `################`;
`FFFF…` means error and `NNNN…` means unsupported.

An answer to a *control* message is `0000000000000000`, which is byte-identical to an
enquiry answer meaning "off" — so, as with serial, answers are correlated through a
pending-request FIFO and only enquiry answers are applied to feedback.

### REST API

`POST http://<ip>/sony/<service>` with `X-Auth-PSK` and a JSON-RPC body. Methods used:
`system.setPowerStatus` / `getPowerStatus` (1.0), `audio.setAudioVolume` (1.2) /
`getVolumeInformation` (1.0) / `setAudioMute` (1.0), `avContent.setPlayContent` /
`getPlayingContentInfo` (1.0).

`getPlayingContentInfo` requires **private**-level authentication; if input feedback
stays `Unknown` on REST while everything else works, that's the likely cause.

---

## Limitations

- **Power toggle** — Sony's RS-232 and REST command sets have no discrete toggle, so the
  toggle button resolves to an on/off command against the last polled state. Enable
  polling for it to behave correctly. (Simple IP has a native `TPOW`, but the same
  polled-state approach is used on all three transports for consistent behavior.)
- **Picture Mute** — only exists as `PMUT` in Simple IP. It is absent from both the
  RS-232 command table and the published REST API reference, so the control is not
  generated at all on those transports.
- **Non-HDMI inputs** are limited to Composite 1 and Component 1 — the only non-HDMI
  inputs with a documented encoding on all three transports. PC and Shared inputs
  exist in the serial command set only and are not exposed.
- Command availability varies by model and firmware; a display that rejects a command
  answers with a non-zero serial status or a `NNNN…` Simple IP parameter, both of which
  are logged as errors.

## Compiling

```
python compile.py Sony-Bravia-Display
```
