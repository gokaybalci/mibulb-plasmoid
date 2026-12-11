import QtCore
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

// Bulb setup (Mi account QR login or IP + token) and the sunset settings, all saved to ~/.config/mibulb.json.
ColumnLayout {
    id: page

    readonly property bool loggingIn: root.busy && root.lastCmd === "login"
    readonly property var s: root.bulb.sunset_settings || { sunset_start: "18:00", sunset_end: "21:00", sunset_bright: 1,
                                                           sunset_ct: 1700, sunset_daily: false, sunset_off: false }
    property int qrTry: 0

    spacing: Kirigami.Units.largeSpacing * 2

    ControlRow {
        iconSource: "im-user"
        title: i18n("Find bulb with Mi account")
        value: root.bulb.ip

        PlasmaComponents.Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.7
            text: page.loggingIn ? i18n("Scan the code with the Mi Home app or your phone camera, then confirm.")
                                 : i18n("Reads the bulb's IP and token from your account. No password is typed here.")
        }
        Image {
            visible: page.loggingIn && status === Image.Ready
            Layout.alignment: Qt.AlignHCenter
            cache: false
            // bulb.py writes the QR a moment after it starts; retry until it is there.
            source: page.loggingIn ? "file://" + StandardPaths.writableLocation(StandardPaths.RuntimeLocation).toString().replace("file://", "")
                                     + "/mibulb-qr.png?" + page.qrTry : ""
            Timer {
                interval: 1000
                running: page.loggingIn && parent.status !== Image.Ready
                repeat: true
                onTriggered: page.qrTry += 1
            }
        }
        PlasmaComponents.Button {
            visible: !page.loggingIn
            icon.name: "view-barcode-qr"
            text: i18n("Log in with QR code…")
            onClicked: root.run("login")
        }
        PlasmaComponents.BusyIndicator {
            visible: page.loggingIn
            Layout.alignment: Qt.AlignHCenter
        }
        RowLayout {
            visible: root.choose.length > 0
            PlasmaComponents.ComboBox {
                id: picker
                Layout.fillWidth: true
                Layout.preferredWidth: 1  // long names would otherwise widen the popup
                model: root.choose
            }
            PlasmaComponents.Button {
                text: i18n("Use")
                onClicked: root.run("pick", picker.currentIndex)
            }
        }
    }

    ControlRow {
        iconSource: "network-wired"
        title: i18n("Or enter it by hand")

        PlasmaComponents.TextField {
            id: ip
            Layout.fillWidth: true
            placeholderText: i18n("Bulb IP, e.g. 192.168.1.50")
            text: root.bulb.ip
        }
        PlasmaComponents.TextField {
            id: token
            Layout.fillWidth: true
            placeholderText: root.bulb.configured ? i18n("Token (leave empty to keep the saved one)") : i18n("Token, 32 characters")
            echoMode: TextInput.Password
        }
    }

    ControlRow {
        iconSource: "weather-clear-night"
        title: i18n("Sunset")

        GridLayout {
            columns: 2
            PlasmaComponents.Label { text: i18n("Start") }
            PlasmaComponents.TextField {
                id: start
                inputMask: "99:99"
                text: page.s.sunset_start
            }
            PlasmaComponents.Label { text: i18n("End") }
            PlasmaComponents.TextField {
                id: end
                inputMask: "99:99"
                text: page.s.sunset_end
            }
            PlasmaComponents.Label { text: i18n("End brightness") }
            PlasmaComponents.SpinBox {
                id: endBright
                from: 1; to: 100
                value: page.s.sunset_bright
                textFromValue: (v) => v + "%"
                valueFromText: (t) => parseInt(t)
            }
            PlasmaComponents.Label { text: i18n("End warmth") }
            PlasmaComponents.SpinBox {
                id: endCt
                from: 1700; to: 6500; stepSize: 100
                value: page.s.sunset_ct
                textFromValue: (v) => v + " K"
                valueFromText: (t) => parseInt(t)
            }
        }
        PlasmaComponents.CheckBox {
            id: daily
            text: i18n("Dim every evening at Start")
            checked: page.s.sunset_daily
        }
        PlasmaComponents.CheckBox {
            id: off
            text: i18n("Turn off at the end")
            checked: page.s.sunset_off
        }
    }

    PlasmaComponents.Label {
        Layout.fillWidth: true
        visible: text !== ""
        wrapMode: Text.Wrap
        color: Kirigami.Theme.negativeTextColor
        text: root.error
    }

    RowLayout {
        Item { Layout.fillWidth: true }
        PlasmaComponents.Button {
            visible: root.bulb.configured
            text: i18n("Back")
            icon.name: "go-previous"
            onClicked: { root.setup = false; root.error = ""; root.run("state") }
        }
        PlasmaComponents.Button {
            text: i18n("Save")
            icon.name: "document-save"
            onClicked: {
                const cfg = { sunset_start: start.text, sunset_end: end.text, sunset_bright: endBright.value,
                              sunset_ct: endCt.value, sunset_daily: daily.checked, sunset_off: off.checked }
                if (ip.text.trim() !== "")
                    cfg.ip = ip.text.trim()
                if (token.text.trim() !== "")
                    cfg.token = token.text.trim()
                root.run("setup", JSON.stringify(cfg))
                token.text = ""
            }
        }
    }
}
