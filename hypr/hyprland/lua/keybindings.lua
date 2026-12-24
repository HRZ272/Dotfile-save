---@module 'hl'

-- 1:1 перенос keybindings.conf
-- bind   -> hl.bind(...)
-- bindl  -> { locked = true }
-- binde  -> { repeating = true }
-- bindel -> { locked = true, repeating = true }
-- bindm  -> { mouse = true }
-- bindp  -> без опций (флаг 'p' в 0.56 не имеет отдельного эффекта)

--####################
--##   PROGRAMS   ###
--####################

local terminal        = "kitty"
local fileManager     = "nautilus"
local editor          = "vscodium"
local browser         = "chromium"
local passwordManager = "keepassxc"

--##################
--## KEYBINDINGS ###
--##################

local mainMod     = "SUPER"
local ctrlMod     = "SUPER + CTRL"
local ctrlShiftMod = "SUPER + CTRL + SHIFT"

-- Application shortcuts
hl.bind(mainMod .. " + W", hl.dsp.exec_cmd("uwsm app -- " .. terminal))
hl.bind(mainMod .. " + SHIFT + W", hl.dsp.exec_cmd("uwsm app -- " .. terminal, {
    float = true,
    size = "700 400",
    move = { "monitor_w*0.6", "monitor_h*0.1" },
}))
hl.bind(mainMod .. " + T", hl.dsp.exec_cmd("tor-browser"))
hl.bind(mainMod .. " + X", hl.dsp.exec_cmd("~/.config/waybar/scripts/weather_popup.py"))
hl.bind("ALT + S", hl.dsp.exec_cmd("pkill -SIGUSR1 -f gpu-screen-recorder"))
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd("uwsm app -- " .. fileManager))
hl.bind(mainMod .. " + C", hl.dsp.exec_cmd("uwsm app -- " .. editor))
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd("uwsm app -- " .. browser))
hl.bind(mainMod .. " + K", hl.dsp.exec_cmd("uwsm app -- " .. passwordManager))

hl.bind(mainMod .. " + SHIFT + E", hl.dsp.exec_cmd("magick -size 1920x1080 canvas:black png:- | satty --filename -"))

hl.bind(mainMod .. " + R", hl.dsp.exec_cmd("vicinae toggle"))

hl.bind(mainMod .. " + V", hl.dsp.exec_cmd("vicinae vicinae://launch/clipboard/history"))
hl.bind(mainMod .. " + N", hl.dsp.exec_cmd("swaync-client -t -sw"))

-- Change wallpaper
hl.bind(mainMod .. " + ALT + P", hl.dsp.exec_cmd("~/.config/bin/change-wall.sh ~/Pictures/Wallpapers"))
hl.bind(mainMod .. " + SHIFT + P", hl.dsp.exec_cmd("~/.config/bin/wall-selector.sh ~/Pictures/Wallpapers"))

-- Toggle Waybar
hl.bind(mainMod .. " + ESCAPE", hl.dsp.exec_cmd("killall waybar && waybar"))

-- Toggle Microphone
hl.bind(mainMod .. " + M", hl.dsp.exec_cmd("~/.config/bin/mic-control.sh m"))

-- Screen Recording
hl.bind(mainMod .. " + SHIFT + R", hl.dsp.exec_cmd("~/.config/bin/record.sh"))

-- Toggle NoScreenShare
hl.bind(mainMod .. " + H", hl.dsp.exec_cmd("~/.config/bin/toggle-noscreenshare.sh"))

-- Sessions and power
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd("loginctl lock-session"))
hl.bind(mainMod .. " + P", hl.dsp.exec_cmd("~/.config/bin/logout-launch.sh"))
hl.bind(mainMod .. " + ALT + D", hl.dsp.dpms(), { locked = true }) -- Toggle display
hl.bind(mainMod .. " + ALT + S", hl.dsp.exec_cmd("systemctl suspend"), { locked = true })

-- Screenshots
hl.bind("Print", hl.dsp.exec_cmd("hyprshot -m output -t 1500 -o ~/Pictures/Screen -f $(date +%F_%H-%M-%S)_hyprshot.png"))
hl.bind("SHIFT + Print", hl.dsp.exec_cmd("hyprshot -m region -t 1500 -o ~/Pictures/Screen -f $(date +%F_%H-%M-%S)_hyprshot.png"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.exec_cmd("grim -g \"$(slurp -d)\" -t ppm - | satty --filename - --actions-on-enter save-to-clipboard,save-to-file,exit"))
hl.bind(mainMod .. " + PRINT", hl.dsp.exec_cmd("~/.config/bin/screenshot-zipline.sh"))

-- Zoom

local function zoom(delta)
    local current = hl.get_config("cursor.zoom_factor")
    local next = math.max(1.0, current + delta)

    hl.config({
        cursor = {
            zoom_factor = next
        }
    })
end

hl.bind(mainMod .. " + Z", function()
    zoom(0.3)
end, { repeating = true })

hl.bind(mainMod .. " + mouse_down", function()
    zoom(0.5)
end)

hl.bind(mainMod .. " + mouse_up", function()
    zoom(-0.5)
end)

hl.bind(mainMod .. " + SHIFT + Z", function()
    hl.config({
        cursor = {
            zoom_factor = 1.0
        }
    })
end)

-- Window management
hl.bind(mainMod .. " + Q", hl.dsp.window.close())

hl.bind(mainMod .. " + D", hl.dsp.layout("togglesplit")) -- dwindle
hl.bind(mainMod .. " + SHIFT + A", hl.dsp.window.pseudo()) -- dwindle
hl.bind(mainMod .. " + F", hl.dsp.window.float())
hl.bind(mainMod .. " + S", hl.dsp.window.pin())

hl.bind(mainMod .. " + A", hl.dsp.window.fullscreen({ mode = "maximized" }))
hl.bind("F11", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
hl.bind(mainMod .. " + ALT + F", hl.dsp.window.fullscreen({ mode = "fullscreen" }))

hl.bind("ALT + Tab", hl.dsp.window.cycle_next())
hl.bind("ALT + Tab", hl.dsp.window.bring_to_top())

-- Move focus with mainMod + arrow keys
hl.bind(mainMod .. " + left", hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up", hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down", hl.dsp.focus({ direction = "down" }))

-- Resize with mainMod + CONTROL + arrow keys
hl.bind(mainMod .. " + CONTROL + right", hl.dsp.window.resize({ x = 24, y = 0, relative = true }), { repeating = true })
hl.bind(mainMod .. " + CONTROL + left", hl.dsp.window.resize({ x = -24, y = 0, relative = true }), { repeating = true })
hl.bind(mainMod .. " + CONTROL + up", hl.dsp.window.resize({ x = 0, y = -24, relative = true }), { repeating = true })
hl.bind(mainMod .. " + CONTROL + down", hl.dsp.window.resize({ x = 0, y = 24, relative = true }), { repeating = true })

-- Move windows with mainMod + SHIFT + arrow keys
hl.bind("SUPER + SHIFT + right", hl.dsp.window.move({ direction = "right" }))
hl.bind("SUPER + SHIFT + left", hl.dsp.window.move({ direction = "left" }))
hl.bind("SUPER + SHIFT + up", hl.dsp.window.move({ direction = "up" }))
hl.bind("SUPER + SHIFT + down", hl.dsp.window.move({ direction = "down" }))

-- Switch workspaces with mainMod + [0-9]
hl.bind(mainMod .. " + 1", hl.dsp.focus({ workspace = 1 }))
hl.bind(mainMod .. " + 2", hl.dsp.focus({ workspace = 2 }))
hl.bind(mainMod .. " + 3", hl.dsp.focus({ workspace = 3 }))
hl.bind(mainMod .. " + 4", hl.dsp.focus({ workspace = 4 }))
hl.bind(mainMod .. " + 5", hl.dsp.focus({ workspace = 5 }))
hl.bind(ctrlMod .. " + 1", hl.dsp.focus({ workspace = 6 }))
hl.bind(ctrlMod .. " + 2", hl.dsp.focus({ workspace = 7 }))
hl.bind(ctrlMod .. " + 3", hl.dsp.focus({ workspace = 8 }))
hl.bind(ctrlMod .. " + 4", hl.dsp.focus({ workspace = 9 }))
hl.bind(ctrlMod .. " + 5", hl.dsp.focus({ workspace = 10 }))

-- Move active window to a workspace with mainMod + SHIFT + [0-9]
hl.bind(mainMod .. " + SHIFT + 1", hl.dsp.window.move({ workspace = 1 }))
hl.bind(mainMod .. " + SHIFT + 2", hl.dsp.window.move({ workspace = 2 }))
hl.bind(mainMod .. " + SHIFT + 3", hl.dsp.window.move({ workspace = 3 }))
hl.bind(mainMod .. " + SHIFT + 4", hl.dsp.window.move({ workspace = 4 }))
hl.bind(mainMod .. " + SHIFT + 5", hl.dsp.window.move({ workspace = 5 }))
hl.bind(ctrlShiftMod .. " + 1", hl.dsp.window.move({ workspace = 6 }))
hl.bind(ctrlShiftMod .. " + 2", hl.dsp.window.move({ workspace = 7 }))
hl.bind(ctrlShiftMod .. " + 3", hl.dsp.window.move({ workspace = 8 }))
hl.bind(ctrlShiftMod .. " + 4", hl.dsp.window.move({ workspace = 9 }))
hl.bind(ctrlShiftMod .. " + 5", hl.dsp.window.move({ workspace = 10 }))

-- Special workspace (scratchpad)
hl.bind(mainMod .. " + TAB", hl.dsp.workspace.toggle_special("scratchpad"))
hl.bind(mainMod .. " + SHIFT + TAB", hl.dsp.window.move({ workspace = "special:scratchpad" }))

-- Scroll through existing workspaces with mainMod + scroll
-- bind = $mainMod, mouse_down, workspace, e+1
-- bind = $mainMod, mouse_up, workspace, e-1

-- Move/resize windows with mainMod + LMB/RMB and dragging
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- Multimedia keys
hl.bind(mainMod .. " + F3", hl.dsp.exec_cmd("~/.config/bin/volume-control.sh d"), { locked = true, repeating = true })
hl.bind(mainMod .. " + F4", hl.dsp.exec_cmd("~/.config/bin/volume-control.sh i"), { locked = true, repeating = true })
hl.bind(mainMod .. " + F5", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true, repeating = true })

-- Laptop multimedia keys for volume and LCD brightness
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("~/.config/bin/volume-control.sh d"), { locked = true, repeating = true })
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("~/.config/bin/volume-control.sh i"), { locked = true, repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("~/.config/bin/volume-control.sh m"), { locked = true, repeating = true })
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("~/.config/bin/mic-control.sh m"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("~/.config/bin/brightness-control.sh -o d"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("~/.config/bin/brightness-control.sh -o i"), { locked = true, repeating = true })

-- Requires playerctl
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })

hl.bind(mainMod .. " + ALT + T", hl.dsp.exec_cmd("~/.config/bin/theme-switch toggle"))

hl.bind("ALT + code:56", hl.dsp.exec_cmd("~/.config/bin/theme-switch newtab"), { non_consuming = true })
