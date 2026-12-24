import QtQuick
import QtQuick.Shapes

// Shape с общими настройками рендера
Shape {
    preferredRendererType: Theme.renderer
    layer.enabled: Theme.renderer !== Shape.CurveRenderer
    layer.samples: 4
}
