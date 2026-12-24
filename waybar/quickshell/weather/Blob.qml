import QtQuick
import QtQuick.Shapes

// радиальное пятно aurora-фона, залитое поверх пути карточки (так оно режется по скруглению)
FillPath {
    id: sp
    property string path: ""
    property real cx: 0
    property real cy: 0
    property real rad: 100
    property color col: "white"
    property real al: 0.2

    fillGradient: RadialGradient {
        centerX: sp.cx; centerY: sp.cy; centerRadius: sp.rad
        focalX: sp.cx; focalY: sp.cy
        GradientStop { position: 0; color: Theme.a(sp.col, sp.al) }
        GradientStop { position: 1; color: Theme.a(sp.col, 0) }
    }
    PathSvg { path: sp.path }
}
