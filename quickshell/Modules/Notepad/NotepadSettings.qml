pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: root

    property bool isVisible: false
    onIsVisibleChanged: {
        if (isVisible)
            forceActiveFocus();
    }
    Keys.onEscapePressed: event => {
        if (!root.isVisible)
            return;
        root.settingsRequested();
        event.accepted = true;
    }
    property bool frameManagesGap: false
    property bool customFontRequested: false
    readonly property bool customFontEnabled: customFontRequested || SettingsData.notepadFontFamily !== ""

    signal settingsRequested

    Rectangle {
        anchors.fill: parent
        visible: root.isVisible
        z: 50
        color: Theme.withAlpha(Theme.hostSurface, 0.85)

        WheelHandler {
            // Hold scroll so the editor beneath doesn't move while settings are open.
            onWheel: event => {
                event.accepted = true;
            }
        }

        MouseArea {
            anchors.fill: parent
            onClicked: root.settingsRequested()
        }
    }

    StyledRect {
        id: settingsMenu
        visible: root.isVisible
        anchors.centerIn: parent
        width: Math.min(400, root.width - Theme.spacingL * 2)
        height: Math.min(settingsColumn.implicitHeight + Theme.spacingL * 2, root.height - Theme.spacingL * 2)
        radius: Theme.windowRadius
        color: Theme.withAlpha(Theme.cardSurface, Theme.notepadTransparency)
        border.color: Theme.outlineMedium
        border.width: Theme.layerOutlineWidth
        z: 100

        DFlickable {
            id: settingsFlickable
            anchors.fill: parent
            clip: true
            contentWidth: width
            contentHeight: settingsColumn.implicitHeight + Theme.spacingL * 2

            Column {
                id: settingsColumn
                x: Theme.spacingL
                y: Theme.spacingL
                width: settingsFlickable.width - Theme.spacingL * 2
                spacing: Theme.spacingM

                RowLayout {
                    width: parent.width
                    spacing: Theme.spacingS

                    StyledText {
                        Layout.fillWidth: true
                        text: I18n.tr("Notepad Settings")
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Theme.fontWeightMedium
                        color: Theme.surfaceText
                    }

                    DIconButton {
                        iconName: "close"
                        size: "s"
                        Accessible.name: I18n.tr("Close")
                        onClicked: root.settingsRequested()
                    }
                }

                SettingsCard {
                    title: I18n.tr("Editor", "notepad settings section title")
                    slotColor: Theme.foregroundColor(Theme.cardSurface)

                    SettingsToggleRow {
                        text: I18n.tr("Use Monospace Font")
                        checked: SettingsData.notepadUseMonospace
                        onToggled: checked => {
                            SettingsData.notepadUseMonospace = checked;
                        }
                    }

                    SettingsToggleRow {
                        text: I18n.tr("Override Font Family", "notepad setting to use a custom font instead of global")
                        checked: root.customFontEnabled
                        onToggled: checked => {
                            root.customFontRequested = checked;
                            if (!checked)
                                SettingsData.notepadFontFamily = "";
                        }
                    }

                    SettingsFontDropdownRow {
                        visible: root.customFontEnabled
                        text: I18n.tr("Font Family")
                        defaultFamily: SettingsData.notepadUseMonospace ? (SettingsData.monoFontFamily || Theme.defaultMonoFontFamily) : (SettingsData.fontFamily || Theme.defaultFontFamily)
                        currentFont: SettingsData.notepadFontFamily || ""
                        onFontSelected: family => {
                            SettingsData.notepadFontFamily = family;
                        }
                    }

                    SettingsSliderRow {
                        text: I18n.tr("Font Size")
                        value: SettingsData.notepadFontSize
                        minimum: SettingsData.notepadFontSizeMin
                        maximum: SettingsData.notepadFontSizeMax
                        step: 1
                        unit: "px"
                        onSliderValueChanged: newValue => {
                            SettingsData.notepadFontSize = newValue;
                        }
                    }

                    SettingsToggleRow {
                        text: I18n.tr("Show Line Numbers")
                        checked: SettingsData.notepadShowLineNumbers
                        onToggled: checked => {
                            SettingsData.notepadShowLineNumbers = checked;
                        }
                    }

                    SettingsToggleRow {
                        text: I18n.tr("Auto-save to disk")
                        description: I18n.tr("Save opened files as you type")
                        checked: SettingsData.notepadAutoSave
                        onToggled: checked => {
                            SettingsData.notepadAutoSave = checked;
                        }
                    }
                }

                SettingsCard {
                    title: I18n.tr("Window & Appearance", "notepad settings section title")
                    slotColor: Theme.foregroundColor(Theme.cardSurface)

                    SettingsButtonGroupRow {
                        text: I18n.tr("Default Mode")
                        size: "small"
                        model: [I18n.tr("Slideout", "noun, notepad default mode option, side panel"), I18n.tr("Popout", "noun, option to open in a popout window")]
                        values: ["slideout", "popout"]
                        value: SettingsData.notepadDefaultMode
                        fallbackValue: "slideout"
                        onValueSelected: value => {
                            SettingsData.notepadDefaultMode = value;
                        }
                    }

                    SettingsButtonGroupRow {
                        visible: SettingsData.notepadDefaultMode !== "popout"
                        text: I18n.tr("Open From")
                        size: "small"
                        model: [I18n.tr("Right"), I18n.tr("Left")]
                        values: ["right", "left"]
                        value: SettingsData.notepadSlideoutSide
                        fallbackValue: "right"
                        onValueSelected: value => {
                            SettingsData.notepadSlideoutSide = value;
                        }
                    }

                    SettingsToggleRow {
                        visible: SettingsData.notepadDefaultMode !== "popout"
                        text: I18n.tr("Use overlay layer")
                        checked: SettingsData.notepadUseOverlayLayer
                        onToggled: checked => {
                            SettingsData.notepadUseOverlayLayer = checked;
                        }
                    }

                    SettingsToggleSliderRow {
                        text: I18n.tr("Surface opacity")
                        description: I18n.tr("Override global window opacity")
                        sliderText: I18n.tr("Opacity", "notepad surface opacity slider label")
                        checked: SettingsData.notepadTransparencyOverride >= 0
                        value: Math.round(Theme.notepadTransparency * 100)
                        minimum: 0
                        maximum: 100
                        step: 1
                        unit: "%"
                        onToggled: checked => {
                            SettingsData.notepadTransparencyOverride = checked ? SettingsData.notepadLastCustomTransparency : -1;
                        }
                        onSliderValueChanged: newValue => {
                            if (SettingsData.notepadTransparencyOverride >= 0)
                                SettingsData.notepadTransparencyOverride = newValue / 100;
                        }
                    }

                    SettingsToggleRow {
                        text: I18n.tr("Auto Compositor Gaps")
                        description: root.frameManagesGap ? I18n.tr("Managed by Frame in Connected Mode") : I18n.tr("Match compositor screen-edge gaps")
                        enabled: !root.frameManagesGap
                        checked: SettingsData.notepadUseCompositorGap
                        onToggled: checked => {
                            SettingsData.notepadUseCompositorGap = checked;
                        }
                    }

                    SettingsSliderRow {
                        visible: !SettingsData.notepadUseCompositorGap
                        enabled: !root.frameManagesGap
                        text: I18n.tr("Manual Gaps")
                        value: SettingsData.notepadEdgeGap
                        minimum: 0
                        maximum: 64
                        step: 1
                        unit: "px"
                        onSliderValueChanged: newValue => {
                            SettingsData.notepadEdgeGap = newValue;
                        }
                    }
                }

                SettingsCard {
                    title: I18n.tr("Keyboard shortcuts")
                    slotColor: Theme.foregroundColor(Theme.cardSurface)
                    collapsible: true
                    expanded: false

                    DKeyHints {
                        width: parent.width
                        height: implicitHeight
                        hints: [
                            {
                                keys: ["Ctrl+S"],
                                label: I18n.tr("Save")
                            },
                            {
                                keys: ["Ctrl+O"],
                                label: I18n.tr("Open")
                            },
                            {
                                keys: ["Ctrl+N"],
                                label: I18n.tr("New", "adjective, shortcut or button that creates a new session or note")
                            },
                            {
                                keys: ["Ctrl+F"],
                                label: I18n.tr("Search", "search field placeholder")
                            },
                            {
                                keys: ["Return"],
                                label: I18n.tr("Next")
                            },
                            {
                                keys: ["Shift+Return"],
                                label: I18n.tr("Previous")
                            },
                            {
                                keys: ["Ctrl+P"],
                                label: I18n.tr("Preview", "notepad keyboard shortcut hint")
                            },
                            {
                                keys: ["Ctrl++"],
                                label: I18n.tr("Increase font size", "notepad keyboard shortcut hint")
                            },
                            {
                                keys: ["Ctrl+-"],
                                label: I18n.tr("Decrease font size", "notepad keyboard shortcut hint")
                            },
                            {
                                keys: ["Escape"],
                                label: I18n.tr("Close")
                            }
                        ]
                    }
                }
            }
        }
    }
}
