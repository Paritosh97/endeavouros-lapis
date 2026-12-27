import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PC3
import org.kde.plasma.plasma5support as P5Support

PlasmoidItem {
    id: root

    property bool oskVisible: false

    Plasmoid.icon: Qt.resolvedUrl(root.oskVisible ? "../icons/osk-on.svg" : "../icons/osk-off.svg").toString()
    Plasmoid.onActivated: {
        root.expanded = false
        root.toggleOsk()
    }
    toolTipMainText: "On-Screen Keyboard"
    toolTipSubText: (root.oskVisible ? "Visible" : "Hidden") + " · Tap to show/hide (works in RNote & XWayland)"
    preferredRepresentation: fullRepresentation

    function toggleOsk() {
        var cmd = root.oskVisible
            ? "qdbus6 org.kde.KWin /VirtualKeyboard org.freedesktop.DBus.Properties.Set org.kde.kwin.VirtualKeyboard active false"
            : "qdbus6 org.kde.KWin /VirtualKeyboard org.kde.kwin.VirtualKeyboard.forceActivate"
        root.oskVisible = !root.oskVisible
        runner.connectSource(cmd)
    }

    function refresh() {
        poll.connectSource("qdbus6 org.kde.KWin /VirtualKeyboard org.freedesktop.DBus.Properties.Get org.kde.kwin.VirtualKeyboard visible")
    }

    P5Support.DataSource {
        id: runner
        engine: "executable"
        onNewData: (src, data) => {
            disconnectSource(src)
            root.refresh()
        }
    }

    P5Support.DataSource {
        id: poll
        engine: "executable"
        onNewData: (src, data) => {
            disconnectSource(src)
            var out = (data && data.stdout) ? data.stdout.trim() : ""
            root.oskVisible = (out === "true")
        }
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    fullRepresentation: PC3.ToolButton {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 1.8
        Layout.preferredWidth: Kirigami.Units.gridUnit * 2
        text: "On-Screen Keyboard"
        Accessible.name: "On-Screen Keyboard"
        onClicked: root.toggleOsk()

        contentItem: Item {
            implicitWidth: 22
            implicitHeight: 22

            Image {
                anchors.centerIn: parent
                width: 22
                height: 22
                sourceSize: Qt.size(48, 48)
                smooth: true
                source: Qt.resolvedUrl(root.oskVisible ? "../icons/osk-on.svg" : "../icons/osk-off.svg")
            }
        }
    }
}
