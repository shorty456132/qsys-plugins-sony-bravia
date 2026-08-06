# Sony Bravia TV Plugin

Controls Sony Bravia professional displays over either:

- **TCP/IP** — Simple IP Control, default port 20060
- **RS-232** — Serial Control, 9600 8N1

The transport is chosen with the **Connection Method** property. It is a design-time
choice: it changes which pins and setup controls the plugin exposes.

## Requirements

### TCP/IP

- Simple IP Control enabled on the display
- Network connectivity between the Q-SYS Core and the display
- Default TCP port: **20060**

### RS-232

- A 3.5 mm stereo mini jack RS-232C cable/adapter to the display
- The plugin's **Serial Port** pin wired to a Q-SYS serial output
- Line settings are fixed by the Sony spec and are not configurable:
  9600 baud, 8 data bits, no parity, 1 stop bit, no flow control

## Enabling control on the display

**Simple IP Control:** Home → **Settings → Network → Home Network Setup → Simple IP Control** → On

**RS-232C:** **Settings → Remotes & Accessories → RS232C control → via serial port**.
The display must be in Normal or Pro mode.

## Setup in Q-SYS Designer

1. Drag the plugin into your schematic
2. Set the **Connection Method** property
3. Navigate to the **Setup** page
4. For TCP/IP, enter the **IP Address** and **Port**. For RS-232, wire the Serial Port pin.
5. Click **Connect** to open the connection

## Properties

| Property | Type | Default | Description |
|----------|------|---------|-------------|
| Connection Method | Enum | `TCP/IP` | `TCP/IP` (Simple IP) or `RS-232` (Serial Control) |
| Debug Print | Boolean | false | Log TX/RX traffic to the Q-SYS log viewer |

## Controls

### Setup Page

| Control | Type | Description |
|---------|------|-------------|
| IPAddress | Text | Display IP address — **TCP/IP only** |
| Port | Text | TCP port, default 20060 — **TCP/IP only** |
| Connect | Button (Toggle) | Open / close the connection |
| Status | Indicator (Status) | Connection state and message |

### Control Page

| Control | Type | Description |
|---------|------|-------------|
| Power | Button (Toggle) | Power on / standby |
| Volume | Fader (0–100) | Volume level |
| Mute | Button (Toggle) | Audio mute on / off |
| Input | ComboBox | HDMI 1–4, Composite 1, Component 1, PC 1 |
| Channel Up / Down | Button (Trigger) | Channel + / − |
| Up / Down / Left / Right | Button (Trigger) | D-pad navigation |
| OK | Button (Trigger) | Confirm / Select |
| Home | Button (Trigger) | Home screen |
| Back | Button (Trigger) | Back / Return |

## Protocol Notes

### RS-232 — Serial Control

Reference: <https://pro-bravia.sony.net/remote-display-control/serial-control/>

```
Control : 0x8C 0x00 <func> <len>  <data...> <checksum>
Enquiry : 0x83 0x00 <func> 0xFF 0xFF        <checksum>
Answer  : 0x70 <answer> [<size> <data...>]  <checksum>
```

`<len>` and `<size>` count the payload **plus** the checksum byte.
`<checksum>` is the low byte of the sum of every preceding byte.

Answer codes: `0x00` OK, `0x01` upper limit exceeded, `0x02` below lower limit,
`0x03` command cancelled, `0x04` parse/checksum error.

The transport is strictly request/response — the plugin sends one frame at a time
and waits for its answer (1 s timeout) before sending the next.

| Function | Code | Example |
|----------|------|---------|
| Power | `0x00` | on `8C 00 00 02 01 8F`, off `8C 00 00 02 00 8E` |
| Input Select | `0x02` | HDMI 1 `8C 00 02 03 04 01 96`, Component 1 `8C 00 02 03 03 01 95` |
| Volume (direct) | `0x05` | level 55 `8C 00 05 03 01 37 CC` |
| Muting | `0x06` | on `8C 00 06 03 01 01 97`, off `8C 00 06 03 01 00 96` |
| IR emulation | `0x67` | `8C 00 67 03 <category> <data> <checksum>` |

Input type bytes: Video/SCART `0x02`, Component `0x03`, HDMI `0x04`, PC `0x05`.

SIRCS category/data pairs used for navigation (see `SerialIrKeys` in `runtime.lua`):

| Button | Category | Data |
|--------|----------|------|
| Cursor Up | `0x01` | `0x74` |
| Cursor Down | `0x01` | `0x75` |
| Cursor Left | `0x01` | `0x34` |
| Cursor Right | `0x01` | `0x33` |
| Select | `0x01` | `0x65` |
| Return | `0x97` | `0x23` |
| Home | `0x01` | `0x60` |
| Channel Up | `0x01` | `0x10` |
| Channel Down | `0x01` | `0x11` |

### TCP/IP — Simple IP Control

```
Command : *SC<FUNC><16-char param>\n
Enquiry : *SE<FUNC>################\n
Answer  : *SA<FUNC><16-char param>\n
Notify  : *SN<FUNC><16-char param>\n
```

| Function | Command | Description |
|----------|---------|-------------|
| `POWR` | `*SCPOWR0000000000000001` | Power on |
| `VOLU` | `*SCVOLU0000000000000050` | Set volume to 50 |
| `AMUT` | `*SCAMUT0000000000000001` | Mute on |
| `INPT` | `*SCINPT0000000100000001` | HDMI 1 |
| `IRCC` | `*SCIRCC0000000000000033` | Channel Up |

`INPT` input types: HDMI `1`, SCART `2`, Composite `3`, Component `4`,
Screen mirroring `5`, PC `6`.

An answer of all `F`s means the function is unsupported; all `N`s means the
request errored. Both are ignored by the parser.

> **Note:** Sony publishes the SIRCS category/data table for RS-232 but not the
> numeric IRCC table for Simple IP, and those numbers vary by model. The values in
> `SsipIrKeys` in `runtime.lua` are a common set — adjust them if a navigation
> button does not respond over TCP. The RS-232 codes are taken directly from Sony's
> published table and are exact.

## Pages

| Page | Contents |
|------|----------|
| Control | Power, Status, Volume, Mute, Input, Navigation D-pad, Channel Up/Down |
| Setup | Connection settings, Connect button, Connection Status |
