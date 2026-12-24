pragma Singleton
import QtQuick
import Quickshell

Singleton {
    // Catppuccin Mocha
    readonly property color lavender: "#b4befe"
    readonly property color mauve:    "#cba6f7"
    readonly property color blue:     "#89b4fa"
    readonly property color teal:     "#94e2d5"
    readonly property color peach:    "#fab387"
    readonly property color green:    "#a6e3a1"
    readonly property color red:      "#f38ba8"
    readonly property color text:     "#cdd6f4"
    readonly property color subtext:  "#a6adc8"
    readonly property color tint:     Qt.rgba(0.130, 0.130, 0.250, 1)
    readonly property color white:    "#ffffff"

    readonly property string font: "JetBrainsMono Nerd Font"

    function mix(a, b, t) {
        return Qt.rgba(a.r + (b.r - a.r) * t,
                       a.g + (b.g - a.g) * t,
                       a.b + (b.b - a.b) * t, 1);
    }

    function alpha(c, a) {
        return Qt.rgba(c.r, c.g, c.b, a);
    }

    function clamp(x, a, b) {
        return x < a ? a : (x > b ? b : x);
    }
}
