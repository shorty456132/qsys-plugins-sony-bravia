-- Sony Bravia TV Plugin
-- by Q-SYS Plugin Creator
-- 2026-02-23

-- Information block for the plugin
--[[ #include "info.lua" ]]

-- Define the color of the plugin object in the design
function GetColor(props)
  return { 0, 50, 130 }  -- Sony blue
end

-- The name that will initially display when dragged into a design
function GetPrettyName(props)
  return "Sony Bravia TV v" .. PluginInfo.Version
end

-- Input sources offered by the plugin. Shared by the layout (ComboBox choices) and
-- the runtime (command lookup), so it lives at file scope where both can see it.
-- Kind is transport-neutral; each driver maps it to its own wire value.
InputList = {
  { Label = "HDMI 1",      Kind = "HDMI",      Number = 1 },
  { Label = "HDMI 2",      Kind = "HDMI",      Number = 2 },
  { Label = "HDMI 3",      Kind = "HDMI",      Number = 3 },
  { Label = "HDMI 4",      Kind = "HDMI",      Number = 4 },
  { Label = "Composite 1", Kind = "Composite", Number = 1 },
  { Label = "Component 1", Kind = "Component", Number = 1 },
  { Label = "PC 1",        Kind = "PC",        Number = 1 }
}

InputChoices = {}
for _, item in ipairs(InputList) do
  table.insert(InputChoices, item.Label)
end

-- Optional function used if plugin has multiple pages
PageNames = { "Control", "Setup" }
function GetPages(props)
  local pages = {}
  --[[ #include "pages.lua" ]]
  return pages
end

-- Optional function to define model if plugin supports more than one model
function GetModel(props)
  local model = {}
  --[[ #include "model.lua" ]]
  return model
end

-- Define User configurable Properties of the plugin
function GetProperties()
  local props = {}
  --[[ #include "properties.lua" ]]
  return props
end

-- Optional function to define pins on the plugin that are not connected to a Control
function GetPins(props)
  local pins = {}
  --[[ #include "pins.lua" ]]
  return pins
end

-- Optional function to update available properties when properties are altered by the user
function RectifyProperties(props)
  --[[ #include "rectify_properties.lua" ]]
  return props
end

-- Optional function to define components used within the plugin
function GetComponents(props)
  local components = {}
  --[[ #include "components.lua" ]]
  return components
end

-- Optional function to define wiring of components used within the plugin
function GetWiring(props)
  local wiring = {}
  --[[ #include "wiring.lua" ]]
  return wiring
end

-- Defines the Controls used within the plugin
function GetControls(props)
  local ctrls = {}
  --[[ #include "controls.lua" ]]
  return ctrls
end

-- Layout of controls and graphics for the plugin UI to display
function GetControlLayout(props)
  local layout = {}
  local graphics = {}
  --[[ #include "layout.lua" ]]
  return layout, graphics
end

-- Start event based logic
if Controls then
  --[[ #include "runtime.lua" ]]
end
