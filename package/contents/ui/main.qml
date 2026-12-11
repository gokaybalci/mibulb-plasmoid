import QtQuick
import QtQuick.Layouts
import QtQuick.Dialogs
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    // The bulb as bulb.py last saw it; see state() in bulb.py.
    property var bulb: ({ configured: true, on: false, bright: 1, ct: 1700, hue: 0, mode: "ct", color: "#fff1dc",
                          fading: false, presets: [], sunset: "", ip: "", sunset_settings: null })
    property string error: ""
    property bool busy: false
    property bool setup: false
    property var choose: []    // bulbs found by the Mi account login, when there are several
    property int latest: 0     // only the newest command's answer is shown, as runs can finish out of order
    property string lastCmd: ""
    property string autoDay: ""

    readonly property string helper: Qt.resolvedUrl("../code/bulb.py").toString().replace("file://", "")

    Plasmoid.icon: Qt.resolvedUrl("../icons/mibulb.svg")
    Plasmoid.status: bulb.configured && error === "" ? PlasmaCore.Types.ActiveStatus : PlasmaCore.Types.PassiveStatus
    toolTipMainText: "Mi Bulb"
    toolTipSubText: error !== "" ? error : !bulb.configured ? i18n("Not set up") : bulb.on ? i18n("On, %1%", bulb.bright) : i18n("Off")

    function quote(s) {
        return "'" + String(s).replace(/'/g, "'\\''") + "'"
    }

    // Each action is one short run of bulb.py, which answers with the bulb's new state.
    function run(cmd, arg) {
        latest += 1
        lastCmd = cmd
        busy = true
        runner.connectSource("python3 " + quote(helper) + " " + cmd + (arg === undefined ? "" : " " + quote(arg)) + " #" + latest)
    }

    P5Support.DataSource {
        id: runner
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source)
            if (Number(source.split("#").pop()) !== root.latest)
                return
            root.busy = false
            let out
            try {
                out = JSON.parse(data.stdout)
            } catch (e) {
                root.error = data.stderr.trim().split("\n").pop() || i18n("The helper did not answer")
                return
            }
            root.error = out.error || ""
            if (out.error)
                return
            root.choose = out.choose || []
            root.bulb = Object.assign({}, root.bulb, out)
            if (["login", "pick", "setup"].includes(root.lastCmd) && out.configured && root.choose.length === 0)
                root.setup = false
        }
    }

    // Each bulb read is a short process: every 10 s while the popup is open, otherwise once a minute for the icon.
    Timer {
        interval: root.expanded ? 10000 : 60000
        running: !root.busy && !root.setup
        repeat: true
        triggeredOnStart: true
        onTriggered: root.run("state")
    }

    // "Dim every evening": a 5 minute window after Start, once a day, as a minute timer can skip the exact minute.
    Timer {
        interval: 60000
        running: true
        repeat: true
        onTriggered: {
            const s = root.bulb.sunset_settings
            const now = new Date()
            const day = now.toDateString()
            if (!s || !s.sunset_daily || root.autoDay === day || root.setup)
                return
            const [h, m] = s.sunset_start.split(":").map(Number)
            if (((now.getHours() * 60 + now.getMinutes() - h * 60 - m) % 1440 + 1440) % 1440 < 5) {
                root.autoDay = day
                root.run("auto")
            }
        }
    }

    onExpandedChanged: if (root.expanded && !root.setup) run("state")

    compactRepresentation: MouseArea {
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton
        onClicked: (mouse) => mouse.button === Qt.MiddleButton && root.bulb.configured
                   ? root.run("power", root.bulb.on ? "off" : "on") : root.expanded = !root.expanded

        Kirigami.Icon {
            anchors.fill: parent
            source: Plasmoid.icon
            opacity: root.bulb.on && root.error === "" ? 1 : 0.4
        }
    }

    fullRepresentation: PlasmaExtras.Representation {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 24
        Layout.preferredHeight: (setupPage.visible ? setupPage.implicitHeight : content.implicitHeight) + Kirigami.Units.largeSpacing * 2
        collapseMarginsHint: true

        SetupPage {
            id: setupPage
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Kirigami.Units.largeSpacing
            visible: root.setup || !root.bulb.configured
        }

        ColumnLayout {
            id: content
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.margins: Kirigami.Units.largeSpacing
            visible: !setupPage.visible
            spacing: Kirigami.Units.largeSpacing * 2

            ControlRow {
                iconSource: Plasmoid.icon
                iconOpacity: root.bulb.on ? 1 : 0.4
                title: "Mi Bulb"
                value: root.bulb.on ? i18n("On") : i18n("Off")

                RowLayout {
                    PlasmaComponents.Switch {
                        Layout.fillWidth: true
                        text: root.bulb.on ? i18n("On") : i18n("Off")
                        checked: root.bulb.on
                        onToggled: {
                            root.run("power", checked ? "on" : "off")
                            checked = Qt.binding(() => root.bulb.on)  // the bulb's answer decides, not the click
                        }
                    }
                    PlasmaComponents.Button {
                        icon.name: "configure"
                        text: i18n("Configure…")
                        onClicked: root.setup = true
                    }
                }
            }

            ControlRow {
                iconSource: "brightness-high"
                title: i18n("Brightness")
                value: Math.round(bright.value) + "%"
                BulbSlider {
                    id: bright
                    from: 1; to: 100
                    current: root.bulb.bright
                    Accessible.name: i18n("Brightness")
                    onPicked: (v) => root.run("bright", v)
                }
            }

            ControlRow {
                iconSource: "redshift-status-on"
                title: i18n("White")
                value: Math.round(ct.value) + " K"
                BulbSlider {
                    id: ct
                    from: 1700; to: 6500; stepSize: 100
                    current: root.bulb.ct
                    Accessible.name: i18n("White")
                    onPicked: (v) => root.run("ct", v)
                }
            }

            ControlRow {
                iconSource: "color-management"
                title: i18n("Color")
                value: Math.round(hue.value) + "°"
                RowLayout {
                    BulbSlider {
                        id: hue
                        from: 0; to: 359
                        current: root.bulb.hue
                        Accessible.name: i18n("Color")
                        onPicked: (v) => root.run("hue", v)
                    }
                    PlasmaComponents.Button {
                        icon.name: "color-picker"
                        text: i18n("Custom…")
                        onClicked: colorDialog.open()
                    }
                }
            }

            ControlRow {
                iconSource: "bookmarks"
                title: i18n("Presets")
                Flow {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing
                    Repeater {
                        model: root.bulb.presets
                        Rectangle {
                            required property var modelData
                            required property int index
                            width: chipText.implicitWidth + Kirigami.Units.largeSpacing * 2
                            height: chipText.implicitHeight + Kirigami.Units.largeSpacing
                            radius: Kirigami.Units.cornerRadius
                            color: modelData.color
                            activeFocusOnTab: true
                            border.width: activeFocus ? 2 : 0
                            border.color: Kirigami.Theme.highlightColor
                            Accessible.role: Accessible.Button
                            Accessible.name: modelData.name
                            Accessible.onPressAction: root.run("preset", index)
                            Keys.onSpacePressed: root.run("preset", index)
                            Keys.onDeletePressed: root.run("delete", index)

                            PlasmaComponents.Label {
                                id: chipText
                                anchors.centerIn: parent
                                text: parent.modelData.name
                                font.weight: Font.DemiBold
                                color: Kirigami.ColorUtils.brightnessForColor(parent.color) === Kirigami.ColorUtils.Light ? "#17181c" : "#ffffff"
                            }
                            HoverHandler {
                                id: hover
                            }
                            PlasmaComponents.ToolTip.text: i18n("%1% · right-click to delete", modelData.bright)
                            PlasmaComponents.ToolTip.visible: hover.hovered
                            TapHandler {
                                onTapped: root.run("preset", parent.index)
                            }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: deleteMenu.open()
                            }
                            PlasmaExtras.Menu {
                                id: deleteMenu
                                PlasmaExtras.MenuItem {
                                    text: i18n("Delete “%1”", modelData.name)
                                    icon: "edit-delete"
                                    onClicked: root.run("delete", index)
                                }
                            }
                        }
                    }
                    PlasmaComponents.Button {
                        icon.name: "list-add"
                        text: i18n("Save current…")
                        onClicked: { presetName.visible = true; presetName.forceActiveFocus() }
                    }
                }
                PlasmaComponents.TextField {
                    id: presetName
                    visible: false
                    Layout.fillWidth: true
                    placeholderText: i18n("Name for the current light")
                    onAccepted: {
                        if (text.trim() !== "")
                            root.run("save", text)
                        text = ""
                        visible = false
                    }
                    Keys.onEscapePressed: visible = false
                }
            }

            ControlRow {
                iconSource: "weather-clear-night"
                title: i18n("Sunset")
                value: root.bulb.sunset
                PlasmaComponents.Switch {
                    text: root.bulb.fading ? i18n("Fading") : i18n("Fade now")
                    checked: root.bulb.fading
                    onToggled: {
                        root.run("sunset")
                        checked = Qt.binding(() => root.bulb.fading)
                    }
                }
            }

            PlasmaComponents.Label {
                Layout.fillWidth: true
                visible: text !== ""
                wrapMode: Text.Wrap
                color: Kirigami.Theme.negativeTextColor
                text: root.error
            }
        }

        ColorDialog {
            id: colorDialog
            selectedColor: root.bulb.color
            onAccepted: root.run("rgb", parseInt(selectedColor.toString().slice(1, 7), 16))
        }
    }
}
