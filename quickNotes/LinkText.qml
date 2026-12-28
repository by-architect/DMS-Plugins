import QtQuick
import qs.Common
import qs.Widgets
import "view.js" as View

// A task's title or notes, with the web links in it clickable. Without a link
// it is plain text; a click anywhere but on a link goes to what is underneath.
StyledText {
    id: root

    property string source: ""
    readonly property var links: View.links(root.source)

    signal linkRequested(string url)

    textFormat: root.links.length ? Text.StyledText : Text.PlainText
    text: root.links.length ? View.linkMarkup(root.source, root.links) : root.source
    linkColor: Theme.primary
    wrapMode: Text.Wrap
    onLinkActivated: href => {
        const link = root.links[Number(href)];
        if (link)
            root.linkRequested(link.url);
    }

    HoverHandler {
        enabled: root.links.length > 0
        cursorShape: root.hoveredLink !== "" ? Qt.PointingHandCursor : Qt.ArrowCursor
    }
}
