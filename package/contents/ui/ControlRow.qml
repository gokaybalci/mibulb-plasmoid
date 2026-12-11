import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

// One row in the style of the system tray's Brightness & Color: icon, name and value, then the control under them.
RowLayout {
    property alias iconSource: icon.source
    property alias iconOpacity: icon.opacity
    property alias title: titleLabel.text
    property alias value: valueLabel.text
    default property alias content: body.data

    Layout.fillWidth: true
    spacing: Kirigami.Units.largeSpacing

    Kirigami.Icon {
        id: icon
        Layout.alignment: Qt.AlignTop
        Layout.preferredWidth: Kirigami.Units.iconSizes.medium
        Layout.preferredHeight: Kirigami.Units.iconSizes.medium
    }
    ColumnLayout {
        id: body
        Layout.fillWidth: true
        spacing: Kirigami.Units.smallSpacing

        RowLayout {
            PlasmaComponents.Label {
                id: titleLabel
                Layout.fillWidth: true
                elide: Text.ElideRight
            }
            PlasmaComponents.Label {
                id: valueLabel
                opacity: 0.7
            }
        }
    }
}
