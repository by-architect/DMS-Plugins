import QtQuick
import qs.Modules.Plugins

PluginSettings {
    pluginId: "memoryRunner"

    StringSetting {
        settingKey: "trigger"
        label: "Trigger"
        description: "Keep the trailing space so ordinary words do not start a process search."
        placeholder: "mem "
        defaultValue: "mem "
    }

    SliderSetting {
        settingKey: "maxResults"
        label: "Results shown"
        description: "How many processes to show, largest memory use first."
        defaultValue: 15
        minimum: 5
        maximum: 50
        leftIcon: "format_list_numbered"
    }

    EditKeys {}
}
