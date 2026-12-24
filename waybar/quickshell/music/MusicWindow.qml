import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.Mpris
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes
import "Util.js" as U

PanelWindow {
    id: win

    // ═════════ ДАННЫЕ ИЗ shell.qml ═════════
    property var player: null            // MprisPlayer или null
    property var helper: null            // Process helper.py (команды — через write)
    property bool helperReady: false
    property var bars: []                // спектр 0..1
    property var artInfo: ({})           // последнее сообщение "art" от helper
    property string paState: "nopactl"   // streams | none | nopactl
    property real paVol: -1
    property int paSeq: 0
    signal dismissed()

    // ═════════ НАСТРОЙКИ ═════════
    readonly property int xOffset: 80
    readonly property int topTarget: 42
    readonly property real cardOpacity: 0.96
    readonly property int bgFps: 15
    readonly property string layerNamespace: "widgetM"
    readonly property bool useRealPlayerVolumeFallback: true

    // ═════════ РАЗМЕРЫ ═════════
    readonly property int cardW: 380
    readonly property int cardH: 240
    readonly property int art: 108
    readonly property int pad: 18
    readonly property int m: 22
    readonly property int tx: pad + art + 18
    readonly property int tw: cardW - tx - pad
    readonly property int seekX0: pad
    readonly property int seekX1: cardW - pad
    readonly property int seekY: 152
    readonly property int ctrlY: 198
    readonly property int volY: 116
    readonly property int volX0: tx + 26
    readonly property int volX1: cardW - pad - 40
    readonly property int nBars: 34

    // ═════════ ОКНО ═════════
    anchors { top: true; left: true }
    margins { left: xOffset - m }
    implicitWidth: cardW + 2 * m
    implicitHeight: topTarget + cardH + m
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: layerNamespace
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
    mask: Region { item: card }

    // ═════════ ПОЯВЛЕНИЕ / ЗАКРЫТИЕ ═════════
    property real cardY: -1000
    readonly property real hiddenY: -(cardH + 26)
    property bool closing: false
    property real ph: 0

    function requestClose() {
        if (closing) return
        closing = true
        openAnim.stop()
        closeAnim.start()
    }
    NumberAnimation {
        id: openAnim
        target: win; property: "cardY"
        from: win.hiddenY; to: win.topTarget
        duration: 600; easing.type: Easing.OutBack; easing.overshoot: 1.5
    }
    NumberAnimation {
        id: closeAnim
        target: win; property: "cardY"
        to: win.hiddenY
        duration: 280; easing.type: Easing.InCubic
        onFinished: win.dismissed()
    }
    Component.onCompleted: {
        cardY = hiddenY
        openAnim.start()
        syncPos()
        sendArt()
        sendPlaying()
        applyVolIn()
    }

    // ═════════ ПЛЕЕР: СОСТОЯНИЕ ═════════
    readonly property bool alive: player !== null
    readonly property bool playing: alive && player.isPlaying
    property int optPlay: -1                       // оптимистичное состояние до ответа плеера
    readonly property bool playingShown: optPlay >= 0 ? optPlay === 1 : playing

    readonly property string title: alive ? (player.trackTitle || "Неизвестный трек") : "Плеер не запущен"
    readonly property string artist: alive ? (player.trackArtist || "Неизвестный исполнитель") : ""
    readonly property string album: alive ? (player.trackAlbum || "") : ""
    readonly property string artUrl: alive ? (player.trackArtUrl || "") : ""
    readonly property string playerName: {
        if (!alive) return ""
        var n = (player.identity || "").slice(0, 16)
        return n
    }
    readonly property real len: (alive && player.lengthSupported) ? Math.max(0, player.length) : 0

    Timer { id: optTimer; interval: 700; onTriggered: win.optPlay = -1 }
    function togglePlay() {
        if (!alive) return
        optPlay = playing ? 0 : 1
        optTimer.restart()
        syncPos()
        player.togglePlaying()
    }
    function nextTrack() { if (alive) player.next() }
    function prevTrack() { if (alive) player.previous() }

    // ── позиция: считаем сами между опросами, как в оригинале ──
    property real posBase: 0
    property real posT: 0
    property real clock: Date.now() / 1000
    property bool dragging: false
    property real dragPos: 0
    readonly property real posNow: {
        var p = posBase
        if (playingShown) p += (clock - posT)
        return len > 0 ? Math.max(0, Math.min(len, p)) : Math.max(0, p)
    }
    readonly property real shownPos: dragging ? dragPos : posNow

    function syncPos() {
        if (!alive || !player.positionSupported) { posBase = 0; posT = Date.now() / 1000; return }
        var now = Date.now() / 1000
        clock = now
        var cur = posNow
        player.positionChanged()
        var np = player.position
        if (playing && Math.abs(np - cur) < 0.6)
            np = cur + (np - cur) * 0.35               // мягкая подстройка без рывков
        posBase = np
        posT = now
    }
    function seekTo(sec) {
        if (!alive || !player.canSeek) return
        sec = Math.max(0, Math.min(len > 0 ? len : sec, sec))
        var now = Date.now() / 1000
        clock = now
        posBase = sec
        posT = now
        player.position = sec
    }
    Timer { interval: 1000; running: win.alive; repeat: true; onTriggered: win.syncPos() }
    property real wavePhase: 0
    FrameAnimation {
        running: win.playingShown
        onTriggered: {
            win.clock = Date.now() / 1000
            win.wavePhase += frameTime * 2.6 * win.waveAmp
        }
    }

    onPlayerChanged: { syncPos(); sendArt(); applyVolIn() }
    onArtUrlChanged: sendArt()
    onPlayingChanged: { syncPos(); sendPlaying() }
    onHelperReadyChanged: { sendArt(); sendPlaying() }
    onPaSeqChanged: applyVolIn()

    Connections {
        target: win.player
        ignoreUnknownSignals: true
        function onTrackTitleChanged() { win.syncPos() }
        function onVolumeChanged() { win.applyVolIn() }
    }

    // ── helper-команды ──
    function send(line) { if (helperReady && helper) helper.write(line + "\n") }
    function sendArt() {
        if (artUrl === "") { applyArt("", null); return }
        send("art " + artUrl)
    }
    function sendPlaying() { send("playing " + (playing ? 1 : 0)) }

    // ═════════ ТЕМА ИЗ ОБЛОЖКИ ═════════
    property color colAcc: Qt.rgba(0.706, 0.745, 0.996, 1)
    property color colAcc2: Qt.rgba(0.796, 0.651, 0.969, 1)
    property color colTint: Qt.rgba(0.130, 0.130, 0.250, 1)
    Behavior on colAcc { ColorAnimation { duration: 650 } }
    Behavior on colAcc2 { ColorAnimation { duration: 650 } }
    Behavior on colTint { ColorAnimation { duration: 650 } }

    property string artFile: ""
    property bool showB: false

    function applyArt(file, info) {
        if (info) {
            colAcc = Qt.rgba(info.acc[0], info.acc[1], info.acc[2], 1)
            colAcc2 = Qt.rgba(info.acc2[0], info.acc2[1], info.acc2[2], 1)
            colTint = Qt.rgba(info.tint[0], info.tint[1], info.tint[2], 1)
        } else {
            colAcc = Qt.rgba(0.706, 0.745, 0.996, 1)
            colAcc2 = Qt.rgba(0.796, 0.651, 0.969, 1)
            colTint = Qt.rgba(0.130, 0.130, 0.250, 1)
        }
        if (file === artFile) return
        artFile = file
        if (file === "") return
        var src = "file://" + file
        if (showB) { imgA.source = src; blurA.source = src }
        else       { imgB.source = src; blurB.source = src }
        showB = !showB
    }
    onArtInfoChanged: {
        if (!artInfo || artInfo.url === undefined) return
        if (artInfo.url !== artUrl) return                 // пришло от предыдущего трека
        applyArt(artInfo.file || "", artInfo)
    }

    // ═════════ ГРОМКОСТЬ ═════════
    property real volume: -1                               // -1 — плеер не умеет
    property real lastPaVol: -1
    property real holdVolUntil: 0
    property real pendingVol: 0

    function applyVolIn() {
        if (Date.now() < holdVolUntil) return
        var pv = (alive && player.volumeSupported) ? Math.max(0, Math.min(1, player.volume)) : -1
        if (paState === "streams" && paVol >= 0) {
            volume = paVol
            lastPaVol = paVol
        } else if (paState === "none") {
            volume = lastPaVol >= 0 ? lastPaVol : (pv >= 0 ? pv : 1.0)
        } else {
            volume = pv
        }
    }
    function setVolume(v) {
        v = Math.max(0, Math.min(1, v))
        volume = v
        lastPaVol = v
        holdVolUntil = Date.now() + 1200
        pendingVol = v
        if (!volTimer.running) volTimer.start()
    }
    Timer {
        id: volTimer
        interval: 70
        onTriggered: {
            if (win.paState === "nopactl") {
                if (win.alive && win.player.volumeSupported) win.player.volume = win.pendingVol
            } else {
                win.send("vol " + win.pendingVol.toFixed(3))
            }
        }
    }
    property real volPrev: 0.6
    function toggleMute() {
        if (volume < 0) return
        if (volume > 0.01) { volPrev = volume; setVolume(0) }
        else setVolume(volPrev)
    }

    // ═════════ SHUFFLE / LOOP (с проверкой, принял ли плеер) ═════════
    property bool shuffleDead: false
    property int shuffleOpt: -1
    readonly property var shuffleShown: {
        if (shuffleDead) return null
        if (shuffleOpt >= 0) return shuffleOpt === 1
        return (alive && player.shuffleSupported) ? player.shuffle : null
    }
    function toggleShuffle() {
        if (shuffleDead || !alive) return
        var want = !(shuffleShown === true)
        shuffleOpt = want ? 1 : 0
        if (player.shuffleSupported && player.canControl) player.shuffle = want
        shuffleCheck.want = want
        shuffleCheck.restart()
    }
    Timer {
        id: shuffleCheck
        property bool want: false
        interval: 900
        onTriggered: {
            var got = (win.alive && win.player.shuffleSupported) ? win.player.shuffle : null
            if (got !== want) {
                win.shuffleDead = true
                Quickshell.execDetached(["notify-send", "widgetM",
                    "Плеер не принимает shuffle через MPRIS — кнопка отключена",
                    "-i", "dialog-information"])
            }
            win.shuffleOpt = -1
        }
    }

    property string locLoop: ""              // режим, который эмулируем сами (плеер игнорирует запись)
    property string loopOpt: ""
    property bool noPlaylist: false
    readonly property bool loopSupportedNow: alive && player.loopSupported
    function loopToName(s) { return s === MprisLoopState.Track ? "Track" : s === MprisLoopState.Playlist ? "Playlist" : "None" }
    function nameToLoop(n) { return n === "Track" ? MprisLoopState.Track : n === "Playlist" ? MprisLoopState.Playlist : MprisLoopState.None }
    readonly property string loopShown:
        loopOpt !== "" ? loopOpt : (locLoop !== "" ? locLoop : (loopSupportedNow ? loopToName(player.loopState) : "None"))
    readonly property bool loopActive: loopShown === "Track" || loopShown === "Playlist"

    function setLoop(want) {
        loopOpt = want
        if (loopSupportedNow && player.canControl) player.loopState = nameToLoop(want)
        loopCheck.want = want
        loopCheck.restart()
    }
    function cycleLoop() {
        if (!alive) return
        var emul = !loopSupportedNow || locLoop !== "" || noPlaylist
        var order = emul ? ["None", "Track"] : ["None", "Playlist", "Track"]
        var i = order.indexOf(loopShown)
        setLoop(i >= 0 ? order[(i + 1) % order.length] : "Track")
    }
    Timer {
        id: loopCheck
        property string want: ""
        interval: 900
        onTriggered: {
            var got = loopSupportedNow ? win.loopToName(win.player.loopState) : ""
            if (got === want) {
                win.locLoop = ""
            } else if (want === "Playlist") {
                win.noPlaylist = true
                win.setLoop("Track")
                return
            } else {
                win.locLoop = want
            }
            win.loopOpt = ""
        }
    }
    // эмуляция «повтор трека»: если плеер её игнорирует — перематываем в начало перед концом
    property real repBlock: 0
    Timer {
        interval: 100
        running: win.locLoop === "Track" && win.playing && win.len > 3
        repeat: true
        onTriggered: {
            if (win.len - win.posNow < 0.7 && Date.now() > win.repBlock) {
                win.repBlock = Date.now() + 3000
                win.seekTo(0)
            }
        }
    }

    // ═════════ АНИМАЦИОННЫЕ ВЕЛИЧИНЫ ═════════
    property real vis: playingShown ? 1 : 0
    Behavior on vis { NumberAnimation { duration: 400 } }
    property real waveAmp: playingShown ? 1 : 0
    Behavior on waveAmp { NumberAnimation { duration: 500; easing.type: Easing.OutCubic } }
    property real morph: playingShown ? 1 : 0
    Behavior on morph { SpringAnimation { spring: 5; damping: 0.42; epsilon: 0.001 } }
    property real coverScale: playingShown ? 1.0 : 0.88
    Behavior on coverScale { SpringAnimation { spring: 3; damping: 0.28; epsilon: 0.002 } }
    property real speedK: playingShown ? 1.0 : 0.18
    Behavior on speedK { NumberAnimation { duration: 500 } }

    // aurora-фон: «время» идёт медленнее на паузе
    Timer {
        interval: Math.round(1000 / win.bgFps)
        running: true; repeat: true
        onTriggered: win.ph += win.speedK / win.bgFps
    }

    // hover/press-пружины для полос
    property real hvSeek: seekArea.containsMouse || seekArea.pressed ? 1 : 0
    property real prSeek: seekArea.pressed ? 1 : 0
    property real hvVol: volArea.containsMouse || volArea.pressed ? 1 : 0
    property real hvMute: muteArea.containsMouse ? 1 : 0
    property real hvDur: durArea.containsMouse ? 1 : 0
    property real hvPlay: playArea.containsMouse ? 1 : 0
    property real prPlay: playArea.pressed ? 1 : 0
    Behavior on hvSeek { SpringAnimation { spring: 4; damping: 0.4; epsilon: 0.004 } }
    Behavior on prSeek { SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.004 } }
    Behavior on hvVol { SpringAnimation { spring: 4; damping: 0.4; epsilon: 0.004 } }
    Behavior on hvMute { SpringAnimation { spring: 4; damping: 0.4; epsilon: 0.004 } }
    Behavior on hvDur { SpringAnimation { spring: 4; damping: 0.4; epsilon: 0.004 } }
    Behavior on hvPlay { SpringAnimation { spring: 5; damping: 0.4; epsilon: 0.004 } }
    Behavior on prPlay { SpringAnimation { spring: 6; damping: 0.45; epsilon: 0.004 } }

    // ═════════ КОНТЕНТ ═════════
    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: event => {
            var k = event.key
            if (k === Qt.Key_Escape || k === Qt.Key_Q) win.requestClose()
            else if (k === Qt.Key_Space) win.togglePlay()
            else if ((k === Qt.Key_Left || k === Qt.Key_Right) && win.len > 0)
                win.seekTo(Math.max(0, Math.min(win.len, win.posNow + (k === Qt.Key_Left ? -5 : 5))))
            else if ((k === Qt.Key_Up || k === Qt.Key_Down) && win.volume >= 0)
                win.setVolume(win.volume + (k === Qt.Key_Up ? 0.05 : -0.05))
            else if (k === Qt.Key_N) win.nextTrack()
            else if (k === Qt.Key_P) win.prevTrack()
            event.accepted = true
        }

        Item {
            id: card
            x: win.m
            y: win.cardY
            width: win.cardW
            height: win.cardH
            opacity: Math.max(0, Math.min(1, (win.cardY - win.hiddenY) / (win.topTarget - win.hiddenY) * 3))

            TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.requestClose() }
            WheelHandler {
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: event => {
                    if (win.volume >= 0)
                        win.setVolume(win.volume + (event.angleDelta.y > 0 ? 0.04 : -0.04) * Math.max(1, Math.abs(event.angleDelta.y) / 120))
                }
            }

            // ── тени ──
            RectangularShadow {
                anchors.fill: parent
                radius: 24; blur: 20
                offset: Qt.vector2d(0, 5)
                color: Qt.rgba(0, 0, 0, 0.5)
            }
            RectangularShadow {
                anchors.fill: parent
                radius: 24; blur: 18
                color: Qt.alpha(win.colAcc, 0.17 * (0.35 + 0.65 * win.vis))
            }

            // ── градиентная рамка ──
            Rectangle {
                anchors.fill: parent
                radius: 24
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: Qt.alpha(U.mixc(win.colAcc, "white", 0.35), 0.95) }
                    GradientStop { position: 0.5; color: Qt.alpha(win.colAcc2, 0.26) }
                    GradientStop { position: 1.0; color: Qt.alpha(win.colAcc, 0.72) }
                }
            }

            // ── фон: градиент темы + размытая обложка + aurora + спектр ──
            ClippingRectangle {
                id: bg
                anchors.fill: parent
                anchors.margins: 1.5
                radius: 22.5
                color: "transparent"

                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.alpha(U.mixc(Qt.rgba(0.105, 0.105, 0.155, 1), win.colTint, 0.42), win.cardOpacity) }
                        GradientStop { position: 1.0; color: Qt.alpha(U.mixc(Qt.rgba(0.040, 0.040, 0.070, 1), win.colTint, 0.26), win.cardOpacity) }
                    }
                }
                // размытая обложка (14×14 → на всю карточку, как в оригинале)
                Image {
                    id: blurA
                    anchors.fill: parent
                    fillMode: Image.Stretch; smooth: true; cache: false; asynchronous: true
                    sourceSize.width: 14; sourceSize.height: 14
                    opacity: (!win.showB && win.artFile !== "") ? 0.42 : 0
                    Behavior on opacity { NumberAnimation { duration: 550; easing.type: Easing.OutCubic } }
                }
                Image {
                    id: blurB
                    anchors.fill: parent
                    fillMode: Image.Stretch; smooth: true; cache: false; asynchronous: true
                    sourceSize.width: 14; sourceSize.height: 14
                    opacity: (win.showB && win.artFile !== "") ? 0.42 : 0
                    Behavior on opacity { NumberAnimation { duration: 550; easing.type: Easing.OutCubic } }
                }
                Rectangle {
                    anchors.fill: parent
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: Qt.rgba(0, 0, 0, 0.14) }
                        GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.46) }
                    }
                }
                Blob {
                    col: win.colAcc; a: 0.22; r: 220
                    x: bg.width * (0.16 + 0.14 * Math.sin(win.ph * 0.31)) - r
                    y: bg.height * (0.28 + 0.22 * Math.cos(win.ph * 0.23)) - r
                }
                Blob {
                    col: win.colAcc2; a: 0.19; r: 240
                    x: bg.width * (0.88 + 0.10 * Math.cos(win.ph * 0.27 + 1.0)) - r
                    y: bg.height * (0.82 + 0.14 * Math.sin(win.ph * 0.19)) - r
                }
                Blob {
                    col: U.mixc(win.colAcc, "white", 0.45); a: 0.07; r: 150
                    x: bg.width * (0.55 + 0.20 * Math.sin(win.ph * 0.17 + 2.0)) - r
                    y: bg.height * (0.50 + 0.30 * Math.cos(win.ph * 0.21 + 0.5)) - r
                }
                Blob { col: "white"; a: 0.085; r: 300; x: 70 - r; y: -20 - r }

                // спектр системного звука
                Repeater {
                    model: win.nBars
                    delegate: Rectangle {
                        readonly property real gp: 3
                        readonly property real bw: (win.cardW - 20 - gp * (win.nBars - 1)) / win.nBars
                        property real v: win.bars[index] || 0
                        Behavior on v { NumberAnimation { duration: 90 } }
                        readonly property real h: 2 + v * 70
                        visible: v >= 0.02
                        x: 10 + index * (bw + gp) - 1.5
                        y: bg.height - h
                        width: bw; height: h + 8; radius: bw / 2
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: Qt.alpha(win.colAcc2, 0.12) }
                            GradientStop { position: 1.0; color: Qt.alpha(win.colAcc, 0.36) }
                        }
                    }
                }
            }

            // ── обложка ──
            Item {
                id: cover
                x: win.pad; y: win.pad
                width: win.art; height: win.art
                scale: win.coverScale
                transformOrigin: Item.Center

                RectangularShadow {
                    x: 4; y: 10; width: parent.width - 8; height: parent.height - 8
                    radius: 18; blur: 22
                    color: Qt.alpha(win.colAcc, 0.40 * Math.min(1, win.coverScale * win.coverScale))
                }
                RectangularShadow {
                    anchors.fill: parent
                    offset: Qt.vector2d(0, 6)
                    radius: 20; blur: 12
                    color: Qt.rgba(0, 0, 0, 0.38)
                }
                ClippingRectangle {
                    anchors.fill: parent
                    radius: 20
                    color: "transparent"

                    // заглушка, если обложки нет
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: U.mixc(win.colAcc, "black", 0.35) }
                            GradientStop { position: 1.0; color: U.mixc(win.colAcc2, "black", 0.55) }
                        }
                        Text {
                            anchors.centerIn: parent
                            text: "\uf001"
                            color: Qt.rgba(1, 1, 1, 0.88)
                            font.family: U.FONT; font.pixelSize: 40
                        }
                    }
                    Image {
                        id: imgA
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop; smooth: true; mipmap: true
                        cache: false; asynchronous: true
                        opacity: (!win.showB && win.artFile !== "") ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 550; easing.type: Easing.OutCubic } }
                    }
                    Image {
                        id: imgB
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop; smooth: true; mipmap: true
                        cache: false; asynchronous: true
                        opacity: (win.showB && win.artFile !== "") ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 550; easing.type: Easing.OutCubic } }
                    }
                    // стеклянный блик
                    Rectangle {
                        anchors.fill: parent
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.18) }
                            GradientStop { position: 0.45; color: Qt.rgba(1, 1, 1, 0.0) }
                            GradientStop { position: 1.0; color: Qt.rgba(0, 0, 0, 0.16) }
                        }
                    }
                }
            }

            // ── шапка: мини-эквалайзер, подпись, плеер ──
            Repeater {
                model: 4
                delegate: Rectangle {
                    property real h: 0.3
                    property real hs: win.playingShown ? h : 0
                    Behavior on hs { NumberAnimation { duration: 220 } }
                    SequentialAnimation on h {
                        running: win.playingShown
                        loops: Animation.Infinite
                        NumberAnimation { to: 0.95; duration: 380 + index * 130; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 0.15; duration: 420 + index * 170; easing.type: Easing.InOutSine }
                    }
                    x: win.tx + index * 4.6
                    width: 2.8; radius: 1.4
                    height: 2.5 + hs * 9.5
                    y: win.pad + 12 - height
                    color: Qt.alpha(win.colAcc, 0.95)
                }
            }
            Text {
                id: label
                x: win.tx + 23; y: win.pad - 1
                text: win.playingShown ? "СЕЙЧАС ИГРАЕТ" : (win.alive ? "ПАУЗА" : "НЕТ ПЛЕЕРА")
                color: Qt.alpha(win.colAcc, 0.95)
                font.family: U.FONT; font.pixelSize: 10; font.bold: true; font.letterSpacing: 1.5
            }
            Text {
                visible: win.playerName !== "" && (label.x + label.implicitWidth + 14 + implicitWidth) < win.cardW - win.pad
                anchors.right: parent.right; anchors.rightMargin: win.pad
                y: win.pad - 1
                text: win.playerName
                color: Qt.rgba(1, 1, 1, 0.32)
                font.family: U.FONT; font.pixelSize: 10
            }

            // ── текст трека ──
            Marquee {
                x: win.tx; y: win.pad + 17; width: win.tw
                text: win.title; pixelSize: 18; bold: true
                color: Qt.rgba(0.97, 0.97, 1.0, 1)
            }
            Marquee {
                x: win.tx; y: win.pad + 47; width: win.tw
                text: win.artist; pixelSize: 14
                scrollable: false
                color: U.mixc(win.colAcc, "white", 0.48); textAlpha: 0.96
            }
            Marquee {
                x: win.tx; y: win.pad + 70; width: win.tw
                text: win.album; pixelSize: 11
                scrollable: false
                color: "white"; textAlpha: 0.42
            }

            // ── громкость ──
            Text {
                x: win.tx + 8 - width / 2; y: win.volY - height / 2
                text: win.volume < 0.01 ? "\uf6a9" : (win.volume < 0.5 ? "\uf027" : "\uf028")
                color: "white"
                opacity: win.volume >= 0 ? 0.55 + 0.45 * win.hvMute : 0.22
                font.family: U.FONT; font.pixelSize: 14
            }
            Rectangle {
                id: volTrack
                readonly property real hh: 3.6 + 1.8 * win.hvVol
                x: win.volX0; y: win.volY - hh / 2
                width: win.volX1 - win.volX0; height: hh; radius: hh / 2
                color: Qt.rgba(1, 1, 1, win.volume >= 0 ? 0.14 : 0.07)

                Rectangle {
                    visible: win.volume > 0.003
                    width: Math.max(parent.height, parent.width * Math.max(0, win.volume))
                    height: parent.height; radius: parent.radius
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0.0; color: win.colAcc }
                        GradientStop { position: 1.0; color: win.colAcc2 }
                    }
                }
                Rectangle {
                    visible: win.hvVol > 0.02 && win.volume > 0.003
                    readonly property real kr: 5.2 * win.hvVol
                    x: parent.width * Math.max(0, win.volume) - kr; y: parent.height / 2 - kr
                    width: 2 * kr; height: 2 * kr; radius: kr
                    color: Qt.rgba(1, 1, 1, 0.98)
                }
            }
            Text {
                anchors.right: parent.right; anchors.rightMargin: win.pad
                y: win.volY - 7
                text: win.volume >= 0 ? Math.round(win.volume * 100) + "%" : "—"
                color: "white"
                opacity: win.volume >= 0 ? 0.55 + 0.25 * win.hvVol : 0.25
                font.family: U.FONT; font.pixelSize: 11
            }

            // ── прогресс-бар-волна ──
            readonly property real seekP: win.len > 0 ? Math.max(0, Math.min(1, win.shownPos / win.len)) : 0
            readonly property real seekXp: win.seekX0 + (win.seekX1 - win.seekX0) * seekP
            readonly property real seekLw: 3.2 + 1.0 * win.hvSeek
            readonly property real waveLw: 2.6 + 0.8 * win.hvSeek
            readonly property real seekGap: 10
            readonly property real seekXe: seekXp - seekGap * 0.6

            // неиграная часть
            Rectangle {
                visible: win.seekX1 > card.seekXp + card.seekGap
                x: card.seekXp + card.seekGap; y: win.seekY - card.seekLw / 2
                width: win.seekX1 - x; height: card.seekLw; radius: card.seekLw / 2
                color: Qt.rgba(1, 1, 1, 0.17)
            }
            // волна: градиент, пропущенный через маску из бегущей синусоиды
            Rectangle {
                id: waveGrad
                visible: false
                x: win.seekX0; y: win.seekY - 14
                width: win.seekX1 - win.seekX0; height: 28
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: win.colAcc }
                    GradientStop { position: 1.0; color: win.colAcc2 }
                }
            }
            Item {
                id: waveMask
                visible: false
                x: win.seekX0; y: win.seekY - 14
                width: win.seekX1 - win.seekX0; height: 28
                layer.enabled: true
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    // основная линия
                    ShapePath {
                        strokeColor: "white"; strokeWidth: card.waveLw
                        fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                        startX: win.wavePts.length ? win.wavePts[0].x : 0
                        startY: win.wavePts.length ? win.wavePts[0].y : 14
                        PathPolyline { path: win.wavePts }
                    }
                }
            }
            // «свечение» — та же синусоида, но толще и полупрозрачная, лежит под основной линией.
            // Прозрачность задаётся у самого эффекта (opacity), а не в маске: маска MultiEffect полупрозрачность не любит.
            Item {
                id: waveMaskGlow
                visible: false
                x: win.seekX0; y: win.seekY - 14
                width: win.seekX1 - win.seekX0; height: 28
                layer.enabled: true
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: "white"; strokeWidth: card.waveLw + 6
                        fillColor: "transparent"; capStyle: ShapePath.RoundCap; joinStyle: ShapePath.RoundJoin
                        startX: win.wavePts.length ? win.wavePts[0].x : 0
                        startY: win.wavePts.length ? win.wavePts[0].y : 14
                        PathPolyline { path: win.wavePts }
                    }
                }
            }
            MultiEffect {
                visible: card.seekXe > win.seekX0 + 0.5
                x: waveGrad.x; y: waveGrad.y; width: waveGrad.width; height: waveGrad.height
                source: waveGrad
                maskEnabled: true
                maskSource: waveMaskGlow
                opacity: 0.28
            }
            // основная линия: градиент, пропущенный через маску волны
            MultiEffect {
                visible: card.seekXe > win.seekX0 + 0.5
                x: waveGrad.x; y: waveGrad.y; width: waveGrad.width; height: waveGrad.height
                source: waveGrad
                maskEnabled: true
                maskSource: waveMask
            }

            // ручка-«пилюля» с мягким свечением
            Blob {
                col: U.mixc(win.colAcc, win.colAcc2, card.seekP); a: 0.55; r: 22
                x: card.seekXp - r; y: win.seekY - r
            }
            Rectangle {
                readonly property real kw: 5.0 + 1.6 * win.hvSeek + 1.0 * win.prSeek
                readonly property real kh: 20.0 + 5.0 * win.hvSeek
                x: card.seekXp - kw / 2; y: win.seekY - kh / 2
                width: kw; height: kh; radius: kw / 2
                color: Qt.rgba(0.98, 0.98, 1.0, 1)
            }

            // тултип со временем под курсором
            Item {
                id: tip
                visible: (seekArea.containsMouse || win.dragging) && win.len > 0
                readonly property real mx: Math.max(win.seekX0, Math.min(win.seekX1, seekArea.mouseX + seekArea.x))
                readonly property real tsec: (mx - win.seekX0) / (win.seekX1 - win.seekX0) * win.len
                readonly property real bw: tipText.implicitWidth + 18
                Rectangle {
                    x: Math.max(win.pad, Math.min(win.cardW - win.pad - tip.bw, tip.mx - tip.bw / 2))
                    y: win.seekY - 40
                    width: tip.bw; height: 22; radius: 11
                    color: Qt.rgba(0.06, 0.06, 0.10, 0.94)
                    border.width: 1; border.color: Qt.alpha(win.colAcc, 0.65)
                    Text {
                        id: tipText
                        anchors.centerIn: parent
                        text: U.fmtTime(tip.tsec)
                        color: Qt.rgba(1, 1, 1, 0.98)
                        font.family: U.FONT; font.pixelSize: 11; font.bold: true
                    }
                }
                Rectangle {
                    x: tip.mx - 0.6; y: win.seekY - 9
                    width: 1.2; height: 18
                    color: Qt.rgba(1, 1, 1, 0.30)
                }
            }

            // ── время ──
            Text {
                x: win.pad; y: win.ctrlY - 8
                text: U.fmtTime(win.shownPos)
                color: "white"; opacity: 0.82
                font.family: U.FONT; font.pixelSize: 12
            }
            Text {
                anchors.right: parent.right; anchors.rightMargin: win.pad
                y: win.ctrlY - 8
                text: win.len > 0 ? (durArea.showRemaining ? "-" + U.fmtTime(Math.max(0, win.len - win.shownPos)) : U.fmtTime(win.len)) : "--:--"
                color: "white"; opacity: 0.46 + 0.4 * win.hvDur
                font.family: U.FONT; font.pixelSize: 12
            }

            // ── кнопки ──
            Ctrl {
                cx: win.cardW / 2 - 116; cy: win.ctrlY; r: 15
                glyph: "\uf074"; glyphSize: 14
                glyphColor: win.shuffleShown === true ? win.colAcc : "white"
                glyphAlpha: win.shuffleShown === null ? 0.15 : (win.shuffleShown === true ? 0.95 : 0.50)
                hoverRing: 0.08
                dot: win.shuffleShown === true; dotColor: win.colAcc
                onClicked: win.toggleShuffle()
            }
            Ctrl {
                cx: win.cardW / 2 - 62; cy: win.ctrlY; r: 20
                glyph: "\uf048"; glyphSize: 16; glyphAlpha: 0.85
                onClicked: win.prevTrack()
            }
            Ctrl {
                cx: win.cardW / 2 + 62; cy: win.ctrlY; r: 20
                glyph: "\uf051"; glyphSize: 16; glyphAlpha: 0.85
                onClicked: win.nextTrack()
            }
            Ctrl {
                cx: win.cardW / 2 + 116; cy: win.ctrlY; r: 15
                glyph: "\uf01e"; glyphSize: 14
                glyphColor: win.loopActive ? win.colAcc : "white"
                glyphAlpha: (!win.loopSupportedNow && win.locLoop === "") ? 0.30 : (win.loopActive ? 0.95 : 0.50)
                badge: win.loopShown === "Track" ? "1" : ""
                hoverRing: 0.08
                dot: win.loopActive; dotColor: win.colAcc
                onClicked: win.cycleLoop()
            }

            // play / pause
            Item {
                id: playBtn
                readonly property real rr: 25 * (1 + 0.07 * win.hvPlay - 0.09 * win.prPlay)
                x: win.cardW / 2 - 25; y: win.ctrlY - 25
                width: 50; height: 50

                RectangularShadow {
                    anchors.centerIn: parent
                    width: playBtn.rr * 2; height: width
                    radius: width / 2; blur: 26
                    color: Qt.alpha(win.colAcc, 0.36 + 0.22 * win.hvPlay + 0.2 * win.vis)
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: playBtn.rr * 2; height: width; radius: width / 2
                    gradient: Gradient {
                        GradientStop { position: 0.0; color: U.mixc(win.colAcc, "white", 0.18) }
                        GradientStop { position: 1.0; color: win.colAcc2 }
                    }
                    Rectangle {
                        anchors.fill: parent; radius: width / 2
                        gradient: Gradient {
                            GradientStop { position: 0.0; color: Qt.rgba(1, 1, 1, 0.28) }
                            GradientStop { position: 0.5; color: Qt.rgba(1, 1, 1, 0.0) }
                        }
                    }
                }
                Item {
                    x: 25 - 2.0 * (1 - win.morph) * (playBtn.rr / 25); y: 25
                    scale: playBtn.rr / 25
                    Shape {
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            fillColor: Qt.rgba(0.075, 0.075, 0.115, 1)
                            strokeColor: Qt.rgba(0.075, 0.075, 0.115, 1)
                            strokeWidth: 2.6; joinStyle: ShapePath.RoundJoin
                            startX: win.ppLeft[0].x; startY: win.ppLeft[0].y
                            PathPolyline { path: win.ppLeft }
                        }
                        ShapePath {
                            fillColor: Qt.rgba(0.075, 0.075, 0.115, 1)
                            strokeColor: Qt.rgba(0.075, 0.075, 0.115, 1)
                            strokeWidth: 2.6; joinStyle: ShapePath.RoundJoin
                            startX: win.ppRight[0].x; startY: win.ppRight[0].y
                            PathPolyline { path: win.ppRight }
                        }
                    }
                }
                MouseArea {
                    id: playArea
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: win.togglePlay()
                }
            }

            // ── зоны ввода: перемотка, громкость, mute, «осталось» ──
            MouseArea {
                id: seekArea
                x: win.seekX0 - 8; y: win.seekY - 15
                width: win.seekX1 - win.seekX0 + 16; height: 30
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                function posAt(mx) {
                    var p = Math.max(0, Math.min(1, (mx + x - win.seekX0) / (win.seekX1 - win.seekX0)))
                    return p * win.len
                }
                onPressed: mouse => { if (win.len > 0) { win.dragging = true; win.dragPos = posAt(mouse.x) } }
                onPositionChanged: mouse => { if (win.dragging) win.dragPos = posAt(mouse.x) }
                onReleased: mouse => {
                    if (win.dragging) { win.seekTo(win.dragPos); win.dragging = false }
                }
                onCanceled: win.dragging = false
            }
            MouseArea {
                id: volArea
                x: win.volX0 - 8; y: win.volY - 11
                width: win.volX1 - win.volX0 + 16; height: 22
                hoverEnabled: true
                enabled: win.volume >= 0
                cursorShape: Qt.PointingHandCursor
                function setAt(mx) { win.setVolume((mx + x - win.volX0) / (win.volX1 - win.volX0)) }
                onPressed: mouse => setAt(mouse.x)
                onPositionChanged: mouse => { if (pressed) setAt(mouse.x) }
            }
            MouseArea {
                id: muteArea
                x: win.tx - 4; y: win.volY - 11; width: 24; height: 22
                hoverEnabled: true
                enabled: win.volume >= 0
                cursorShape: Qt.PointingHandCursor
                onClicked: win.toggleMute()
            }
            MouseArea {
                id: durArea
                property bool showRemaining: false
                x: win.cardW - win.pad - 44; y: win.ctrlY - 12; width: 44; height: 24
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: showRemaining = !showRemaining
            }
        }
    }

    // ═════════ ГЕОМЕТРИЯ ДЛЯ ШЕЙПОВ (считается только при смене morph / ширины) ═════════
    function lerpPts(A, B, t) {
        var o = []
        for (var i = 0; i < A.length; i++)
            o.push(Qt.point(A[i][0] + (B[i][0] - A[i][0]) * t, A[i][1] + (B[i][1] - A[i][1]) * t))
        o.push(o[0])
        return o
    }
    readonly property var ppL0: [[-7, -10], [1.5, -5.5], [1.5, 5.5], [-7, 10]]
    readonly property var ppL1: [[-8, -10], [-3, -10], [-3, 10], [-8, 10]]
    readonly property var ppR0: [[1.5, -5.5], [11, 0], [11, 0], [1.5, 5.5]]
    readonly property var ppR1: [[3, -10], [8, -10], [8, 10], [3, 10]]
    readonly property real mt: Math.max(-0.05, Math.min(1.05, morph))
    readonly property var ppLeft: lerpPts(ppL0, ppL1, mt)
    readonly property var ppRight: lerpPts(ppR0, ppR1, mt)

    // волна: синусоида (период 24 px) × огибающая — нарастает у начала и затухает у ручки
    readonly property var wavePts: {
        var pts = []
        var x0 = seekX0, xe = card.seekXe
        if (xe <= x0 + 0.5) return pts
        var k = Math.PI * 2 / 24
        var amp = 3.3 * waveAmp
        var ph = wavePhase
        function sstep(t) { t = t < 0 ? 0 : t > 1 ? 1 : t; return t * t * (3 - 2 * t) }
        var x = x0
        while (true) {
            var env = sstep((x - x0) / 14) * sstep((xe - x) / 20)
            pts.push(Qt.point(x - x0, 14 + amp * env * Math.sin(k * (x - x0) - ph)))
            if (x >= xe) break
            x = Math.min(x + 1.5, xe)
        }
        return pts
    }
}
