pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PC3
import org.kde.plasma.plasma5support as P5Support

PlasmoidItem {
    id: root

    readonly property string statusCommand: "/usr/bin/timeout 5s /usr/bin/tailscale status --json --peers=false"
    property string stateName: ""
    property string errorMessage: ""
    property bool checking: false
    property bool busy: false
    readonly property bool connected: stateName === "Running"
    readonly property bool canToggle: !busy && (connected || stateName === "Stopped")
    readonly property string statusText: {
        if (busy)
            return "Changing Tailscale connection…"
        switch (stateName) {
        case "Running": return "Connected · click to disconnect"
        case "Stopped": return "Disconnected · click to connect"
        case "Starting": return "Connecting…"
        case "NeedsLogin": return "Sign in with tailscale up"
        case "NeedsMachineAuth": return "Waiting for device approval"
        default: return stateName ? "Tailscale unavailable" : "Checking connection…"
        }
    }

    Plasmoid.icon: Qt.resolvedUrl(connected ? "../icons/tailscale-on.svg" : "../icons/tailscale-off.svg").toString()
    Plasmoid.onActivated: {
        root.expanded = false
        root.toggle()
    }
    toolTipMainText: "Tailscale"
    toolTipSubText: errorMessage ? statusText + "\n" + errorMessage : statusText
    preferredRepresentation: fullRepresentation

    function refresh() {
        if (!checking && !busy) {
            checking = true
            probe.connectSource(statusCommand)
        }
    }

    function toggle() {
        if (!canToggle)
            return
        busy = true
        errorMessage = ""
        const command = connected ? "down" : "up --timeout=10s"
        action.connectSource("/usr/bin/timeout 12s /usr/bin/tailscale " + command)
    }

    P5Support.DataSource {
        id: probe
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source)
            root.checking = false
            if (root.busy)
                return
            try {
                root.stateName = JSON.parse(data.stdout).BackendState || "Unavailable"
            } catch (error) {
                root.stateName = "Unavailable"
            }
        }
    }

    P5Support.DataSource {
        id: action
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source)
            root.busy = false
            if (data["exit code"] !== 0)
                root.errorMessage = "Could not change the connection. Check tailscale status."
            root.refresh()
        }
    }

    Timer {
        interval: 3000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    fullRepresentation: PC3.ToolButton {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 1.5
        text: "Tailscale"
        Accessible.name: "Tailscale: " + root.statusText
        enabled: root.canToggle
        onClicked: root.toggle()

        contentItem: Item {
            implicitWidth: dots.implicitWidth
            implicitHeight: dots.implicitHeight

            Grid {
                id: dots
                anchors.centerIn: parent
                columns: 3
                spacing: 2
                opacity: root.connected && !root.busy ? 1 : 0.55

                Repeater {
                    model: 9

                    Rectangle {
                        required property int index
                        width: 4
                        height: width
                        radius: width / 2
                        color: root.connected ? Kirigami.Theme.positiveTextColor : Kirigami.Theme.textColor
                        opacity: index < 3 || index % 3 === 1 ? 1 : 0.35
                    }
                }
            }

            Rectangle {
                visible: root.stateName === "Stopped" && !root.busy
                anchors.centerIn: dots
                width: dots.width * 1.25
                height: 2
                radius: 1
                rotation: -45
                color: Kirigami.Theme.textColor
            }
        }

        PC3.ToolTip {
            text: root.toolTipMainText + "\n" + root.toolTipSubText
        }
    }
}
