pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Widgets
import "view.js" as View

// One task: its circle, its title (struck through once done) with its notes
// and tags under it, and on the right whether it is still on its way to the server,
// how old it is, a button that opens its link when it has one, and a delete
// button that shows on hover.
Rectangle {
    id: row

    // A row from view.js rows(); null for a moment while the list catches up.
    property var task: null
    property bool selected: false
    // Its text is in the field, being changed (Ctrl+E).
    property bool editing: false
    property real nowMs: 0

    signal selectRequested
    signal toggleRequested
    signal deleteRequested
    signal linkRequested(string url)

    readonly property bool done: !!task && task.completed === true
    readonly property string firstLink: task ? View.firstLink(task) : ""
    readonly property string failed: task && task.failed ? task.failed : ""

    height: Math.max(36, body.implicitHeight + Theme.spacingS * 2)
    radius: Theme.cornerRadius
    color: selected ? Theme.withAlpha(Theme.primary, 0.14) : hover.hovered ? Theme.surfaceHover : "transparent"
    border.color: selected || editing ? Theme.primary : "transparent"
    border.width: selected || editing ? 1 : 0

    HoverHandler {
        id: hover
    }

    MouseArea {
        anchors.fill: parent
        onClicked: row.selectRequested()
    }

    Item {
        id: check

        x: Theme.spacingS + (row.task ? row.task.depth || 0 : 0) * 22
        y: (36 - height) / 2
        width: 24
        height: 24

        DankIcon {
            anchors.centerIn: parent
            name: row.done ? "check_circle" : "radio_button_unchecked"
            size: 20
            color: row.done ? Theme.primary : Theme.surfaceVariantText
        }

        MouseArea {
            anchors.fill: parent
            anchors.margins: -4
            cursorShape: Qt.PointingHandCursor
            onClicked: row.toggleRequested()
        }
    }

    Column {
        id: body

        anchors.left: check.right
        anchors.leftMargin: Theme.spacingS
        anchors.right: trailing.left
        anchors.rightMargin: Theme.spacingS
        anchors.verticalCenter: parent.verticalCenter
        spacing: 2

        LinkText {
            objectName: "taskTitle"
            width: parent.width
            source: row.task ? row.task.summary || "(untitled)" : ""
            onLinkRequested: url => row.linkRequested(url)
            font.pixelSize: Theme.fontSizeMedium
            font.strikeout: row.done
            color: row.done ? Theme.surfaceVariantText : Theme.surfaceText
        }

        // Two lines of notes, all of them when selected.
        LinkText {
            objectName: "taskNotes"
            width: parent.width
            visible: source !== ""
            source: row.task ? row.task.description || "" : ""
            onLinkRequested: url => row.linkRequested(url)
            maximumLineCount: row.selected ? 40 : 2
            elide: Text.ElideRight
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
        }

        Flow {
            id: tags

            width: parent.width
            visible: tagChips.count > 0
            spacing: Theme.spacingXS

            Repeater {
                id: tagChips

                objectName: "taskTags"
                model: row.task ? row.task.tags || [] : []
                delegate: TagChip {
                    required property string modelData

                    label: modelData
                    width: Math.min(implicitWidth, tags.width)
                }
            }
        }

        StyledText {
            width: parent.width
            visible: row.failed !== ""
            text: row.failed + " — Ctrl+R tries again"
            wrapMode: Text.Wrap
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.error
        }
    }

    Row {
        id: trailing

        anchors.right: parent.right
        anchors.rightMargin: Theme.spacingXS
        anchors.top: parent.top
        anchors.topMargin: (36 - height) / 2
        spacing: Theme.spacingXS

        DankIcon {
            visible: row.editing
            name: "edit"
            size: 14
            color: Theme.primary
            anchors.verticalCenter: parent.verticalCenter
        }

        DankIcon {
            visible: !!row.task && row.task.pending && row.failed === ""
            name: "cloud_upload"
            size: 14
            color: Theme.surfaceVariantText
            anchors.verticalCenter: parent.verticalCenter
        }

        DankIcon {
            visible: row.failed !== ""
            name: "error"
            size: 14
            color: Theme.error
            anchors.verticalCenter: parent.verticalCenter
        }

        StyledText {
            text: row.task ? View.age(row.done && row.task.completedAt ? row.task.completedAt : row.task.created, row.nowMs) : ""
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            anchors.verticalCenter: parent.verticalCenter
        }

        // The first link; the others are clicked where they stand.
        DankActionButton {
            objectName: "openLink"
            visible: row.firstLink !== ""
            iconName: "open_in_new"
            iconSize: 16
            anchors.verticalCenter: parent.verticalCenter
            onClicked: row.linkRequested(row.firstLink)
        }

        DankActionButton {
            iconName: "close"
            iconSize: 16
            opacity: hover.hovered || row.selected ? 1 : 0
            enabled: opacity > 0
            anchors.verticalCenter: parent.verticalCenter
            onClicked: row.deleteRequested()
        }
    }
}
