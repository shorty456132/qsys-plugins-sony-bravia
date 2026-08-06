--[[ Sony Bravia TV - Runtime

  The "Connection Method" property picks one of two transports. Both expose the
  same Driver interface (Open/Close/Power/Volume/Mute/SelectInput/Ircc/Poll) so the
  control event handlers below never care which one is in use.

  TCP/IP - Simple IP Control, ASCII, default port 20060
           *S<type><FUNC><16-char param>\n   type: C=command E=enquiry A=answer N=notify

  RS-232 - Serial Control, binary, 9600 8N1, no flow control
           Control : 0x8C 0x00 <func> <len>  <data...> <checksum>
           Enquiry : 0x83 0x00 <func> 0xFF 0xFF        <checksum>
           Answer  : 0x70 <answer> [<size> <data...>]  <checksum>
           <len> and <size> count the payload plus the checksum byte.
           <checksum> is the low byte of the sum of every preceding byte.
           Setup:    https://pro-bravia.sony.net/remote-display-control/serial-control/
           Commands: https://pro-bravia.sony.net/remote-display-control/serial-control/command/
]]

--------------------
-- Components ------
--------------------
-- None required
-- End Components --

--------------------
-- Variables -------
--------------------
ConnectionMethod = Properties["Connection Method"].Value
DebugPrint = Properties["Debug Print"].Value
IsSerial = (ConnectionMethod == "RS-232")

StatusState = {
  OK = 0,
  Compromised = 1,
  Fault = 2,
  NotPresent = 3,
  Missing = 4,
  Initializing = 5
}

PollTimer = Timer.New()
HeartbeatTimer = Timer.New()
PollInterval = 5
HeartbeatTimeout = 15

-- Set by SetControl() before it writes a control, and cleared by that control's
-- own handler. Stops device feedback from being echoed straight back as a command.
FeedbackGuard = {}

-- Input Kind -> wire value, per transport.
-- RS-232 input types (function 0x02): Video/SCART 0x02, Component 0x03, HDMI 0x04, PC 0x05
SerialInputType = { HDMI = 0x04, Composite = 0x02, Component = 0x03, PC = 0x05 }
-- Simple IP input types (INPT): HDMI 1, SCART 2, Composite 3, Component 4, Mirroring 5, PC 6
SsipInputType = { HDMI = 1, Composite = 3, Component = 4, PC = 6 }

SerialInputKind, SsipInputKind = {}, {}
for kind, value in pairs(SerialInputType) do SerialInputKind[value] = kind end
for kind, value in pairs(SsipInputType) do SsipInputKind[value] = kind end

-- RS-232 function codes
SerialFunc = {
  Power = 0x00,
  Input = 0x02,
  Volume = 0x05,
  Mute = 0x06,
  Ir = 0x67
}

-- SIRCS category/data pairs for the RS-232 IR emulation command (0x67)
SerialIrKeys = {
  Power       = { 0x01, 0x15 },
  Input       = { 0x01, 0x25 },
  Display     = { 0x01, 0x3A },
  Home        = { 0x01, 0x60 },
  Up          = { 0x01, 0x74 },
  Down        = { 0x01, 0x75 },
  Left        = { 0x01, 0x34 },
  Right       = { 0x01, 0x33 },
  Select      = { 0x01, 0x65 },
  Return      = { 0x97, 0x23 },
  Options     = { 0x97, 0x36 },
  VolumeUp    = { 0x01, 0x12 },
  VolumeDown  = { 0x01, 0x13 },
  Mute        = { 0x01, 0x14 },
  ChannelUp   = { 0x01, 0x10 },
  ChannelDown = { 0x01, 0x11 }
}

-- Simple IP IRCC numbers. Sony does not publish these alongside the RS-232 table
-- and they vary by model — adjust if a button does not respond.
SsipIrKeys = {
  Up = 57,
  Down = 58,
  Left = 59,
  Right = 60,
  Select = 65,
  Home = 36,
  Return = 40,
  ChannelUp = 33,
  ChannelDown = 34
}

SerialAnswerText = {
  [0x01] = "upper limit exceeded",
  [0x02] = "below lower limit",
  [0x03] = "command cancelled",
  [0x04] = "parse or checksum error"
}

-- RS-232 is strictly request/response: one frame in flight at a time.
RxBuffer = ""
TxQueue = {}
TxQueueLimit = 40
Pending = nil
ReplyTimer = Timer.New()
ReplyTimeout = 1.0

if IsSerial then
  SerialPort = SerialPorts[1]
else
  TCP = TcpSocket.New()
  TCP.ReadTimeout = 0
  TCP.WriteTimeout = 0
  TCP.ReconnectTimeout = 5
end
-- End Variables ---

--------------------
-- Functions -------
--------------------
function Debug(...)
  if DebugPrint then print(string.format(...)) end
end

function BytesToHex(str)
  return (str:gsub(".", function(c) return string.format("%02X ", string.byte(c)) end))
end

function ReportStatus(state, msg)
  Controls["Status"].Value = StatusState[state]
  Controls["Status"].String = msg
end

-- Write a control without the write looping back out as a device command.
function SetControl(name, key, value)
  local ctl = Controls[name]
  if ctl[key] ~= value then
    FeedbackGuard[name] = true
    ctl[key] = value
  end
end

-- Wraps a handler so writes made by SetControl() are swallowed once.
function Guarded(name, fn)
  return function(ctl)
    if FeedbackGuard[name] then
      FeedbackGuard[name] = nil
      return
    end
    fn(ctl)
  end
end

function InputByLabel(label)
  for _, item in ipairs(InputList) do
    if item.Label == label then return item end
  end
  return nil
end

function ApplyInput(kind, number)
  for _, item in ipairs(InputList) do
    if item.Kind == kind and item.Number == number then
      SetControl("Input", "String", item.Label)
      return
    end
  end
  Debug("RX: input %s %s is not in the plugin's input list", tostring(kind), tostring(number))
end

-- Called on every valid device response: proves the link is alive.
function Beat()
  if Controls["Status"].Value ~= StatusState.OK then
    ReportStatus("OK", IsSerial and "Connected (RS-232)" or "Connected")
  end
  HeartbeatTimer:Stop()
  HeartbeatTimer:Start(HeartbeatTimeout)
end

----- Simple IP (TCP) transport -----

function SsipSend(msg)
  if not TCP.IsConnected then
    print("TX dropped, not connected: " .. msg)
    return
  end
  Debug("TX: %s", msg)
  TCP:Write(msg .. "\n")
end

function SsipCommand(func, param)
  SsipSend("*SC" .. func .. param)
end

function SsipEnquiry(func)
  SsipSend("*SE" .. func .. string.rep("#", 16))
end

function SsipParse(line)
  Debug("RX: %s", line)
  -- *S + type(1) + func(4) + param(16) = 23 characters
  if #line < 23 then return end

  local func = line:sub(4, 7)
  local param = line:sub(8, 23)
  Beat()

  -- All-F means "not supported", all-N means the request errored.
  if param:match("^F+$") then
    Debug("RX: %s is not supported by this display", func)
    return
  elseif param:match("^N+$") then
    Debug("RX: %s returned an error", func)
    return
  end

  if func == "POWR" then
    SetControl("Power", "Boolean", tonumber(param) == 1)
  elseif func == "VOLU" then
    SetControl("Volume", "Value", tonumber(param) or 0)
  elseif func == "AMUT" then
    SetControl("Mute", "Boolean", tonumber(param) == 1)
  elseif func == "INPT" then
    local kind = SsipInputKind[tonumber(param:sub(1, 8))]
    ApplyInput(kind, tonumber(param:sub(9, 16)))
  end
end

TcpDriver = {}

TcpDriver.Open = function()
  local ip = Controls["IPAddress"].String
  local port = tonumber(Controls["Port"].String) or 20060

  if ip == "" then
    print("No IP address configured")
    ReportStatus("Missing", "No IP Address")
    SetControl("Connect", "Boolean", false)
    return
  end

  print("Connecting to " .. ip .. ":" .. tostring(port))
  ReportStatus("Initializing", "Connecting...")

  local ok, err = pcall(function() TCP:Connect(ip, port) end)
  if not ok then
    print("Connection error: " .. tostring(err))
    ReportStatus("Fault", "Connection Error")
    SetControl("Connect", "Boolean", false)
  end
end

TcpDriver.Close = function()
  TCP:Disconnect()
end

TcpDriver.Power = function(on)
  SsipCommand("POWR", on and "0000000000000001" or "0000000000000000")
end

TcpDriver.Volume = function(level)
  SsipCommand("VOLU", string.format("%016d", level))
end

TcpDriver.Mute = function(muted)
  SsipCommand("AMUT", muted and "0000000000000001" or "0000000000000000")
end

TcpDriver.SelectInput = function(kind, number)
  local inputType = SsipInputType[kind]
  if inputType == nil then
    print("Input " .. tostring(kind) .. " is not supported over Simple IP")
    return
  end
  SsipCommand("INPT", string.format("%08d%08d", inputType, number))
end

TcpDriver.Ircc = function(key)
  local code = SsipIrKeys[key]
  if code == nil then
    print("No Simple IP IRCC code defined for " .. key)
    return
  end
  SsipCommand("IRCC", string.format("%016d", code))
end

TcpDriver.Poll = function()
  SsipEnquiry("POWR")
  SsipEnquiry("VOLU")
  SsipEnquiry("AMUT")
  SsipEnquiry("INPT")
end

----- Serial Control (RS-232) transport -----

function SerialChecksum(bytes)
  local sum = 0
  for _, b in ipairs(bytes) do sum = sum + b end
  return sum % 256
end

-- Appends the checksum and packs the byte list into a string.
function SerialFrame(bytes)
  table.insert(bytes, SerialChecksum(bytes))
  local chars = {}
  for _, b in ipairs(bytes) do table.insert(chars, string.char(b)) end
  return table.concat(chars)
end

function SerialEnqueue(item)
  if #TxQueue >= TxQueueLimit then
    print("Serial TX queue full — dropping command")
    return
  end
  table.insert(TxQueue, item)
  SerialPump()
end

function SerialPump()
  if Pending ~= nil or #TxQueue == 0 then return end
  if SerialPort == nil or not SerialPort.IsOpen then
    TxQueue = {}
    return
  end

  local item = table.remove(TxQueue, 1)
  Debug("TX: %s", BytesToHex(item.Bytes))

  local ok, err = pcall(function() SerialPort:Write(item.Bytes) end)
  if not ok then
    print("Serial write error: " .. tostring(err))
    return
  end

  Pending = item
  ReplyTimer:Start(ReplyTimeout)
end

-- Control frame: 0x8C 0x00 <func> <len> <data...> <checksum>
function SerialControl(func, ...)
  local data = { ... }
  local bytes = { 0x8C, 0x00, func, #data + 1 }
  for _, b in ipairs(data) do table.insert(bytes, b) end
  SerialEnqueue({ Bytes = SerialFrame(bytes), Kind = "control", Func = func })
end

-- Enquiry frame: 0x83 0x00 <func> 0xFF 0xFF <checksum>
function SerialEnquiry(func)
  local bytes = { 0x83, 0x00, func, 0xFF, 0xFF }
  SerialEnqueue({ Bytes = SerialFrame(bytes), Kind = "query", Func = func })
end

function SerialApplyQuery(func, data)
  if func == SerialFunc.Power then
    SetControl("Power", "Boolean", data[1] == 1)
  elseif func == SerialFunc.Volume then
    SetControl("Volume", "Value", data[1] or 0)
  elseif func == SerialFunc.Mute then
    SetControl("Mute", "Boolean", data[1] == 1)
  elseif func == SerialFunc.Input then
    ApplyInput(SerialInputKind[data[1]], data[2])
  end
end

function SerialHandleAnswer(frame)
  Debug("RX: %s", BytesToHex(frame))

  local sum = 0
  for i = 1, #frame - 1 do sum = sum + frame:byte(i) end
  if sum % 256 ~= frame:byte(#frame) then
    print("Serial checksum mismatch: " .. BytesToHex(frame))
    Pending = nil
    ReplyTimer:Stop()
    SerialPump()
    return
  end

  local request = Pending
  Pending = nil
  ReplyTimer:Stop()

  local answer = frame:byte(2)
  if answer ~= 0x00 then
    print(string.format("Device error (%s) on function 0x%02X",
      SerialAnswerText[answer] or string.format("0x%02X", answer),
      request and request.Func or 0))
  elseif request ~= nil and request.Kind == "query" then
    SerialApplyQuery(request.Func, { frame:byte(4, #frame - 1) })
  end

  Beat()
  SerialPump()
end

function SerialProcessBuffer()
  while #RxBuffer > 0 do
    -- Every answer starts with 0x70; drop anything else to regain framing.
    if RxBuffer:byte(1) ~= 0x70 then
      Debug("RX: discarding stray byte %02X", RxBuffer:byte(1))
      RxBuffer = RxBuffer:sub(2)
    else
      if #RxBuffer < 3 then return end

      -- A successful answer to an enquiry carries a size byte; everything else
      -- is header + answer + checksum. The pending request tells us which.
      local frameLen = 3
      if Pending ~= nil and Pending.Kind == "query" and RxBuffer:byte(2) == 0x00 then
        frameLen = 3 + RxBuffer:byte(3)
      end
      if #RxBuffer < frameLen then return end

      local frame = RxBuffer:sub(1, frameLen)
      RxBuffer = RxBuffer:sub(frameLen + 1)
      SerialHandleAnswer(frame)
    end
  end
end

SerialDriver = {}

SerialDriver.Open = function()
  if SerialPort == nil then
    print("No serial port available on this plugin instance")
    ReportStatus("Missing", "No Serial Port")
    SetControl("Connect", "Boolean", false)
    return
  end

  print("Opening serial port at 9600 8N1")
  ReportStatus("Initializing", "Opening Serial Port...")
  RxBuffer, TxQueue, Pending = "", {}, nil

  local ok, err = pcall(function()
    if SerialPort.IsOpen then SerialPort:Close() end
    SerialPort:Open(9600, 8, "N")
  end)
  if not ok then
    print("Error opening serial port: " .. tostring(err))
    ReportStatus("Fault", "Serial Open Failed")
    SetControl("Connect", "Boolean", false)
  end
end

SerialDriver.Close = function()
  ReplyTimer:Stop()
  RxBuffer, TxQueue, Pending = "", {}, nil
  if SerialPort ~= nil and SerialPort.IsOpen then
    local ok, err = pcall(function() SerialPort:Close() end)
    if not ok then print("Error closing serial port: " .. tostring(err)) end
  end
end

SerialDriver.Power = function(on)
  SerialControl(SerialFunc.Power, on and 0x01 or 0x00)
end

SerialDriver.Volume = function(level)
  SerialControl(SerialFunc.Volume, 0x01, level)
end

SerialDriver.Mute = function(muted)
  SerialControl(SerialFunc.Mute, 0x01, muted and 0x01 or 0x00)
end

SerialDriver.SelectInput = function(kind, number)
  local inputType = SerialInputType[kind]
  if inputType == nil then
    print("Input " .. tostring(kind) .. " is not supported over RS-232")
    return
  end
  SerialControl(SerialFunc.Input, inputType, number)
end

SerialDriver.Ircc = function(key)
  local pair = SerialIrKeys[key]
  if pair == nil then
    print("No RS-232 IR code defined for " .. key)
    return
  end
  SerialControl(SerialFunc.Ir, pair[1], pair[2])
end

SerialDriver.Poll = function()
  SerialEnquiry(SerialFunc.Power)
  SerialEnquiry(SerialFunc.Volume)
  SerialEnquiry(SerialFunc.Mute)
  SerialEnquiry(SerialFunc.Input)
end

----- Transport-neutral entry points -----

Driver = IsSerial and SerialDriver or TcpDriver

function Initialize()
  Driver.Open()
end

function Disconnect()
  PollTimer:Stop()
  HeartbeatTimer:Stop()
  Driver.Close()
  SetControl("Connect", "Boolean", false)
  ReportStatus("Missing", "Disconnected")
  print("Disconnected")
end
-- End Functions ---

--------------------
-- EventHandlers ---
--------------------
if IsSerial then

  SerialPort.Connected = function()
    print("Serial port opened")
    ReportStatus("Initializing", "Port Open — Polling")
    SetControl("Connect", "Boolean", true)
    RxBuffer, TxQueue, Pending = "", {}, nil
    PollTimer:Start(PollInterval)
    HeartbeatTimer:Start(HeartbeatTimeout)
    Driver.Poll()
  end

  SerialPort.Reconnect = function()
    print("Serial port reconnecting...")
    ReportStatus("Initializing", "Reconnecting...")
  end

  SerialPort.Data = function(port)
    RxBuffer = RxBuffer .. port:Read(port.BufferLength)
    SerialProcessBuffer()
  end

  SerialPort.Closed = function()
    print("Serial port closed")
    PollTimer:Stop()
    HeartbeatTimer:Stop()
    ReplyTimer:Stop()
    RxBuffer, TxQueue, Pending = "", {}, nil
    ReportStatus("Missing", "Port Closed")
  end

  SerialPort.Error = function(port, err)
    print("Serial port error: " .. tostring(err))
    PollTimer:Stop()
    ReplyTimer:Stop()
    RxBuffer, TxQueue, Pending = "", {}, nil
    ReportStatus("Fault", "Serial Error: " .. tostring(err))
  end

  ReplyTimer.EventHandler = function()
    ReplyTimer:Stop()
    if Pending ~= nil then
      print(string.format("No answer to function 0x%02X within %.1fs", Pending.Func, ReplyTimeout))
    end
    Pending = nil
    RxBuffer = ""
    SerialPump()
  end

else

  TCP.Connected = function()
    print("Connected to " .. Controls["IPAddress"].String)
    SetControl("Connect", "Boolean", true)
    ReportStatus("OK", "Connected")
    PollTimer:Start(PollInterval)
    HeartbeatTimer:Start(HeartbeatTimeout)
    Driver.Poll()
  end

  TCP.Reconnect = function()
    print("Reconnecting to " .. Controls["IPAddress"].String .. "...")
    ReportStatus("Initializing", "Reconnecting...")
  end

  TCP.Data = function()
    local line = TCP:ReadLine(TcpSocket.EOL.Custom, "\n")
    while line do
      line = line:gsub("\r", "")
      if #line > 0 then SsipParse(line) end
      line = TCP:ReadLine(TcpSocket.EOL.Custom, "\n")
    end
  end

  TCP.Closed = function()
    print("Socket closed")
    PollTimer:Stop()
    HeartbeatTimer:Stop()
    SetControl("Connect", "Boolean", false)
    ReportStatus("Missing", "Disconnected")
  end

  TCP.Error = function(sock, err)
    print("Socket error: " .. tostring(err))
    PollTimer:Stop()
    HeartbeatTimer:Stop()
    SetControl("Connect", "Boolean", false)
    ReportStatus("Fault", "Error: " .. tostring(err))
  end

  TCP.Timeout = function()
    print("Socket timeout")
    ReportStatus("Fault", "Timeout")
  end

  -- IP or port changed: drop the connection so the user can reconnect.
  Controls["IPAddress"].EventHandler = Guarded("IPAddress", function()
    if Controls["Connect"].Boolean then Disconnect() end
  end)

  Controls["Port"].EventHandler = Guarded("Port", function()
    if Controls["Connect"].Boolean then Disconnect() end
  end)

end

PollTimer.EventHandler = function()
  Driver.Poll()
end

HeartbeatTimer.EventHandler = function()
  print("Heartbeat lost — reinitializing")
  ReportStatus("Fault", "No Response")
  if Controls["Connect"].Boolean then
    Driver.Close()
    Timer.CallAfter(function()
      if Controls["Connect"].Boolean then Driver.Open() end
    end, 2)
  end
end

-- Connect / Disconnect
Controls["Connect"].EventHandler = Guarded("Connect", function(ctl)
  if ctl.Boolean then
    Initialize()
  else
    Disconnect()
  end
end)

-- Power
Controls["Power"].EventHandler = Guarded("Power", function(ctl)
  Driver.Power(ctl.Boolean)
end)

-- Volume
Controls["Volume"].EventHandler = Guarded("Volume", function(ctl)
  local level = math.max(0, math.min(100, math.floor(ctl.Value + 0.5)))
  Driver.Volume(level)
end)

-- Mute
Controls["Mute"].EventHandler = Guarded("Mute", function(ctl)
  Driver.Mute(ctl.Boolean)
end)

-- Input
Controls["Input"].EventHandler = Guarded("Input", function(ctl)
  local item = InputByLabel(ctl.String)
  if item == nil then
    print("Unknown input: " .. ctl.String)
    return
  end
  Driver.SelectInput(item.Kind, item.Number)
end)

-- Channel and navigation, all routed through the driver's IR emulation
NavButtons = {
  ["Channel Up"] = "ChannelUp",
  ["Channel Down"] = "ChannelDown",
  ["Up"] = "Up",
  ["Down"] = "Down",
  ["Left"] = "Left",
  ["Right"] = "Right",
  ["OK"] = "Select",
  ["Home"] = "Home",
  ["Back"] = "Return"
}

for name, key in pairs(NavButtons) do
  local irKey = key
  Controls[name].EventHandler = function()
    Driver.Ircc(irKey)
  end
end
--End Eventhandlers-

-- Initialize --
if not IsSerial and Controls["Port"].String == "" then
  SetControl("Port", "String", "20060")
end

ReportStatus("Missing", "Not Connected")

if IsSerial then
  -- Serial pins are not reliably openable for the first second of runtime.
  Timer.CallAfter(function()
    if Controls["Connect"].Boolean then Driver.Open() end
  end, 1)
elseif Controls["Connect"].Boolean then
  Driver.Open()
end
