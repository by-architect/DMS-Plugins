import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Modules.Plugins
import "usage.js" as Usage

PopoutComponent {
    id: popout

    readonly property var account: UsageService.selected
    readonly property bool remaining: UsageService.showRemaining
    readonly property real now: UsageService.now
    readonly property var readings: account?.windows.filter(w => Usage.live(w, now)) ?? []
    readonly property var models: (account?.models ?? []).filter(m => m.windows.some(w => Usage.live(w, now)))

    function ago(time) {
        const minutes = Math.floor((now - time) / 60000);
        return minutes < 1 ? "just now" : Usage.duration(minutes) + " ago";
    }

    function accountName(a) {
        const same = UsageService.accounts.filter(other => other.label === a.label);
        return same.length > 1 ? a.label + " · " + a.id.slice(-5) : a.label;
    }

    headerText: "CLIProxyAPI Usage"
    detailsText: {
        if (!account)
            return UsageService.error || (UsageService.checked ? "No enabled accounts on this server." : "Checking usage…");
        const status = account.unavailable ? "Unavailable" : UsageService.busy ? "Refreshing…" : "Checked " + ago(UsageService.checked);
        return accountName(account) + "  ·  " + status;
    }
    headerActions: Component {
        DActionButton {
            iconName: "refresh"
            buttonSize: 32
            iconColor: Theme.surfaceVariantText
            tooltipText: "Refresh usage"
            enabled: !UsageService.busy
            onClicked: UsageService.refresh()
        }
    }

    component Card: StyledRect {
        width: parent.width
        radius: Theme.cornerRadius
        color: Theme.surfaceContainerHigh
    }

    component Caption: StyledText {
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        textFormat: Text.PlainText
    }

    DFlickable {
        width: parent.width
        height: Math.min(620, body.implicitHeight)
        clip: true
        contentWidth: width
        contentHeight: body.implicitHeight

        Column {
            id: body
            width: parent.width
            spacing: Theme.spacingM

            Caption {
                width: parent.width
                visible: !!popout.account && !!UsageService.error
                color: Theme.error
                wrapMode: Text.WordWrap
                text: UsageService.error + " Showing the last reading."
            }

            Flow {
                width: parent.width
                spacing: Theme.spacingXS
                visible: UsageService.accounts.length > 1
                Repeater {
                    model: [null].concat(UsageService.accounts)
                    StyledRect {
                        id: tab
                        required property var modelData
                        readonly property string accountId: modelData?.id ?? ""
                        readonly property bool chosen: UsageService.selectedId === accountId
                        readonly property var reading: Usage.primary(modelData, popout.now)
                        width: title.implicitWidth + 20
                        height: title.implicitHeight + 12
                        radius: height / 2
                        color: chosen ? Theme.primary : Theme.surfaceContainerHigh
                        Caption {
                            id: title
                            anchors.centerIn: parent
                            text: !tab.modelData ? "Auto" : popout.accountName(tab.modelData)
                                + (tab.reading ? " · " + Usage.duration(tab.reading.minutes) + " " + Usage.amount(tab.reading, popout.remaining) : "")
                            color: tab.chosen ? Theme.primaryText : Theme.surfaceText
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.PointingHandCursor
                            onClicked: UsageService.selectedId = tab.accountId
                        }
                    }
                }
            }

            Caption {
                width: parent.width
                visible: !!popout.account && !popout.readings.length
                text: "No current quota reading. CLIProxyAPI updates limits when this account handles a request."
                wrapMode: Text.WordWrap
            }

            Repeater {
                model: popout.readings
                Card {
                    id: windowCard
                    required property var modelData
                    required property int index
                    readonly property var pace: UsageService.showPacing ? Usage.pace(modelData, popout.now) : null
                    height: Math.max(ring.height, info.implicitHeight) + 2 * Theme.spacingS

                    UsageRing {
                        id: ring
                        anchors.left: parent.left
                        anchors.leftMargin: Theme.spacingS
                        anchors.verticalCenter: parent.verticalCenter
                        width: windowCard.index === 0 ? 98 : 74
                        reading: windowCard.modelData
                        pace: windowCard.pace
                        showText: true
                    }

                    Column {
                        id: info
                        anchors.left: ring.right
                        anchors.leftMargin: Theme.spacingM
                        anchors.right: parent.right
                        anchors.rightMargin: Theme.spacingS
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Theme.spacingXS
                        StyledText {
                            width: parent.width
                            wrapMode: Text.WordWrap
                            text: Usage.duration(ring.reading.minutes) + "  ·  " + Usage.amount(ring.reading, popout.remaining)
                                + "  ·  " + Usage.amount(ring.reading, !popout.remaining)
                            font.pixelSize: Theme.fontSizeMedium
                            color: Theme.surfaceText
                        }
                        Caption {
                            visible: !!ring.pace
                            text: ring.pace?.label ?? ""
                            color: ring.pace?.over ? Theme.tempWarning : Theme.primary
                        }
                        Caption {
                            text: ring.reading.reset ? "Resets in " + Usage.duration(Math.ceil((ring.reading.reset - popout.now) / 60000)) : "Reset time unknown"
                        }
                        Caption {
                            visible: ring.reading.observed > 0
                            text: "Observed " + popout.ago(ring.reading.observed)
                        }
                    }
                }
            }

            Card {
                visible: !!popout.account
                height: traffic.implicitHeight + 2 * Theme.spacingM

                Column {
                    id: traffic
                    anchors.centerIn: parent
                    width: parent.width - 2 * Theme.spacingM
                    spacing: Theme.spacingS
                    readonly property var buckets: popout.account?.recent ?? []
                    readonly property real peak: Math.max(1, ...buckets.map(b => b.success + b.failed))
                    property var hovered: null

                    StyledText {
                        text: "Proxy requests"
                        font.pixelSize: Theme.fontSizeMedium
                        color: Theme.surfaceText
                    }
                    Caption {
                        text: (popout.account?.success ?? "—") + " successful    ·    " + (popout.account?.failed ?? "—") + " failed"
                    }
                    Row {
                        id: chart
                        visible: traffic.buckets.length > 0
                        width: parent.width
                        height: 56
                        Repeater {
                            model: traffic.buckets
                            Item {
                                id: bucket
                                required property var modelData
                                width: chart.width / traffic.buckets.length
                                height: chart.height
                                Rectangle {
                                    anchors.bottom: parent.bottom
                                    width: parent.width - 3
                                    height: parent.height
                                    radius: 3
                                    color: Theme.surfaceVariant
                                    opacity: hover.containsMouse ? 0.85 : 0.3
                                }
                                Rectangle {
                                    id: good
                                    anchors.bottom: parent.bottom
                                    width: parent.width - 3
                                    height: chart.height * bucket.modelData.success / traffic.peak
                                    color: Theme.primary
                                }
                                Rectangle {
                                    anchors.bottom: good.top
                                    width: good.width
                                    height: chart.height * bucket.modelData.failed / traffic.peak
                                    color: Theme.error
                                }
                                MouseArea {
                                    id: hover
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onEntered: traffic.hovered = bucket.modelData
                                    onExited: traffic.hovered = null
                                }
                            }
                        }
                    }
                    Caption {
                        visible: chart.visible
                        text: traffic.hovered ? traffic.hovered.time + "  ·  " + traffic.hovered.success + " successful  ·  " + traffic.hovered.failed + " failed"
                                              : "Recent activity  ·  Failures in red"
                    }
                }
            }

            Card {
                visible: popout.models.length > 0
                height: modelList.implicitHeight + 2 * Theme.spacingM
                Column {
                    id: modelList
                    anchors.centerIn: parent
                    width: parent.width - 2 * Theme.spacingM
                    spacing: Theme.spacingS
                    StyledText {
                        text: "Last observed by model"
                        font.pixelSize: Theme.fontSizeMedium
                        color: Theme.surfaceText
                    }
                    Repeater {
                        model: popout.models
                        Item {
                            id: modelRow
                            required property var modelData
                            width: modelList.width
                            height: name.implicitHeight
                            Caption {
                                id: name
                                anchors.left: parent.left
                                anchors.right: amounts.left
                                anchors.rightMargin: Theme.spacingS
                                elide: Text.ElideRight
                                text: modelRow.modelData.name
                            }
                            Caption {
                                id: amounts
                                anchors.right: parent.right
                                color: Theme.primary
                                text: modelRow.modelData.windows.filter(w => Usage.live(w, popout.now))
                                    .map(w => Usage.duration(w.minutes) + " " + Usage.amount(w, popout.remaining)).join("  ·  ")
                            }
                        }
                    }
                }
            }
        }
    }
}
