import QtQuick 2.15

Rectangle {
    id: root
    width: 1600
    height: 900
    color: "#050a14"

    property int sessionIndex: sessionModel.lastIndex
    property string fontFamily: "DejaVu Sans"
    property color accent: "#4da6ff"
    property color textMain: "#eef5ff"
    property color textDim: "#8fa6c4"

    function doLogin() {
        errorText.text = ""
        errorText.color = "#ff8d8d"
        sddm.login(userInput.text, passwordInput.text, sessionIndex)
    }

    Image {
        id: bg
        anchors.fill: parent
        source: config.background
        fillMode: Image.PreserveAspectCrop
        onStatusChanged: {
            if (status === Image.Error)
                source = "/usr/share/wallpapers/nanoarch-sddm.png"
        }
    }

    Rectangle {
        anchors.fill: parent
        color: "#14060c16"
    }

    Column {
        anchors.top: parent.top
        anchors.right: parent.right
        anchors.margins: 34
        spacing: 2

        Text {
            id: clockText
            anchors.right: parent.right
            color: root.textMain
            font.family: root.fontFamily
            font.pixelSize: 42
            font.weight: Font.Light
            text: Qt.formatDateTime(new Date(), "HH:mm")
        }
        Text {
            id: dateText
            anchors.right: parent.right
            color: root.textDim
            font.family: root.fontFamily
            font.pixelSize: 14
            text: Qt.formatDateTime(new Date(), "dddd, d MMMM yyyy")
        }
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: {
            clockText.text = Qt.formatDateTime(new Date(), "HH:mm")
            dateText.text = Qt.formatDateTime(new Date(), "dddd, d MMMM yyyy")
        }
    }

    Rectangle {
        id: card
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Math.round(parent.height * 0.05)
        width: Math.min(430, parent.width - 48)
        height: cardColumn.implicitHeight + 52
        radius: 20
        color: "#e0081120"
        border.color: "#554da6ff"
        border.width: 1

        Column {
            id: cardColumn
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: 26
            spacing: 10

            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "Welcome to NanoArch"
                color: root.textMain
                font.family: root.fontFamily
                font.pixelSize: 21
                font.bold: true
            }
            Text {
                anchors.horizontalCenter: parent.horizontalCenter
                text: sddm.hostName ? sddm.hostName : "nanoarch"
                color: root.textDim
                font.family: root.fontFamily
                font.pixelSize: 12
            }

            Item { width: 1; height: 2 }

            Text {
                text: "User"
                color: root.textDim
                font.family: root.fontFamily
                font.pixelSize: 12
            }
            Rectangle {
                width: parent.width
                height: 42
                radius: 10
                color: "#cc0b1628"
                border.width: 1
                border.color: userInput.activeFocus ? root.accent : "#404da6ff"

                TextInput {
                    id: userInput
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    color: root.textMain
                    selectionColor: root.accent
                    selectedTextColor: "#06101f"
                    font.family: root.fontFamily
                    font.pixelSize: 15
                    text: userModel.lastUser ? userModel.lastUser : "nano"
                    KeyNavigation.tab: passwordInput
                    onAccepted: passwordInput.forceActiveFocus()
                }
            }

            Text {
                text: "Password"
                color: root.textDim
                font.family: root.fontFamily
                font.pixelSize: 12
            }
            Rectangle {
                width: parent.width
                height: 42
                radius: 10
                color: "#cc0b1628"
                border.width: 1
                border.color: passwordInput.activeFocus ? root.accent : "#404da6ff"

                TextInput {
                    id: passwordInput
                    anchors.fill: parent
                    anchors.leftMargin: 12
                    anchors.rightMargin: 12
                    verticalAlignment: TextInput.AlignVCenter
                    echoMode: TextInput.Password
                    passwordCharacter: "\u2022"
                    color: root.textMain
                    selectionColor: root.accent
                    selectedTextColor: "#06101f"
                    font.family: root.fontFamily
                    font.pixelSize: 15
                    KeyNavigation.tab: userInput
                    KeyNavigation.backtab: userInput
                    onAccepted: root.doLogin()
                }
            }

            Text {
                id: errorText
                width: parent.width
                color: "#ff8d8d"
                font.family: root.fontFamily
                font.pixelSize: 12
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                visible: text.length > 0
                height: visible ? implicitHeight : 0
            }

            Rectangle {
                id: loginButton
                width: parent.width
                height: 44
                radius: 10
                color: loginMouse.pressed ? "#2b78c9" : (loginMouse.containsMouse ? "#55a9ff" : "#3d8fe6")
                border.color: "#804da6ff"
                border.width: 1

                Text {
                    anchors.centerIn: parent
                    text: "Log In"
                    color: "#ffffff"
                    font.family: root.fontFamily
                    font.pixelSize: 15
                    font.bold: true
                }
                MouseArea {
                    id: loginMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: root.doLogin()
                }
            }

            Row {
                width: parent.width
                spacing: 10

                Rectangle {
                    width: (parent.width - 10) / 2
                    height: 36
                    radius: 10
                    color: restartMouse.containsMouse ? "#3022406e" : "#1a16294a"
                    border.color: "#334da6ff"
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: "Restart"
                        color: root.textDim
                        font.family: root.fontFamily
                        font.pixelSize: 13
                    }
                    MouseArea {
                        id: restartMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sddm.reboot()
                    }
                }

                Rectangle {
                    width: (parent.width - 10) / 2
                    height: 36
                    radius: 10
                    color: powerMouse.containsMouse ? "#3022406e" : "#1a16294a"
                    border.color: "#334da6ff"
                    border.width: 1

                    Text {
                        anchors.centerIn: parent
                        text: "Shut Down"
                        color: root.textDim
                        font.family: root.fontFamily
                        font.pixelSize: 13
                    }
                    MouseArea {
                        id: powerMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: sddm.powerOff()
                    }
                }
            }
        }
    }

    Connections {
        target: sddm

        function onLoginFailed() {
            passwordInput.text = ""
            errorText.color = "#ff8d8d"
            errorText.text = "Login failed. Please try again."
            passwordInput.forceActiveFocus()
        }

        function onLoginSucceeded() {
            errorText.color = "#8fe3a8"
            errorText.text = "Logging in..."
        }

        function onInformationMessage(message) {
            errorText.color = "#ffd38d"
            errorText.text = message
        }
    }

    Component.onCompleted: passwordInput.forceActiveFocus()
}
