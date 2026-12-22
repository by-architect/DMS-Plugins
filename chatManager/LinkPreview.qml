import QtQuick
import qs.Common
import qs.Widgets

// The domain and click target always come from the original link. The
// website can supply plain text and a thumbnail, never markup or a new URL.
Rectangle {
    id: card

    required property var info
    required property var previews
    required property bool onScreen
    signal openRequested(string url)

    readonly property string lookup: info?.lookup || ""
    readonly property string requestUrl: visible && onScreen && previews.enabled && previews.link.isConnected ? lookup : ""
    readonly property var result: lookup ? previews.entries[lookup]?.card : null
    readonly property string title: info?.title || result?.title || ""
    readonly property string description: info?.description || result?.description || ""
    readonly property string thumbnail: result?.image || ""

    // Scrolling past a row or loading a page of history shouldn't contact
    // every site on it. Wait until the link has settled in the viewport.
    onRequestUrlChanged: {
        if (requestUrl)
            delay.restart();
        else
            delay.stop();
    }
    Timer {
        id: delay
        interval: 300
        onTriggered: card.previews.load(card.requestUrl)
    }

    implicitHeight: Math.max(details.implicitHeight, image.height) + Theme.spacingS * 2
    radius: Theme.cornerRadius / 2
    color: Theme.withAlpha(Theme.primary, click.containsMouse ? 0.17 : 0.09)

    Image {
        id: image

        anchors.left: parent.left
        anchors.leftMargin: Theme.spacingS
        anchors.verticalCenter: parent.verticalCenter
        source: card.thumbnail.startsWith("data:image/jpeg;base64,") ? card.thumbnail : ""
        visible: status === Image.Ready
        width: visible ? Math.min(76, card.width * 0.3) : 0
        height: width
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        cache: false
    }

    Column {
        id: details

        anchors.left: image.right
        anchors.leftMargin: image.visible ? Theme.spacingS : 0
        anchors.right: parent.right
        anchors.rightMargin: Theme.spacingS
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.spacingXS

        Row {
            width: parent.width
            spacing: Theme.spacingXS

            DankIcon {
                name: "open_in_new"
                size: Theme.fontSizeSmall
                color: Theme.primary
                anchors.verticalCenter: parent.verticalCenter
            }
            StyledText {
                width: Math.max(0, parent.width - Theme.fontSizeSmall - parent.spacing)
                text: card.info?.host || ""
                textFormat: Text.PlainText
                font.pixelSize: Theme.fontSizeSmall
                font.weight: Font.Medium
                color: Theme.primary
                elide: Text.ElideMiddle
            }
        }
        StyledText {
            width: parent.width
            text: card.title
            visible: text !== ""
            textFormat: Text.PlainText
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Font.DemiBold
            color: Theme.surfaceText
            maximumLineCount: 2
            wrapMode: Text.Wrap
            elide: Text.ElideRight
        }
        StyledText {
            width: parent.width
            text: card.description
            visible: text !== ""
            textFormat: Text.PlainText
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            maximumLineCount: 3
            wrapMode: Text.Wrap
            elide: Text.ElideRight
        }
    }

    MouseArea {
        id: click
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: card.openRequested(card.info.url)
    }
}
