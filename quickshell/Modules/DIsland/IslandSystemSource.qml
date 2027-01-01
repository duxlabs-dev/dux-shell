pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services
import qs.Modules.OSD

QtObject {
    id: root

    required property IslandController controller

    readonly property MediaPlaybackWatcher mediaPlayback: MediaPlaybackWatcher {
        active: root.enabled && SettingsData.osdMediaPlaybackEnabled
        vertical: root.controller.isVertical
        artDecodeSize: Math.max(1, Math.ceil(root.controller.mediaCompactMaxLength * (root.controller.screen?.devicePixelRatio ?? 1)))
        // The media face already shows the track, so a pulse over it would only repeat it.
        onPulse: {
            if (root.controller.activeActivity !== "media")
                root.show("mediaplayback");
        }
        onPlayerLost: root.controller.releaseSystemActivity("mediaplayback")
    }
    property string kind: "volume"
    // Off: system levels and state changes keep their OSDs and only the face's own controls open this activity.
    property bool enabled: true
    property bool chargingPulseEnabled: true
    readonly property bool airplaneMode: DMSService.airplaneMode
    property bool _airplaneModeInitialized: false

    onAirplaneModeChanged: {
        if (root.enabled && _airplaneModeInitialized && DMSService.rfkillStateInitialized && SettingsData.osdAirplaneModeEnabled)
            root.show("airplanemode");
    }

    readonly property bool volumeActivity: kind === "volume"
    readonly property bool micActivity: kind === "mic"
    readonly property bool brightnessActivity: kind === "brightness"
    readonly property bool mediaVolumeActivity: kind === "mediavolume"
    readonly property bool levelActivity: volumeActivity || micActivity || brightnessActivity || mediaVolumeActivity
    readonly property var mediaPlayer: MprisController.activePlayer
    readonly property var audio: volumeActivity ? AudioService.sink?.audio : (micActivity ? AudioService.source?.audio : null)
    readonly property bool available: levelActivity ? (brightnessActivity ? BrightnessService.brightnessAvailable : (mediaVolumeActivity ? (mediaPlayer?.volumeSupported ?? false) : !!audio)) : true
    readonly property bool muted: mediaVolumeActivity ? (!!mediaPlayer && (mediaPlayer.volume ?? 0) === 0) : (!!audio && (audio.muted ?? false))
    readonly property bool mutable: volumeActivity || micActivity || mediaVolumeActivity
    readonly property real value: {
        switch (kind) {
        case "volume":
            return AudioService.sinkVolumePercent;
        case "mic":
            return AudioService.sourceVolumePercent;
        case "mediavolume":
            return Math.min(100, Math.round((mediaPlayer?.volume ?? 0) * 100));
        case "brightness":
            BrightnessService.brightnessVersion;
            return BrightnessService.getDeviceBrightness(brightnessDeviceId);
        }
        return 0;
    }
    property var _osdBrightnessTargets: []
    readonly property var _validOsdBrightnessTargets: _osdBrightnessTargets.length > 0 ? _osdBrightnessTargets.filter(id => Boolean(BrightnessService.getCurrentDeviceInfoByName(id))) : []
    readonly property var brightnessTargets: brightnessActivity && _validOsdBrightnessTargets.length > 0 ? _validOsdBrightnessTargets : BrightnessService.screenTargets(controller.screen)
    readonly property string brightnessDeviceId: brightnessTargets[0] ?? ""
    readonly property var brightnessDevice: BrightnessService.getCurrentDeviceInfoByName(brightnessDeviceId)
    readonly property real maximum: {
        switch (kind) {
        case "volume":
            return AudioService.sinkMaxVolume;
        case "brightness":
            brightnessExponential;
            return BrightnessService.brightnessMaximum(brightnessDevice);
        }
        return 100;
    }
    readonly property int minimum: brightnessActivity ? BrightnessService.brightnessMinimum(brightnessDevice) : 0
    readonly property bool brightnessExponential: Boolean(brightnessDeviceId && SessionData.getBrightnessExponential(brightnessDeviceId))
    readonly property int trackStep: brightnessActivity ? BrightnessService.sliderStep(brightnessDevice) : 1
    readonly property int trackMaximum: {
        brightnessExponential;
        return brightnessActivity ? BrightnessService.sliderMaximum(brightnessDevice) : Math.round(maximum);
    }
    readonly property int trackValue: brightnessActivity ? BrightnessService.toSliderValue(value, brightnessDevice) : Math.round(value)
    readonly property bool trackShowStops: brightnessActivity && BrightnessService.sliderShowStops(brightnessDevice)
    readonly property real ratio: maximum > 0 ? Math.max(0, Math.min(1, value / maximum)) : 0
    readonly property string title: {
        switch (kind) {
        case "volume":
            return I18n.tr("Volume", "island system face: volume title");
        case "mic":
            return I18n.tr("Microphone", "island system face: microphone title");
        case "mediavolume":
            return I18n.tr("Media volume", "island system face: media player volume title");
        case "keyboardlayout":
            return KeyboardLayoutService.currentLayout;
        case "inputmethod":
            return Fcitx5Service.currentIMLabel;
        case "audiooutput":
            return I18n.tr("Audio Output", "island system face: audio output title");
        case "brightness":
            return I18n.tr("Brightness", "island system face: brightness title");
        case "capslock":
            return I18n.tr("Caps lock", "island system face: caps lock title");
        case "numlock":
            return I18n.tr("Num lock", "island system face: num lock title");
        case "touchpad":
            return I18n.tr("Touchpad", "island system face: touchpad title");
        case "airplanemode":
            return I18n.tr("Airplane mode", "island system face: airplane mode title");
        case "powerprofile":
            return I18n.tr("Power profile", "island system face: power profile title");
        case "idleinhibitor":
            return I18n.tr("Idle inhibitor", "island system face: idle inhibitor title");
        case "dnd":
            return I18n.tr("Do not disturb");
        case "charging":
            return BatteryService.isPluggedIn ? I18n.tr("Plugged in", "island system face: power connected title") : I18n.tr("Discharging", "island system face: power disconnected title");
        case "breakreminder":
            return breakLabel(breakRemaining);
        }
        return "";
    }
    readonly property string unit: {
        brightnessExponential;
        return brightnessActivity ? BrightnessService.brightnessUnit(brightnessDevice) : "%";
    }
    readonly property string displayValue: {
        switch (kind) {
        case "capslock":
            return DMSService.capsLockState ? I18n.tr("On") : I18n.tr("Off");
        case "keyboardlayout":
        case "inputmethod":
            return "";
        case "audiooutput":
            return _audioOutputName;
        case "numlock":
            return DMSService.numLockState ? I18n.tr("On") : I18n.tr("Off");
        case "touchpad":
            return NiriService.touchpadEnabled ? I18n.tr("On") : I18n.tr("Off");
        case "airplanemode":
            return DMSService.airplaneMode ? I18n.tr("On") : I18n.tr("Off");
        case "powerprofile":
            return Theme.getPowerProfileLabel(PowerProfileWatcher.currentProfile);
        case "idleinhibitor":
            return SessionService.idleInhibited ? I18n.tr("On") : I18n.tr("Off");
        case "dnd":
            return SessionData.doNotDisturb ? I18n.tr("On") : I18n.tr("Off");
        case "charging":
            return root.chargingValue();
        }
        return muted ? I18n.tr("Muted", "island system face: muted value label") : Math.round(value) + unit;
    }
    readonly property string iconName: {
        switch (kind) {
        case "volume":
            return AudioService.sinkVolumeIconName;
        case "mic":
            return muted ? "mic_off" : "mic";
        case "mediavolume":
            return muted ? "music_off" : "music_note";
        case "keyboardlayout":
            return "keyboard";
        case "inputmethod":
            return "language";
        case "audiooutput":
            return _audioOutputIcon;
        case "brightness":
            return BrightnessService.brightnessIconName(brightnessDevice, value);
        case "capslock":
            return DMSService.capsLockState ? "shift_lock" : "shift_lock_off";
        case "numlock":
            return "dialpad";
        case "touchpad":
            return NiriService.touchpadEnabled ? "touchpad_mouse" : "touchpad_mouse_off";
        case "airplanemode":
            return DMSService.airplaneMode ? "airplanemode_active" : "airplanemode_inactive";
        case "powerprofile":
            return Theme.getPowerProfileIcon(PowerProfileWatcher.currentProfile);
        case "idleinhibitor":
            return "local_cafe";
        case "dnd":
            return SessionData.doNotDisturb ? "notifications_off" : "notifications";
        case "charging":
            return BatteryService.getBatteryIcon();
        case "breakreminder":
            return BreakReminderService.kind === "long" ? "spa" : "self_improvement";
        }
        return "";
    }
    // Level pulses carry their own controls, so only state pulses link out.
    readonly property string controlCenterSection: {
        switch (kind) {
        case "mic":
            return "audioInput";
        case "powerprofile":
        case "charging":
            return "battery";
        case "idleinhibitor":
            return "idleInhibitor";
        case "dnd":
            return "doNotDisturb";
        }
        return "";
    }

    property string _audioOutputName: ""
    property string _audioOutputIcon: "speaker"

    function chargingValue() {
        const level = Math.round(BatteryService.displayBatteryLevel) + "%";
        const seconds = BatteryService.estimatedSeconds();
        if (!seconds)
            return level;
        return level + " · " + BatteryService.formatTimeRemaining();
    }

    readonly property bool breakActive: controller.activeActivity === "breakreminder"
    property int breakRemaining: 1
    property bool breakRunning: false
    property bool _breakPending: false
    readonly property bool islandExpanded: controller.expanded

    onBreakActiveChanged: {
        if (breakActive)
            kind = "breakreminder";
    }

    onIslandExpandedChanged: {
        if (islandExpanded || !_breakPending || !breakRunning)
            return;
        updateBreakRemaining();
        _breakPending = !show("breakreminder");
    }

    function breakLabel(seconds) {
        const lead = I18n.duration(seconds);
        if (BreakReminderService.kind === "long")
            return I18n.tr("Long break in %1", "break reminder heads-up, %1 is a duration like 5 seconds").arg(lead);
        return I18n.tr("Short break in %1", "break reminder heads-up, %1 is a duration like 5 seconds").arg(lead);
    }

    function updateBreakRemaining() {
        const left = BreakReminderService.warningEndsAt - Date.now();
        if (left <= 0) {
            releaseBreak();
            return;
        }
        breakRemaining = Math.ceil(left / 1000);
    }

    function releaseBreak() {
        breakRunning = false;
        _breakPending = false;
        controller.releaseSystemActivity("breakreminder");
    }

    function snoozeBreak() {
        BreakReminderService.snooze();
        releaseBreak();
    }

    function skipBreak() {
        BreakReminderService.skip();
        releaseBreak();
    }

    property Timer breakCountdown: Timer {
        interval: 250
        repeat: true
        running: root.breakRunning
        onTriggered: root.updateBreakRemaining()
    }

    property Connections breakConnection: Connections {
        target: BreakReminderService
        enabled: root.enabled && SettingsData.osdBreakReminderEnabled

        function onWarningShown() {
            root.breakRunning = true;
            root.updateBreakRemaining();
            if (root.breakRunning)
                root._breakPending = !root.show("breakreminder");
        }

        function onWarningDismissed() {
            root.releaseBreak();
        }
    }

    function show(activityKind, targets = []) {
        if (!enabled || SessionData.suppressOSD)
            return false;
        return open(activityKind, targets);
    }

    function open(activityKind, targets = []) {
        if (!controller.requestSystemActivity(activityKind))
            return false;
        _osdBrightnessTargets = activityKind === "brightness" ? targets : [];
        kind = activityKind;
        return true;
    }

    function setRatio(nextRatio) {
        const clampedRatio = Math.max(0, Math.min(1, nextRatio));
        SessionData.suppressOSDTemporarily();
        switch (kind) {
        case "volume":
            AudioService.setVolume(Math.round(clampedRatio * maximum));
            return;
        case "mic":
            AudioService.setMicVolume(Math.round(clampedRatio * maximum));
            return;
        case "mediavolume":
            if (mediaPlayer)
                mediaPlayer.volume = clampedRatio;
            return;
        case "brightness":
            BrightnessService.setGroupBrightness(Math.round(clampedRatio * maximum), brightnessTargets, true);
            return;
        }
    }

    function toggleMute() {
        if (!mutable || !available)
            return;
        SessionData.suppressOSDTemporarily();
        if (mediaVolumeActivity) {
            if (mediaPlayer.volume > 0) {
                _mediaUnmuteVolume = mediaPlayer.volume;
                mediaPlayer.volume = 0;
                return;
            }
            mediaPlayer.volume = _mediaUnmuteVolume;
            return;
        }
        if (micActivity) {
            AudioService.toggleMicMute();
            return;
        }
        AudioService.toggleMute();
    }

    property Connections audioConnection: Connections {
        target: AudioService.sink?.audio ?? null
        enabled: root.enabled

        function onVolumeChanged() {
            if (SettingsData.osdVolumeEnabled)
                root.show("volume");
        }

        function onMutedChanged() {
            if (SettingsData.osdVolumeEnabled)
                root.show("volume");
        }
    }

    property Connections micConnection: Connections {
        target: AudioService.source?.audio ?? null
        enabled: root.enabled

        function onMutedChanged() {
            if (SettingsData.osdMicMuteEnabled)
                root.show("mic");
        }
    }

    property Connections micServiceConnection: Connections {
        target: AudioService
        enabled: root.enabled

        function onMicVolumeChanged() {
            if (SettingsData.osdMicVolumeEnabled)
                root.show("mic");
        }
    }

    property bool _mediaPlayerSettling: false
    property real _mediaUnmuteVolume: 1

    onMediaPlayerChanged: {
        _mediaUnmuteVolume = 1;
        if (!enabled)
            return;
        _mediaPlayerSettling = true;
        mediaPlayerSettleTimer.restart();
    }

    property Timer mediaPlayerSettleTimer: Timer {
        interval: Timing.hold
        onTriggered: root._mediaPlayerSettling = false
    }

    property Connections mediaVolumeConnection: Connections {
        target: root.mediaPlayer
        enabled: root.enabled && SettingsData.osdMediaVolumeEnabled

        function onVolumeChanged() {
            if (root.mediaPlayer?.volumeSupported && !root._mediaPlayerSettling)
                root.show("mediavolume");
        }
    }

    readonly property string watchedLayout: enabled && SettingsData.osdKeyboardLayoutEnabled && KeyboardLayoutService.layoutKnown ? KeyboardLayoutService.currentLayout : ""
    property string _seenLayout: ""

    onWatchedLayoutChanged: {
        if (_seenLayout !== "" && watchedLayout !== "")
            show("keyboardlayout");
        _seenLayout = watchedLayout;
    }

    readonly property string watchedInputMethod: enabled && SettingsData.osdInputMethodEnabled && Fcitx5Service.currentIMLabel !== "" ? Fcitx5Service.currentIM : ""
    property string _seenInputMethod: ""

    onWatchedInputMethodChanged: {
        if (_seenInputMethod !== "" && watchedInputMethod !== "")
            show("inputmethod");
        _seenInputMethod = watchedInputMethod;
    }

    readonly property bool consumesLayout: enabled && SettingsData.osdKeyboardLayoutEnabled && KeyboardLayoutService.available
    readonly property bool consumesInputMethod: enabled && SettingsData.osdInputMethodEnabled && Fcitx5Service.available
    property bool _layoutConsumed: false
    property bool _inputMethodConsumed: false

    function syncLayoutRef(wanted) {
        if (wanted === _layoutConsumed)
            return;
        _layoutConsumed = wanted;
        KeyboardLayoutService.consumers += wanted ? 1 : -1;
    }

    function syncInputMethodRef(wanted) {
        if (wanted === _inputMethodConsumed)
            return;
        _inputMethodConsumed = wanted;
        Fcitx5Service.consumers += wanted ? 1 : -1;
    }

    onConsumesLayoutChanged: syncLayoutRef(consumesLayout)
    onConsumesInputMethodChanged: syncInputMethodRef(consumesInputMethod)

    Component.onDestruction: {
        syncLayoutRef(false);
        syncInputMethodRef(false);
    }

    property Connections audioOutputConnection: Connections {
        target: AudioService
        enabled: root.enabled && SettingsData.osdAudioOutputEnabled

        function onAudioOutputCycled(deviceName, deviceIcon) {
            root._audioOutputName = deviceName;
            root._audioOutputIcon = deviceIcon;
            root.show("audiooutput");
        }
    }

    property Connections brightnessConnection: Connections {
        target: BrightnessService
        enabled: root.enabled

        function onBrightnessChanged(showOsd, deviceIds) {
            if (!showOsd || !SettingsData.osdBrightnessEnabled || !BrightnessService.screenShowsOsd(root.controller.screen, deviceIds))
                return;
            const ids = deviceIds || [];
            const ledTargets = ids.length > 0 && ids.every(id => BrightnessService.getCurrentDeviceInfoByName(id)?.class === "leds") ? ids : [];
            root.show("brightness", ledTargets);
        }
    }

    property Connections capsLockConnection: Connections {
        target: DMSService
        enabled: root.enabled

        function onCapsLockStateChanged() {
            if (SettingsData.osdCapsLockEnabled)
                root.show("capslock");
        }
    }

    property Connections numLockConnection: Connections {
        target: DMSService
        enabled: root.enabled

        function onNumLockStateChanged() {
            if (SettingsData.osdNumLockEnabled && DMSService.evdevStateInitialized)
                root.show("numlock");
        }
    }

    property Connections touchpadConnection: Connections {
        target: NiriService
        enabled: root.enabled && CompositorService.isNiri

        function onTouchpadToggled() {
            if (SettingsData.osdTouchpadEnabled)
                root.show("touchpad");
        }
    }

    property Connections powerProfileConnection: Connections {
        target: PowerProfileWatcher
        enabled: root.enabled

        function onProfileChanged() {
            if (SettingsData.osdPowerProfileEnabled)
                root.show("powerprofile");
        }
    }

    property Connections idleInhibitorConnection: Connections {
        target: SessionService
        enabled: root.enabled

        function onInhibitorChanged() {
            if (SettingsData.osdIdleInhibitorEnabled)
                root.show("idleinhibitor");
        }
    }

    property Connections dndConnection: Connections {
        target: SessionData
        enabled: root.enabled

        function onDoNotDisturbChanged() {
            if (SettingsData.osdDoNotDisturbEnabled)
                root.show("dnd");
        }
    }

    property Connections batteryConnection: Connections {
        target: BatteryService
        enabled: root.enabled

        function onIsPluggedInChanged() {
            if (root.chargingPulseEnabled && BatteryService.batteryAvailable)
                root.show("charging");
        }
    }

    Component.onCompleted: {
        _airplaneModeInitialized = true;
        _seenLayout = watchedLayout;
        _seenInputMethod = watchedInputMethod;
        syncLayoutRef(consumesLayout);
        syncInputMethodRef(consumesInputMethod);
    }
}
