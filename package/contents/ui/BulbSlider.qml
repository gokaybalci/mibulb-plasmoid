import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents

PlasmaComponents.Slider {
    id: slider

    property int current
    signal picked(int value)

    Layout.fillWidth: true
    stepSize: 1
    // Follow the bulb, except while the user is holding the handle.
    onCurrentChanged: if (!pressed) value = current
    Component.onCompleted: value = current
    // Send once on release (or per key press), not on every drag step.
    onPressedChanged: if (!pressed) picked(Math.round(value))
    onMoved: if (!pressed) picked(Math.round(value))
}
