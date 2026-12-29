import QtQuick
import qs.Modules.Plugins
import "usage.js" as Usage

PluginSettings {
    pluginId: "cliProxyUsage"

    StringSetting {
        settingKey: "server"
        label: "CLIProxyAPI server"
        description: "Use a trusted server over HTTPS, localhost or your private network. The widget sends the management password here."
        defaultValue: Usage.defaultServer
    }

    StringSetting {
        settingKey: "keyFile"
        label: "Management key file"
        description: "Path to a file containing the web panel password. Enter only the file path here."
        defaultValue: Usage.defaultKeyFile
    }

    SliderSetting {
        settingKey: "refreshMinutes"
        label: "Refresh every"
        minimum: 1
        maximum: 15
        defaultValue: 2
        unit: " min"
        leftIcon: "refresh"
    }

    ToggleSetting {
        settingKey: "showRemaining"
        label: "Show remaining quota"
        description: "Match the management panel on the bar, rings and account tabs. Turn off to track usage instead."
        defaultValue: true
    }

    ToggleSetting {
        settingKey: "showPacing"
        label: "Show usage pace"
        description: "Compare usage with the time elapsed in each quota window."
        defaultValue: true
    }

    EditKeys {}
}
