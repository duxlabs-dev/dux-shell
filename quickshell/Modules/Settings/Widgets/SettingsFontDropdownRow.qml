pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Common as DCommon

SettingsDropdownRow {
    id: root

    property string currentFont: ""
    property string defaultFamily: Theme.defaultFontFamily
    // The family "Default" renders in, if the shell resolves defaultFamily to another one
    property string defaultPreviewFamily: defaultFamily
    signal fontSelected(string family)

    property bool _enumerated: false
    // Rebuilt when the default changes: the list leaves it out
    property var _families: ["Default"].concat(_enumerated ? DCommon.Fonts.selectableFamilies(root.defaultFamily) : [])

    enableFuzzySearch: true
    popupWidthOffset: SettingsMetrics.fontMenuExtraWidth
    options: _families
    optionFontMap: {
        const fonts = {};
        for (const family of _families)
            fonts[family] = family === "Default" ? root.defaultPreviewFamily : family;
        return fonts;
    }
    currentValue: (root.currentFont === "" || root.currentFont === root.defaultFamily) ? "Default" : root.currentFont
    onValueChanged: value => root.fontSelected(value === "Default" ? "" : value)

    Component.onCompleted: Qt.callLater(() => _enumerated = true)
}
