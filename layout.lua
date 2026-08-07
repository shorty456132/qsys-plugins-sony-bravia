local CurrentPage = PageNames[props["page_index"].Value]
local method      = props["Control Method"].Value
local hdmiCount   = props["HDMI Input Count"].Value
local isSerial    = (method == "RS-232")
local isSimpleIP  = (method == "TCP/IP (Simple IP)")
local isRest      = (method == "HTTP (REST API)")

-- Palette
local cCanvas    = { 35, 35, 35 }
local cGroup     = { 55, 55, 55 }
local cGroupEdge = { 80, 80, 80 }
local cTitle     = { 235, 235, 235 }
local cLabel     = { 200, 200, 200 }
local cFaint     = { 130, 130, 130 }
local cWhite     = { 255, 255, 255 }
local cGreen     = { 0, 180, 80 }
local cRed       = { 190, 45, 45 }
local cBlue      = { 45, 105, 190 }
local cAmber     = { 200, 150, 40 }
local cOff       = { 80, 80, 80 }
local cDarkOff   = { 50, 50, 50 }

local PAGE_W = 480

-- Canvas + page title + build-version stamp, shared by every page.
local function Frame(pageHeight, title)
  table.insert(graphics, {
    Type = "GroupBox",
    Fill = cCanvas,
    StrokeColor = cCanvas,
    StrokeWidth = 0,
    CornerRadius = 0,
    Position = { 0, 0 },
    Size = { PAGE_W, pageHeight },
    ZOrder = -10
  })
  table.insert(graphics, {
    Type = "Header",
    Text = title,
    Color = cTitle,
    Font = "Roboto",
    FontSize = 15,
    FontStyle = "Bold",
    HTextAlign = "Center",
    Position = { 0, 4 },
    Size = { PAGE_W, 22 }
  })
  table.insert(graphics, {
    Type = "Label",
    Text = "v" .. PluginInfo.BuildVersion,
    Color = cFaint,
    Font = "Roboto",
    FontSize = 9,
    HTextAlign = "Left",
    Position = { 10, pageHeight - 22 },
    Size = { 200, 16 }
  })
  table.insert(graphics, {
    Type = "Label",
    Text = method,
    Color = cFaint,
    Font = "Roboto",
    FontSize = 9,
    HTextAlign = "Right",
    Position = { PAGE_W - 210, pageHeight - 22 },
    Size = { 200, 16 }
  })
end

local function Group(text, x, y, w, h)
  table.insert(graphics, {
    Type = "GroupBox",
    Text = text,
    Fill = cGroup,
    Color = { 221, 221, 221 },
    StrokeColor = cGroupEdge,
    StrokeWidth = 1,
    CornerRadius = 8,
    Font = "Roboto",
    FontSize = 11,
    Position = { x, y },
    Size = { w, h },
    ZOrder = -5
  })
end

local function Label(text, x, y, w, h, align)
  table.insert(graphics, {
    Type = "Label",
    Text = text,
    Color = cLabel,
    Font = "Roboto",
    FontSize = 11,
    HTextAlign = align or "Right",
    Position = { x, y },
    Size = { w, h }
  })
end

local function Note(text, x, y, w)
  table.insert(graphics, {
    Type = "Label",
    Text = text,
    Color = cFaint,
    Font = "Roboto",
    FontSize = 9,
    HTextAlign = "Left",
    Position = { x, y },
    Size = { w, 16 }
  })
end

local function TextBox(name, pretty, x, y, w, h)
  layout[name] = {
    PrettyName = pretty,
    Style = "Text",
    Position = { x, y },
    Size = { w, h },
    Font = "Roboto",
    FontSize = 11,
    Color = cWhite,
    CornerRadius = 4
  }
end

local function ComboBox(name, pretty, x, y, w, h)
  layout[name] = {
    PrettyName = pretty,
    Style = "ComboBox",
    Position = { x, y },
    Size = { w, h },
    Font = "Roboto",
    FontSize = 11,
    Color = cWhite,
    CornerRadius = 4
  }
end

local function Btn(name, pretty, legend, x, y, w, h, onColor, style)
  layout[name] = {
    PrettyName = pretty,
    Style = "Button",
    ButtonStyle = style or "Trigger",
    ButtonVisualStyle = "Flat",
    Legend = legend,
    Position = { x, y },
    Size = { w, h },
    Font = "Roboto",
    FontSize = 12,
    Color = onColor,
    OffColor = cDarkOff,
    UnlinkOffColor = true,
    CornerRadius = 4
  }
end

--------------------------------------------------------------------------------
if CurrentPage == "Control" then
  local H = 440
  Frame(H, "Sony BRAVIA Professional Display")

  ---- Power ----
  Group("Power", 10, 32, 460, 86)
  Btn("PowerOn",  "Power~On",     "POWER ON",  22, 60, 96, 34, cGreen, "Trigger")
  Btn("PowerOff", "Power~Off",    "POWER OFF", 124, 60, 96, 34, cRed,  "Trigger")
  Btn("PowerToggle", "Power~Toggle", "TOGGLE",  226, 60, 96, 34, cGreen, "Toggle")

  layout["PowerStatus"] = {
    PrettyName = "Power~State LED",
    Style = "Led",
    Position = { 336, 68 },
    Size = { 18, 18 },
    Color = { 0, 255, 0 },
    OffColor = { 90, 0, 0 },
    UnlinkOffColor = true
  }
  layout["PowerStatusText"] = {
    PrettyName = "Power~State",
    Style = "Text",
    Position = { 360, 60 },
    Size = { 98, 34 },
    Font = "Roboto",
    FontSize = 12,
    Color = cWhite,
    CornerRadius = 4
  }

  ---- Inputs ----
  Group("Input", 10, 126, 460, 110)
  for i = 1, hdmiCount do
    Btn("InputHDMI" .. i,
        string.format("Input~HDMI %i", i),
        "HDMI " .. i,
        22 + (110 * (i - 1)), 154, 100, 30,
        cBlue, "Toggle")
  end
  Btn("InputComposite", "Input~Composite", "COMPOSITE",  22, 190, 100, 30, cBlue, "Toggle")
  Btn("InputComponent", "Input~Component", "COMPONENT", 132, 190, 100, 30, cBlue, "Toggle")
  Label("Current:", 242, 190, 58, 30)
  layout["CurrentInput"] = {
    PrettyName = "Input~Current",
    Style = "Text",
    Position = { 304, 190 },
    Size = { 154, 30 },
    Font = "Roboto",
    FontSize = 11,
    Color = cWhite,
    CornerRadius = 4
  }

  ---- Audio / Picture ----
  Group("Audio & Picture", 10, 244, 460, 106)
  Label("Volume", 22, 272, 58, 26)
  layout["Volume"] = {
    PrettyName = "Audio~Volume",
    Style = "Fader",
    Position = { 86, 272 },
    Size = { 200, 26 },
    Color = cBlue,
    Font = "Roboto",
    FontSize = 11
  }
  Btn("VolumeDown", "Audio~Volume Down", "-", 292, 270, 44, 30, cBlue, "Trigger")
  Btn("VolumeUp",   "Audio~Volume Up",   "+", 340, 270, 44, 30, cBlue, "Trigger")
  Btn("AudioMute",  "Audio~Mute",     "MUTE", 390, 270, 68, 30, cAmber, "Toggle")

  if isSimpleIP then
    Btn("PictureMute", "Picture~Picture Mute", "PICTURE MUTE", 22, 310, 140, 30, cAmber, "Toggle")
  else
    Note("Picture Mute is not available on this transport (Simple IP only).", 22, 314, 430)
  end

  ---- Status ----
  Group("Connection", 10, 358, 460, 52)
  layout["Status"] = {
    PrettyName = "Connection~Status",
    Style = "Text",
    Position = { 22, 378 },
    Size = { 436, 24 },
    Font = "Roboto",
    FontSize = 11,
    Color = cWhite,
    CornerRadius = 4
  }

--------------------------------------------------------------------------------
elseif CurrentPage == "Setup" then
  local H = 300
  Frame(H, "Setup")

  ---- Transport settings ----
  Group("Device", 10, 32, 460, 108)

  if isSerial then
    Label("Baud Rate", 22, 62, 88, 26)
    ComboBox("BaudRate", "Device~Baud Rate", 116, 62, 120, 26)
    Note("Sony specifies 9600 8-N-1, no flow control.", 244, 66, 220)
    Note("Wire the plugin's Serial Port pin to a Core or I/O Frame serial port.", 22, 100, 430)
    Note("Serial is not available in Q-SYS Designer emulation.", 22, 116, 430)
  else
    Label("IP Address", 22, 62, 88, 26)
    TextBox("IPAddress", "Device~IP Address", 116, 62, 180, 26)
    Label("Port", 302, 62, 40, 26)
    TextBox("Port", "Device~Port", 346, 62, 106, 26)

    if isRest then
      Label("PSK", 22, 96, 88, 26)
      TextBox("Password", "Device~Pre-Shared Key", 116, 96, 180, 26)
      Note("Set the same PSK on the display under Network > IP Control.", 302, 100, 160)
    else
      Note("Simple IP Control listens on TCP 20060. Enable it on the display under Network > IP Control.", 22, 100, 430)
    end
  end

  ---- Connection ----
  Group("Connection", 10, 148, 460, 60)
  Btn("Connect", "Connection~Connect", "CONNECT", 22, 174, 130, 30, cGreen, "Toggle")
  layout["Status"] = {
    PrettyName = "Connection~Status",
    Style = "Text",
    Position = { 162, 174 },
    Size = { 296, 30 },
    Font = "Roboto",
    FontSize = 11,
    Color = cWhite,
    CornerRadius = 4
  }

  ---- Polling / debug ----
  Group("Polling & Debug", 10, 216, 460, 60)
  Btn("PollEnable", "Polling~Enable", "POLLING", 22, 242, 110, 30, cGreen, "Toggle")
  Label("Interval (s)", 138, 242, 72, 30)
  layout["PollInterval"] = {
    PrettyName = "Polling~Interval",
    Style = "Text",
    Position = { 214, 242 },
    Size = { 60, 30 },
    Font = "Roboto",
    FontSize = 11,
    Color = cWhite,
    CornerRadius = 4
  }
  Label("Debug", 282, 242, 52, 30)
  ComboBox("DebugPrint", "Debug~Print Level", 340, 242, 118, 30)

--------------------------------------------------------------------------------
elseif CurrentPage == "Debug" then
  local H = 300
  Frame(H, "Debug / Raw Command")

  Group("Send", 10, 32, 460, 92)
  TextBox("TxCommand", "Debug~Tx Command", 22, 58, 330, 28)
  Btn("SendCommand", "Debug~Send", "SEND", 360, 58, 98, 28, cBlue, "Trigger")

  if isSerial then
    Note("Hex bytes, whitespace optional, checksum included: 8C 00 00 02 01 8F", 22, 90, 430)
  elseif isSimpleIP then
    Note("Simple IP message without the trailing LF: *SEPOWR################", 22, 90, 430)
  else
    Note("service|method|version|paramsJSON  e.g.  system|getPowerStatus|1.0|[]", 22, 90, 430)
  end

  Group("Receive Log", 10, 132, 460, 140)
  layout["RxLog"] = {
    PrettyName = "Debug~Rx Log",
    Style = "Text",
    Position = { 22, 158 },
    Size = { 436, 106 },
    Font = "Roboto Mono",
    FontSize = 10,
    Color = cWhite,
    CornerRadius = 4
  }
end
