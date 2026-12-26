import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents3
import org.kde.kirigami as Kirigami

ColumnLayout {
    id: pad

    signal pinSubmitted(string pin)

    property string pin: ""
    property int maxLength: 12
    property bool errorState: false
    property real keyWidth: 78
    property real keyHeight: 46
    property real rowGap: 8
    property real colGap: 10

    spacing: 10
    focus: visible

    function appendDigit(d) {
        if (errorState) {
            errorState = false
            pin = ""
        }
        if (pin.length < maxLength) {
            pin = pin + d
        }
    }

    function backspace() {
        if (errorState) {
            errorState = false
            pin = ""
            return
        }
        if (pin.length > 0) {
            pin = pin.slice(0, pin.length - 1)
        }
    }

    function submit() {
        if (pin.length >= 4) {
            const value = pin
            pin = ""
            pinSubmitted(value)
        } else if (pin.length > 0) {
            flashError()
        }
    }

    function flashError() {
        errorState = true
        clearTimer.restart()
    }

    function reset() {
        clearTimer.stop()
        errorState = false
        pin = ""
    }

    Timer {
        id: clearTimer
        interval: 650
        onTriggered: pad.reset()
    }

    Keys.onPressed: event => {
        if (!pad.visible)
            return
        if (event.key >= Qt.Key_0 && event.key <= Qt.Key_9) {
            pad.appendDigit(String(event.key - Qt.Key_0))
            event.accepted = true
        } else if (event.key === Qt.Key_Backspace) {
            pad.backspace()
            event.accepted = true
        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            pad.submit()
            event.accepted = true
        } else if (event.key === Qt.Key_Escape) {
            pad.reset()
            event.accepted = true
        }
    }

    // PIN dot indicator pill
    Rectangle {
        Layout.alignment: Qt.AlignHCenter
        Layout.preferredWidth: pad.keyWidth * 3 + keypad.columnSpacing * 2
        Layout.preferredHeight: Math.max(32, Math.round(pad.keyHeight * 0.78))
        radius: height / 2
        color: Qt.rgba(0, 0, 0, 0.34)
        border.width: 1
        border.color: pad.errorState
            ? Kirigami.Theme.negativeTextColor
            : Qt.rgba(1, 1, 1, 0.28)

        Row {
            anchors.centerIn: parent
            spacing: 10
            visible: pad.pin.length > 0

            Repeater {
                model: pad.pin.length
                Rectangle {
                    width: 10
                    height: 10
                    radius: 5
                    color: pad.errorState ? Kirigami.Theme.negativeTextColor : "#ffffff"
                }
            }
        }

        PlasmaComponents3.Label {
            anchors.centerIn: parent
            visible: pad.pin.length === 0
            text: pad.errorState ? "Wrong PIN" : "Enter PIN"
            font.pointSize: Kirigami.Theme.defaultFont.pointSize
            color: pad.errorState ? Kirigami.Theme.negativeTextColor : Qt.rgba(1, 1, 1, 0.72)
        }
    }

    // Responsive 3x4 numeric keypad (touch/mouse + physical keyboard)
    GridLayout {
        id: keypad
        Layout.alignment: Qt.AlignHCenter
        columns: 3
        rowSpacing: pad.rowGap
        columnSpacing: pad.colGap

        Repeater {
            model: ["1", "2", "3", "4", "5", "6", "7", "8", "9", "⌫", "0", "↵"]

            delegate: Rectangle {
                required property string modelData
                Layout.preferredWidth: pad.keyWidth
                Layout.preferredHeight: pad.keyHeight
                radius: height / 2
                color: keyMouse.pressed
                    ? Qt.rgba(1, 1, 1, 0.36)
                    : (modelData === "↵" && pad.pin.length >= 4
                        ? Qt.rgba(Kirigami.Theme.highlightColor.r, Kirigami.Theme.highlightColor.g, Kirigami.Theme.highlightColor.b, 0.88)
                        : Qt.rgba(1, 1, 1, 0.18))
                border.width: 1
                border.color: Qt.rgba(1, 1, 1, 0.28)

                PlasmaComponents3.Label {
                    anchors.centerIn: parent
                    text: modelData
                    color: "#ffffff"
                    font.pointSize: Math.max(11, Math.round(pad.keyHeight * 0.32))
                    font.bold: modelData !== "⌫" && modelData !== "↵"
                }

                MouseArea {
                    id: keyMouse
                    anchors.fill: parent
                    onClicked: {
                        pad.forceActiveFocus()
                        if (modelData === "⌫") {
                            pad.backspace()
                        } else if (modelData === "↵") {
                            pad.submit()
                        } else {
                            pad.appendDigit(modelData)
                        }
                    }
                }
            }
        }
    }
}
