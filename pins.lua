-- A serial pin is only added when the plugin is configured for RS-232. The pin is
-- just a connection point: wire it to an inventory Serial Port component (Q-SYS Core
-- or I/O Frame) in the schematic. At runtime it becomes SerialPorts[1].
if props["Control Method"].Value == "RS-232" then
  table.insert(pins, {
    Name = "Serial Port",
    Direction = "input",
    Domain = "serial"
  })
end
