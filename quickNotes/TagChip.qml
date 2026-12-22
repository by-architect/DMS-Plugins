import QtQuick
import qs.Common
import qs.Widgets

Rectangle {
    id: chip

    required property string label
    property bool active: false

    implicitWidth: caption.implicitWidth + Theme.spacingS * 2
    implicitHeight: caption.implicitHeight + Theme.spacingXS
    radius: height / 2
    color: active ? Theme.withAlpha(Theme.primary, 0.16) : Theme.surfaceContainerHigh
    border.color: active ? Theme.primary : "transparent"

    StyledText {
        id: caption

        anchors.centerIn: parent
        width: Math.max(0, chip.width - Theme.spacingS * 2)
        text: chip.label
        textFormat: Text.PlainText
        font.pixelSize: Theme.fontSizeSmall
        color: chip.active ? Theme.primary : Theme.surfaceVariantText
        maximumLineCount: 1
        elide: Text.ElideRight
    }
}
