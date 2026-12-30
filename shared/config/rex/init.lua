-- Splits (cmd+d, shift+cmd+d) and pane focus (alt+cmd+arrows) are Rex defaults.
rex.bind("shift+cmd+r", "client.tab.rename")

-- Vim-style pane focus, carried over from wezterm.lua
rex.bind("alt+h", "pane.focus", { direction = "left" })
rex.bind("alt+j", "pane.focus", { direction = "down" })
rex.bind("alt+k", "pane.focus", { direction = "up" })
rex.bind("alt+l", "pane.focus", { direction = "right" })

-- Rex preview.25 has no built-in Pi resume rule; this matches the one newer Rex ships.
-- Pi 1.7+ reports `pi --session <uuid>`, which this trusts.
rex.set("resume.trust.pi", {
  command = { "pi", "--session", rex.match.uuid },
})

-- Needs a Light that reports `light --session <uuid>` itself (jdtzmn/light#203);
-- without that report this rule matches nothing.
rex.set("resume.trust.light", {
  command = { "light", "--session", rex.match.uuid },
})
