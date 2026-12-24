---@module 'hl'

-- 1:1 перенос autostart.conf
-- exec-once -> hl.on("hyprland.start", ...) + hl.exec_cmd(...)

--################
--##   EXEC    ###
--################

hl.on("hyprland.start", function()
    --## Required
    hl.exec_cmd("systemctl --user import-environment WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")
    hl.exec_cmd("dbus-update-activation-environment --all")
    hl.exec_cmd("sleep 1 && dbus-update-activation-environment --systemd WAYLAND_DISPLAY XDG_CURRENT_DESKTOP")
    hl.exec_cmd("uwsm app -- gnome-keyring-daemon --start --components=secrets")
    hl.exec_cmd("uwsm app -- /usr/lib/polkit-gnome/polkit-gnome-authentication-agent-1")

    -- exec-once = uwsm app -- swww-daemon
    hl.exec_cmd("uwsm app -- sleep 0.3; ~/.config/bin/change-wall.sh ~/Pictures/Wallpapers")
    hl.exec_cmd("uwsm app -- qs -c ~/.config/waybar/quickshell/weather -d")
    hl.exec_cmd("uwsm app -- nwg-look -a")
    hl.exec_cmd("sleep 3 && ~/.config/bin/theme-switch restore")
    hl.exec_cmd("uwsm app -- vicinae server")
    hl.exec_cmd("uwsm app -- swaync -c ~/.config/swaync/config.json")
    hl.exec_cmd("uwsm app -- waybar -c ~/.config/waybar/config.jsonc -s ~/.config/waybar/style.css")

    --## Recommended
    hl.exec_cmd("uwsm app -- nm-applet")
    hl.exec_cmd("uwsm app -- blueman-applet")
    --## User programs
    -- hl.exec_cmd("uwsm app -- kdeconnectd")
    -- hl.exec_cmd("uwsm app -- kdeconnect-indicator")

    -- exec-once = [workspace 5 silent] uwsm app -- keepassxc
    hl.exec_cmd("uwsm app -- qs -c /home/horizon/.config/waybar/quickshell/sysinfo/ -d")
    hl.exec_cmd("uwsm app -- qs -c /home/horizon/.config/waybar/quickshell/music/ -d")
    hl.exec_cmd("uwsm app -- qs -p ~/.config/waybar/quickshell/power -d")
    hl.exec_cmd("uwsm app -- qs -p ~/.config/waybar/quickshell/launcher -d")
    hl.exec_cmd("qs -p ~/.config/waybar/quickshell/calendar -d")
    hl.exec_cmd("sleep 3 && ~/.config/bin/theme-switch restore")
end)
