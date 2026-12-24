import QtQuick
import QtQuick.Shapes

// Мягкое цветное пятно (радиальный градиент) — GPU-примитив
Shape {
    id: b
    property color col: "white"
    property real a: 0.2
    property real r: 200

    width: 2 * r
    height: 2 * r
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        strokeWidth: -1
        strokeColor: "transparent"
        fillGradient: RadialGradient {
            centerX: b.r; centerY: b.r; centerRadius: b.r
            focalX: b.r; focalY: b.r
            GradientStop { position: 0.0; color: Qt.rgba(b.col.r, b.col.g, b.col.b, b.a) }
            GradientStop { position: 1.0; color: Qt.rgba(b.col.r, b.col.g, b.col.b, 0.0) }
        }
        startX: 0; startY: 0
        PathLine { x: 2 * b.r; y: 0 }
        PathLine { x: 2 * b.r; y: 2 * b.r }
        PathLine { x: 0;       y: 2 * b.r }
        PathLine { x: 0;       y: 0 }
    }
}
