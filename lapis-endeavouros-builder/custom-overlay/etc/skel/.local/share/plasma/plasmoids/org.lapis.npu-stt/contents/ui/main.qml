import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PC3
import org.kde.plasma.plasma5support as P5Support

PlasmoidItem {
    id: root

    property string sttState: "idle"

    readonly property string iconFile: {
        if (root.sttState === "recording")
            return "../icons/mic-rec.svg"
        if (root.sttState === "transcribing")
            return "../icons/mic-busy.svg"
        return "../icons/mic-idle.svg"
    }

    Plasmoid.icon: Qt.resolvedUrl(root.iconFile).toString()
    Plasmoid.onActivated: {
        root.expanded = false
        root.toggleStt()
    }
    toolTipMainText: "NPU Voice Dictation"
    toolTipSubText: {
        if (root.sttState === "recording")
            return "Live dictating on HTP v75 NPU… Tap again to stop"
        if (root.sttState === "transcribing")
            return "Transcribing on Hexagon HTP v75 NPU…"
        return "Tap to dictate (strictly on HTP v75 NPU, offline)"
    }
    preferredRepresentation: fullRepresentation

    function toggleStt() {
        runner.connectSource("/usr/local/bin/lapis-npu-stt --toggle")
        root.sttState = (root.sttState === "recording") ? "transcribing" : "recording"
    }

    function refresh() {
        poll.connectSource("/usr/local/bin/lapis-npu-stt --status")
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
            try {
                var obj = JSON.parse(((data && data.stdout) ? data.stdout : "").trim())
                if (obj.state)
                    root.sttState = obj.state
            } catch (e) {}
        }
    }

    Timer {
        interval: 600
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }

    fullRepresentation: PC3.ToolButton {
        Layout.minimumWidth: Kirigami.Units.gridUnit * 1.8
        Layout.preferredWidth: Kirigami.Units.gridUnit * 2
        text: "NPU Dictation"
        Accessible.name: "NPU Dictation"
        onClicked: root.toggleStt()

        contentItem: Item {
            implicitWidth: 22
            implicitHeight: 22

            Image {
                anchors.centerIn: parent
                width: 22
                height: 22
                sourceSize: Qt.size(48, 48)
                smooth: true
                source: Qt.resolvedUrl(root.iconFile)
            }
        }
    }
}
