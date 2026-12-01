pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets

// What you can press inside the chat window.
//
// Only shortcuts that work here; the global bindings for opening chat live in
// Settings under Keyboard Shortcuts, because those are the user's to choose and
// this cannot know what they picked.
//
// Ctrl and a letter, for all of it. The text field keeps focus the whole time,
// so every one of these has to be a chord it does not want for itself -- and
// one modifier for the lot is one thing to remember rather than three.
StyledRect {
    id: root

    signal dismissed

    color: Theme.withAlpha(Theme.surfaceContainer, 0.97)
    radius: Theme.cornerRadius

    // Swallow clicks so nothing behind reacts while help is up.
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onClicked: root.dismissed()
    }

    readonly property var groups: [
        {
            "title": I18n.tr("Selecting a message"),
            "binds": [
                {
                    "keys": "Ctrl + K",
                    "text": I18n.tr("Select the previous message")
                },
                {
                    "keys": "Ctrl + J",
                    "text": I18n.tr("Select the next message")
                },
                {
                    "keys": I18n.tr("Click"),
                    "text": I18n.tr("Select the message clicked, or click it again to let it go. A picture or file opens on a click, a link too")
                },
                {
                    "keys": "Ctrl + Enter",
                    "text": I18n.tr("Open the selected message's attachment or link")
                },
                {
                    "keys": "Esc",
                    "text": I18n.tr("Clear the selection, then close")
                }
            ]
        },
        {
            "title": I18n.tr("Writing"),
            "binds": [
                {
                    "keys": "Ctrl + .",
                    "text": I18n.tr("Pick an emoji to put in the message -- or type its :name:, like :joy: or :+1:")
                }
            ]
        },
        {
            "title": I18n.tr("Acting on the selected message"),
            "binds": [
                {
                    "keys": "Ctrl + Shift + C",
                    "text": I18n.tr("Copy the text, or the attachment as a file")
                },
                {
                    "keys": "Ctrl + R",
                    "text": I18n.tr("Reply to it, or press again to take the reply back")
                },
                {
                    "keys": "Ctrl + F",
                    "text": I18n.tr("Forward to another conversation")
                },
                {
                    "keys": "Ctrl + T",
                    "text": I18n.tr("React -- or, with nothing selected, react to the newest message from someone else")
                },
                {
                    "keys": "Ctrl + E",
                    "text": I18n.tr("Edit it, when it is yours -- or, with nothing selected, your last message")
                },
                {
                    "keys": "Ctrl + Delete",
                    "text": I18n.tr("Delete from this device, after confirming")
                },
                {
                    "keys": "Ctrl + Shift + Delete",
                    "text": I18n.tr("Delete for everyone, after confirming")
                }
            ]
        },
        {
            "title": I18n.tr("An invitation"),
            "binds": [
                {
                    "keys": "Ctrl + Y",
                    "text": I18n.tr("Join the conversation you have been invited to")
                },
                {
                    "keys": "Ctrl + N",
                    "text": I18n.tr("Decline the invitation and remove it")
                }
            ]
        },
        {
            "title": I18n.tr("Writing"),
            "binds": [
                {
                    "keys": "Enter",
                    "text": I18n.tr("Send, always -- the text field keeps focus")
                },
                {
                    "keys": "Shift + Enter",
                    "text": I18n.tr("New line, for code blocks and lists")
                },
                {
                    "keys": "Ctrl + V",
                    "text": I18n.tr("Attach an image or file from the clipboard")
                },
                {
                    "keys": "@",
                    "text": I18n.tr("Mention someone: pick who from the list with ↑ / ↓ and Enter or Tab, or click them; Esc to keep typing. On Matrix it is sent as a mention that notifies them")
                },
                {
                    "keys": "↑",
                    "text": I18n.tr("With nothing typed: edit your last message. Enter saves the edit, Esc leaves it")
                },
                {
                    "keys": "Ctrl + W",
                    "text": I18n.tr("Delete the word before the cursor -- in this and every other text field")
                },
                {
                    "keys": "Ctrl + U",
                    "text": I18n.tr("Clear everything typed. Ctrl+Z puts either back")
                },
                {
                    "keys": "Tab",
                    "text": I18n.tr("Back to where the conversation was picked: Chat Runner, on the list it was opened from, or the search box in the window -- where Tab comes back")
                },
                {
                    "keys": "**bold**  *italic*  `code`",
                    "text": I18n.tr("Formatting: also ~~strike~~, ``` blocks, > quotes, - lists, # headings, [links](url). WhatsApp uses its own: *bold* _italic_ ~strike~")
                }
            ]
        },
        {
            "title": I18n.tr("Finding"),
            "binds": [
                {
                    "keys": "Ctrl + Shift + F",
                    "text": I18n.tr("Find a message in this conversation: the words in any order, part of a word, capitals and accents ignored; \"a phrase\" in quotes; from:name or from:me for one person. Nothing as typed: what is a typo away. Enter or a click goes to the match, ↑ and ↓ (or the arrows on the bar) to older and newer ones, Esc closes and leaves it selected")
                },
                {
                    "keys": I18n.tr("Type in the search box"),
                    "text": I18n.tr("Filters conversations, and searches message text after two characters")
                },
                {
                    "keys": "↑ / ↓",
                    "text": I18n.tr("Move through the conversations listed, without leaving the search box")
                },
                {
                    "keys": "Enter",
                    "text": I18n.tr("Open the conversation the arrows are on -- the best match, as you type")
                },
                {
                    "keys": "↑ / ↓  ·  Enter",
                    "text": I18n.tr("Choose where a forward goes, or which conversation a name meant")
                },
                {
                    "keys": "@name:server",
                    "text": I18n.tr("Typed in the search box, then Enter: message someone you have no conversation with yet. #room:server joins a room. Where the provider can")
                }
            ]
        }
    ]

    Keys.onEscapePressed: event => {
        root.dismissed();
        event.accepted = true;
    }

    DFlickable {
        anchors.fill: parent
        anchors.margins: Theme.spacingL
        clip: true
        contentHeight: helpColumn.height

        Column {
            id: helpColumn
            width: parent.width
            spacing: Theme.spacingM

            Row {
                width: parent.width
                spacing: Theme.spacingS

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - closeButton.width - Theme.spacingS
                    text: I18n.tr("Keyboard Shortcuts")
                    font.pixelSize: Theme.fontSizeLarge
                    font.weight: Font.Medium
                    color: Theme.surfaceText
                }

                DActionButton {
                    id: closeButton
                    anchors.verticalCenter: parent.verticalCenter
                    buttonSize: 28
                    iconName: "close"
                    iconColor: Theme.surfaceVariantText
                    onClicked: root.dismissed()
                }
            }

            Repeater {
                model: root.groups

                Column {
                    required property var modelData

                    width: helpColumn.width
                    spacing: Theme.spacingXS

                    StyledText {
                        text: parent.modelData.title
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Font.Medium
                        color: Theme.primary
                        bottomPadding: 2
                    }

                    Repeater {
                        model: parent.modelData.binds

                        Row {
                            required property var modelData

                            width: helpColumn.width
                            spacing: Theme.spacingM

                            StyledRect {
                                width: Math.max(110, keyLabel.implicitWidth + Theme.spacingM)
                                height: keyLabel.implicitHeight + Theme.spacingXS * 2
                                radius: Theme.cornerRadius / 2
                                color: Theme.withAlpha(Theme.surfaceVariantText, 0.14)

                                StyledText {
                                    id: keyLabel
                                    anchors.centerIn: parent
                                    text: parent.parent.modelData.keys
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.family: Theme.monoFontFamily
                                    color: Theme.surfaceText
                                }
                            }

                            StyledText {
                                anchors.verticalCenter: parent.verticalCenter
                                width: helpColumn.width - Math.max(110, keyLabel.implicitWidth + Theme.spacingM) - Theme.spacingM
                                text: parent.modelData.text
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                                wrapMode: Text.WordWrap
                            }
                        }
                    }
                }
            }

            StyledText {
                width: parent.width
                topPadding: Theme.spacingS
                text: I18n.tr("Shortcuts for opening chat from anywhere are set under Settings, Keyboard Shortcuts.")
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                wrapMode: Text.WordWrap
            }
        }
    }
}
