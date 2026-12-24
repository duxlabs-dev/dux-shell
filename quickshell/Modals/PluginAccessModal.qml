import QtQuick
import qs.Common
import qs.Modals.Common
import qs.Widgets
import qs.DCommon.Widgets

// Asks the user for something a plugin wants. It can come up at any moment, and a plugin can
// choose the moment: the answer that gives nothing has the focus, and none does anything until
// the dialog has been there long enough to be seen.
DModal {
    id: root

    layerNamespace: "dms:plugin-access"
    keepPopoutsOpen: true
    useOverlayLayer: true
    closeOnEscapeKey: false

    property string title: ""
    // The plugin's id, which no other plugin has: its name is whatever it says.
    property string from: ""
    property string intro: ""
    // [{ icon, text, description }]
    property var lines: []
    // A command line, shown as it is.
    property string command: ""
    property string note: ""
    property bool danger: false
    // If what is asked for is everything the account can reach.
    property bool full: false
    // [{ text, answer }], the one that gives nothing first.
    property var answers: []
    property bool armed: false
    // The question is on the screen and has no answer yet.
    property bool _asking: false

    // "" if the dialog was closed without one.
    signal answered(string answer)

    function ask(request) {
        title = request.title;
        from = request.pluginId;
        intro = request.intro ?? "";
        lines = request.lines ?? [];
        command = request.command ?? "";
        note = request.note ?? "";
        danger = request.danger === true;
        full = request.full === true;
        answers = request.answers;
        armed = false;
        _asking = false;
        open();
        arm.restart();
    }

    // Takes the question back, without an answer.
    function withdraw() {
        _asking = false;
        close();
    }

    function _answer(answer) {
        if (!_asking)
            return;
        _asking = false;
        close();
        answered(answer);
    }

    function _dismiss() {
        if (armed)
            _answer("");
    }

    shouldBeVisible: false
    allowStacking: true
    shouldHaveFocus: true
    modalWidth: 420
    modalHeight: contentLoader.item ? contentLoader.item.implicitHeight : 200
    onBackgroundClicked: _dismiss()
    onOpened: {
        _asking = true;
        Qt.callLater(() => {
            modalFocusScope.forceActiveFocus();
            contentLoader?.item?.focusFirst();
        });
    }
    // Closed by something else than an answer.
    onShouldBeVisibleChanged: {
        if (!shouldBeVisible)
            _answer("");
    }
    modalFocusScope.Keys.onEscapePressed: event => {
        event.accepted = true;
        _dismiss();
    }

    Timer {
        id: arm
        interval: 900
        onTriggered: root.armed = true
    }

    content: Component {
        Item {
            id: page

            implicitHeight: column.implicitHeight + Theme.spacingL * 2

            function focusFirst() {
                buttons.itemAt(0)?.forceActiveFocus(Qt.TabFocusReason);
            }

            Column {
                id: column

                x: Theme.spacingL
                y: Theme.spacingL
                width: parent.width - Theme.spacingL * 2
                spacing: Theme.spacingM
                Accessible.role: Accessible.Dialog
                Accessible.name: root.title
                Accessible.description: [root.intro, root.command].concat(root.lines.map(line => line.text)).concat(root.full ? [I18n.tr("This is full access: everything your account can reach.", "plugin access dialog, what the plugin asks for reaches everything")] : [], [root.from]).filter(Boolean).join("\n")

                StyledText {
                    width: parent.width
                    text: root.title
                    font.pixelSize: Theme.fontSizeLarge
                    font.weight: Theme.fontWeightMedium
                    color: Theme.surfaceText
                    wrapMode: Text.Wrap
                }

                StyledText {
                    width: parent.width
                    text: I18n.tr("Plugin: %1", "label on a window of a plugin's that takes the keyboard, %1 is the plugin name").arg(root.from)
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    wrapMode: Text.WrapAnywhere
                }

                StyledText {
                    width: parent.width
                    visible: root.full
                    text: I18n.tr("This is full access: everything your account can reach.", "plugin access dialog, what the plugin asks for reaches everything")
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Theme.fontWeightMedium
                    color: Theme.error
                    wrapMode: Text.Wrap
                }

                StyledText {
                    width: parent.width
                    visible: text !== ""
                    text: root.intro
                    font.pixelSize: Theme.fontSizeMedium
                    color: Theme.surfaceVariantText
                    wrapMode: Text.Wrap
                }

                DFlickable {
                    width: parent.width
                    height: Math.min(contentHeight, 320)
                    visible: root.lines.length > 0
                    contentHeight: list.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    Column {
                        id: list

                        width: parent.width
                        spacing: Theme.spacingM

                        Repeater {
                            model: root.lines

                            Row {
                                required property var modelData

                                width: list.width
                                spacing: Theme.spacingM

                                DIcon {
                                    id: icon
                                    name: modelData.icon || "extension"
                                    size: Theme.iconSize
                                    color: root.danger ? Theme.error : Theme.primary
                                }

                                Column {
                                    width: parent.width - icon.width - parent.spacing

                                    StyledText {
                                        width: parent.width
                                        text: modelData.text
                                        font.pixelSize: Theme.fontSizeMedium
                                        color: Theme.surfaceText
                                        wrapMode: Text.Wrap
                                    }

                                    StyledText {
                                        width: parent.width
                                        visible: text !== ""
                                        text: modelData.description ?? ""
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceVariantText
                                        wrapMode: Text.Wrap
                                    }
                                }
                            }
                        }
                    }
                }

                Rectangle {
                    width: parent.width
                    height: commandText.implicitHeight + Theme.spacingM * 2
                    visible: root.command !== ""
                    radius: Theme.cornerRadiusS
                    color: Theme.surfaceContainerHighest

                    StyledText {
                        id: commandText

                        x: Theme.spacingM
                        y: Theme.spacingM
                        width: parent.width - Theme.spacingM * 2
                        text: root.command
                        font.family: Theme.monoFontFamily
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceText
                        wrapMode: Text.WrapAnywhere
                    }
                }

                StyledText {
                    width: parent.width
                    visible: text !== ""
                    text: root.note
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    wrapMode: Text.Wrap
                }

                Column {
                    width: parent.width
                    spacing: Theme.spacingS

                    Repeater {
                        id: buttons

                        model: root.answers

                        DButton {
                            required property var modelData
                            required property int index

                            width: parent.width
                            maximumWidth: width
                            wrapText: true
                            text: modelData.text
                            // Off, the first would lose the focus.
                            enabled: index === 0 || root.armed
                            variant: "tonal"
                            danger: root.danger && (modelData.answer === "always" || modelData.answer === "session")
                            KeyNavigation.tab: buttons.itemAt((index + 1) % buttons.count)
                            KeyNavigation.down: buttons.itemAt((index + 1) % buttons.count)
                            KeyNavigation.up: buttons.itemAt((index + buttons.count - 1) % buttons.count)
                            onClicked: {
                                if (root.armed)
                                    root._answer(modelData.answer);
                            }
                        }
                    }
                }
            }
        }
    }
}
