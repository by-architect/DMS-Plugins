import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins
import "usage.js" as Usage

PluginComponent {
    id: root

    layerNamespacePlugin: "cli-proxy-usage"
    popoutWidth: 390
    pillRightClickAction: () => UsageService.refresh()
    Component.onCompleted: UsageService.consumers++
    Component.onDestruction: UsageService.consumers--

    readonly property var reading: UsageService.primary
    readonly property string period: reading ? Usage.duration(reading.minutes) : ""
    readonly property bool over: UsageService.showPacing && !!Usage.pace(reading, UsageService.now)?.over
    readonly property bool remaining: UsageService.showRemaining
    readonly property string value: !reading ? (UsageService.busy ? "…" : "—")
        : Usage.percent(reading, remaining) + "%" + (over ? (remaining ? " ↓" : " ↑") : "")

    component PillText: StyledText {
        property string separator: " "
        text: (root.period === "7d" ? root.period + separator : "")
            + root.value + (UsageService.error ? " !" : "")
            + (root.reading ? separator + (root.remaining ? "left" : "used") : "")
        color: UsageService.error ? Theme.error : root.over ? Theme.tempWarning : Theme.widgetTextColor
        font.pixelSize: root.textSize
    }

    horizontalBarPill: Component {
        Row {
            spacing: Theme.spacingXS
            UsageRing {
                anchors.verticalCenter: parent.verticalCenter
                width: root.iconSize
                reading: root.reading
            }
            PillText {
                anchors.verticalCenter: parent.verticalCenter
            }
        }
    }

    verticalBarPill: Component {
        Column {
            spacing: Theme.spacingXS
            UsageRing {
                anchors.horizontalCenter: parent.horizontalCenter
                width: root.iconSize
                reading: root.reading
            }
            PillText {
                anchors.horizontalCenter: parent.horizontalCenter
                separator: "\n"
                width: root.widgetThickness
                horizontalAlignment: Text.AlignHCenter
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: 8
            }
        }
    }

    popoutContent: Component { UsagePopout {} }
}
