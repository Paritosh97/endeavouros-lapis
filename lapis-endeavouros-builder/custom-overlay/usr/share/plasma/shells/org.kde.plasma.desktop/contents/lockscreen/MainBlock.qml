/*
    SPDX-FileCopyrightText: 2016 David Edmundson <davidedmundson@kde.org>

    SPDX-License-Identifier: LGPL-2.0-or-later
*/

import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2

import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import org.kde.kscreenlocker as ScreenLocker

import org.kde.breeze.components

FocusScope {
    id: sessionManager

    // Compatibility API expected by LockScreenUi.qml
    property alias notificationMessage: notificationsLabel.text
    property alias actionItems: actionItemsLayout.children
    property alias actionItemsVisible: actionItemsLayout.visible
    property alias userListModel: userListView.model
    property alias userListCurrentIndex: userListView.currentIndex
    property alias userListCurrentItem: userListView.currentItem
    property bool showUserList: true
    property alias userList: userListView
    property real fontSize: Kirigami.Theme.defaultFont.pointSize + 2
    property Item authenticationTypeItem: null

    property bool usePasswordMode: false
    property alias passwordInputVisible: authContainer.visible
    readonly property alias mainPasswordBox: passwordBox
    property bool lockScreenUiVisible: false
    property alias showPassword: passwordBox.showPassword

    property int visibleBoundary: mapFromItem(modeToggleButton, 0, 0).y
    onHeightChanged: visibleBoundary = mapFromItem(modeToggleButton, 0, 0).y + modeToggleButton.height + Kirigami.Units.smallSpacing

    signal userSelected()
    signal passwordResult(string password)

    readonly property bool isLandscape: width > height
    readonly property real computedKeyHeight: isLandscape
        ? Math.max(40, Math.min(54, Math.floor(height * 0.082)))
        : Math.max(48, Math.min(64, Math.floor(height * 0.068)))
    readonly property real computedKeyWidth: isLandscape
        ? Math.max(76, Math.min(98, Math.floor(computedKeyHeight * 1.75)))
        : Math.max(66, Math.min(86, Math.floor(computedKeyHeight * 1.32)))

    function playHighlightAnimation() {
        bounceAnimation.start();
    }

    onUserSelected: {
        const nextControl = (sessionManager.usePasswordMode ? passwordBox : pinPad);
        nextControl.forceActiveFocus(Qt.TabFocusReason);
    }

    onLockScreenUiVisibleChanged: {
        if (lockScreenUiVisible && !usePasswordMode) {
            pinPad.forceActiveFocus();
        }
    }

    function startLogin() {
        const password = passwordBox.text
        loginButton.forceActiveFocus();
        passwordBox.showPassword = false;
        passwordResult(password);
    }

    function submitPin(digits) {
        passwordResult("lapis-pin:" + digits);
    }

    // Single vertical ColumnLayout so nothing can ever overlap in portrait or landscape.
    ColumnLayout {
        id: mainColumn
        anchors.fill: parent
        anchors.topMargin: sessionManager.isLandscape ? Kirigami.Units.gridUnit * 2 : Kirigami.Units.gridUnit * 4
        anchors.bottomMargin: Kirigami.Units.gridUnit * 4
        anchors.leftMargin: Kirigami.Units.largeSpacing
        anchors.rightMargin: Kirigami.Units.largeSpacing
        spacing: sessionManager.isLandscape ? Kirigami.Units.smallSpacing : Kirigami.Units.largeSpacing

        Item {
            Layout.fillHeight: true
            Layout.minimumHeight: sessionManager.isLandscape ? 8 : 24
        }

        // User avatar + name
        UserList {
            id: userListView
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(Kirigami.Units.gridUnit * 4, implicitHeight)
            visible: sessionManager.showUserList
            fontSize: sessionManager.fontSize
            onUserSelected: sessionManager.userSelected()
        }

        // Optional authenticator selector (when multiple authenticators exist)
        RowLayout {
            Layout.maximumWidth: Kirigami.Units.gridUnit * 18
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            visible: sessionManager.authenticationTypeItem !== null
            children: sessionManager.authenticationTypeItem ? [sessionManager.authenticationTypeItem] : []
        }

        // Notifications / Caps Lock label
        PlasmaComponents3.Label {
            id: notificationsLabel
            font.pointSize: sessionManager.fontSize
            Layout.maximumWidth: Kirigami.Units.gridUnit * 20
            Layout.alignment: Qt.AlignHCenter
            Layout.fillWidth: true
            horizontalAlignment: Text.AlignHCenter
            textFormat: Text.PlainText
            wrapMode: Text.WordWrap
            font.italic: true
            visible: text.length > 0

            SequentialAnimation {
                id: bounceAnimation
                loops: 1
                PropertyAnimation {
                    target: notificationsLabel
                    properties: "scale"
                    from: 1.0
                    to: 1.1
                    duration: Kirigami.Units.longDuration
                    easing.type: Easing.OutQuad
                }
                PropertyAnimation {
                    target: notificationsLabel
                    properties: "scale"
                    from: 1.1
                    to: 1.0
                    duration: Kirigami.Units.longDuration
                    easing.type: Easing.InQuad
                }
            }
        }

        // Auth controls: PIN pad OR Password fallback + mode toggle
        ColumnLayout {
            id: authContainer
            Layout.alignment: Qt.AlignHCenter
            Layout.maximumWidth: Kirigami.Units.gridUnit * 22
            spacing: Kirigami.Units.smallSpacing

            PinPad {
                id: pinPad
                Layout.alignment: Qt.AlignHCenter
                visible: !sessionManager.usePasswordMode
                keyHeight: sessionManager.computedKeyHeight
                keyWidth: sessionManager.computedKeyWidth
                rowGap: sessionManager.isLandscape ? 6 : 8
                colGap: sessionManager.isLandscape ? 10 : 12
                onPinSubmitted: digits => {
                    if (sessionManager.lockScreenUiVisible) {
                        sessionManager.submitPin(digits);
                    }
                }

                Connections {
                    target: root
                    function onClearPassword() {
                        if (!sessionManager.usePasswordMode) {
                            pinPad.flashError();
                            pinPad.forceActiveFocus();
                        }
                    }
                }
            }

            RowLayout {
                id: passwordLayout
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: Kirigami.Units.gridUnit * 16
                visible: sessionManager.usePasswordMode

                PlasmaExtras.PasswordField {
                    id: passwordBox
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize + 1
                    Layout.fillWidth: true
                    text: PasswordSync.password

                    placeholderText: i18ndc("plasma_shell_org.kde.plasma.desktop", "@info:placeholder in text field", "Password")
                    focus: sessionManager.usePasswordMode
                    cursorVisible: visible

                    onAccepted: {
                        if (sessionManager.lockScreenUiVisible) {
                            sessionManager.startLogin();
                        }
                    }

                    Keys.onPressed: event => {
                        if (event.key === Qt.Key_Left && !text) {
                            sessionManager.userList.decrementCurrentIndex();
                            event.accepted = true
                        }
                        if (event.key === Qt.Key_Right && !text) {
                            sessionManager.userList.incrementCurrentIndex();
                            event.accepted = true
                        }
                    }

                    Connections {
                        target: root
                        function onClearPassword() {
                            if (sessionManager.usePasswordMode) {
                                passwordBox.forceActiveFocus()
                            }
                            passwordBox.text = "";
                            passwordBox.text = Qt.binding(() => PasswordSync.password);
                        }
                        function onNotificationRepeated() {
                            sessionManager.playHighlightAnimation();
                        }
                    }
                }
                Binding {
                    target: PasswordSync
                    property: "password"
                    value: passwordBox.text
                }

                PlasmaComponents3.Button {
                    id: loginButton
                    Accessible.name: i18ndc("plasma_shell_org.kde.plasma.desktop", "@action:button accessible only", "Unlock")
                    Layout.preferredHeight: passwordBox.implicitHeight
                    Layout.preferredWidth: loginButton.Layout.preferredHeight
                    icon.name: LayoutMirroring.enabled ? "go-previous" : "go-next"
                    onClicked: sessionManager.startLogin()
                    Keys.onEnterPressed: clicked()
                    Keys.onReturnPressed: clicked()
                }
            }

            PlasmaComponents3.Button {
                id: modeToggleButton
                Layout.alignment: Qt.AlignHCenter
                flat: true
                text: sessionManager.usePasswordMode ? "Use PIN" : "Use password"
                icon.name: sessionManager.usePasswordMode ? "input-dialpad" : "dialog-password"
                onClicked: {
                    sessionManager.usePasswordMode = !sessionManager.usePasswordMode;
                    if (sessionManager.usePasswordMode) {
                        passwordBox.forceActiveFocus();
                    } else {
                        pinPad.reset();
                        pinPad.forceActiveFocus();
                    }
                }
            }
        }

        // Fingerprint / smartcard hint
        component FailableLabel : PlasmaComponents3.Label {
            id: _failableLabel
            required property int kind
            required property string label

            visible: authenticator.authenticatorTypes & kind
            text: label
            textFormat: Text.PlainText
            horizontalAlignment: Text.AlignHCenter
            Layout.fillWidth: true

            RejectPasswordAnimation {
                id: _rejectAnimation
                target: _failableLabel
                onFinished: _timer.restart()
            }

            Connections {
                target: authenticator
                function onNoninteractiveError(kind, authenticator) {
                    if (kind & _failableLabel.kind) {
                        _failableLabel.text = Qt.binding(() => authenticator.errorMessage)
                        _rejectAnimation.start()
                    }
                }
            }
            Timer {
                id: _timer
                interval: Kirigami.Units.humanMoment
                onTriggered: {
                    _failableLabel.text = Qt.binding(() => _failableLabel.label)
                }
            }
        }

        FailableLabel {
            kind: ScreenLocker.Authenticator.Fingerprint
            label: i18ndc("plasma_shell_org.kde.plasma.desktop", "@info:usagetip", "(or scan your fingerprint on the reader)")
        }
        FailableLabel {
            kind: ScreenLocker.Authenticator.Smartcard
            label: i18ndc("plasma_shell_org.kde.plasma.desktop", "@info:usagetip", "(or scan your smartcard)")
        }

        Item {
            Layout.fillHeight: true
            Layout.minimumHeight: Kirigami.Units.largeSpacing
        }

        // Bottom action buttons (Sleep, Switch User, etc.) — always cleanly separated below!
        GridLayout {
            id: actionItemsLayout
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: Kirigami.Units.largeSpacing
            readonly property int spacing: Kirigami.Units.largeSpacing * 1.5
            rowSpacing: spacing
            columnSpacing: spacing
            readonly property int buttonCount: visibleChildren.length
            readonly property int singleRowWidth: buttonCount > 0 ? (children[0].implicitWidth * buttonCount) + (spacing * (buttonCount - 1)) : 0
            columns: buttonCount > 0 ? (singleRowWidth < sessionManager.width ? buttonCount : Math.ceil(buttonCount / 2)) : 1
        }
    }
}
