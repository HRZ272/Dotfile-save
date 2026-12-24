import QtQuick
import Quickshell
import Quickshell.Io
import "WeatherLogic.js" as Logic

// Загрузка прогноза с wttr.in (curl) + кэш на диске + парсинг в компактную структуру
Scope {
    id: root
    property var fc: null
    property real updated: 0          // ms since epoch
    property string err: ""
    property bool loading: false
    property bool active: false       // автообновление, пока окно открыто
    property bool gotData: false

    // ── неделя + почасовка (Open-Meteo, грузится лениво — только когда нужна) ──
    property var week: null
    property real weekUpdated: 0
    property string weekErr: ""
    property bool weekLoading: false
    property bool weekWanted: false      // Card ставит true, пока открыта неделя/часы
    property bool weekGot: false

    readonly property string url: "https://wttr.in/" + Theme.lat + "," + Theme.lon + "?format=j1&lang=" + Theme.wlang
    readonly property string weekUrl: "https://api.open-meteo.com/v1/forecast?latitude=" + Theme.lat + "&longitude=" + Theme.lon
        + "&hourly=temperature_2m,apparent_temperature,relative_humidity_2m,precipitation,precipitation_probability,weather_code,wind_speed_10m,is_day"
        + "&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,uv_index_max,sunrise,sunset"
        + "&timezone=auto&forecast_days=7&wind_speed_unit=kmh"
    readonly property string weekCachePath: Quickshell.env("HOME") + "/.cache/weather_quickshell_week.json"
    readonly property string cachePath: Quickshell.env("HOME") + "/.cache/weather_quickshell.json"

    function refresh() {
        if (loading) return
        loading = true
        gotData = false
        proc.running = true
    }

    function refreshIfStale(maxAgeSec) {
        if (!fc || Date.now() - updated > maxAgeSec * 1000) refresh()
    }

    function weekIsToday() {
        return week && week.days.length > 0 && Logic.sameDay(week.days[0].date, new Date())
    }

    function refreshWeek() {
        if (weekLoading) return
        weekLoading = true
        weekGot = false
        weekErr = ""
        weekProc.running = true
    }

    function refreshWeekIfStale(maxAgeSec) {
        if (!week || !weekIsToday() || Date.now() - weekUpdated > maxAgeSec * 1000) refreshWeek()
    }

    function onWeekFetched(text) {
        if (!text) return
        try {
            const data = JSON.parse(text)
            week = Logic.parseWeek(data)
            weekUpdated = Date.now()
            weekErr = ""
            weekGot = true
            weekCache.setText(JSON.stringify({ ts: weekUpdated, data: data }))
        } catch (e) {
            weekErr = String(e.message || e)
        }
        weekLoading = false
    }

    function onFetched(text) {
        if (!text) return
        try {
            const data = JSON.parse(text)
            fc = parse(data)
            updated = Date.now()
            err = ""
            gotData = true
            cache.setText(JSON.stringify({ ts: updated, data: data }))
        } catch (e) {
            err = String(e.message || e)
        }
        loading = false
    }

    Process {
        id: proc
        command: ["curl", "-fsS", "-m", "12", "-A", "curl/8.0", root.url]
        stdout: StdioCollector { onStreamFinished: root.onFetched(text) }
        stderr: StdioCollector { id: errOut }
        onExited: (code, status) => {
            if (code !== 0) {
                root.err = errOut.text.trim() || ("curl завершился с кодом " + code)
                root.loading = false
            } else if (!root.gotData) {
                root.err = "пустой ответ"
                root.loading = false
            }
        }
    }

    Process {
        id: weekProc
        command: ["curl", "-fsS", "-m", "15", "-A", "curl/8.0", root.weekUrl]
        stdout: StdioCollector { onStreamFinished: root.onWeekFetched(text) }
        stderr: StdioCollector { id: weekErrOut }
        onExited: (code, status) => {
            if (code !== 0) {
                root.weekErr = weekErrOut.text.trim() || ("curl завершился с кодом " + code)
                root.weekLoading = false
            } else if (!root.weekGot && root.weekErr === "") {
                root.weekErr = "пустой ответ"
                root.weekLoading = false
            }
        }
    }

    FileView {
        id: weekCache
        path: root.weekCachePath
        onLoaded: {
            try {
                const o = JSON.parse(weekCache.text())
                if (!root.week) {
                    const w = Logic.parseWeek(o.data)
                    if (Logic.sameDay(w.days[0].date, new Date())) {   // вчерашний кэш не нужен
                        root.week = w
                        root.weekUpdated = o.ts || 0
                    }
                }
            } catch (e) {}
        }
    }

    FileView {
        id: cache
        path: root.cachePath
        onLoaded: {
            try {
                const o = JSON.parse(cache.text())
                if (!root.fc) {
                    root.fc = root.parse(o.data)
                    root.updated = o.ts || 0
                }
            } catch (e) {}
        }
    }

    Timer {
        interval: Theme.refreshSec * 1000
        repeat: true
        running: root.active
        onTriggered: {
            root.refresh()
            if (root.weekWanted) root.refreshWeek()
        }
    }

    // ───────── парсинг ─────────
    readonly property var codeSets: ({
        clear: ["113"], partly: ["116"], fog: ["143", "248", "260"],
        thunder: ["200", "386", "389", "392"],
        snow: ["227", "230", "323", "326", "329", "332", "335", "338", "368", "371", "395"],
        sleet: ["179", "182", "185", "281", "284", "311", "314", "317", "320", "350", "362", "365", "374", "377"],
        rain: ["176", "263", "266", "293", "296", "299", "302", "305", "308", "353", "356", "359"]
    })

    function iconKind(code, night) {
        code = String(code)
        const s = codeSets
        if (s.clear.indexOf(code) >= 0) return night ? "clear_night" : "clear"
        if (s.partly.indexOf(code) >= 0) return night ? "partly_night" : "partly"
        if (s.fog.indexOf(code) >= 0) return "fog"
        if (s.thunder.indexOf(code) >= 0) return "thunder"
        if (s.snow.indexOf(code) >= 0) return "snow"
        if (s.sleet.indexOf(code) >= 0) return "sleet"
        if (s.rain.indexOf(code) >= 0) return "rain"
        return "cloud"
    }

    function windDir(deg) {
        const dirs = ["С", "СВ", "В", "ЮВ", "Ю", "ЮЗ", "З", "СЗ"]
        return dirs[Math.round(parseFloat(deg) / 45) % 8]
    }

    function pad2(n) { return (n < 10 ? "0" : "") + n }

    // '08:13 AM' → [минуты от полуночи, '08:13']
    function parse12(s) {
        s = (s || "").trim()
        const m = /(\d+):(\d+)\s*(AM|PM)/i.exec(s)
        if (!m) return [null, s]
        let h = parseInt(m[1]) % 12
        if (m[3].toUpperCase() === "PM") h += 12
        const mi = parseInt(m[2])
        return [h * 60 + mi, pad2(h) + ":" + pad2(mi)]
    }

    function desc(item) {
        const v = item["lang_" + Theme.wlang]
        return ((v && v.length) ? v[0].value : item.weatherDesc[0].value).trim()
    }

    function parse(data) {
        const cur = data.current_condition[0]
        const days = []
        for (const d of data.weather.slice(0, 3)) {
            const astro = d.astronomy[0]
            const hours = d.hourly.map(h => {
                const code = String(h.weatherCode || "113")
                const k = iconKind(code, false)
                return {
                    h: Math.floor(parseInt(h.time) / 100),
                    t: Math.trunc(parseFloat(h.tempC)),
                    p: parseFloat(h.precipMM || 0) || 0,
                    code: code,
                    snowy: k === "snow" || k === "sleet"
                }
            })
            const mid = d.hourly.length > 4 ? d.hourly[4] : d.hourly[Math.floor(d.hourly.length / 2)]
            const sr = parse12(astro.sunrise), ss = parse12(astro.sunset)
            const ymd = d.date.split("-").map(Number)
            days.push({
                date: new Date(ymd[0], ymd[1] - 1, ymd[2]),
                max: Math.trunc(parseFloat(d.maxtempC)), min: Math.trunc(parseFloat(d.mintempC)),
                kind: iconKind(mid.weatherCode || "113", false),
                desc: desc(mid),
                hours: hours,
                sunrise: sr[1], sunset: ss[1], srMin: sr[0], ssMin: ss[0],
                moon: astro.moon_phase || "",
                uv: parseFloat(d.uvIndex || 0) || 0,
                precip: hours.reduce((a, x) => a + x.p, 0)
            })
        }
        if (!days.length) throw new Error("пустой прогноз")

        const d0 = days[0]
        const now = new Date()
        const nmin = now.getHours() * 60 + now.getMinutes()
        const night = d0.srMin !== null && d0.ssMin !== null && (nmin < d0.srMin || nmin > d0.ssMin)
        const c = {
            temp: Math.trunc(parseFloat(cur.temp_C)), feels: Math.trunc(parseFloat(cur.FeelsLikeC)),
            kind: iconKind(cur.weatherCode || "113", night), desc: desc(cur),
            humid: Math.trunc(parseFloat(cur.humidity)), wspd: Math.trunc(parseFloat(cur.windspeedKmph)),
            wdeg: parseFloat(cur.winddirDegree || 0), wdir: windDir(cur.winddirDegree || 0),
            vis: Math.trunc(parseFloat(cur.visibility)), pres: Math.trunc(parseFloat(cur.pressure)),
            uv: parseFloat(cur.uvIndex || d0.uv) || 0
        }
        return { cur: c, days: days }
    }
}
