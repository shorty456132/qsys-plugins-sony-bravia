-- Transport selection. This is genuinely design-time: it changes which pins the
-- plugin block exposes (RS-232 adds a serial pin) and which Setup controls exist.
table.insert(props, {
  Name = "Control Method",
  Type = "enum",
  Choices = { "RS-232", "TCP/IP (Simple IP)", "HTTP (REST API)" },
  Value = "TCP/IP (Simple IP)"
})

-- Drives the number of discrete HDMI select buttons that get generated.
table.insert(props, {
  Name = "HDMI Input Count",
  Type = "integer",
  Value = 4,
  Min = 1,
  Max = 4
})

table.insert(props, {
  Name = "Model",
  Type = "enum",
  Choices = { "Generic BRAVIA", "BZ Series", "EZ Series", "X Series" },
  Value = "Generic BRAVIA"
})
