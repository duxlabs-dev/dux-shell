import QtQuick
import qs.Common
import qs.Modules.Settings.Widgets

Item {
    id: localeTab

    readonly property string _systemDefaultLabel: I18n.tr("System default")

    function _localeDisplayName(localeCode) {
        const locale = I18n.presentLocales[localeCode];
        if (!locale)
            return;
        const nativeName = locale.nativeLanguageName;
        const label = nativeName[0].toUpperCase() + nativeName.slice(1);
        // Qt resolves a bare "pt" to pt_BR, so "pt" and "pt_BR" share a language name
        if (!localeCode.includes("_") || !_sharesLanguageName(localeCode))
            return label;
        return label + " (" + locale.nativeTerritoryName + ")";
    }

    function _sharesLanguageName(localeCode) {
        const name = I18n.presentLocales[localeCode].nativeLanguageName;
        return Object.keys(I18n.presentLocales).some(code => code !== localeCode && I18n.presentLocales[code].nativeLanguageName === name);
    }

    function _allLocaleOptions() {
        return [_systemDefaultLabel].concat(Object.keys(I18n.presentLocales).map(_localeDisplayName));
    }

    function _codeForDisplayName(displayName) {
        if (displayName === _systemDefaultLabel)
            return "";
        for (const code of Object.keys(I18n.presentLocales)) {
            if (_localeDisplayName(code) === displayName)
                return code;
        }
        return "";
    }

    SettingsPage {
        id: mainColumn

        SettingsDeferred {
            SettingsCard {
                tab: "locale"
                tags: ["locale", "language", "country"]
                settingKey: "localeGeneral"
                title: I18n.tr("General")
                iconName: "language"

                SettingsDropdownRow {
                    id: localeDropdown
                    tab: "locale"
                    tags: ["locale", "language", "country"]
                    settingKey: "locale"
                    text: I18n.tr("Language", "interface language dropdown label")
                    options: localeTab._allLocaleOptions()
                    enableFuzzySearch: true

                    Component.onCompleted: {
                        currentValue = SessionData.locale ? localeTab._localeDisplayName(SessionData.locale) : localeTab._systemDefaultLabel;
                    }

                    onValueChanged: value => {
                        SessionData.set("locale", localeTab._codeForDisplayName(value));
                    }
                }

                SettingsDropdownRow {
                    id: timeLocaleDropdown
                    tab: "locale"
                    tags: ["locale", "time", "date", "format", "region"]
                    settingKey: "timeLocale"
                    text: I18n.tr("Time and date")
                    options: localeTab._allLocaleOptions()
                    enableFuzzySearch: true

                    Component.onCompleted: {
                        currentValue = SessionData.timeLocale ? localeTab._localeDisplayName(SessionData.timeLocale) : localeTab._systemDefaultLabel;
                    }

                    onValueChanged: value => {
                        SessionData.set("timeLocale", localeTab._codeForDisplayName(value));
                    }
                }
            }
        }
    }
}
