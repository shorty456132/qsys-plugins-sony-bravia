local method    = props["Control Method"].Value
local hdmiCount = props["HDMI Input Count"].Value
local isSerial  = (method == "RS-232")
local isSimpleIP = (method == "TCP/IP (Simple IP)")
local isRest    = (method == "HTTP (REST API)")

--------------------------------------------------
-- Setup page -- connection settings as controls --
--------------------------------------------------

-- IP transports need an address and port. RS-232 gets its connection from the
-- wired serial pin instead, so those controls are simply not generated.
if not isSerial then
  table.insert(ctrls, {
    Name = "IPAddress",
    ControlType = "Text",
    Count = 1,
    UserPin = true,
    PinStyle = "Both"
  })
  table.insert(ctrls, {
    Name = "Port",
    ControlType = "Text",
    Count = 1,
    UserPin = true,
    PinStyle = "Both"
  })
end

-- Pre-Shared Key for the REST API (sent as the X-Auth-PSK header).
if isRest then
  table.insert(ctrls, {
    Name = "Password",
    ControlType = "Text",
    Count = 1,
    UserPin = true,
    PinStyle = "Both"
  })
end

if isSerial then
  table.insert(ctrls, {
    Name = "BaudRate",
    ControlType = "Text",
    Count = 1,
    UserPin = true,
    PinStyle = "Both"
  })
end

table.insert(ctrls, {
  Name = "Connect",
  ControlType = "Button",
  ButtonType = "Toggle",
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

table.insert(ctrls, {
  Name = "Status",
  ControlType = "Indicator",
  IndicatorType = "Status",
  Count = 1,
  UserPin = true,
  PinStyle = "Output"
})

table.insert(ctrls, {
  Name = "PollEnable",
  ControlType = "Button",
  ButtonType = "Toggle",
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

table.insert(ctrls, {
  Name = "PollInterval",
  ControlType = "Knob",
  ControlUnit = "Integer",
  Min = 1,
  Max = 60,
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

table.insert(ctrls, {
  Name = "DebugPrint",
  ControlType = "Text",
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

--------------------------------------------------
-- Control page -- power                        --
--------------------------------------------------

table.insert(ctrls, {
  Name = "PowerOn",
  ControlType = "Button",
  ButtonType = "Trigger",
  Icon = "Power",
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

table.insert(ctrls, {
  Name = "PowerOff",
  ControlType = "Button",
  ButtonType = "Trigger",
  Icon = "Power",
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

-- Toggle carries the power-state feedback: its Boolean tracks the display's
-- actual polled state, so it reads correctly even after a front-panel change.
table.insert(ctrls, {
  Name = "PowerToggle",
  ControlType = "Button",
  ButtonType = "Toggle",
  Icon = "Power",
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

table.insert(ctrls, {
  Name = "PowerStatus",
  ControlType = "Indicator",
  IndicatorType = "Led",
  Count = 1,
  UserPin = true,
  PinStyle = "Output"
})

table.insert(ctrls, {
  Name = "PowerStatusText",
  ControlType = "Indicator",
  IndicatorType = "Text",
  Count = 1,
  UserPin = true,
  PinStyle = "Output"
})

--------------------------------------------------
-- Control page -- inputs                       --
--------------------------------------------------

-- Individually named, property-driven. Toggle type so the button itself carries
-- the "this input is currently selected" feedback.
for i = 1, hdmiCount do
  table.insert(ctrls, {
    Name = "InputHDMI" .. i,
    ControlType = "Button",
    ButtonType = "Toggle",
    Count = 1,
    UserPin = true,
    PinStyle = "Both"
  })
end

table.insert(ctrls, {
  Name = "InputComposite",
  ControlType = "Button",
  ButtonType = "Toggle",
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

table.insert(ctrls, {
  Name = "InputComponent",
  ControlType = "Button",
  ButtonType = "Toggle",
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

table.insert(ctrls, {
  Name = "CurrentInput",
  ControlType = "Indicator",
  IndicatorType = "Text",
  Count = 1,
  UserPin = true,
  PinStyle = "Output"
})

--------------------------------------------------
-- Control page -- audio / picture              --
--------------------------------------------------

table.insert(ctrls, {
  Name = "Volume",
  ControlType = "Knob",
  ControlUnit = "Integer",
  Min = 0,
  Max = 100,
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

table.insert(ctrls, {
  Name = "VolumeUp",
  ControlType = "Button",
  ButtonType = "Trigger",
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

table.insert(ctrls, {
  Name = "VolumeDown",
  ControlType = "Button",
  ButtonType = "Trigger",
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

table.insert(ctrls, {
  Name = "AudioMute",
  ControlType = "Button",
  ButtonType = "Toggle",
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

-- Picture Mute exists only in the Simple IP command set (PMUT). It is absent from
-- both the RS-232 command table and the published REST API reference, so the control
-- is not generated at all on those transports rather than sitting there dead.
if isSimpleIP then
  table.insert(ctrls, {
    Name = "PictureMute",
    ControlType = "Button",
    ButtonType = "Toggle",
    Count = 1,
    UserPin = true,
    PinStyle = "Both"
  })
end

--------------------------------------------------
-- Debug page                                   --
--------------------------------------------------

table.insert(ctrls, {
  Name = "TxCommand",
  ControlType = "Text",
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

table.insert(ctrls, {
  Name = "SendCommand",
  ControlType = "Button",
  ButtonType = "Trigger",
  Count = 1,
  UserPin = true,
  PinStyle = "Both"
})

table.insert(ctrls, {
  Name = "RxLog",
  ControlType = "Indicator",
  IndicatorType = "Text",
  Count = 1,
  UserPin = true,
  PinStyle = "Output"
})
