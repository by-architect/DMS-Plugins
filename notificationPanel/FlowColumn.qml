import QtQuick
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Widgets
import "rownav.js" as RowNav

// The full-height column on the right: every notification, newest first,
// narrowed only by the search bar (no category filter applies here).
Rectangle {
    id: root

    required property var items
    required property string emptyReason
    // Shared across every container by the window; see CategoryTile for why.
    property int currentRowIndex: -1
    // The window's clock, handed on to every card's age stamp.
    property real nowMs: 0

    onCurrentRowIndexChanged: RowNav.scrollRowIntoView(flowFlick, flowRepeater, currentRowIndex)

    radius: Theme.cornerRadius
    color: Theme.floatingWindowNestedSurface
    border.color: Theme.outlineMedium
    border.width: Theme.layerOutlineWidth
    clip: true

    Column {
        anchors.fill: parent
        anchors.margins: Theme.spacingM
        spacing: Theme.spacingS

        Item {
            width: parent.width
            height: 22

            DIcon {
                id: flowIcon

                name: "notifications"
                size: 18
                color: Theme.primary
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
            }

            StyledText {
                anchors.left: flowIcon.right
                anchors.leftMargin: Theme.spacingS
                anchors.verticalCenter: parent.verticalCenter
                text: "Flow"
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Font.Medium
                color: Theme.surfaceText
            }

            StyledText {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                text: root.items.length
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
            }
        }

        Rectangle {
            width: parent.width
            height: 1
            color: Theme.outlineVariant
            opacity: 0.5
        }

        Item {
            width: parent.width
            height: parent.height - 18 - 1 - Theme.spacingS * 2

            DFlickable {
                id: flowFlick

                anchors.fill: parent
                clip: true
                contentHeight: flowCol.height
                contentWidth: width
                visible: root.items.length > 0

                Column {
                    id: flowCol

                    width: parent.width
                    spacing: 1

                    Repeater {
                        id: flowRepeater

                        model: root.items

                        NotificationRow {
                            required property var modelData
                            required property int index

                            item: modelData
                            isCurrent: index === root.currentRowIndex
                            nowMs: root.nowMs
                            onRemoveRequested: NotificationService.removeFromHistory(modelData.id)
                        }
                    }
                }
            }

            Column {
                anchors.centerIn: parent
                spacing: Theme.spacingS
                width: parent.width - Theme.spacingM * 2
                visible: root.items.length === 0

                DIcon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    name: "notifications_off"
                    size: 24
                    color: Theme.surfaceVariantText
                    opacity: 0.6
                }

                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: root.emptyReason
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    wrapMode: Text.WordWrap
                }
            }
        }
    }
}
