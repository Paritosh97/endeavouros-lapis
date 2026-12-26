import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PC3
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    property bool hideWithDeskflow: true
    property bool deskflowConnected: false
    property bool busy: false

    Plasmoid.icon: root.hideWithDeskflow ? "input-keyboard-virtual-off" : "input-keyboard-virtual-on"
    Plasmoid.onActivated: {
        root.expanded = false
        if (!root.busy)
            root.setHideWithDeskflow(!root.hideWithDeskflow)
    }
    toolTipMainText: "Deskflow keyboard"
    toolTipSubText: {
        var text = "Hide on-screen keyboard: " + (hideWithDeskflow ? "On" : "Off")
        text += "\nDeskflow: " + (deskflowConnected ? "Connected" : "Not connected")
        if (hideWithDeskflow && deskflowConnected)
            text += " · keyboard hidden"
        return text + "\nClick to toggle"
    }

    function refresh() {
        if (busy)
            return
        poll.connectSource("lapis-deskflow-osk status")
    }

    function setHideWithDeskflow(on) {
        hideWithDeskflow = on
        busy = true
        run.connectSource("lapis-deskflow-osk set " + (on ? "on" : "off"))
    }

    P5Support.DataSource {
        id: run
        engine: "executable"
        onNewData: (src, data) => {
            disconnectSource(src)
            root.busy = false
            root.refresh()
        }
    }

    P5Support.DataSource {
        id: poll
        engine: "executable"
        onNewData: (src, data) => {
            disconnectSource(src)
            var out = (data && data.stdout) ? data.stdout.trim() : ""
            var parts = out.split(/\s+/)
            if (parts.length >= 2) {
                root.hideWithDeskflow = parts[0] === "1"
                root.deskflowConnected = parts[1] === "1"
            }
        }
    }

    Timer {
        interval: 1500
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    onExpandedChanged: {
        if (expanded)
            root.refresh()
    }

    preferredRepresentation: compactRepresentation

    compactRepresentation: PC3.ToolButton {
        id: compactIcon
        icon.name: root.hideWithDeskflow ? "input-keyboard-virtual-off" : "input-keyboard-virtual-on"
        text: "Deskflow keyboard"
        display: PC3.AbstractButton.IconOnly
        onClicked: root.setHideWithDeskflow(!root.hideWithDeskflow)
    }

    fullRepresentation: ColumnLayout {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 15
        Layout.preferredWidth: Kirigami.Units.gridUnit * 17
        spacing: Kirigami.Units.smallSpacing

        PC3.Label {
            text: "Deskflow keyboard"
            font.bold: true
        }

        PC3.Switch {
            Layout.fillWidth: true
            text: "Hide on-screen keyboard while Deskflow is connected"
            checked: root.hideWithDeskflow
            onToggled: root.setHideWithDeskflow(checked)
        }

        PC3.Label {
            Layout.fillWidth: true
            text: "Deskflow is " + (root.deskflowConnected ? "connected." : "not connected.")
            opacity: 0.75
        }

        PC3.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            visible: root.hideWithDeskflow && root.deskflowConnected
            text: "The on-screen keyboard is currently suspended."
            opacity: 0.75
        }
    }
}
