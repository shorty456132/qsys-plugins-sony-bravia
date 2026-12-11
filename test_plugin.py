"""Headless validation of the Sony BRAVIA plugin via lupa.

Pass 1 (design time): execute plugin.lua with `Controls` unset so the runtime
block is skipped, then exercise GetProperties/GetPins/GetPages/GetControls/
GetControlLayout for every Control Method x HDMI Input Count combination and
assert the control names line up with the layout keys.

Pass 2 (runtime): build a mock Controls table from GetControls(), stub the Q-SYS
globals, and execute the same source again so the runtime block runs. Then drive
the event handlers and assert the right bytes/strings go out on the wire.
"""

import os
import re
import sys
from lupa import LuaRuntime

PLUGIN_DIR = os.path.dirname(os.path.abspath(__file__))
INCLUDE_PATTERN = re.compile(r'^(\s*)--\[\[\s*#include\s+"([^"]+)"\s*\]\]')

failures = []


def check(cond, msg):
    if cond:
        print(f"  PASS  {msg}")
    else:
        print(f"  FAIL  {msg}")
        failures.append(msg)


def resolve(path, seen=None):
    out = []
    with open(path, "r", encoding="utf-8") as f:
        for line in f:
            m = INCLUDE_PATTERN.match(line)
            if m:
                inc = os.path.join(os.path.dirname(path), m.group(2))
                out.append(resolve(inc))
            else:
                out.append(line.rstrip("\n"))
    return "\n".join(out)


SOURCE = resolve(os.path.join(PLUGIN_DIR, "plugin.lua"))

PREAMBLE = r"""
-- Minimal Q-SYS design-time environment
function BuildProps(defs, method, hdmi, pageIndex)
  local props = {}
  for i = 1, #defs do
    local d = defs[i]
    props[d.Name] = { Value = d.Value, Type = d.Type, Choices = d.Choices,
                      Min = d.Min, Max = d.Max, IsHidden = false }
  end
  props["Control Method"].Value = method
  props["HDMI Input Count"].Value = hdmi
  props["page_index"] = { Value = pageIndex or 1 }
  return props
end
"""

METHODS = ["RS-232", "TCP/IP (Simple IP)", "HTTP (REST API)"]


# --------------------------------------------------------------------------
# Pass 1 -- design time
# --------------------------------------------------------------------------
print("\n=== Design-time: controls vs. layout ===")

for method in METHODS:
    for hdmi in (1, 4):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute(PREAMBLE)
        try:
            lua.execute(SOURCE)
        except Exception as e:
            check(False, f"{method}/{hdmi}: source loads -- {e}")
            continue

        g = lua.globals()
        prop_defs = g.GetProperties()
        props = g.BuildProps(prop_defs, method, hdmi, 1)
        props = g.RectifyProperties(props)

        ctrls = g.GetControls(props)
        names = [ctrls[i].Name for i in range(1, len(ctrls) + 1)]

        check(len(names) == len(set(names)),
              f"{method}/{hdmi}: no duplicate control names ({len(names)} controls)")

        pages = g.GetPages(props)
        page_names = [pages[i].name for i in range(1, len(pages) + 1)]
        check(page_names == ["Control", "Setup", "Debug"],
              f"{method}/{hdmi}: pages = {page_names}")

        layout_keys = set()
        for idx in range(1, len(page_names) + 1):
            p = g.BuildProps(prop_defs, method, hdmi, idx)
            layout, graphics = g.GetControlLayout(p)
            for k in layout.keys():
                layout_keys.add(k)
            check(len(list(graphics.keys())) > 0,
                  f"{method}/{hdmi}: page '{page_names[idx-1]}' has graphics")

        missing = sorted(set(names) - layout_keys)
        orphan = sorted(layout_keys - set(names))
        check(not missing, f"{method}/{hdmi}: every control is laid out (missing: {missing})")
        check(not orphan, f"{method}/{hdmi}: no layout entry without a control (orphans: {orphan})")

        pins = g.GetPins(props)
        pin_names = [pins[i].Name for i in range(1, len(pins) + 1)]
        if method == "RS-232":
            check(pin_names == ["Serial Port"] and pins[1].Domain == "serial",
                  f"{method}: serial pin declared with Domain=serial")
        else:
            check(pin_names == [], f"{method}: no serial pin")

        # Transport-conditional controls
        if method == "RS-232":
            check("BaudRate" in names and "IPAddress" not in names,
                  f"{method}: BaudRate present, IPAddress absent")
            check("PictureMute" not in names, f"{method}: PictureMute absent")
        elif method == "TCP/IP (Simple IP)":
            check("IPAddress" in names and "Password" not in names,
                  f"{method}: IPAddress present, Password absent")
            check("PictureMute" in names, f"{method}: PictureMute present")
        else:
            check("Password" in names and "PictureMute" not in names,
                  f"{method}: Password present, PictureMute absent")

        expected_hdmi = [f"InputHDMI{i}" for i in range(1, hdmi + 1)]
        check(all(n in names for n in expected_hdmi)
              and f"InputHDMI{hdmi+1}" not in names,
              f"{method}/{hdmi}: HDMI controls = {expected_hdmi}")


# --------------------------------------------------------------------------
# Pass 2 -- runtime
# --------------------------------------------------------------------------
RUNTIME_ENV = r"""
TxLog = {}
Printed = {}

function print(...)
  local parts = {}
  for i = 1, select("#", ...) do parts[#parts+1] = tostring((select(i, ...))) end
  Printed[#Printed+1] = table.concat(parts, " ")
end

System = { IsEmulating = false }

-- Timer: capture callbacks, never actually fire on their own.
Timer = {}
Timer.__index = Timer
function Timer.New()
  return setmetatable({ Running = false, EventHandler = nil }, Timer)
end
function Timer:Start(t) self.Running = true; self.Period = t end
function Timer:Stop() self.Running = false end
DeferredInit = nil
function Timer.CallAfter(fn, t) DeferredInit = fn end

-- TcpSocket
TcpSocket = { EOL = { Lf = "Lf", CrLf = "CrLf", Custom = "Custom" } }
function TcpSocket.New()
  local s = { IsConnected = false, RxQueue = {} }
  function s:Connect(ip, port) self.Host = ip; self.Port = port; self.IsConnected = true end
  function s:Disconnect() self.IsConnected = false end
  function s:Write(d) TxLog[#TxLog+1] = { Kind = "tcp", Data = d } end
  function s:ReadLine(eol) return table.remove(self.RxQueue, 1) end
  return s
end

-- SerialPorts
SerialPorts = { EOL = { Custom = "Custom", CrLf = "CrLf", Lf = "Lf" } }
SerialPorts[1] = {
  IsOpen = false,
  BufferLength = 0,
  RxBuf = "",
  Open = function(self, baud, bits, parity, stop)
    self.IsOpen = true; self.Baud = baud; self.Bits = bits; self.Parity = parity
  end,
  Close = function(self) self.IsOpen = false end,
  Write = function(self, d) TxLog[#TxLog+1] = { Kind = "serial", Data = d } end,
  Read = function(self, n) local d = self.RxBuf; self.RxBuf = ""; return d end,
}

-- HttpClient
HttpClient = {}
function HttpClient.Upload(t)
  TxLog[#TxLog+1] = { Kind = "http", Url = t.Url, Method = t.Method,
                      Data = t.Data, Psk = t.Headers["X-Auth-PSK"],
                      Handler = t.EventHandler }
end
function HttpClient.Download(t) error("Download must not be used for POST") end

package.preload["rapidjson"] = function()
  local json = {}
  function json.encode(t) return "<json>" end
  -- decode is replaced per-test with a table-returning stub
  function json.decode(s) return JsonStub end
  return json
end

Properties = {}
Controls = {}

-- Q-SYS fires a control's EventHandler on *any* value change, including writes
-- made by the script itself. Modelling that is the whole point here: it is what
-- turns a feedback write into a potential command echo / infinite loop.
EventDepth = 0

function MakeControls(defs)
  local c = {}
  for i = 1, #defs do
    local d = defs[i]
    local store = { Value = 0, String = "", Boolean = false, Position = 0,
                    Choices = {}, IsInvisible = false, EventHandler = nil,
                    _name = d.Name, _type = d.ControlType }
    local proxy
    proxy = setmetatable({}, {
      __index = function(_, k) return store[k] end,
      __newindex = function(_, k, v)
        if k == "EventHandler" or k == "Choices" or k == "IsInvisible" then
          store[k] = v
          return
        end
        local old = store[k]
        store[k] = v
        -- Keep Value/Boolean coherent the way a real Q-SYS control does.
        if k == "Value" then store.Boolean = (v ~= 0)
        elseif k == "Boolean" then store.Value = v and 1 or 0 end
        if old ~= v and store.EventHandler then
          EventDepth = EventDepth + 1
          if EventDepth > 8 then
            EventDepth = 0
            error("feedback loop: " .. tostring(store._name) .. " re-entered 8 deep")
          end
          store.EventHandler(proxy)
          EventDepth = EventDepth - 1
        end
      end
    })
    c[d.Name] = proxy
  end
  return c
end

-- nil value = a Trigger button press (Q-SYS fires the handler regardless of value)
function Press(name, value)
  local ctl = Controls[name]
  if value == nil then
    if ctl.EventHandler then ctl.EventHandler(ctl) end
  elseif type(value) == "boolean" then ctl.Boolean = value
  elseif type(value) == "number" then ctl.Value = value
  else ctl.String = value end
end

function LastTx() return TxLog[#TxLog] end
function ClearTx() TxLog = {} end

function HexOf(s)
  local o = {}
  for i = 1, #s do o[#o+1] = string.format("%02X", s:byte(i)) end
  return table.concat(o, " ")
end

-- Binary payloads must be hexed on the Lua side; raw bytes >0x7F cannot round
-- trip through lupa's UTF-8 string conversion.
function LastHex() local t = TxLog[#TxLog]; return t and HexOf(t.Data) or "" end
function TxHexAt(i) return TxLog[i] and HexOf(TxLog[i].Data) or "" end

function FeedSerial(bytes)
  local s = {}
  for i = 1, #bytes do s[i] = string.char(bytes[i]) end
  local d = table.concat(s)
  SerialPorts[1].RxBuf = d
  SerialPorts[1].BufferLength = #d
  SerialPorts[1].Data(SerialPorts[1])
end
"""


def runtime_env(method, hdmi=4):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(PREAMBLE)
    lua.execute(RUNTIME_ENV)
    lua.execute(SOURCE)  # pass 1: Controls is an empty table -> truthy!
    return lua


# NOTE: `Controls = {}` is truthy in Lua, so a single execute already runs the
# runtime block. Build the real Controls table first, then execute once.
def build(method, hdmi=4):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(PREAMBLE)
    lua.execute(RUNTIME_ENV)
    g = lua.globals()

    # Design-time pass with Controls unset
    g.Controls = None
    lua.execute(SOURCE)
    prop_defs = g.GetProperties()
    props = g.BuildProps(prop_defs, method, hdmi, 1)
    ctrls = g.GetControls(props)

    g.Controls = g.MakeControls(ctrls)
    g.Properties = lua.eval(
        '{["Control Method"]={Value=%r},["HDMI Input Count"]={Value=%d},'
        '["Model"]={Value="Generic BRAVIA"}}' % (method, hdmi))

    lua.execute(SOURCE)  # pass 2: runtime block runs
    return lua, g


print("\n=== Runtime: RS-232 ===")
lua, g = build("RS-232")
g.Controls["DebugPrint"].String = "None"
g.Controls["Connect"].Boolean = True
g.Controls["PollEnable"].Boolean = True
g.Controls["BaudRate"].String = "9600"
g.DeferredInit()  # Timer.CallAfter(Initialize, 1)

check(g.SerialPorts[1].IsOpen, "RS-232: serial port opened")
check(g.SerialPorts[1].Baud == 9600 and g.SerialPorts[1].Parity == "N",
      "RS-232: opened 9600 8-N-1")

def serial_case(label, control, value, expected):
    g.ClearTx()
    g.Press(control, value)
    got = g.LastHex()
    check(got == expected, f"RS-232 {label} = {got}  (Sony doc: {expected})")
    feed(0x70, 0x00, 0x70)  # ACK, so the next command is released onto the wire


def feed(*byte_vals):
    g.FeedSerial(lua.table_from(list(byte_vals)))


serial_case("power on",  "PowerOn",  None,  "8C 00 00 02 01 8F")
serial_case("power off", "PowerOff", None,  "8C 00 00 02 00 8E")
serial_case("HDMI 1",    "InputHDMI1", True, "8C 00 02 03 04 01 96")
serial_case("Component", "InputComponent", True, "8C 00 02 03 03 01 95")
serial_case("Composite", "InputComposite", True, "8C 00 02 03 02 01 94")
serial_case("volume up",   "VolumeUp",   None, "8C 00 05 03 00 00 94")
serial_case("volume down", "VolumeDown", None, "8C 00 05 03 00 01 95")
serial_case("mute on",  "AudioMute", True,  "8C 00 06 03 01 01 97")
serial_case("mute off", "AudioMute", False, "8C 00 06 03 01 00 96")

# Unanswered commands stay queued behind the one on the wire. Firing the purge
# timer is what a real 2s silence would do.
g.ClearTx()
g.Press("PowerOn", None)
g.Press("PowerOff", None)
g.Press("VolumeUp", None)
check(len(g.SerialPending) == 3, "RS-232: unanswered commands accumulate in the FIFO")
g.SerialPendingTimer.EventHandler()
check(len(g.SerialPending) == 0 and len(g.SerialBuffer) == 0,
      "RS-232: pending timeout purges the FIFO so it can resynchronize")

# Poll -> queries, then feed answers back
g.ClearTx()
g.Xport.Poll()
check(g.TxHexAt(1) == "83 00 00 FF FF 81",
      f"RS-232 power query = {g.TxHexAt(1)}  (doc: 83 00 00 FF FF 81)")

# Answer: 0x70 0x00 <size=2> <0x01> <checksum>
feed(0x70, 0x00, 0x02, 0x01, (0x70 + 0x00 + 0x02 + 0x01) & 0xFF)
check(g.PowerState is True, "RS-232: power query answer sets PowerState=True")
check(g.Controls["PowerToggle"].Boolean is True, "RS-232: PowerToggle reflects power on")
check(g.Controls["PowerStatusText"].String == "On", "RS-232: status text = On")

# Feedback must not echo back out as a command
g.ClearTx()
g.SetPowerFeedback(True)
check(len(g.TxLog) == 0, "RS-232: power feedback does not echo a command back out")

# Toggle now inverts the known state -> power off
g.ClearTx()
g.Press("PowerToggle", False)
check(g.LastHex() == "8C 00 00 02 00 8E",
      "RS-232: toggle against known ON state sends discrete OFF")

# A bare control ACK must not be misread as a query answer
g.ClearTx()
g.Press("PowerOn", None)          # queues a pending "power" (no data expected)
before = g.PowerState
feed(0x70, 0x00, 0x70)
check(len(g.SerialBuffer) == 0, "RS-232: 3-byte control ACK fully consumed, buffer empty")
check(g.PowerState == before, "RS-232: control ACK does not corrupt power feedback")

# Split frame across two reads
g.ClearTx()
g.SerialPendingClear()
g.Xport.Poll()
feed(0x70, 0x00)
check(len(g.SerialBuffer) == 2, "RS-232: partial frame is held in the buffer")
feed(0x02, 0x00, 0x72)
check(g.PowerState is False, "RS-232: frame split across reads reassembles (power off)")

# A garbage lead byte must be skipped without eating the good frame behind it.
g.SerialPendingClear()
g.Xport.Poll()
feed(0xAA, 0x70, 0x00, 0x02, 0x01, 0x73)
check(g.PowerState is True, "RS-232: resyncs past a garbage byte and reads the next frame")

# The display parses back-to-back packets as one malformed packet (answers
# 70 04 74 once, then drops the rest), so only one request may be on the wire
# at a time: the next packet goes out only after the previous one is answered.
g.SerialPendingClear()
g.ClearTx()
g.Xport.Poll()                    # PowerState is True -> 4 queries
check(len(g.SerialPending) == 4, "RS-232: a full poll queues all four queries")
check(len(g.TxLog) == 1 and g.TxHexAt(1) == "83 00 00 FF FF 81",
      f"RS-232: only the power query is written before any answer ({len(g.TxLog)} written)")
feed(0x70, 0x00, 0x02, 0x01, 0x73)            # power? -> on
check(len(g.TxLog) == 2 and g.TxHexAt(2) == "83 00 02 FF FF 83",
      f"RS-232: input query is written after the power answer = {g.TxHexAt(2)}")
feed(0x70, 0x00, 0x03, 0x04, 0x02, 0x79)      # input? -> HDMI 2
check(g.Controls["InputHDMI2"].Boolean is True, "RS-232: sequenced input answer applied")
check(len(g.TxLog) == 3 and g.TxHexAt(3) == "83 00 05 FF FF 86",
      f"RS-232: volume query is written after the input answer = {g.TxHexAt(3)}")
feed(0x70, 0x00, 0x02, 0x14, 0x86)            # volume? -> 20
check(g.Controls["Volume"].Value == 20, "RS-232: sequenced volume answer applied")
check(len(g.TxLog) == 4 and g.TxHexAt(4) == "83 00 06 FF FF 87",
      f"RS-232: mute query is written after the volume answer = {g.TxHexAt(4)}")
feed(0x70, 0x00, 0x02, 0x01, 0x73)            # mute? -> on
check(g.Controls["AudioMute"].Boolean is True, "RS-232: sequenced mute answer applied")
check(len(g.SerialPending) == 0 and len(g.TxLog) == 4,
      "RS-232: queue drains with nothing extra written")

# A rejected request still releases the next one.
g.ClearTx()
g.Press("PowerOn", None)
g.Press("PowerOff", None)
check(len(g.TxLog) == 1, "RS-232: second control waits behind the first")
feed(0x70, 0x04, 0x74)
check(len(g.TxLog) == 2 and g.TxHexAt(2) == "8C 00 00 02 00 8E",
      "RS-232: an error answer still releases the next queued packet")
feed(0x70, 0x00, 0x70)

# After a timeout purge, the next request goes straight out.
g.ClearTx()
g.Press("PowerOn", None)
g.Press("PowerOff", None)
g.SerialPendingTimer.EventHandler()
g.ClearTx()
g.Press("PowerOn", None)
check(len(g.TxLog) == 1 and g.LastHex() == "8C 00 00 02 01 8F",
      "RS-232: after a timeout purge the next request is written immediately")
g.SerialPendingClear()


print("\n=== Runtime: Simple IP ===")
lua, g = build("TCP/IP (Simple IP)")
g.Controls["DebugPrint"].String = "None"
g.Controls["Connect"].Boolean = True
g.Controls["PollEnable"].Boolean = True
g.Controls["IPAddress"].String = "10.0.0.50"
g.DeferredInit()

check(g.Controls["Port"].String == "20060", "Simple IP: port defaults to 20060")
check(g.SIP.IsConnected and g.SIP.Host == "10.0.0.50" and g.SIP.Port == 20060,
      "Simple IP: connected to 10.0.0.50:20060")

g.ClearTx()
g.Press("PowerOn", None)
msg = g.LastTx().Data
check(msg == "*SCPOWR0000000000000001\n",
      f"Simple IP power on = {msg!r}")
check(len(msg) == 24, f"Simple IP message is 24 bytes (got {len(msg)})")

g.ClearTx()
g.Press("InputHDMI2", True)
check(g.LastTx().Data == "*SCINPT0000000100000002\n",
      f"Simple IP HDMI2 = {g.LastTx().Data!r} (doc: type 00000001 + port 00000002)")

g.ClearTx()
g.Press("Volume", 41)
check(g.LastTx().Data == "*SCVOLU0000000000000041\n",
      f"Simple IP volume 41 = {g.LastTx().Data!r}")

g.ClearTx()
g.Press("PictureMute", True)
check(g.LastTx().Data == "*SCPMUT0000000000000001\n",
      f"Simple IP picture mute = {g.LastTx().Data!r}")

g.SipPendingTimer.EventHandler()                # drop the unanswered stale entries
check(len(g.SipPending) == 0, "Simple IP: pending timeout purges the FIFO")

# The critical case: an answer to a CONTROL POWR is all zeros and must NOT be
# read as "power is off".
g.ClearTx()
g.SetPowerFeedback(True)
g.Press("PowerOff", None)                       # queues pending POWR (control)
g.SipParse("*SAPOWR0000000000000000")
check(g.PowerState is True,
      "Simple IP: all-zero ACK to a control POWR is not misread as power-off")

# An enquiry answer with the same payload MUST be applied.
g.SipPendingClear()
g.Xport.Poll()                                  # queues POWR enquiry first
g.SipParse("*SAPOWR0000000000000000")
check(g.PowerState is False,
      "Simple IP: all-zero answer to a POWR *enquiry* is applied as power-off")

# Unsolicited notify carries a real value and bypasses the FIFO.
g.SipParse("*SNPOWR0000000000000001")
check(g.PowerState is True, "Simple IP: firePowerChange notify applies immediately")
g.SipParse("*SNINPT0000000100000003")
check(g.Controls["CurrentInput"].String == "HDMI 3",
      f"Simple IP: fireInputChange notify -> {g.Controls['CurrentInput'].String}")
check(g.Controls["InputHDMI3"].Boolean is True and g.Controls["InputHDMI1"].Boolean is False,
      "Simple IP: input notify lights exactly one select button")

g.SipParse("*SNVOLU0000000000000029")
check(g.Controls["Volume"].Value == 29, "Simple IP: volume notify updates the knob")
g.ClearTx()
g.SetVolumeFeedback(29)
check(len(g.TxLog) == 0, "Simple IP: volume feedback does not echo back out")

g.ClearTx()
g.SipParse("*SEAMUTFFFFFFFFFFFFFFFF")
check(any("error" in p for p in
          [g.Printed[i] for i in range(1, len(g.Printed) + 1)]),
      "Simple IP: FFFF... parameter is logged as an error")


print("\n=== Runtime: REST API ===")
lua, g = build("HTTP (REST API)")
g.Controls["DebugPrint"].String = "None"
g.Controls["Connect"].Boolean = True
g.Controls["PollEnable"].Boolean = True
g.Controls["IPAddress"].String = "10.0.0.60"
g.Controls["Password"].String = "1234"
g.DeferredInit()

check(g.Controls["Port"].String == "80", "REST: port defaults to 80")
first = g.TxLog[1]
check(first.Kind == "http" and first.Method == "POST",
      "REST: uses HttpClient.Upload with Method=POST (Download cannot carry a body)")
check(first.Url == "http://10.0.0.60:80/sony/system",
      f"REST: system service URL = {first.Url}")
check(first.Psk == "1234", "REST: X-Auth-PSK header carries the PSK")
check('"params":[]' in first.Data,
      f"REST: empty params render as [] not {{}} -- body = {first.Data}")

g.ClearTx()
g.Press("PowerOn", None)
check('"method":"setPowerStatus"' in g.LastTx().Data
      and '"status":"active"' in g.LastTx().Data
      and '"version":"1.0"' in g.LastTx().Data,
      f"REST power on body = {g.LastTx().Data}")

g.ClearTx()
g.Press("InputHDMI2", True)
check(g.LastTx().Url.endswith("/sony/avContent")
      and '"uri":"extInput:hdmi?port=2"' in g.LastTx().Data,
      f"REST HDMI2 = {g.LastTx().Data}")

g.ClearTx()
g.Press("Volume", 25)
check(g.LastTx().Url.endswith("/sony/audio")
      and '"volume":"25"' in g.LastTx().Data
      and '"version":"1.2"' in g.LastTx().Data,
      f"REST volume = {g.LastTx().Data}")

g.ClearTx()
g.Press("AudioMute", True)
check('"method":"setAudioMute"' in g.LastTx().Data
      and '"status":true' in g.LastTx().Data,
      f"REST mute = {g.LastTx().Data}")

# Response handling with a stubbed rapidjson.decode
g.ClearTx()
g.Xport.Poll()
handler = g.TxLog[1].Handler
g.JsonStub = lua.eval('{ result = { { status = "active" } }, id = 1 }')
handler(None, 200, '{"result":[{"status":"active"}],"id":1}', None, None)
check(g.PowerState is True, "REST: getPowerStatus result -> PowerState=True")

g.JsonStub = lua.eval(
    '{ result = { { { target = "speaker", volume = 33, mute = false } } }, id = 2 }')
g.RestResponse("volume?", 200, "{}", None)
check(g.Controls["Volume"].Value == 33, "REST: getVolumeInformation -> volume 33")
check(g.Controls["AudioMute"].Boolean is False, "REST: getVolumeInformation -> mute false")

g.JsonStub = lua.eval('{ result = { { uri = "extInput:hdmi?port=4" } }, id = 3 }')
g.RestResponse("input?", 200, "{}", None)
check(g.Controls["CurrentInput"].String == "HDMI 4",
      f"REST: getPlayingContentInfo -> {g.Controls['CurrentInput'].String}")

g.JsonStub = lua.eval('{ error = { 403, "Forbidden" }, id = 4 }')
g.RestResponse("power?", 200, "{}", None)
check(g.Controls["Status"].Value == 1, "REST: JSON-RPC error sets Compromised status")

g.Controls["Status"].Value = 0
g.RestResponse("power?", 404, "", "Not Found")
check(g.Controls["Status"].Value == 2, "REST: HTTP 404 sets Fault status")


print("\n=== Disconnected behavior ===")
lua, g = build("TCP/IP (Simple IP)")
g.Controls["DebugPrint"].String = "None"
g.Controls["Connect"].Boolean = False
g.DeferredInit()
check(g.Controls["Status"].Value == 3, "Disconnected: status = NotPresent")
g.ClearTx()
g.Press("PowerOn", None)
check(len(g.TxLog) == 0, "Disconnected: commands are not sent")


print("\n" + "=" * 60)
if failures:
    print(f"{len(failures)} FAILURE(S):")
    for f in failures:
        print("  - " + f)
    sys.exit(1)
print("All checks passed.")
