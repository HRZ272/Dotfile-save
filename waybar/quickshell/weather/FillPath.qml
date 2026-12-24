import QtQuick.Shapes

// только заливка (обводка выключена)
ShapePath {
    strokeColor: "transparent"
    strokeWidth: -1
    fillRule: ShapePath.WindingFill
}
