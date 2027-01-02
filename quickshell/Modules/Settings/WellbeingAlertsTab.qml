pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Modules.Settings.Widgets

Item {
    id: root

    property var parentModal: null

    readonly property string breaksReason: SettingsData.wellbeingBreaksEnabled ? "" : SettingsReason.requires(I18n.tr("Break reminders", "settings page title and main toggle, reminders to rest from the screen"))
    readonly property string soundReason: breaksReason || (SettingsData.soundsEnabled ? "" : SettingsReason.requires(I18n.tr("System sounds")))

    SettingsPage {
        SettingsCard {
            iconName: "notifications_paused"
            title: I18n.tr("Smart suppression", "settings card title, conditions that hold break reminders back")
            settingKey: "wellbeingBreakSuppression"
            tab: "wellbeing_alerts"
            tags: ["wellbeing", "break", "suppress", "postpone", "fullscreen", "meeting"]

            SettingsToggleRow {
                tab: "wellbeing_alerts"
                tags: ["wellbeing", "break", "suppress", "fullscreen", "game", "video"]
                settingKey: "wellbeingBreakSuppressFullscreen"
                disabledReason: root.breaksReason
                text: I18n.tr("Suppress in fullscreen", "break reminder setting")
                description: I18n.tr("Postpones breaks while an app is fullscreen", "break reminder setting description")
                checked: SettingsData.wellbeingBreakSuppressFullscreen
                onToggled: checked => SettingsData.set("wellbeingBreakSuppressFullscreen", checked)
            }

            SettingsToggleRow {
                tab: "wellbeing_alerts"
                tags: ["wellbeing", "break", "suppress", "meeting", "call", "microphone"]
                settingKey: "wellbeingBreakSuppressMeetings"
                disabledReason: root.breaksReason
                text: I18n.tr("Suppress during meetings", "break reminder setting")
                description: I18n.tr("Postpones breaks while the microphone is in use", "break reminder setting description")
                checked: SettingsData.wellbeingBreakSuppressMeetings
                onToggled: checked => SettingsData.set("wellbeingBreakSuppressMeetings", checked)
            }
        }

        SettingsCard {
            iconName: "block"
            title: I18n.tr("Actions")
            settingKey: "wellbeingBreakActions"
            tab: "wellbeing_alerts"
            tags: ["wellbeing", "break", "snooze", "skip", "postpone", "button"]

            SettingsToggleRow {
                tab: "wellbeing_alerts"
                tags: ["wellbeing", "break", "snooze", "postpone", "button"]
                settingKey: "wellbeingBreakAllowSnooze"
                disabledReason: root.breaksReason
                text: I18n.tr("Allow snoozing", "break reminder setting")
                description: I18n.tr("Shows the Snooze button on break reminders", "break reminder setting description")
                checked: SettingsData.wellbeingBreakAllowSnooze
                onToggled: checked => SettingsData.set("wellbeingBreakAllowSnooze", checked)
            }

            SettingsToggleRow {
                tab: "wellbeing_alerts"
                tags: ["wellbeing", "break", "skip", "button", "escape"]
                settingKey: "wellbeingBreakAllowSkip"
                disabledReason: root.breaksReason
                text: I18n.tr("Allow skipping", "break reminder setting")
                description: I18n.tr("Shows the Skip button on break reminders", "break reminder setting description")
                checked: SettingsData.wellbeingBreakAllowSkip
                onToggled: checked => SettingsData.set("wellbeingBreakAllowSkip", checked)
            }
        }

        SettingsDeferred {
            SettingsCard {
                iconName: "volume_up"
                title: I18n.tr("Audio & playback", "settings card title, sound and media behavior of break reminders")
                settingKey: "wellbeingBreakAudio"
                tab: "wellbeing_alerts"
                tags: ["wellbeing", "break", "sound", "music", "media", "pause"]

                SettingsToggleRow {
                    tab: "wellbeing_alerts"
                    tags: ["wellbeing", "break", "music", "media", "pause", "mpris"]
                    settingKey: "wellbeingBreakPauseMedia"
                    disabledReason: root.breaksReason
                    text: I18n.tr("Pause media during breaks", "break reminder setting")
                    description: I18n.tr("Pauses playing media when a break starts and resumes it after", "break reminder setting description")
                    checked: SettingsData.wellbeingBreakPauseMedia
                    onToggled: checked => SettingsData.set("wellbeingBreakPauseMedia", checked)
                }

                SettingsToggleRow {
                    tab: "wellbeing_alerts"
                    tags: ["wellbeing", "break", "sound", "alert", "chime"]
                    settingKey: "wellbeingBreakSound"
                    disabledReason: root.soundReason
                    text: I18n.tr("Sound alerts", "break reminder setting")
                    description: I18n.tr("Plays a sound when a break starts or ends", "break reminder setting description")
                    checked: SettingsData.wellbeingBreakSound
                    onToggled: checked => SettingsData.set("wellbeingBreakSound", checked)
                }
            }
        }
    }
}
