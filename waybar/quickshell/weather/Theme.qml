pragma Singleton
import QtQuick
import QtQuick.Shapes

QtObject {
    // ═══════════════ НАСТРОЙКИ ═══════════════
    readonly property string lat: "55.697726"
    readonly property string lon: "37.321721"
    readonly property string wlang: "ru"            // язык описаний wttr.in

    readonly property string anchorMode: "center"   // "center" | "left" | "right"
    readonly property int xOffset: 80               // отступ от края (только для left / right)
    readonly property int topTarget: 40             // отступ сверху (под waybar)
    readonly property string ns: "weather_popup"    // namespace для layerrule

    readonly property real cardOpacity: 0.96        // < 1 → сквозь карточку виден blur композитора
    readonly property int openMs: 550
    readonly property int closeMs: 260
    readonly property int refreshSec: 900           // автообновление, пока окно открыто
    readonly property string font: "JetBrainsMono Nerd Font"

    // Shape.CurveRenderer (Qt ≥ 6.6) — сглаженные векторы без MSAA.
    // Если что-то рисуется криво — поставь Shape.GeometryRenderer (включится MSAA-слой).
    readonly property int renderer: Shape.CurveRenderer

    // ═══════════════ ГЕОМЕТРИЯ ═══════════════
    readonly property int cardW: 780
    readonly property int cardRadius: 24
    readonly property int pad: 16
    readonly property int m: 22                     // запас вокруг карточки под тень
    readonly property int headH: 68
    readonly property int gap: 9
    readonly property int fullW: cardW - 2 * pad
    readonly property int curH: 104
    readonly property int dayH: 252
    readonly property real dayW: (fullW - 2 * gap) / 3

    // раскрывающиеся блоки: неделя и «все часы» выбранного дня
    readonly property int btnH: 30                  // кнопка «Показать неделю»
    readonly property int weekH: 120                // ряд ещё 4 дней
    readonly property int detailH: 240              // панель по часам
    readonly property real chipW: (fullW - 3 * gap) / 4
    readonly property int cardH: headH + curH + gap + dayH + gap + btnH + pad                    // свёрнутая
    readonly property int maxCardH: cardH + gap + weekH + gap + detailH                          // всё раскрыто

    // внутри блока дня
    readonly property int lblY: 110
    readonly property int plotTop: 128
    readonly property int plotH: 46
    readonly property int hrY: plotTop + plotH + 8
    readonly property int barBase: 212
    readonly property int barH: 12
    readonly property int footDiv: 224
    readonly property int footY: 233
    readonly property int chX0: 20

    // ═══════════════ Catppuccin Mocha ═══════════════
    readonly property color lavender: "#b4befe"
    readonly property color mauve: "#cba6f7"
    readonly property color blue: "#89b4fa"
    readonly property color sky: "#89dceb"
    readonly property color teal: "#94e2d5"
    readonly property color green: "#a6e3a1"
    readonly property color yellow: "#f9e2af"
    readonly property color peach: "#fab387"
    readonly property color red: "#f38ba8"
    readonly property color text: "#cdd6f4"
    readonly property color subtext: "#a6adc8"
    readonly property color white: "#ffffff"

    readonly property var months: ["", "янв", "фев", "мар", "апр", "мая", "июн", "июл", "авг", "сен", "окт", "ноя", "дек"]
    readonly property var weekdays: ["ПОНЕДЕЛЬНИК", "ВТОРНИК", "СРЕДА", "ЧЕТВЕРГ", "ПЯТНИЦА", "СУББОТА", "ВОСКРЕСЕНЬЕ"]

    // ═══════════════ ПОМОЩНИКИ ═══════════════
    function a(c, al) { return Qt.rgba(c.r, c.g, c.b, al) }

    function mix(c1, c2, t) {
        return Qt.rgba(c1.r + (c2.r - c1.r) * t, c1.g + (c2.g - c1.g) * t, c1.b + (c2.b - c1.b) * t, 1)
    }

    readonly property var tempStops: [[-25, blue], [-8, sky], [2, teal], [12, green], [20, yellow], [27, peach], [34, red]]

    function tempCol(v) {
        const st = tempStops
        if (v <= st[0][0]) return st[0][1]
        for (let i = 0; i < st.length - 1; i++) {
            const A = st[i], B = st[i + 1]
            if (v <= B[0]) return mix(A[1], B[1], (v - A[0]) / (B[0] - A[0]))
        }
        return st[st.length - 1][1]
    }

    function uvCol(u) { return u < 3 ? green : u < 6 ? yellow : u < 8 ? peach : red }

    function tStr(v) {
        v = Math.round(v)
        if (v === 0) return "0°"
        return v > 0 ? "+" + v + "°" : "−" + (-v) + "°"
    }

    function condColor(kind) {
        switch (kind) {
        case "clear": return peach
        case "partly": return yellow
        case "fog": return subtext
        case "rain": return blue
        case "sleet": return sky
        case "snow": return mix(sky, white, 0.4)
        case "thunder": return mauve
        default: return lavender   // cloud, clear_night, partly_night
        }
    }

    // SVG-пути (по часовой стрелке — для union через WindingFill)
    function rr(x, y, w, h, r) {
        r = Math.max(0, Math.min(r, w / 2, h / 2))
        return `M ${x + r} ${y} L ${x + w - r} ${y} A ${r} ${r} 0 0 1 ${x + w} ${y + r} ` +
               `L ${x + w} ${y + h - r} A ${r} ${r} 0 0 1 ${x + w - r} ${y + h} ` +
               `L ${x + r} ${y + h} A ${r} ${r} 0 0 1 ${x} ${y + h - r} ` +
               `L ${x} ${y + r} A ${r} ${r} 0 0 1 ${x + r} ${y} Z `
    }

    // против часовой — «дырка» внутри кольца
    function rrCCW(x, y, w, h, r) {
        r = Math.max(0, Math.min(r, w / 2, h / 2))
        return `M ${x + r} ${y} A ${r} ${r} 0 0 0 ${x} ${y + r} L ${x} ${y + h - r} ` +
               `A ${r} ${r} 0 0 0 ${x + r} ${y + h} L ${x + w - r} ${y + h} ` +
               `A ${r} ${r} 0 0 0 ${x + w} ${y + h - r} L ${x + w} ${y + r} ` +
               `A ${r} ${r} 0 0 0 ${x + w - r} ${y} Z `
    }

    function circ(cx, cy, r) {
        return `M ${cx - r} ${cy} A ${r} ${r} 0 1 1 ${cx + r} ${cy} A ${r} ${r} 0 1 1 ${cx - r} ${cy} Z `
    }
}
