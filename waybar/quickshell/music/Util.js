.pragma library

// ── шрифт ──
var FONT = "JetBrainsMono Nerd Font"

// ── Catppuccin Mocha (0..1) ──
var LAVENDER = [0.706, 0.745, 0.996]
var MAUVE    = [0.796, 0.651, 0.969]
var BLUE     = [0.537, 0.706, 0.980]
var SKY      = [0.537, 0.863, 0.922]
var TEAL     = [0.580, 0.886, 0.835]
var GREEN    = [0.651, 0.890, 0.631]
var YELLOW   = [0.976, 0.886, 0.686]
var PEACH    = [0.980, 0.702, 0.529]
var RED      = [0.953, 0.545, 0.659]
var TEXT     = [0.804, 0.839, 0.957]
var SUBTEXT  = [0.651, 0.678, 0.784]
var TINT     = [0.130, 0.130, 0.250]
var WHITE    = [1.0, 1.0, 1.0]

function clamp(x, a, b) {
    if (a === undefined) a = 0
    if (b === undefined) b = 1
    return x < a ? a : x > b ? b : x
}
function lerp(a, b, t) { return a + (b - a) * t }
function mix(c1, c2, t) { return [lerp(c1[0], c2[0], t), lerp(c1[1], c2[1], t), lerp(c1[2], c2[2], t)] }
function rgba(c, a) { return Qt.rgba(c[0], c[1], c[2], a === undefined ? 1 : a) }

// цвет по нагрузке / температуре (массив rgb)
function loadRgb(p) {
    p = clamp(p, 0, 100)
    if (p < 50) return mix(GREEN, YELLOW, p / 50)
    if (p < 80) return mix(YELLOW, PEACH, (p - 50) / 30)
    return mix(PEACH, RED, (p - 80) / 20)
}
function tempRgb(t) { return t < 60 ? GREEN : t < 80 ? PEACH : RED }

// ── форматирование ──
function fmtBytes(b) {
    var units = [["TB", Math.pow(1024, 4)], ["GB", Math.pow(1024, 3)], ["MB", 1024 * 1024], ["KB", 1024]]
    for (var i = 0; i < units.length; i++) {
        if (b >= units[i][1]) {
            var v = b / units[i][1]
            return (v < 100 ? v.toFixed(1) : v.toFixed(0)) + " " + units[i][0]
        }
    }
    return b.toFixed(0) + " B"
}
function fmtSpeed(bps) {
    if (bps < 1024) return bps.toFixed(0) + " B/s"
    if (bps < 1024 * 1024) return (bps / 1024).toFixed(0) + " KB/s"
    return (bps / 1024 / 1024).toFixed(1) + " MB/s"
}
function fmtUptime(sec) {
    var d = Math.floor(sec / 86400), h = Math.floor((sec % 86400) / 3600), m = Math.floor((sec % 3600) / 60)
    if (d) return d + " д " + h + " ч"
    if (h) return h + " ч " + m + " мин"
    return m + " мин"
}
function pluralThreads(n) {
    if (n % 10 === 1 && n % 100 !== 11) return n + " поток"
    if (n % 10 >= 2 && n % 10 <= 4 && !(n % 100 >= 12 && n % 100 <= 14)) return n + " потока"
    return n + " потоков"
}
function shortMount(m, limit) {
    if (limit === undefined) limit = 20
    return m.length <= limit ? m : "…" + m.slice(m.length - (limit - 1))
}

// ── для color-значений (QML color, а не массивов) ──
function mixc(c1, c2, t) {
    c1 = Qt.color(c1)
    c2 = Qt.color(c2)
    return Qt.rgba(lerp(c1.r, c2.r, t), lerp(c1.g, c2.g, t), lerp(c1.b, c2.b, t), 1)
}
function fmtTime(sec) {
    sec = Math.max(0, Math.floor(sec))
    var s = sec % 60
    return Math.floor(sec / 60) + ":" + (s < 10 ? "0" : "") + s
}
