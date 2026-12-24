import QtQuick
import QtQuick.Shapes
import "Util.js" as U

// Содержимое блока СЕТЬ: скорости ↑/↓ и живой график
Item {
    id: net

    property var hist: []        // [[up, dn], ...]
    property real up: 0
    property real dn: 0

    readonly property int histN: 60
    readonly property real gx: 12
    readonly property real gy: 60
    readonly property real gw: width - 24
    readonly property real gh: 34

    function calcWant() {
        var m = 0
        for (var i = 0; i < hist.length; i++) m = Math.max(m, hist[i][0], hist[i][1])
        return Math.max(m * 1.15, 100 * 1024)
    }
    property real want: calcWant()
    property real scale: want
    Behavior on scale { NumberAnimation { duration: 250 } }

    function build(idx) {
        var n = hist.length, out = []
        if (n < 2) return out
        var step = gw / (histN - 1)
        var xf = gx + gw - (n - 1) * step          // свежие значения справа
        for (var i = 0; i < n; i++)
            out.push(Qt.point(xf + i * step, gy + gh - U.clamp(hist[i][idx] / scale) * gh))
        return out
    }
    function area(pts) {
        if (pts.length < 2) return []
        var a = [Qt.point(pts[0].x, gy + gh)]
        a = a.concat(pts)
        a.push(Qt.point(pts[pts.length - 1].x, gy + gh))
        return a
    }

    property var upPts: build(0)
    property var dnPts: build(1)
    property var upArea: area(upPts)
    property var dnArea: area(dnPts)

    Text {
        x: 12; y: 36
        text: "↑ " + U.fmtSpeed(net.up)
        color: U.rgba(U.MAUVE, 0.97)
        font.family: U.FONT; font.pixelSize: 12; font.bold: true
    }
    Text {
        anchors.right: parent.right; anchors.rightMargin: 12; y: 36
        text: "↓ " + U.fmtSpeed(net.dn)
        color: U.rgba(U.TEAL, 0.97)
        font.family: U.FONT; font.pixelSize: 12; font.bold: true
    }

    Rectangle { x: net.gx; y: net.gy + net.gh; width: net.gw; height: 1; color: Qt.rgba(1, 1, 1, 0.07) }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer

        // ↓ (бирюзовый) — рисуем первым
        ShapePath {
            strokeWidth: -1; strokeColor: "transparent"
            fillGradient: LinearGradient {
                x1: 0; y1: net.gy; x2: 0; y2: net.gy + net.gh
                GradientStop { position: 0.0; color: U.rgba(U.TEAL, 0.28) }
                GradientStop { position: 1.0; color: U.rgba(U.TEAL, 0.0) }
            }
            startX: net.dnArea.length ? net.dnArea[0].x : 0
            startY: net.dnArea.length ? net.dnArea[0].y : 0
            PathPolyline { path: net.dnArea }
        }
        ShapePath {
            strokeColor: U.rgba(U.TEAL, 0.95); strokeWidth: 1.5
            fillColor: "transparent"; joinStyle: ShapePath.RoundJoin
            startX: net.dnPts.length ? net.dnPts[0].x : 0
            startY: net.dnPts.length ? net.dnPts[0].y : 0
            PathPolyline { path: net.dnPts }
        }

        // ↑ (мовый) — сверху
        ShapePath {
            strokeWidth: -1; strokeColor: "transparent"
            fillGradient: LinearGradient {
                x1: 0; y1: net.gy; x2: 0; y2: net.gy + net.gh
                GradientStop { position: 0.0; color: U.rgba(U.MAUVE, 0.28) }
                GradientStop { position: 1.0; color: U.rgba(U.MAUVE, 0.0) }
            }
            startX: net.upArea.length ? net.upArea[0].x : 0
            startY: net.upArea.length ? net.upArea[0].y : 0
            PathPolyline { path: net.upArea }
        }
        ShapePath {
            strokeColor: U.rgba(U.MAUVE, 0.95); strokeWidth: 1.5
            fillColor: "transparent"; joinStyle: ShapePath.RoundJoin
            startX: net.upPts.length ? net.upPts[0].x : 0
            startY: net.upPts.length ? net.upPts[0].y : 0
            PathPolyline { path: net.upPts }
        }
    }
}
