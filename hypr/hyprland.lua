---@module 'hl'

-- Точка входа Lua-конфига Hyprland 0.55+.
-- Порядок require = порядок source в hyprland.conf.
--
-- Чтобы реально переехать: переименовать этот файл в
--   ~/.config/hypr/hyprland.lua
-- (Hyprland ищет именно hyprland.lua; пока файл называется
-- hyprland_after_the_DDAY.lua, он не подхватывается и работает старый .conf)

local general     = require("hyprland/lua/general")
local autostart   = require("hyprland/lua/autostart")
local monitors    = require("hyprland/lua/monitors")
local keybindings = require("hyprland/lua/keybindings")
local rules       = require("hyprland/lua/rules")
