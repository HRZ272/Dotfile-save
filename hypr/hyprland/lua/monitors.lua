---@module 'hl'

-- 1:1 перенос monitors.conf

--################
--## MONITORS ###
--################

-- https://wiki.hyprland.org/Configuring/Monitors/
hl.monitor({ output = "HDMI-A-1", mode = "1920x1080@180", position = "0x0", scale = "1" })
hl.monitor({ output = "DP-1", mode = "1920x1080@180", position = "1920x0", scale = "1" })
-- Mirroring the first monitor on the second
-- hl.monitor({ output = "HDMI-A-1", mode = "highres", position = "auto", scale = "1", mirror = "eDP-1" })
