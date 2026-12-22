import QtQuick
import QtTest
import "../chatColors.js" as Colors
import "../../notificationPanel/chatColors.js" as PanelColors

TestCase {
    name: "ChatNotificationColors"

    readonly property color dark: "#181824"
    readonly property color light: "#faf8ff"

    function notification(title, app = "Matrix") {
        return { appName: app, summary: title };
    }

    function test_group_ignores_sender_body_and_count() {
        const a = notification("Ada · Hiking");
        const b = notification("Max · Hiking (8)");
        b.body = "New message";
        compare(Colors.accent(a, dark), Colors.accent(b, dark));
        compare(Colors.accent(a, dark), PanelColors.accent(b, dark));
        verify(String(Colors.accent(a, dark)) !== String(Colors.accent(notification("Ada · Design"), dark)));
    }

    function test_direct_chats_and_providers() {
        const a = notification("Ada");
        compare(Colors.accent(a, light), Colors.accent(notification("Ada (2)"), light));
        const color = String(Colors.accent(a, dark));
        verify(color !== String(Colors.accent(notification("Max"), dark)));
        verify(color !== String(Colors.accent(notification("Ada", "Signal"), dark)));
        verify(color !== String(Colors.accent(notification("Max · Ada"), dark)));
        verify(Colors.accent(a, dark).hslLightness > Colors.accent(a, light).hslLightness);
        verify(Colors.accent(notification("Ada", "WhatsApp"), light) !== null);
    }

    function test_another_provider_with_the_chat_icon() {
        const n = notification("Ali · Design", "Community");
        n.appIcon = "material:chat";
        verify(Colors.accent(n, dark) !== null);
        compare(Colors.accent(n, dark), PanelColors.accent(n, dark));
    }

    function test_unrelated_and_combined_notifications() {
        compare(Colors.accent(null, dark), null);
        compare(Colors.accent(notification("Transfer · Finished", "Files"), dark), null);
        compare(Colors.accent(notification("Matrix Chat"), dark), null);
        verify(Colors.accent(notification("Ada · Matrix Chat"), dark) !== null);
        compare(Colors.accent(notification(""), dark), null);
    }
}
