import QtQuick

// Кнопка-полоса «Показать неделю» / «Свернуть неделю»
Tile {
    id: root
    property bool open: false
    property bool busy: false
    property string textClosed: "Показать неделю"
    property string textOpen: "Свернуть неделю"
    property string keyHint: "w"

    acc: Theme.lavender
    clickable: true
    selected: open

    Chevron { x: lab.x - 16; y: root.height / 2; up: root.open; al: 0.6 + 0.35 * root.hov }
    Lbl {
        id: lab
        px: root.width / 2 + 8; py: (root.height - 14) / 2 - 0.5
        align: "c"
        text: root.open ? root.textOpen : root.textClosed
        sz: 11; bold: true
        col: Theme.mix(Theme.subtext, Theme.text, Math.min(1, root.hov))
        al: 0.78 + 0.2 * Math.min(1, root.hov)
        spacing: 0.4
    }
    Spinner {
        visible: root.busy
        x: lab.x + lab.width + 18; y: root.height / 2
        r: 4.6; lw: 1.7; al: 0.9
    }
    Rectangle {
        x: root.width - 12 - 22; y: (root.height - 18) / 2
        width: 22; height: 18; radius: 7
        color: Qt.rgba(1, 1, 1, 0.06)
        border.width: 1; border.color: Qt.rgba(1, 1, 1, 0.09)
        Lbl { px: parent.width / 2; py: 3; align: "c"; text: root.keyHint; sz: 10; col: Theme.subtext; al: 0.65 }
    }
}
