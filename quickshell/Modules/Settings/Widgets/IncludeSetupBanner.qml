import QtQuick
import qs.Common

SettingsSetupBanner {
    id: root

    required property ConfigInclude include
    property bool visibleCondition: true
    property string note: ""

    readonly property bool showLegacy: include.readOnly
    readonly property bool showSetup: !showLegacy && !include.included

    title: showLegacy ? I18n.tr("%1 not found").arg("hyprland.lua") : I18n.tr("First Time Setup")
    text: showLegacy ? I18n.tr("Run %1 to create it before changing these settings.", "hyprland.lua missing warning, %1 is a command").arg("dms setup") : I18n.tr("Click 'Setup' to create %1 and add include to your compositor config.").arg(include.fragmentLabel) + (note ? " " + note : "")
    actionText: showSetup ? (include.fixing ? I18n.tr("Setting up...") : I18n.tr("Setup")) : ""
    actionEnabled: !include.fixing && !include.readOnly
    visible: visibleCondition && include.compositorSupported && (showLegacy || showSetup) && !include.checking
    onActionClicked: include.fix()
}
