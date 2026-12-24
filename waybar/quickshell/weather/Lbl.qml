import QtQuick

// Текст с позиционированием по px/py и выравниванием l / c / r относительно px
Text {
    property real px: 0
    property real py: 0
    property string align: "l"
    property real sz: 10
    property color col: Theme.text
    property real al: 1
    property bool bold: false
    property real spacing: 0
    property real maxw: -1
    property int lines: 1

    width: maxw > 0 ? maxw : implicitWidth
    x: px - (align === "c" ? width / 2 : align === "r" ? width : 0)
    y: py
    font.family: Theme.font
    font.pixelSize: sz
    font.bold: bold
    font.letterSpacing: spacing
    color: Qt.rgba(col.r, col.g, col.b, al)
    horizontalAlignment: align === "c" ? Text.AlignHCenter : align === "r" ? Text.AlignRight : Text.AlignLeft
    maximumLineCount: lines
    wrapMode: lines > 1 ? Text.Wrap : Text.NoWrap
    elide: maxw > 0 ? Text.ElideRight : Text.ElideNone
}
