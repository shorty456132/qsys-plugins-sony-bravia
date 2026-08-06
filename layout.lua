local CurrentPage = PageNames[props["page_index"].Value]
local IsSerial = props["Connection Method"].Value == "RS-232"

if CurrentPage == "Control" then

  -- Background
  table.insert(graphics, {
    Type = "GroupBox",
    Fill = { 35, 35, 35 },
    StrokeColor = { 35, 35, 35 },
    StrokeWidth = 0,
    CornerRadius = 0,
    Position = { 0, 0 },
    Size = { 500, 540 },
    ZOrder = -10
  })

  -- Power Section
  table.insert(graphics, {
    Type = "GroupBox",
    Text = "Power",
    Fill = { 55, 55, 55 },
    Color = { 200, 200, 200 },
    StrokeColor = { 75, 75, 75 },
    StrokeWidth = 1,
    CornerRadius = 8,
    Font = "Roboto",
    FontSize = 11,
    Position = { 10, 10 },
    Size = { 480, 70 },
    ZOrder = -5
  })
  table.insert(graphics, {
    Type = "Label",
    Text = "Power",
    Color = { 180, 180, 180 },
    FontSize = 11,
    Font = "Roboto",
    HTextAlign = "Right",
    Position = { 20, 38 },
    Size = { 85, 20 }
  })
  layout["Power"] = {
    PrettyName = "Power~Power",
    Style = "Button",
    ButtonStyle = "Toggle",
    ButtonVisualStyle = "Flat",
    Legend = "Power",
    Position = { 110, 32 },
    Size = { 120, 28 },
    Color = { 255, 160, 0 },
    OffColor = { 60, 60, 60 },
    UnlinkOffColor = true,
    FontSize = 12,
    CornerRadius = 4
  }
  layout["Status"] = {
    PrettyName = "Power~Connection Status",
    Style = "Text",
    Position = { 260, 32 },
    Size = { 215, 28 },
    FontSize = 11,
    CornerRadius = 4
  }

  -- Audio Section
  table.insert(graphics, {
    Type = "GroupBox",
    Text = "Audio",
    Fill = { 55, 55, 55 },
    Color = { 200, 200, 200 },
    StrokeColor = { 75, 75, 75 },
    StrokeWidth = 1,
    CornerRadius = 8,
    Font = "Roboto",
    FontSize = 11,
    Position = { 10, 88 },
    Size = { 480, 80 },
    ZOrder = -5
  })
  table.insert(graphics, {
    Type = "Label",
    Text = "Volume",
    Color = { 180, 180, 180 },
    FontSize = 11,
    Font = "Roboto",
    HTextAlign = "Right",
    Position = { 20, 114 },
    Size = { 85, 20 }
  })
  layout["Volume"] = {
    PrettyName = "Audio~Volume",
    Style = "Fader",
    Position = { 110, 108 },
    Size = { 230, 28 },
    Color = { 0, 150, 220 },
    FontSize = 11
  }
  layout["Mute"] = {
    PrettyName = "Audio~Mute",
    Style = "Button",
    ButtonStyle = "Toggle",
    ButtonVisualStyle = "Flat",
    Legend = "Mute",
    Position = { 355, 108 },
    Size = { 120, 28 },
    Color = { 200, 60, 60 },
    OffColor = { 60, 60, 60 },
    UnlinkOffColor = true,
    FontSize = 12,
    CornerRadius = 4
  }

  -- Input Section
  table.insert(graphics, {
    Type = "GroupBox",
    Text = "Input",
    Fill = { 55, 55, 55 },
    Color = { 200, 200, 200 },
    StrokeColor = { 75, 75, 75 },
    StrokeWidth = 1,
    CornerRadius = 8,
    Font = "Roboto",
    FontSize = 11,
    Position = { 10, 176 },
    Size = { 480, 65 },
    ZOrder = -5
  })
  table.insert(graphics, {
    Type = "Label",
    Text = "Input",
    Color = { 180, 180, 180 },
    FontSize = 11,
    Font = "Roboto",
    HTextAlign = "Right",
    Position = { 20, 200 },
    Size = { 85, 20 }
  })
  layout["Input"] = {
    PrettyName = "Input~Source",
    Style = "ComboBox",
    ComboChoices = InputChoices,
    Position = { 110, 196 },
    Size = { 260, 28 },
    FontSize = 11,
    CornerRadius = 4
  }

  -- Navigation Section
  table.insert(graphics, {
    Type = "GroupBox",
    Text = "Navigation",
    Fill = { 55, 55, 55 },
    Color = { 200, 200, 200 },
    StrokeColor = { 75, 75, 75 },
    StrokeWidth = 1,
    CornerRadius = 8,
    Font = "Roboto",
    FontSize = 11,
    Position = { 10, 249 },
    Size = { 480, 210 },
    ZOrder = -5
  })
  layout["Up"] = {
    PrettyName = "Navigation~Up",
    Style = "Button",
    ButtonStyle = "Trigger",
    ButtonVisualStyle = "Flat",
    Legend = "▲",
    Position = { 220, 278 },
    Size = { 60, 28 },
    Color = { 80, 100, 150 },
    FontSize = 14,
    CornerRadius = 4
  }
  layout["Left"] = {
    PrettyName = "Navigation~Left",
    Style = "Button",
    ButtonStyle = "Trigger",
    ButtonVisualStyle = "Flat",
    Legend = "◀",
    Position = { 155, 310 },
    Size = { 60, 28 },
    Color = { 80, 100, 150 },
    FontSize = 14,
    CornerRadius = 4
  }
  layout["OK"] = {
    PrettyName = "Navigation~OK",
    Style = "Button",
    ButtonStyle = "Trigger",
    ButtonVisualStyle = "Flat",
    Legend = "OK",
    Position = { 220, 310 },
    Size = { 60, 28 },
    Color = { 60, 130, 200 },
    FontSize = 12,
    CornerRadius = 4
  }
  layout["Right"] = {
    PrettyName = "Navigation~Right",
    Style = "Button",
    ButtonStyle = "Trigger",
    ButtonVisualStyle = "Flat",
    Legend = "▶",
    Position = { 285, 310 },
    Size = { 60, 28 },
    Color = { 80, 100, 150 },
    FontSize = 14,
    CornerRadius = 4
  }
  layout["Down"] = {
    PrettyName = "Navigation~Down",
    Style = "Button",
    ButtonStyle = "Trigger",
    ButtonVisualStyle = "Flat",
    Legend = "▼",
    Position = { 220, 342 },
    Size = { 60, 28 },
    Color = { 80, 100, 150 },
    FontSize = 14,
    CornerRadius = 4
  }
  layout["Home"] = {
    PrettyName = "Navigation~Home",
    Style = "Button",
    ButtonStyle = "Trigger",
    ButtonVisualStyle = "Flat",
    Legend = "Home",
    Position = { 30, 380 },
    Size = { 90, 28 },
    Color = { 80, 80, 120 },
    FontSize = 12,
    CornerRadius = 4
  }
  layout["Back"] = {
    PrettyName = "Navigation~Back",
    Style = "Button",
    ButtonStyle = "Trigger",
    ButtonVisualStyle = "Flat",
    Legend = "Back",
    Position = { 375, 380 },
    Size = { 90, 28 },
    Color = { 80, 80, 120 },
    FontSize = 12,
    CornerRadius = 4
  }

  -- Channel Section
  table.insert(graphics, {
    Type = "GroupBox",
    Text = "Channel",
    Fill = { 55, 55, 55 },
    Color = { 200, 200, 200 },
    StrokeColor = { 75, 75, 75 },
    StrokeWidth = 1,
    CornerRadius = 8,
    Font = "Roboto",
    FontSize = 11,
    Position = { 10, 467 },
    Size = { 480, 65 },
    ZOrder = -5
  })
  layout["Channel Up"] = {
    PrettyName = "Channel~Channel Up",
    Style = "Button",
    ButtonStyle = "Trigger",
    ButtonVisualStyle = "Flat",
    Legend = "CH +",
    Position = { 110, 487 },
    Size = { 120, 28 },
    Color = { 70, 100, 150 },
    FontSize = 12,
    CornerRadius = 4
  }
  layout["Channel Down"] = {
    PrettyName = "Channel~Channel Down",
    Style = "Button",
    ButtonStyle = "Trigger",
    ButtonVisualStyle = "Flat",
    Legend = "CH -",
    Position = { 255, 487 },
    Size = { 120, 28 },
    Color = { 70, 100, 150 },
    FontSize = 12,
    CornerRadius = 4
  }

elseif CurrentPage == "Setup" then

  -- Background
  table.insert(graphics, {
    Type = "GroupBox",
    Fill = { 35, 35, 35 },
    StrokeColor = { 35, 35, 35 },
    StrokeWidth = 0,
    CornerRadius = 0,
    Position = { 0, 0 },
    Size = { 500, 540 },
    ZOrder = -10
  })

  -- Connection Section
  table.insert(graphics, {
    Type = "GroupBox",
    Text = "Connection",
    Fill = { 55, 55, 55 },
    Color = { 200, 200, 200 },
    StrokeColor = { 75, 75, 75 },
    StrokeWidth = 1,
    CornerRadius = 8,
    Font = "Roboto",
    FontSize = 11,
    Position = { 10, 10 },
    Size = { 480, 160 },
    ZOrder = -5
  })
  if IsSerial then
    table.insert(graphics, {
      Type = "Label",
      Text = "Method",
      Color = { 180, 180, 180 },
      FontSize = 11,
      Font = "Roboto",
      HTextAlign = "Right",
      Position = { 20, 38 },
      Size = { 85, 20 }
    })
    table.insert(graphics, {
      Type = "Label",
      Text = "RS-232C  —  9600 baud, 8 data bits, no parity, 1 stop bit, no flow control",
      Color = { 220, 220, 220 },
      FontSize = 11,
      Font = "Roboto",
      HTextAlign = "Left",
      Position = { 110, 38 },
      Size = { 370, 20 }
    })
    table.insert(graphics, {
      Type = "Label",
      Text = "Wire the Serial Port pin to a Q-SYS serial output, and enable\n[Settings] > [Remotes & Accessories] > [RS232C control] > [via serial port] on the display.",
      Color = { 160, 160, 160 },
      FontSize = 10,
      Font = "Roboto",
      HTextAlign = "Left",
      Position = { 110, 60 },
      Size = { 370, 40 }
    })
  else
    table.insert(graphics, {
      Type = "Label",
      Text = "IP Address",
      Color = { 180, 180, 180 },
      FontSize = 11,
      Font = "Roboto",
      HTextAlign = "Right",
      Position = { 20, 38 },
      Size = { 85, 20 }
    })
    layout["IPAddress"] = {
      PrettyName = "Connection~IP Address",
      Style = "Text",
      Position = { 110, 35 },
      Size = { 200, 26 },
      FontSize = 11,
      CornerRadius = 4
    }
    table.insert(graphics, {
      Type = "Label",
      Text = "Port",
      Color = { 180, 180, 180 },
      FontSize = 11,
      Font = "Roboto",
      HTextAlign = "Right",
      Position = { 20, 74 },
      Size = { 85, 20 }
    })
    layout["Port"] = {
      PrettyName = "Connection~Port",
      Style = "Text",
      Position = { 110, 71 },
      Size = { 100, 26 },
      FontSize = 11,
      CornerRadius = 4
    }
  end
  layout["Connect"] = {
    PrettyName = "Connection~Connect",
    Style = "Button",
    ButtonStyle = "Toggle",
    ButtonVisualStyle = "Flat",
    Legend = "Connect",
    Position = { 110, 110 },
    Size = { 120, 28 },
    Color = { 0, 180, 80 },
    OffColor = { 60, 60, 60 },
    UnlinkOffColor = true,
    FontSize = 12,
    CornerRadius = 4
  }

  -- Status Section
  table.insert(graphics, {
    Type = "GroupBox",
    Text = "Status",
    Fill = { 55, 55, 55 },
    Color = { 200, 200, 200 },
    StrokeColor = { 75, 75, 75 },
    StrokeWidth = 1,
    CornerRadius = 8,
    Font = "Roboto",
    FontSize = 11,
    Position = { 10, 178 },
    Size = { 480, 55 },
    ZOrder = -5
  })
  layout["Status"] = {
    PrettyName = "Connection~Status",
    Style = "Text",
    Position = { 25, 195 },
    Size = { 450, 26 },
    FontSize = 11,
    CornerRadius = 4
  }

end
