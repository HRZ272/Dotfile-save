.pragma library

// Чистая логика для недельного прогноза (Open-Meteo). Без зависимостей от QML.

// ── WMO weather_code → вид иконки ──
function wmoKind(code, night) {
    code = Number(code)
    if (code === 0 || code === 1) return night ? "clear_night" : "clear"
    if (code === 2) return night ? "partly_night" : "partly"
    if (code === 3) return "cloud"
    if (code === 45 || code === 48) return "fog"
    if ([56, 57, 66, 67].indexOf(code) >= 0) return "sleet"
    if ([51, 53, 55, 61, 63, 65, 80, 81, 82].indexOf(code) >= 0) return "rain"
    if ([71, 73, 75, 77, 85, 86].indexOf(code) >= 0) return "snow"
    if ([95, 96, 99].indexOf(code) >= 0) return "thunder"
    return "cloud"
}

// ── WMO weather_code → описание по-русски ──
var DESC = {
    0: "Ясно", 1: "Преимущественно ясно", 2: "Переменная облачность", 3: "Пасмурно",
    45: "Туман", 48: "Изморозь, туман",
    51: "Лёгкая морось", 53: "Морось", 55: "Сильная морось",
    56: "Ледяная морось", 57: "Сильная ледяная морось",
    61: "Небольшой дождь", 63: "Дождь", 65: "Сильный дождь",
    66: "Ледяной дождь", 67: "Сильный ледяной дождь",
    71: "Небольшой снег", 73: "Снег", 75: "Сильный снегопад", 77: "Снежные зёрна",
    80: "Небольшой ливень", 81: "Ливень", 82: "Сильный ливень",
    85: "Снежный ливень", 86: "Сильный снежный ливень",
    95: "Гроза", 96: "Гроза с градом", 99: "Сильная гроза с градом"
}

function wmoDesc(code) {
    return DESC[Number(code)] || "—"
}

// ── фаза луны (названия как у wttr.in, их понимает Moon.qml) ──
function moonPhaseName(date) {
    var synodic = 29.530588853
    var ref = Date.UTC(2000, 0, 6, 18, 14)
    var d = (Date.UTC(date.getFullYear(), date.getMonth(), date.getDate(), 12) - ref) / 86400000
    var p = (((d % synodic) + synodic) % synodic) / synodic
    var idx = Math.floor(p * 8 + 0.5) % 8
    return ["New Moon", "Waxing Crescent", "First Quarter", "Waxing Gibbous",
            "Full Moon", "Waning Gibbous", "Last Quarter", "Waning Crescent"][idx]
}

// "2026-12-16T08:56" → { str: "08:56", min: 536 }
function timeParts(iso) {
    if (!iso || iso.length < 16) return { str: "", min: null }
    var h = parseInt(iso.slice(11, 13)), m = parseInt(iso.slice(14, 16))
    return { str: iso.slice(11, 16), min: h * 60 + m }
}

function num(v, dflt) {
    return (v === null || v === undefined || isNaN(v)) ? dflt : Number(v)
}

// ── разбор ответа Open-Meteo ──
function parseWeek(data) {
    if (!data || !data.daily || !data.hourly) throw new Error("неожиданный ответ Open-Meteo")
    var dl = data.daily, hl = data.hourly
    var days = [], byDate = {}

    for (var i = 0; i < dl.time.length; i++) {
        var ymd = dl.time[i].split("-").map(Number)
        var date = new Date(ymd[0], ymd[1] - 1, ymd[2])
        var sr = timeParts(dl.sunrise ? dl.sunrise[i] : ""), ss = timeParts(dl.sunset ? dl.sunset[i] : "")
        var code = num(dl.weather_code[i], 3)
        var day = {
            date: date,
            max: Math.round(num(dl.temperature_2m_max[i], 0)),
            min: Math.round(num(dl.temperature_2m_min[i], 0)),
            code: code, kind: wmoKind(code, false), desc: wmoDesc(code),
            precip: num(dl.precipitation_sum[i], 0),
            uv: num(dl.uv_index_max[i], 0),
            sunrise: sr.str, sunset: ss.str, srMin: sr.min, ssMin: ss.min,
            moon: moonPhaseName(date),
            hours: []
        }
        byDate[dl.time[i]] = day
        days.push(day)
    }

    for (var j = 0; j < hl.time.length; j++) {
        var ts = hl.time[j]
        var dd = byDate[ts.slice(0, 10)]
        if (!dd) continue
        var night = hl.is_day ? num(hl.is_day[j], 1) === 0 : false
        var hc = num(hl.weather_code[j], 3)
        var kind = wmoKind(hc, night)
        var pp = hl.precipitation_probability ? hl.precipitation_probability[j] : null
        dd.hours.push({
            h: parseInt(ts.slice(11, 13)),
            t: Math.round(num(hl.temperature_2m[j], 0)),
            feels: Math.round(num(hl.apparent_temperature[j], 0)),
            p: num(hl.precipitation[j], 0),
            pp: (pp === null || pp === undefined) ? -1 : Math.round(pp),
            code: hc, kind: kind, desc: wmoDesc(hc),
            wind: Math.round(num(hl.wind_speed_10m[j], 0)),
            hum: Math.round(num(hl.relative_humidity_2m[j], 0)),
            night: night,
            snowy: kind === "snow" || kind === "sleet"
        })
    }

    // день без часов нам не нужен
    days = days.filter(function (x) { return x.hours.length > 0 })
    if (!days.length) throw new Error("пустой прогноз")
    return { days: days }
}

function sameDay(a, b) {
    return a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth() && a.getDate() === b.getDate()
}
