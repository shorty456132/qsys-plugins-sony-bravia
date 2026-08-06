-- Transport is a design-time choice: it changes which pins and setup controls exist.
table.insert(props, {
  Name = "Connection Method",
  Type = "enum",
  Choices = { "TCP/IP", "RS-232" },
  Value = "TCP/IP"
})

table.insert(props, {
  Name = "Debug Print",
  Type = "boolean",
  Value = false
})
