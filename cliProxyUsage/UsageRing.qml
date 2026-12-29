import QtQuick
import qs.Common
import qs.DCommon.Widgets
import "usage.js" as Usage

Canvas {
    id: ring

    required property var reading
    property var pace: null
    property bool showText: false
    readonly property bool remaining: UsageService.showRemaining
    readonly property color accent: !reading ? Theme.surfaceVariantText
        : reading.used > 80 ? Theme.error : reading.used > 50 ? Theme.tempWarning : Theme.primary
    readonly property color track: Theme.surfaceVariant
    readonly property color marker: Theme.surfaceText

    height: width
    onReadingChanged: requestPaint()
    onRemainingChanged: requestPaint()
    onPaceChanged: requestPaint()
    onWidthChanged: requestPaint()
    onTrackChanged: requestPaint()
    onAccentChanged: requestPaint()
    onMarkerChanged: requestPaint()
    onPaint: {
        const ctx = getContext("2d");
        ctx.reset();
        const center = width / 2;
        const thickness = width * (showText ? 0.085 : 0.125);
        const radius = width * 0.39;
        const start = -Math.PI / 2;
        ctx.lineWidth = thickness;
        ctx.strokeStyle = track;
        ctx.beginPath();
        ctx.arc(center, center, radius, 0, Math.PI * 2);
        ctx.stroke();
        if (!reading)
            return;
        const used = Math.min(1, reading.used / 100);
        const fill = remaining ? 1 - used : used;
        if (fill > 0) {
            ctx.strokeStyle = accent;
            ctx.lineCap = "round";
            ctx.beginPath();
            ctx.arc(center, center, radius, start, start + Math.PI * 2 * fill);
            ctx.stroke();
        }
        if (pace) {
            ctx.translate(center, center);
            ctx.rotate(start + (remaining ? 1 - pace.elapsed : pace.elapsed) * 2 * Math.PI);
            ctx.strokeStyle = marker;
            ctx.lineWidth = 2;
            ctx.beginPath();
            ctx.moveTo(radius - thickness * 0.65, 0);
            ctx.lineTo(radius + thickness * 0.65, 0);
            ctx.stroke();
        }
    }

    StyledText {
        visible: ring.showText
        anchors.centerIn: parent
        font.pixelSize: Math.round(ring.width * 0.21)
        color: Theme.surfaceText
        text: ring.reading ? Usage.percent(ring.reading, ring.remaining) + "%" : "—"
    }
}
