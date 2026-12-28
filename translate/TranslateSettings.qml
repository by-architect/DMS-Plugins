import QtQuick
import qs.Common
import qs.Widgets
import qs.Modules.Plugins
import "translate.js" as Translate

PluginSettings {
    id: root

    pluginId: "translate"

    readonly property var languages: Translate.LANGUAGES.map(l => ({
                "label": l[1],
                "value": l[0]
            }))

    StyledText {
        width: parent.width
        text: "Bind dms ipc call translate toggle to a key to open the window. What you type there is sent to the translation service as you write, so keep passwords and other secrets out of it."
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    SelectionSetting {
        settingKey: "first"
        label: "Translate to"
        description: "Whatever you write becomes this language"
        options: root.languages
        defaultValue: "tr"
    }

    SelectionSetting {
        settingKey: "second"
        label: "When I write in that language, translate to"
        description: "Pick a different language from the one above"
        options: root.languages
        defaultValue: "en"
    }

    SelectionSetting {
        settingKey: "service"
        label: "Translation service"
        description: "Neither needs an account. MyMemory takes about 500 characters at a time and has a daily limit"
        options: [
            {
                "label": "Google, else MyMemory",
                "value": "auto"
            },
            {
                "label": "Google only",
                "value": "google"
            },
            {
                "label": "MyMemory only",
                "value": "mymemory"
            }
        ]
        defaultValue: "auto"
    }
}
