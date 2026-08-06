-- A serial pin is only exposed when the plugin is configured for RS-232 control.
-- SerialPorts[1] in runtime.lua binds to this pin.
if props["Connection Method"].Value == "RS-232" then
  table.insert(pins, {
    Name = "Serial Port",
    Direction = "input",
    Domain = "serial"
  })
end
