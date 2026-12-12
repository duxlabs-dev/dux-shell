import QtQuick
import qs.Common
import qs.DCommon.Widgets
import qs.Widgets
import qs.Modules.Settings.Widgets
import qs.Modules.DDash
import "../../../Common/DateFormats.js" as DateFormats

SettingsRow {
    id: root

    required property var spec
    property var value

    readonly property var choices: spec.choices ?? []
    readonly property int choiceIndex: choices.findIndex(c => c.value === value)
    readonly property bool isDateFormat: spec.type === "dateFormat"
    property bool editingCustomFormat: false
    readonly property bool showCustomFormat: isDateFormat && (editingCustomFormat || DateFormats.isCustom(value))

    signal committed(var next)

    function commit(next) {
        committed(next);
    }

    title: spec.text ?? spec.key
    subtitle: spec.description ?? ""
    clickable: spec.type === "toggle"
    trailingOnTitleLine: spec.type === "slider"
    onClicked: commit(value !== true)

    Loader {
        anchors.verticalCenter: parent.verticalCenter
        sourceComponent: {
            switch (root.spec.type) {
            case "toggle":
                return toggleControl;
            case "choice":
                return choiceControl;
            case "dateFormat":
                return dateFormatControl;
            case "number":
                return numberControl;
            case "slider":
                return sliderBody.item ? sliderLabel : null;
            }
            return null;
        }
    }

    body: Loader {
        id: sliderBody
        width: parent?.width ?? 0
        active: root.spec.type === "slider" || root.showCustomFormat
        sourceComponent: root.isDateFormat ? customFormatControl : sliderControl
    }

    Component {
        id: toggleControl

        DToggle {
            hideText: true
            checked: root.value === true
            onToggled: checked => root.commit(checked)
        }
    }

    Component {
        id: choiceControl

        DDropdown {
            id: dropdown
            options: root.choices.map(c => c.text)
            optionFontMap: {
                const fonts = {};
                if (root.spec.previewFonts)
                    for (const choice of root.choices)
                        fonts[choice.text] = choice.value;
                return fonts;
            }
            onValueChanged: value => {
                const choice = root.choices.find(c => c.text === value);
                if (!choice)
                    return;
                root.commit(choice.value);
            }

            // A pick assigns currentValue, which would drop a plain binding and show a stale value after undo or reset.
            Binding {
                target: dropdown
                property: "currentValue"
                value: root.choices[root.choiceIndex]?.text ?? ""
            }
        }
    }

    Component {
        id: dateFormatControl

        DDropdown {
            id: formatDropdown

            readonly property string followLabel: I18n.tr("Follow region", "date format option: use the Region page's date format")
            readonly property DateFormatLabels labels: DateFormatLabels {}

            options: [followLabel].concat(labels.presets, [labels.custom])
            onValueChanged: value => {
                root.editingCustomFormat = value === labels.custom;
                if (root.editingCustomFormat)
                    return;
                const picked = DateFormats.formatFor(value, labels.presets, followLabel);
                if (picked !== undefined)
                    root.commit(picked);
            }

            Binding {
                target: formatDropdown
                property: "currentValue"
                value: DateFormats.labelFor(root.value, formatDropdown.labels.presets, formatDropdown.followLabel, I18n.tr("Custom", "date format option"))
            }
        }
    }

    Component {
        id: customFormatControl

        Column {
            width: sliderBody.width
            spacing: Theme.spacingS

            DTextField {
                width: parent.width
                outlined: true
                leftIconName: "calendar_today"
                labelText: I18n.tr("Format", "noun, time or date format setting label")
                placeholderText: "ddd MMM d"
                text: root.value ?? ""
                onEditingFinished: {
                    if (text && text !== root.value)
                        root.commit(text);
                }
            }

            SettingsDateFormatLegend {}
        }
    }

    Component {
        id: numberControl

        DNumberStepper {
            readonly property real step: root.spec.step ?? 1
            readonly property real current: Number(root.value) || 0

            text: current + (root.spec.unit ?? "")
            incrementEnabled: root.spec.max === undefined || current + step <= root.spec.max
            decrementEnabled: root.spec.min === undefined || current - step >= root.spec.min
            onIncrement: () => root.commit(current + step)
            onDecrement: () => root.commit(current - step)
        }
    }

    Component {
        id: sliderLabel

        SettingsSliderValue {
            slider: sliderBody.item
            minimumLabel: root.spec.minimumLabel ?? ""
        }
    }

    Component {
        id: sliderControl

        SettingsSliderControl {
            value: Number(root.value) || 0
            minimum: root.spec.min
            maximum: root.spec.max
            step: root.spec.step
            accessibleName: root.title
            onSliderValueChanged: newValue => root.commit(newValue)
        }
    }
}
