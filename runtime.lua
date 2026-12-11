--[[ Description
  Sony BRAVIA Professional Display control.

  One control surface, three interchangeable transports selected by the
  "Control Method" property:

    RS-232              binary packet protocol, 9600 8-N-1 on a wired serial pin
    TCP/IP (Simple IP)  fixed 24-byte ASCII messages on TCP 20060
    HTTP (REST API)     JSON-RPC over HTTP POST to /sony/<service>

  Each transport implements the same Xport interface (Start, Stop, Power, Input,
  Volume, VolumeStep, Mute, PictureMute, Poll, Raw) so the event handlers and
  feedback logic below are transport-agnostic.

  Answer correlation: neither the serial protocol nor Simple IP echoes enough
  information to identify which request an answer belongs to -- a serial ACK is
  bare (0x70 0x00 0x70), and a Simple IP answer to a *control* POWR is
  "0000000000000000", which is byte-identical to an enquiry answer meaning
  "power off". Both transports are therefore driven through a FIFO of pending
  requests, and a value is only applied to feedback when the FIFO says the
  matching request was an enquiry.
]]

rapidjson = require("rapidjson")

--------------------
-- Variables -------
--------------------

ControlMethod = Properties["Control Method"].Value
HdmiCount     = Properties["HDMI Input Count"].Value

IsSerial   = (ControlMethod == "RS-232")
IsSimpleIP = (ControlMethod == "TCP/IP (Simple IP)")
IsRest     = (ControlMethod == "HTTP (REST API)")

-- Known device state. nil means "not yet learned". These double as echo
-- suppression: an EventHandler that finds the control already matches the known
-- state is a feedback write, not a user press, and sends nothing.
PowerState       = nil
VolumeState      = nil
MuteState        = nil
PictureMuteState = nil
CurrentInputCtl  = nil

DebugLevels   = { ["None"] = 0, ["Tx/Rx"] = 1, ["All"] = 2 }
DebugChoices  = { "None", "Tx/Rx", "All" }
BaudChoices   = { "9600", "19200", "38400", "115200" }

StatusOK, StatusCompromised, StatusFault, StatusNotPresent, StatusMissing, StatusInitializing = 0, 1, 2, 3, 4, 5

RxLogLines    = {}
MaxRxLogLines = 14

DefaultPort = IsSimpleIP and "20060" or "80"

-- Input map. One entry per select button; each carries the encoding for all
-- three transports so feedback from any of them can find the same entry.
InputDefs = {}
for i = 1, HdmiCount do
  table.insert(InputDefs, {
    Ctl = "InputHDMI" .. i,
    Label = "HDMI " .. i,
    SerialType = 0x04, SerialPort = i,
    SipType = 1, SipPort = i,
    RestUri = "extInput:hdmi?port=" .. i
  })
end
table.insert(InputDefs, {
  Ctl = "InputComposite", Label = "Composite",
  SerialType = 0x02, SerialPort = 1,
  SipType = 3, SipPort = 1,
  RestUri = "extInput:composite?port=1"
})
table.insert(InputDefs, {
  Ctl = "InputComponent", Label = "Component",
  SerialType = 0x03, SerialPort = 1,
  SipType = 4, SipPort = 1,
  RestUri = "extInput:component?port=1"
})

Xport = nil  -- assigned in Initialize()

-- End Variables ---

--------------------
-- Functions -------
--------------------

------------ Logging ------------

function DebugLevel()
  local ctl = Controls["DebugPrint"]
  return DebugLevels[ctl and ctl.String or ""] or 1
end

function LogTx(msg)
  if DebugLevel() >= 1 then print("TX: " .. msg) end
end

function LogRx(msg)
  if DebugLevel() >= 1 then print("RX: " .. msg) end
  AppendRxLog(msg)
end

function LogInfo(msg)
  if DebugLevel() >= 2 then print(msg) end
end

-- Errors always print, regardless of debug level.
function LogErr(msg)
  print("ERROR: " .. msg)
end

function AppendRxLog(msg)
  table.insert(RxLogLines, msg)
  while #RxLogLines > MaxRxLogLines do
    table.remove(RxLogLines, 1)
  end
  Controls["RxLog"].String = table.concat(RxLogLines, "\n")
end

function SetStatus(code, msg)
  Controls["Status"].Value = code
  Controls["Status"].String = msg
end

------------ Byte helpers ------------

function BytesToHex(str)
  local out = {}
  for i = 1, #str do
    table.insert(out, string.format("%02X", str:byte(i)))
  end
  return table.concat(out, " ")
end

function HexStringToBytes(str)
  local bytes = {}
  for hex in str:gmatch("%x%x") do
    table.insert(bytes, tonumber(hex, 16))
  end
  return bytes
end

------------ Feedback setters ------------
-- Each sets the known-state variable *before* writing the control, so the
-- control's EventHandler sees a match and suppresses the outbound echo.

function SetPowerFeedback(on)
  PowerState = on
  Controls["PowerStatus"].Boolean = on
  Controls["PowerToggle"].Boolean = on
  Controls["PowerStatusText"].String = on and "On" or "Standby"
end

function SetVolumeFeedback(vol)
  if vol == nil then return end
  VolumeState = math.floor(vol)
  Controls["Volume"].Value = VolumeState
end

function SetMuteFeedback(muted)
  MuteState = muted
  Controls["AudioMute"].Boolean = muted
end

function SetPictureMuteFeedback(muted)
  if not Controls["PictureMute"] then return end
  PictureMuteState = muted
  Controls["PictureMute"].Boolean = muted
end

function SetInputFeedback(def)
  CurrentInputCtl = def and def.Ctl or nil
  for _, d in ipairs(InputDefs) do
    Controls[d.Ctl].Boolean = (def ~= nil and d.Ctl == def.Ctl)
  end
  Controls["CurrentInput"].String = def and def.Label or "Unknown"
end

-- Resolve a device-reported input back to an InputDefs entry.
function FindInput(key, a, b)
  for _, d in ipairs(InputDefs) do
    if key == "Serial" and d.SerialType == a and d.SerialPort == b then return d end
    if key == "Sip" and d.SipType == a and d.SipPort == b then return d end
    if key == "Rest" and d.RestUri == a then return d end
  end
  return nil
end

function ClearFeedback()
  PowerState, VolumeState, MuteState, PictureMuteState = nil, nil, nil, nil
  SetInputFeedback(nil)
  Controls["PowerStatusText"].String = "Unknown"
end

------------ Heartbeat ------------

HeartbeatTimer = Timer.New()

HeartbeatTimer.EventHandler = function()
  LogErr("Lost communication with display -- no valid response within the heartbeat window")
  SetStatus(StatusFault, "No response from display")
  ClearFeedback()
  if Controls["Connect"].Boolean then Initialize() end
end

function HeartbeatWindow()
  return math.max(15, PollSeconds() * 3)
end

function ResetHeartbeat()
  HeartbeatTimer:Stop()
  if Controls["Connect"].Boolean and Controls["PollEnable"].Boolean then
    HeartbeatTimer:Start(HeartbeatWindow())
  end
end

function PollSeconds()
  local v = math.floor(Controls["PollInterval"].Value)
  if v < 1 then v = 5 end
  return v
end

--------------------------------------------------------------------
-- Transport: RS-232
--------------------------------------------------------------------

SerialBuffer  = ""

-- Outbound queue. Only SerialPending[1] is ever on the wire: the display parses
-- back-to-back packets as one malformed packet (answers 70 04 74 once and drops
-- the rest), so each packet waits for the previous one's answer. Entries carry
-- their bytes (Raw) so the next one can be written when an answer pops the head.
SerialPending = {}

-- Answers are matched to requests positionally, so a single dropped answer would
-- desynchronize the queue for good. If the packet on the wire is unanswered after
-- this many seconds, the whole queue is discarded and resynchronizes on the next poll.
PendingTimeout = 2

SerialPendingTimer = Timer.New()
SerialPendingTimer.EventHandler = function()
  if #SerialPending > 0 then
    LogErr("no serial answer within " .. PendingTimeout .. "s; discarding " ..
           #SerialPending .. " pending request(s)")
    SerialPendingClear()
    SerialBuffer = ""
  end
end

-- Writes the head of the queue and arms the answer timeout. A head that cannot
-- be written is dropped so it cannot stall the requests behind it.
function SerialTransmitHead()
  SerialPendingTimer:Stop()
  while #SerialPending > 0 do
    local entry = SerialPending[1]
    LogTx(entry.Tag .. "  " .. BytesToHex(entry.Raw))
    local ok, err = pcall(function() SerialPort:Write(entry.Raw) end)
    if ok then
      SerialPendingTimer:Start(PendingTimeout)
      return
    end
    LogErr("serial write failed: " .. tostring(err))
    table.remove(SerialPending, 1)
  end
end

function SerialPendingPush(entry)
  table.insert(SerialPending, entry)
  if #SerialPending == 1 then SerialTransmitHead() end
end

-- Removes the answered head and puts the next queued packet on the wire.
function SerialPendingPop()
  local entry = table.remove(SerialPending, 1)
  SerialTransmitHead()
  return entry
end

function SerialPendingClear()
  SerialPending = {}
  SerialPendingTimer:Stop()
end

function SerialChecksum(bytes)
  local sum = 0
  for _, b in ipairs(bytes) do sum = sum + b end
  return sum % 256
end

function SerialPack(bytes)
  local chars = {}
  for i, b in ipairs(bytes) do chars[i] = string.char(b) end
  return table.concat(chars)
end

-- tag identifies what the answer will mean; expectsData is true for queries,
-- which return Header/Status/Size/Data.../Checksum instead of a bare 3-byte ACK.
function SerialSend(bytes, tag, expectsData)
  if not SerialPort then
    LogErr("no serial pin wired to this plugin")
    return
  end
  if not SerialPort.IsOpen then
    LogErr("serial port is not open; dropping " .. tag)
    return
  end
  SerialPendingPush({ Tag = tag, Data = expectsData == true, Raw = SerialPack(bytes) })
end

function SerialControl(fn, data, tag)
  local pkt = { 0x8C, 0x00, fn, #data + 1 }
  for _, b in ipairs(data) do table.insert(pkt, b) end
  table.insert(pkt, SerialChecksum(pkt))
  SerialSend(pkt, tag, false)
end

function SerialQuery(fn, tag)
  local pkt = { 0x83, 0x00, fn, 0xFF, 0xFF }
  table.insert(pkt, SerialChecksum(pkt))
  SerialSend(pkt, tag, true)
end

SerialStatusText = {
  [0x00] = "Completed",
  [0x01] = "Upper limit exceeded",
  [0x02] = "Lower limit exceeded",
  [0x03] = "Command cancelled",
  [0x04] = "Parse error / bad checksum"
}

function SerialParse()
  while #SerialBuffer > 0 do
    if SerialBuffer:byte(1) ~= 0x70 then
      LogErr(string.format("serial resync, discarding 0x%02X", SerialBuffer:byte(1)))
      SerialBuffer = SerialBuffer:sub(2)
    else
      if #SerialBuffer < 3 then return end
      local status  = SerialBuffer:byte(2)
      local pending = SerialPending[1]
      -- Only a successful answer to a query carries a size byte and payload.
      local hasData = (status == 0x00) and pending ~= nil and pending.Data
      local frameLen = 3
      if hasData then frameLen = 3 + SerialBuffer:byte(3) end
      if #SerialBuffer < frameLen then return end

      local frame = SerialBuffer:sub(1, frameLen)
      SerialBuffer = SerialBuffer:sub(frameLen + 1)
      SerialPendingPop()
      SerialHandleFrame(frame, status, hasData, pending)
    end
  end
end

function SerialHandleFrame(frame, status, hasData, pending)
  LogRx(BytesToHex(frame))
  local n = #frame
  local sum = 0
  for i = 1, n - 1 do sum = sum + frame:byte(i) end
  if sum % 256 ~= frame:byte(n) then
    LogErr("serial checksum mismatch on " .. BytesToHex(frame))
    return
  end

  ResetHeartbeat()
  SetStatus(StatusOK, "Connected (RS-232)")

  local tag = pending and pending.Tag or "?"
  if status ~= 0x00 then
    LogErr("display rejected " .. tag .. ": " .. (SerialStatusText[status] or string.format("0x%02X", status)))
    return
  end
  if not hasData then return end

  local d = {}
  for i = 4, n - 1 do table.insert(d, frame:byte(i)) end

  if tag == "power?" then
    SetPowerFeedback(d[1] == 0x01)
  elseif tag == "input?" then
    SetInputFeedback(FindInput("Serial", d[1], d[2]))
  elseif tag == "volume?" then
    SetVolumeFeedback(d[1])
  elseif tag == "mute?" then
    SetMuteFeedback(d[1] == 0x01)
  else
    LogInfo("serial data for " .. tag .. ": " .. BytesToHex(frame))
  end
end

SerialTransport = {
  Start = function()
    if System.IsEmulating then
      SetStatus(StatusCompromised, "Serial is unavailable in emulation")
      LogErr("serial ports do not function in Q-SYS Designer emulation")
      return
    end
    if not SerialPort then
      SetStatus(StatusMissing, "No serial pin wired")
      LogErr("no serial pin -- wire the plugin's Serial Port pin to a Core serial port")
      return
    end
    SerialBuffer = ""
    SerialPendingClear()
    local baud = tonumber(Controls["BaudRate"].String) or 9600
    SetStatus(StatusInitializing, "Opening serial port at " .. baud .. " 8-N-1")
    local ok, err = pcall(function() SerialPort:Open(baud, 8, "N", 1) end)
    if not ok then
      LogErr("could not open serial port: " .. tostring(err))
      SetStatus(StatusFault, "Serial port open failed")
    end
  end,

  Stop = function()
    SerialPendingClear()
    SerialBuffer = ""
    if SerialPort and SerialPort.IsOpen then
      pcall(function() SerialPort:Close() end)
    end
  end,

  Power = function(on) SerialControl(0x00, { on and 0x01 or 0x00 }, "power") end,
  Input = function(def) SerialControl(0x02, { def.SerialType, def.SerialPort }, "input") end,
  Volume = function(v) SerialControl(0x05, { 0x01, math.floor(v) }, "volume") end,
  -- Byte0 0x00 selects up/down mode; Byte1 0x00 = up, 0x01 = down.
  VolumeStep = function(dir) SerialControl(0x05, { 0x00, dir > 0 and 0x00 or 0x01 }, "volumestep") end,
  Mute = function(on) SerialControl(0x06, { 0x01, on and 0x01 or 0x00 }, "mute") end,

  PictureMute = function()
    LogErr("Picture Mute is not in the Sony RS-232 command set")
  end,

  Poll = function()
    SerialQuery(0x00, "power?")
    if PowerState then
      SerialQuery(0x02, "input?")
      SerialQuery(0x05, "volume?")
      SerialQuery(0x06, "mute?")
    end
  end,

  Raw = function(str)
    local bytes = HexStringToBytes(str)
    if #bytes == 0 then
      LogErr("raw serial command must be hex bytes, e.g. 8C 00 00 02 01 8F")
      return
    end
    SerialSend(bytes, "raw", bytes[1] == 0x83)
  end
}

--------------------------------------------------------------------
-- Transport: Simple IP Control (TCP 20060)
--------------------------------------------------------------------

SipPending = {}
SIP_ENQ = "################"

-- Same positional-matching hazard as serial; see PendingTimeout above.
SipPendingTimer = Timer.New()
SipPendingTimer.EventHandler = function()
  if #SipPending > 0 then
    LogErr("no Simple IP answer within " .. PendingTimeout .. "s; discarding " ..
           #SipPending .. " pending request(s)")
    SipPendingClear()
  end
end

function SipPendingPush(entry)
  table.insert(SipPending, entry)
  SipPendingTimer:Stop()
  SipPendingTimer:Start(PendingTimeout)
end

function SipPendingPop()
  local entry = table.remove(SipPending, 1)
  SipPendingTimer:Stop()
  if #SipPending > 0 then SipPendingTimer:Start(PendingTimeout) end
  return entry
end

function SipPendingClear()
  SipPending = {}
  SipPendingTimer:Stop()
end

function SipPad(n)
  return string.format("%016d", math.floor(n))
end

function SipSend(mtype, cmd, param)
  if not SIP.IsConnected then
    LogErr("Simple IP socket is not connected; dropping " .. cmd)
    return
  end
  local msg = "*S" .. mtype .. cmd .. param
  LogTx(msg)
  SIP:Write(msg .. "\n")
  SipPendingPush({ Cmd = cmd, Enquiry = (mtype == "E") })
end

function SipControl(cmd, param) SipSend("C", cmd, param) end
function SipEnquire(cmd) SipSend("E", cmd, SIP_ENQ) end

-- Applies a value carried by an enquiry answer or an unsolicited notify.
function SipApply(cmd, param)
  if cmd == "POWR" then
    SetPowerFeedback(tonumber(param) == 1)
  elseif cmd == "VOLU" then
    SetVolumeFeedback(tonumber(param))
  elseif cmd == "AMUT" then
    SetMuteFeedback(tonumber(param) == 1)
  elseif cmd == "PMUT" then
    SetPictureMuteFeedback(tonumber(param) == 1)
  elseif cmd == "INPT" then
    SetInputFeedback(FindInput("Sip", tonumber(param:sub(1, 8)), tonumber(param:sub(9, 16))))
  else
    LogInfo("unhandled Simple IP command " .. cmd .. " = " .. param)
  end
end

function SipParse(line)
  line = line:gsub("[\r\n]", "")
  if line == "" then return end
  LogRx(line)

  if line:sub(1, 2) ~= "*S" or #line < 23 then
    LogErr("malformed Simple IP message: " .. line)
    return
  end

  local mtype = line:sub(3, 3)
  local cmd   = line:sub(4, 7)
  local param = line:sub(8, 23)

  ResetHeartbeat()
  SetStatus(StatusOK, "Connected (Simple IP)")

  if param == "FFFFFFFFFFFFFFFF" then
    LogErr(cmd .. " returned an error")
    if mtype == "A" then SipPendingPop() end
    return
  end
  if param == "NNNNNNNNNNNNNNNN" then
    LogErr(cmd .. " is not supported by this display")
    if mtype == "A" then SipPendingPop() end
    return
  end

  if mtype == "N" then
    -- Notifies always carry a real value and are never in the pending FIFO.
    SipApply(cmd, param)
  elseif mtype == "A" then
    local pending = SipPendingPop()
    if pending == nil then
      LogErr("unsolicited Simple IP answer for " .. cmd)
      return
    end
    if pending.Cmd ~= cmd then
      LogErr("Simple IP answer out of order: expected " .. pending.Cmd .. ", got " .. cmd)
      SipPendingClear()
      return
    end
    -- An answer to a control message is an all-zero ack, which for POWR/AMUT is
    -- indistinguishable from a real "off" value. Only enquiries carry values.
    if pending.Enquiry then SipApply(cmd, param) end
  end
end

SIP = TcpSocket.New()
SIP.ReadTimeout = 0
SIP.WriteTimeout = 0
SIP.ReconnectTimeout = 5

SIP.Connected = function()
  LogInfo("Simple IP socket connected")
  SipPendingClear()
  SetStatus(StatusOK, "Connected (Simple IP)")
  Xport.Poll()
end

SIP.Reconnect = function()
  LogInfo("Simple IP socket reconnecting")
  SetStatus(StatusInitializing, "Reconnecting")
end

SIP.Data = function()
  local line = SIP:ReadLine(TcpSocket.EOL.Lf)
  while line do
    SipParse(line)
    line = SIP:ReadLine(TcpSocket.EOL.Lf)
  end
end

SIP.Closed = function()
  LogInfo("Simple IP socket closed")
  SipPendingClear()
  SetStatus(StatusNotPresent, "Socket closed")
  ClearFeedback()
end

SIP.Error = function(sock, err)
  LogErr("Simple IP socket error: " .. tostring(err))
  SipPendingClear()
  SetStatus(StatusFault, "Socket error: " .. tostring(err))
end

SIP.Timeout = function()
  LogErr("Simple IP socket timeout")
end

SimpleIPTransport = {
  Start = function()
    local ip = Controls["IPAddress"].String
    if ip == "" then
      SetStatus(StatusMissing, "No IP address configured")
      LogErr("set an IP address on the Setup page")
      return
    end
    local port = tonumber(Controls["Port"].String) or 20060
    SipPendingClear()
    SetStatus(StatusInitializing, "Connecting to " .. ip .. ":" .. port)
    LogInfo("connecting to " .. ip .. ":" .. port)
    SIP:Connect(ip, port)
  end,

  Stop = function()
    SipPendingClear()
    SIP:Disconnect()
  end,

  Power = function(on) SipControl("POWR", SipPad(on and 1 or 0)) end,
  Input = function(def) SipControl("INPT", string.format("%08d%08d", def.SipType, def.SipPort)) end,
  Volume = function(v) SipControl("VOLU", SipPad(v)) end,

  -- Simple IP has no relative volume command; step from the last known value.
  VolumeStep = function(dir)
    local base = VolumeState or 0
    local target = math.min(100, math.max(0, base + dir))
    SipControl("VOLU", SipPad(target))
  end,

  Mute = function(on) SipControl("AMUT", SipPad(on and 1 or 0)) end,
  PictureMute = function(on) SipControl("PMUT", SipPad(on and 1 or 0)) end,

  Poll = function()
    SipEnquire("POWR")
    if PowerState then
      SipEnquire("INPT")
      SipEnquire("VOLU")
      SipEnquire("AMUT")
      SipEnquire("PMUT")
    end
  end,

  Raw = function(str)
    local msg = str:gsub("[\r\n]", "")
    if msg:sub(1, 2) ~= "*S" or #msg < 23 then
      LogErr("raw Simple IP command must be a 23-character message, e.g. *SEPOWR################")
      return
    end
    SipSend(msg:sub(3, 3), msg:sub(4, 7), msg:sub(8, 23))
  end
}

--------------------------------------------------------------------
-- Transport: REST API (JSON-RPC over HTTP POST)
--------------------------------------------------------------------

RestId = 0

-- params is pre-rendered JSON so an empty list stays "[]". rapidjson encodes an
-- empty Lua table as "{}", which the display rejects.
function RestPost(service, method, version, paramsJson, tag)
  local ip = Controls["IPAddress"].String
  if ip == "" then
    LogErr("set an IP address on the Setup page")
    return
  end
  local port = tonumber(Controls["Port"].String) or 80
  local url = string.format("http://%s:%d/sony/%s", ip, port, service)

  RestId = (RestId % 2147483646) + 1
  local body = string.format('{"method":"%s","id":%d,"params":%s,"version":"%s"}',
                             method, RestId, paramsJson, version)
  LogTx(url .. "  " .. body)

  HttpClient.Upload({
    Url = url,
    Method = "POST",
    Headers = {
      ["Content-Type"] = "application/json",
      ["X-Auth-PSK"] = Controls["Password"].String
    },
    Data = body,
    Timeout = 10,
    EventHandler = function(tbl, code, data, err, headers)
      RestResponse(tag, code, data, err)
    end
  })
end

function RestResponse(tag, code, data, err)
  if code ~= 200 then
    LogErr(string.format("HTTP %s on %s: %s", tostring(code), tag, tostring(err)))
    SetStatus(StatusFault, "HTTP " .. tostring(code))
    return
  end
  LogRx(tostring(data))

  local ok, resp = pcall(rapidjson.decode, data)
  if not ok or type(resp) ~= "table" then
    LogErr("could not decode JSON response: " .. tostring(data))
    return
  end
  if resp.error ~= nil then
    LogErr("API error on " .. tag .. ": " .. rapidjson.encode(resp.error))
    SetStatus(StatusCompromised, "API error on " .. tag)
    return
  end

  ResetHeartbeat()
  SetStatus(StatusOK, "Connected (REST API)")

  local result = resp.result
  if type(result) ~= "table" then return end

  if tag == "power?" then
    local r = result[1]
    if type(r) == "table" then SetPowerFeedback(r.status == "active") end

  elseif tag == "volume?" then
    -- result[1] is an array of per-target volume objects.
    local list = result[1]
    if type(list) == "table" then
      local chosen = nil
      for _, entry in ipairs(list) do
        if type(entry) == "table" and (chosen == nil or entry.target == "speaker") then
          chosen = entry
        end
      end
      if chosen then
        SetVolumeFeedback(tonumber(chosen.volume))
        if chosen.mute ~= nil then SetMuteFeedback(chosen.mute == true) end
      end
    end

  elseif tag == "input?" then
    local r = result[1]
    if type(r) == "table" and r.uri then
      SetInputFeedback(FindInput("Rest", r.uri))
    end
  end
end

RestTransport = {
  Start = function()
    local ip = Controls["IPAddress"].String
    if ip == "" then
      SetStatus(StatusMissing, "No IP address configured")
      LogErr("set an IP address on the Setup page")
      return
    end
    -- HTTP is stateless; "connected" simply means polling is allowed to run.
    SetStatus(StatusInitializing, "Querying " .. ip)
    RestTransport.Poll()
  end,

  Stop = function() end,

  Power = function(on)
    RestPost("system", "setPowerStatus", "1.0",
             string.format('[{"status":"%s"}]', on and "active" or "standby"), "power")
  end,

  Input = function(def)
    RestPost("avContent", "setPlayContent", "1.0",
             string.format('[{"uri":"%s"}]', def.RestUri), "input")
  end,

  Volume = function(v)
    RestPost("audio", "setAudioVolume", "1.2",
             string.format('[{"volume":"%d","target":"speaker","ui":"on"}]', math.floor(v)), "volume")
  end,

  -- The REST API accepts a signed relative value as the volume string.
  VolumeStep = function(dir)
    RestPost("audio", "setAudioVolume", "1.2",
             string.format('[{"volume":"%s1","target":"speaker","ui":"on"}]', dir > 0 and "+" or "-"),
             "volumestep")
  end,

  Mute = function(on)
    RestPost("audio", "setAudioMute", "1.0",
             string.format('[{"status":%s}]', on and "true" or "false"), "mute")
  end,

  PictureMute = function()
    LogErr("Picture Mute is not in the published Sony REST API reference")
  end,

  Poll = function()
    RestPost("system", "getPowerStatus", "1.0", "[]", "power?")
    if PowerState then
      RestPost("audio", "getVolumeInformation", "1.0", "[]", "volume?")
      RestPost("avContent", "getPlayingContentInfo", "1.0", "[]", "input?")
    end
  end,

  Raw = function(str)
    local service, method, version, params = str:match("^%s*([^|]+)|([^|]+)|([^|]+)|(.+)%s*$")
    if not service then
      LogErr("raw REST command format is service|method|version|paramsJSON, e.g. system|getPowerStatus|1.0|[]")
      return
    end
    RestPost(service, method, version, params, "raw")
  end
}

--------------------------------------------------------------------
-- Polling
--------------------------------------------------------------------

PollTimer = Timer.New()

PollTimer.EventHandler = function()
  if Controls["Connect"].Boolean and Controls["PollEnable"].Boolean and Xport then
    Xport.Poll()
  end
end

--------------------------------------------------------------------
-- Initialization
--------------------------------------------------------------------

function ApplyControlDefaults()
  if Controls["Port"] and Controls["Port"].String == "" then
    Controls["Port"].String = DefaultPort
  end
  if Controls["BaudRate"] then
    Controls["BaudRate"].Choices = BaudChoices
    if Controls["BaudRate"].String == "" then Controls["BaudRate"].String = "9600" end
  end
  Controls["DebugPrint"].Choices = DebugChoices
  if Controls["DebugPrint"].String == "" then Controls["DebugPrint"].String = "Tx/Rx" end
  if Controls["PollInterval"].Value < 1 then Controls["PollInterval"].Value = 5 end
end

function Initialize()
  LogInfo("initializing -- control method: " .. ControlMethod)

  PollTimer:Stop()
  HeartbeatTimer:Stop()
  if Xport then Xport.Stop() end

  ApplyControlDefaults()
  ClearFeedback()

  if IsSerial then
    Xport = SerialTransport
  elseif IsSimpleIP then
    Xport = SimpleIPTransport
  else
    Xport = RestTransport
  end

  if not Controls["Connect"].Boolean then
    SetStatus(StatusNotPresent, "Disconnected")
    Controls["PowerStatus"].Boolean = false
    Controls["PowerToggle"].Boolean = false
    return
  end

  Xport.Start()

  if Controls["PollEnable"].Boolean then
    PollTimer:Start(PollSeconds())
    ResetHeartbeat()
  end
end

-- End Functions ---

--------------------
-- EventHandlers ---
--------------------

Controls["Connect"].EventHandler = function()
  Initialize()
end

Controls["PollEnable"].EventHandler = function(ctl)
  if ctl.Boolean then
    PollTimer:Start(PollSeconds())
    ResetHeartbeat()
    if Controls["Connect"].Boolean and Xport then Xport.Poll() end
  else
    PollTimer:Stop()
    HeartbeatTimer:Stop()
  end
end

Controls["PollInterval"].EventHandler = function()
  if Controls["PollEnable"].Boolean then
    PollTimer:Stop()
    PollTimer:Start(PollSeconds())
    ResetHeartbeat()
  end
end

------------ Power ------------

Controls["PowerOn"].EventHandler = function()
  if Xport then Xport.Power(true) end
end

Controls["PowerOff"].EventHandler = function()
  if Xport then Xport.Power(false) end
end

-- The Sony RS-232 and REST command sets have no discrete power-toggle command,
-- so the toggle always resolves to a discrete on/off against the last known
-- state. Matching PowerState means this write came from SetPowerFeedback, not a
-- user press, so nothing is sent.
Controls["PowerToggle"].EventHandler = function(ctl)
  if PowerState ~= nil and ctl.Boolean == PowerState then return end
  if Xport then Xport.Power(ctl.Boolean) end
end

------------ Inputs ------------

for _, def in ipairs(InputDefs) do
  local d = def
  Controls[d.Ctl].EventHandler = function(ctl)
    if not ctl.Boolean then
      -- Inputs behave as a radio group: deselecting the active input is not a
      -- meaningful action, so put the button back.
      if CurrentInputCtl == d.Ctl then ctl.Boolean = true end
      return
    end
    if CurrentInputCtl == d.Ctl then return end
    if Xport then Xport.Input(d) end
  end
end

------------ Audio / picture ------------

Controls["Volume"].EventHandler = function(ctl)
  local v = math.floor(ctl.Value + 0.5)
  if v == VolumeState then return end
  VolumeState = v
  if Xport then Xport.Volume(v) end
end

Controls["VolumeUp"].EventHandler = function()
  if Xport then Xport.VolumeStep(1) end
end

Controls["VolumeDown"].EventHandler = function()
  if Xport then Xport.VolumeStep(-1) end
end

Controls["AudioMute"].EventHandler = function(ctl)
  if ctl.Boolean == MuteState then return end
  if Xport then Xport.Mute(ctl.Boolean) end
end

if Controls["PictureMute"] then
  Controls["PictureMute"].EventHandler = function(ctl)
    if ctl.Boolean == PictureMuteState then return end
    if Xport then Xport.PictureMute(ctl.Boolean) end
  end
end

------------ Debug ------------

Controls["SendCommand"].EventHandler = function()
  local cmd = Controls["TxCommand"].String
  if cmd == "" then
    LogErr("nothing to send -- enter a command first")
    return
  end
  if Xport then Xport.Raw(cmd) end
end

Controls["DebugPrint"].EventHandler = function(ctl)
  print("Debug print level set to " .. ctl.String)
end

--End Eventhandlers-

-- Initialize --

-- Serial ports must not be locals (garbage collection) and must not be opened
-- immediately -- Sony recommends letting the port settle for a second first.
if IsSerial then
  SerialPort = SerialPorts[1]
  if SerialPort then
    SerialPort.Data = function(port)
      SerialBuffer = SerialBuffer .. port:Read(port.BufferLength)
      SerialParse()
    end
    SerialPort.Connected = function()
      -- Fires regardless of whether a display is actually attached, so this is
      -- deliberately not treated as an OK status. The poll response is.
      LogInfo("serial port opened")
    end
    SerialPort.Closed = function()
      LogInfo("serial port closed")
      SetStatus(StatusNotPresent, "Serial port closed")
    end
    SerialPort.Error = function(port, err)
      LogErr("serial port error: " .. tostring(err))
      SetStatus(StatusFault, "Serial error: " .. tostring(err))
    end
    SerialPort.Timeout = function(port, err)
      LogErr("serial port timeout: " .. tostring(err))
    end
  end
end

Timer.CallAfter(Initialize, 1)
