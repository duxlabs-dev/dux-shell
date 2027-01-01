import QtCore
import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: root

    readonly property var log: Log.scoped("CompositorLayoutTab")
    property var parentModal: null

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    property string xrayConflictSource: ""
    readonly property string umbrielLayoutMode: UmbrielService.options.setting("layout.mode") ?? ""
    readonly property string umbrielLockedText: I18n.tr("Set in your %1", "description of a disabled setting, %1 is the config file that already sets it").arg("config.toml")

    readonly property bool umbrielWobble: UmbrielService.options.setting("animation.windows_drag.physics") === true
    readonly property var umbrielCorners: ["top_left", "top_right", "bottom_left", "bottom_right"]

    component UmbrielToggleRow: SettingsToggleRow {
        required property string option
        property bool shown: true
        property string hint: ""
        readonly property bool locked: UmbrielService.options.isLocked(option)

        visible: shown && UmbrielService.options.supports(option) // search: true
        resetStore: UmbrielService.options
        resetKeys: [option]
        enabled: !locked
        description: locked ? root.umbrielLockedText : hint
        checked: UmbrielService.options.setting(option) === true
        onToggled: checked => UmbrielService.options.apply(option, checked)
    }

    component UmbrielChoiceRow: SettingsButtonGroupRow {
        required property string option
        property bool shown: true
        property string hint: ""
        readonly property bool locked: UmbrielService.options.isLocked(option)

        visible: shown && UmbrielService.options.supports(option) // search: true
        resetStore: UmbrielService.options
        resetKeys: [option]
        enabled: !locked
        description: locked ? root.umbrielLockedText : hint
        value: UmbrielService.options.setting(option)
        onValueSelected: value => UmbrielService.options.apply(option, value)
    }

    component UmbrielSliderRow: SettingsSliderRow {
        required property string option
        // Sliders hold whole numbers; the option holds value / factor
        property real factor: 100
        property bool shown: true
        readonly property bool locked: UmbrielService.options.isLocked(option)

        visible: shown && UmbrielService.options.supports(option) // search: true
        resetStore: UmbrielService.options
        resetKeys: [option]
        enabled: !locked
        description: locked ? root.umbrielLockedText : ""
        value: Math.round((UmbrielService.options.setting(option) ?? 0.5) * factor)
        onSliderValueChanged: newValue => UmbrielService.options.apply(option, newValue / factor)
    }

    component UmbrielCornerRow: SettingsDropdownRow {
        required property string corner
        readonly property string enabledOption: "hot_corners." + corner + ".enabled"
        readonly property string actionOption: "hot_corners." + corner + ".action"
        readonly property bool locked: UmbrielService.options.isLocked(enabledOption) || UmbrielService.options.isLocked(actionOption)

        visible: UmbrielService.options.supports(actionOption) // search: true
        resetStore: UmbrielService.options
        resetKeys: [enabledOption, actionOption]
        enabled: !locked
        description: locked ? root.umbrielLockedText : ""
        optionValues: ["none", "overview-open", "overview-open spread", "workspace-focus-last", "workspace-toggle-show-desktop", "spawn dms ipc call spotlight toggle", "spawn dms ipc call control-center toggle", "spawn dms ipc call notifications toggle", "spawn dms ipc call powermenu toggle", "spawn dms ipc call lock lock"]
        options: [I18n.tr("None"), I18n.tr("Overview"), I18n.tr("Window spread", "Umbriel hot corner action, an overview of windows in one flat grid"), I18n.tr("Previous workspace", "Umbriel hot corner action"), I18n.tr("Show desktop", "Umbriel hot corner action, minimizes floating windows"), I18n.tr("Launcher"), I18n.tr("Control Center"), I18n.tr("Notification Center"), I18n.tr("Power menu"), I18n.tr("Lock screen")]
        currentValue: UmbrielService.options.setting(enabledOption) === true ? (UmbrielService.options.setting(actionOption) ?? "none") : "none"
        onValueChanged: value => {
            if (value === "none") {
                UmbrielService.options.resetToDefault(resetKeys);
                return;
            }
            UmbrielService.options.applyAll({
                [enabledOption]: true,
                [actionOption]: value
            });
        }
    }

    ConfigInclude {
        id: layoutInclude
        includeKind: "layout"
        onFixed: {
            SettingsData.updateCompositorLayout();
            UmbrielService.refreshShadowState();
        }
    }

    onVisibleChanged: {
        if (!CompositorService.isUmbriel)
            return;
        UmbrielService.optionsWanted = visible;
        if (visible)
            layoutInclude.check();
    }

    Component.onDestruction: UmbrielService.optionsWanted = false

    function checkXrayConflicts() {
        if (!CompositorService.isNiri)
            return;
        const configDir = Paths.strip(StandardPaths.writableLocation(StandardPaths.ConfigLocation));
        const script = `cd "${configDir}/niri" 2>/dev/null || exit 0
files="config.kdl"
for f in $(sed -nE 's/^[[:space:]]*include[[:space:]]+"([^"]+)".*/\\1/p' config.kdl 2>/dev/null); do
    case "$f" in dms/*|/*dms/*) continue ;; esac
    [ -f "$f" ] && files="$files $f"
done
awk '$1 == "xray" { print FILENAME ":" FNR; exit }' $files 2>/dev/null`;

        Proc.runCommand("check-xray-conflict", ["sh", "-c", script], (output, exitCode) => {
            xrayConflictSource = exitCode === 0 ? output.trim() : "";
        });
    }

    Component.onCompleted: {
        UmbrielService.optionsWanted = visible && CompositorService.isUmbriel;
        checkXrayConflicts();
    }

    SettingsPage {
        id: layoutColumn

        IncludeSetupBanner {
            include: layoutInclude
            visibleCondition: layoutInclude.compositorSupported
        }

        StyledRect {
            width: parent.width
            height: xrayConflictRow.implicitHeight + Theme.spacingL * 2
            radius: Theme.cornerRadius
            color: Theme.withAlpha(Theme.primary, 0.15)
            border.color: Theme.withAlpha(Theme.primary, 0.3)
            border.width: Theme.outlineWidth
            visible: root.xrayConflictSource !== ""

            Row {
                id: xrayConflictRow
                anchors.fill: parent
                anchors.margins: Theme.spacingL
                spacing: Theme.spacingM

                DIcon {
                    name: "warning"
                    size: Theme.iconSize
                    color: Theme.primary
                    anchors.verticalCenter: parent.verticalCenter
                }

                StyledText {
                    width: parent.width - Theme.iconSize - Theme.spacingM
                    anchors.verticalCenter: parent.verticalCenter
                    text: I18n.tr("An xray rule at %1 may conflict with the Xray settings below", "compositor layout warning, %1 is a config location").arg(root.xrayConflictSource)
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                    wrapMode: Text.WordWrap
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isNiri

            SettingsCard {
                width: parent.width
                tags: ["niri", "layout", "gaps", "radius", "window", "border"]
                title: I18n.tr("Layout overrides")
                settingKey: "niriLayout"
                iconName: "layers"

                SettingsButtonGroupRow {
                    tags: ["niri", "gaps", "override", "unmanaged"]
                    settingKey: "niriLayoutGapsMode"
                    resetKeys: ["niriLayoutGapsOverride"]
                    text: I18n.tr("Gaps", "noun, window gaps mode in compositor layout settings")
                    description: I18n.tr("Auto follows bar spacing, Off keeps your %1 config", "gaps mode description, %1 is the compositor name").arg("niri")
                    model: [I18n.tr("Auto"), I18n.tr("Custom"), I18n.tr("Off")]
                    currentIndex: {
                        if (SettingsData.niriLayoutGapsOverride === -2)
                            return 2;
                        return SettingsData.niriLayoutGapsOverride >= 0 ? 1 : 0;
                    }
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        switch (index) {
                        case 1:
                            SettingsData.set("niriLayoutGapsOverride", Math.max(4, (SettingsData.getPrimaryBarConfig()?.spacing ?? 4)));
                            return;
                        case 2:
                            SettingsData.set("niriLayoutGapsOverride", -2);
                            return;
                        default:
                            SettingsData.set("niriLayoutGapsOverride", -1);
                        }
                    }
                }

                SettingsSliderRow {
                    tags: ["niri", "gaps", "override"]
                    settingKey: "niriLayoutGapsOverride"
                    resetKeys: []
                    text: I18n.tr("Window gaps")
                    visible: SettingsData.niriLayoutGapsOverride >= 0
                    value: Math.max(0, SettingsData.niriLayoutGapsOverride)
                    minimum: 0
                    maximum: 50
                    unit: "px"
                    onSliderValueChanged: newValue => SettingsData.set("niriLayoutGapsOverride", newValue)
                }

                SettingsControlledBy {
                    target: "surfaces"
                    parentModal: root.parentModal
                    section: "windowRadius"
                    settingLabel: I18n.tr("Window radius")
                    reason: Math.round(Theme.windowRadius) + "px"
                }

                SettingsToggleSliderRow {
                    tags: ["niri", "border", "override", "focus-ring"]
                    settingKey: "niriLayoutBorderSizeEnabled"
                    text: I18n.tr("Override border size")
                    sliderText: I18n.tr("Size")
                    checked: SettingsData.niriLayoutBorderSize >= 0
                    value: Math.max(0, SettingsData.niriLayoutBorderSize)
                    minimum: 0
                    maximum: 10
                    unit: "px"
                    onToggled: checked => SettingsData.set("niriLayoutBorderSize", checked ? 2 : -1)
                    onSliderValueChanged: newValue => SettingsData.set("niriLayoutBorderSize", newValue)
                }

                SettingsToggleRow {
                    visible: CompositorService.isNiri && NiriService.supports("transparent-fullscreen-backdrop")
                    tags: ["niri", "fullscreen", "backdrop", "transparent", "transparency", "background"]
                    settingKey: "niriLayoutTransparentBackdrop"
                    text: I18n.tr("Transparent fullscreen backdrop", "niri layout toggle, nothing opaque is drawn behind fullscreen windows")
                    description: I18n.tr("Semi-transparent fullscreen windows show what is behind them")
                    checked: SettingsData.niriLayoutTransparentBackdrop
                    onToggled: checked => SettingsData.set("niriLayoutTransparentBackdrop", checked)
                }

                SettingsToggleRow {
                    visible: CompositorService.isNiri
                    tags: ["niri", "xray", "blur", "background-effect", "performance"]
                    settingKey: "niriLayoutXrayEnabled"
                    text: I18n.tr("Xray blur")
                    description: I18n.tr("Blurred surfaces show the wallpaper, not the windows beneath")
                    checked: NiriService.layoutXrayEnabled
                    onToggled: checked => NiriService.setLayoutXray(checked)
                }

                SettingsToggleRow {
                    visible: CompositorService.isNiri && !(SettingsData.connectedFrameModeActive && SettingsData.frameCoversEveryScreen() && !SettingsData.dotBarConfig?.enabled)
                    disabledReason: NiriService.layoutXrayEnabled ? SettingsReason.disabledBy(I18n.tr("Xray blur")) : ""
                    tags: ["niri", "xray", "bar", "frame", "performance"]
                    settingKey: "niriLayoutBarXrayEnabled"
                    text: SettingsData.frameEnabled && !SettingsData.connectedFrameModeActive ? I18n.tr("Frame xray") : I18n.tr("Bar xray")
                    description: I18n.tr("Blur against the wallpaper even with xray off")
                    checked: NiriService.layoutBarXrayEnabled
                    onToggled: checked => NiriService.setLayoutBarXray(checked)
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isUmbriel

            SettingsCard {
                width: parent.width
                tags: ["umbriel", "layout", "gaps", "radius", "window", "border"]
                title: I18n.tr("Layout overrides")
                settingKey: "umbrielLayout"
                iconName: "layers"

                SettingsNoteRow {
                    visible: UmbrielService.layoutShadowed.length > 0
                    noteIconName: "warning"
                    text: I18n.tr("Your config.toml overrides DMS layout settings: %1", "warning listing keys from Umbriel's config.toml that override DMS-generated settings").arg(UmbrielService.layoutShadowed.join(", "))
                }

                SettingsButtonGroupRow {
                    tags: ["umbriel", "gaps", "override", "unmanaged"]
                    settingKey: "umbrielLayoutGapsMode"
                    resetKeys: ["umbrielLayoutGapsOverride"]
                    text: I18n.tr("Gaps", "noun, window gaps mode in compositor layout settings")
                    model: [I18n.tr("Auto"), I18n.tr("Custom"), I18n.tr("Default")]
                    currentIndex: {
                        if (SettingsData.umbrielLayoutGapsOverride === -2)
                            return 2;
                        return SettingsData.umbrielLayoutGapsOverride >= 0 ? 1 : 0;
                    }
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        switch (index) {
                        case 1:
                            SettingsData.set("umbrielLayoutGapsOverride", Math.max(4, (SettingsData.getPrimaryBarConfig()?.spacing ?? 4)));
                            return;
                        case 2:
                            SettingsData.set("umbrielLayoutGapsOverride", -2);
                            return;
                        default:
                            SettingsData.set("umbrielLayoutGapsOverride", -1);
                        }
                    }
                }

                SettingsSliderRow {
                    tags: ["umbriel", "gaps", "override"]
                    settingKey: "umbrielLayoutGapsOverride"
                    resetKeys: []
                    text: I18n.tr("Window gaps")
                    visible: SettingsData.umbrielLayoutGapsOverride >= 0
                    value: Math.max(0, SettingsData.umbrielLayoutGapsOverride)
                    minimum: 0
                    maximum: 50
                    unit: "px"
                    onSliderValueChanged: newValue => SettingsData.set("umbrielLayoutGapsOverride", newValue)
                }

                SettingsControlledBy {
                    target: "surfaces"
                    parentModal: root.parentModal
                    section: "windowRadius"
                    settingLabel: I18n.tr("Window radius")
                    reason: Math.round(Theme.windowRadius) + "px"
                }

                SettingsToggleSliderRow {
                    tags: ["umbriel", "border", "override", "focus-ring"]
                    settingKey: "umbrielLayoutBorderSizeEnabled"
                    text: I18n.tr("Override border size")
                    sliderText: I18n.tr("Size")
                    checked: SettingsData.umbrielLayoutBorderSize >= 0
                    value: Math.max(0, SettingsData.umbrielLayoutBorderSize)
                    minimum: 0
                    maximum: 10
                    unit: "px"
                    onToggled: checked => SettingsData.set("umbrielLayoutBorderSize", checked ? 2 : -1)
                    onSliderValueChanged: newValue => SettingsData.set("umbrielLayoutBorderSize", newValue)
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isUmbriel && UmbrielService.options.supports("layout.mode") // search: CompositorService.isUmbriel

            SettingsCard {
                width: parent.width
                tags: ["umbriel", "layout", "tiling", "scrolling", "dwindle", "master", "stacking"]
                title: I18n.tr("Tiling layout", "Hyprland settings card title")
                settingKey: "umbrielTilingLayout"
                iconName: "view_quilt"

                UmbrielChoiceRow {
                    values: ["scrolling", "dwindle", "master", "stacking"]
                    tags: ["umbriel", "layout", "tiling", "scrolling", "dwindle", "master", "stacking"]
                    settingKey: "umbrielTilingLayout"
                    option: "layout.mode"
                    text: I18n.tr("Layout")
                    model: [I18n.tr("Scrolling", "Hyprland tiling layout name"), I18n.tr("Dwindle", "Hyprland tiling layout name"), I18n.tr("Master", "Hyprland tiling layout name"), I18n.tr("Stacking", "Umbriel layout name, freely overlapping windows")]
                }

                UmbrielChoiceRow {
                    values: ["never", "on_overflow", "always"]
                    tags: ["umbriel", "scrolling", "center", "focus", "column"]
                    settingKey: "umbrielScrollingCenterFocused"
                    option: "layout.scrolling.center_focused"
                    shown: root.umbrielLayoutMode === "scrolling"
                    text: I18n.tr("Center focused column", "Umbriel scrolling layout option, when the view centers on the focused column")
                    model: [I18n.tr("Never"), I18n.tr("When needed", "Umbriel center focused column option, only when the column does not fit next to the previous one"), I18n.tr("Always", "Umbriel center focused column option, the focused column is always centered")]
                }

                UmbrielSliderRow {
                    tags: ["umbriel", "scrolling", "column", "width"]
                    settingKey: "umbrielScrollingColumnWidth"
                    option: "layout.scrolling.default_extent_fraction"
                    shown: root.umbrielLayoutMode === "scrolling"
                    text: I18n.tr("Column Width")
                    minimum: 10
                    maximum: 100
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "dwindle", "preserve", "split"]
                    settingKey: "umbrielDwindlePreserveSplit"
                    option: "layout.dwindle.preserve_split"
                    shown: root.umbrielLayoutMode === "dwindle"
                    text: I18n.tr("Preserve split", "Hyprland dwindle layout toggle")
                    hint: I18n.tr("Split direction stays fixed when the container resizes", "Hyprland preserve split toggle description")
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "dwindle", "split", "cursor"]
                    settingKey: "umbrielDwindleSplitTowardCursor"
                    option: "layout.dwindle.new_toward_cursor"
                    shown: root.umbrielLayoutMode === "dwindle"
                    text: I18n.tr("Split toward cursor", "Umbriel dwindle layout toggle, new windows open on the side of the window the pointer is on")
                }

                UmbrielChoiceRow {
                    values: ["left", "center", "right"]
                    tags: ["umbriel", "master", "position"]
                    settingKey: "umbrielMasterPosition"
                    option: "layout.master.position"
                    shown: root.umbrielLayoutMode === "master"
                    text: I18n.tr("Master position", "Hyprland master layout dropdown, where the master window sits")
                    model: [I18n.tr("Left"), I18n.tr("Center"), I18n.tr("Right")]
                }

                UmbrielSliderRow {
                    tags: ["umbriel", "master", "size", "width", "ratio"]
                    settingKey: "umbrielMasterWidth"
                    option: "layout.master.default_width_fraction"
                    shown: root.umbrielLayoutMode === "master"
                    text: I18n.tr("Master size", "Hyprland master layout slider, share of the screen the master window takes")
                    minimum: 10
                    maximum: 90
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "master", "new", "window"]
                    settingKey: "umbrielMasterNewBecomesMaster"
                    option: "layout.master.new_becomes_master"
                    shown: root.umbrielLayoutMode === "master"
                    text: I18n.tr("New windows become master", "Umbriel master layout toggle")
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "stacking", "snap", "drag", "edge", "corner"]
                    settingKey: "umbrielStackingDropZones"
                    option: "layout.stacking.drop_zones"
                    shown: root.umbrielLayoutMode === "stacking"
                    text: I18n.tr("Snap to screen edges", "Umbriel stacking layout toggle, dragging a window to an edge or corner tiles it there")
                }
            }
        }

        // Dwindle and stacking windows cannot be grouped into tabs.
        SettingsDeferred {
            when: CompositorService.isUmbriel && (root.umbrielLayoutMode === "scrolling" || root.umbrielLayoutMode === "master") // search: CompositorService.isUmbriel

            SettingsCard {
                width: parent.width
                tags: ["umbriel", "group", "tabs", "tab bar"]
                title: I18n.tr("Window tabs", "Umbriel settings card title, tabbed window groups")
                settingKey: "umbrielTabs"
                iconName: "tab"

                UmbrielChoiceRow {
                    values: ["titles", "indicator"]
                    tags: ["umbriel", "tabs", "titles", "indicator"]
                    settingKey: "umbrielTabStyle"
                    option: "appearance.tab_bar.style"
                    text: I18n.tr("Tab style", "Umbriel tab bar setting")
                    model: [I18n.tr("Titles", "Umbriel tab style, tabs show window titles"), I18n.tr("Indicator", "Umbriel tab style, thin bars without titles")]
                }

                UmbrielChoiceRow {
                    values: ["top", "bottom", "left", "right"]
                    tags: ["umbriel", "tabs", "position"]
                    settingKey: "umbrielTabPosition"
                    option: "appearance.tab_bar.position"
                    text: I18n.tr("Tab position", "Umbriel tab bar setting, which side of the window tabs sit on")
                    model: [I18n.tr("Top"), I18n.tr("Bottom"), I18n.tr("Left"), I18n.tr("Right")]
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "tabs", "single", "hide"]
                    settingKey: "umbrielTabHideWhenSingle"
                    option: "appearance.tab_bar.hide_when_single"
                    text: I18n.tr("Hide with one window", "Hyprland groupbar toggle, no tab bar when the group holds a single window")
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "tabs", "middle", "click", "close"]
                    settingKey: "umbrielTabMiddleClickClose"
                    option: "layout.tabs.middle_click_closes"
                    text: I18n.tr("Middle click closes", "Hyprland groupbar toggle, middle clicking a tab closes that window")
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isUmbriel && UmbrielService.options.supports("workspaces.back_and_forth") // search: CompositorService.isUmbriel

            SettingsCard {
                width: parent.width
                tags: ["umbriel", "behavior", "workspace", "resize", "focus"]
                title: I18n.tr("Behavior")
                settingKey: "umbrielBehavior"
                iconName: "tune"

                UmbrielToggleRow {
                    tags: ["umbriel", "workspace", "back", "forth", "previous", "toggle"]
                    settingKey: "umbrielWorkspaceBackAndForth"
                    option: "workspaces.back_and_forth"
                    text: I18n.tr("Workspace back and forth", "Hyprland option, switching to the current workspace goes to the previous one")
                    hint: I18n.tr("Switching to the current workspace returns to the previous one")
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "resize", "border", "edge", "mouse", "tiled"]
                    settingKey: "umbrielTiledEdgeResize"
                    option: "input.tiled_edge_resize"
                    text: I18n.tr("Resize on border")
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "focus", "activate", "urgent", "attention"]
                    settingKey: "umbrielFocusOnActivate"
                    option: "general.focus_on_activate"
                    text: I18n.tr("Focus windows that ask for attention", "Umbriel toggle, a window requesting activation takes focus")
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isUmbriel && UmbrielService.options.supports("animation.windows_drag.physics") // search: CompositorService.isUmbriel

            SettingsCard {
                width: parent.width
                tags: ["umbriel", "effects", "wobbly", "dim", "shadow", "opacity"]
                title: I18n.tr("Visual effects")
                settingKey: "umbrielEffects"
                iconName: "auto_awesome"

                UmbrielToggleRow {
                    tags: ["umbriel", "wobble", "wobbly", "windows", "drag", "jelly"]
                    settingKey: "umbrielWobble"
                    option: "animation.windows_drag.physics"
                    text: I18n.tr("Wobbly windows", "Hyprland toggle, windows flex while moving and resizing")
                }

                UmbrielSliderRow {
                    tags: ["umbriel", "wobble", "wobbly", "windows", "intensity"]
                    settingKey: "umbrielWobbleIntensity"
                    option: "animation.windows_drag.pointer_response"
                    shown: root.umbrielWobble
                    text: I18n.tr("Intensity")
                    factor: 10
                    decimals: 1
                    unit: ""
                    minimum: 0
                    maximum: 100
                }

                UmbrielSliderRow {
                    tags: ["umbriel", "wobble", "stiffness", "spring"]
                    settingKey: "umbrielWobbleStiffness"
                    option: "animation.windows_drag.stiffness"
                    shown: root.umbrielWobble
                    text: I18n.tr("Wobble stiffness", "Hyprland slider, higher values settle wobbly windows faster")
                    factor: 1
                    unit: ""
                    minimum: 1
                    maximum: 200
                }

                UmbrielSliderRow {
                    tags: ["umbriel", "wobble", "damping", "spring"]
                    settingKey: "umbrielWobbleDamping"
                    option: "animation.windows_drag.damping"
                    shown: root.umbrielWobble
                    text: I18n.tr("Wobble damping", "Hyprland slider, how quickly wobbly windows stop swinging")
                    factor: 10
                    decimals: 1
                    unit: ""
                    minimum: 10
                    maximum: 300
                }

                UmbrielSliderRow {
                    tags: ["umbriel", "dim", "unfocused", "inactive", "darken"]
                    settingKey: "umbrielDimUnfocused"
                    option: "animation.dim_unfocused.dim"
                    text: I18n.tr("Dim unfocused windows", "Umbriel slider, how much windows without focus are darkened")
                    minimum: 0
                    maximum: 100
                }

                UmbrielSliderRow {
                    tags: ["umbriel", "drag", "opacity", "transparent"]
                    settingKey: "umbrielDragOpacity"
                    option: "appearance.drag_opacity"
                    text: I18n.tr("Opacity while dragging", "Umbriel slider, opacity of a window being dragged")
                    minimum: 0
                    maximum: 100
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "shadow", "window"]
                    settingKey: "umbrielShadows"
                    option: "appearance.shadow.enabled"
                    text: I18n.tr("Window shadows", "Umbriel toggle, drop shadows around windows")
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isUmbriel && UmbrielService.options.supports("hot_corners.top_left.action") // search: CompositorService.isUmbriel

            SettingsCard {
                width: parent.width
                tags: ["umbriel", "hot corners", "screen", "edge", "overview"]
                title: I18n.tr("Hot corners")
                settingKey: "umbrielHotCorners"
                iconName: "select_all"

                UmbrielCornerRow {
                    tags: ["umbriel", "hot corner", "top", "left", "action", "overview"]
                    settingKey: "umbrielHotCornerTopLeft"
                    corner: "top_left"
                    text: I18n.tr("Top Left")
                }

                UmbrielCornerRow {
                    tags: ["umbriel", "hot corner", "top", "right", "action", "overview"]
                    settingKey: "umbrielHotCornerTopRight"
                    corner: "top_right"
                    text: I18n.tr("Top Right")
                }

                UmbrielCornerRow {
                    tags: ["umbriel", "hot corner", "bottom", "left", "action", "overview"]
                    settingKey: "umbrielHotCornerBottomLeft"
                    corner: "bottom_left"
                    text: I18n.tr("Bottom Left")
                }

                UmbrielCornerRow {
                    tags: ["umbriel", "hot corner", "bottom", "right", "action", "overview"]
                    settingKey: "umbrielHotCornerBottomRight"
                    corner: "bottom_right"
                    text: I18n.tr("Bottom Right")
                }

                SettingsSliderRow {
                    // Corners whose delay config.toml sets keep their own
                    readonly property var delayOptions: root.umbrielCorners.map(corner => "hot_corners." + corner + ".delay_ms")
                    readonly property var editable: delayOptions.filter(option => !UmbrielService.options.isLocked(option))
                    tags: ["umbriel", "hot corner", "delay", "time"]
                    settingKey: "umbrielHotCornerDelay"
                    visible: root.umbrielCorners.some(corner => UmbrielService.options.setting("hot_corners." + corner + ".enabled") === true) // search: true
                    resetStore: UmbrielService.options
                    resetKeys: delayOptions
                    enabled: editable.length > 0
                    text: I18n.tr("Open delay")
                    description: enabled ? "" : root.umbrielLockedText
                    value: UmbrielService.options.setting(editable[0] ?? delayOptions[0]) ?? 0
                    minimum: 0
                    maximum: 2000
                    step: 50
                    unit: "ms"
                    onSliderValueChanged: newValue => {
                        const values = {};
                        for (const option of editable)
                            values[option] = newValue;
                        UmbrielService.options.applyAll(values);
                    }
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isUmbriel && UmbrielService.options.supports("overview.zoom") // search: CompositorService.isUmbriel

            SettingsCard {
                width: parent.width
                tags: ["umbriel", "overview", "workspaces", "windows", "zoom"]
                title: I18n.tr("Overview")
                settingKey: "umbrielOverview"
                iconName: "overview_key"

                UmbrielSliderRow {
                    tags: ["umbriel", "overview", "zoom", "size", "workspace"]
                    settingKey: "umbrielOverviewZoom"
                    option: "overview.zoom"
                    text: I18n.tr("Zoom")
                    minimum: 10
                    maximum: 75
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "overview", "title"]
                    settingKey: "umbrielOverviewTitles"
                    option: "overview.titles"
                    text: I18n.tr("Show window titles", "Umbriel overview toggle")
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "overview", "close", "button"]
                    settingKey: "umbrielOverviewCloseButtons"
                    option: "overview.close_buttons"
                    text: I18n.tr("Show close buttons", "Umbriel overview toggle")
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "overview", "wallpaper", "workspace"]
                    settingKey: "umbrielOverviewWallpaper"
                    option: "overview.workspace_wallpaper"
                    text: I18n.tr("Wallpaper in workspace previews", "Umbriel overview toggle")
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "overview", "blur", "background"]
                    settingKey: "umbrielOverviewBlur"
                    option: "overview.background_blur"
                    text: I18n.tr("Blur on overview")
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "overview", "spread", "workspaces"]
                    settingKey: "umbrielSpreadAllWorkspaces"
                    option: "overview.spread.all_workspaces"
                    text: I18n.tr("Window spread shows all workspaces", "Umbriel toggle, the window spread is an overview of windows in one flat grid")
                }

                UmbrielToggleRow {
                    tags: ["umbriel", "overview", "spread", "displays", "monitors"]
                    settingKey: "umbrielSpreadAllOutputs"
                    option: "overview.spread.all_outputs"
                    text: I18n.tr("Window spread shows all displays", "Umbriel toggle, the window spread is an overview of windows in one flat grid")
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isUmbriel && UmbrielService.options.supports("appearance.title_bar.mode") // search: CompositorService.isUmbriel

            SettingsCard {
                id: titleBarCard
                readonly property string mode: UmbrielService.options.setting("appearance.title_bar.mode") ?? "off"

                width: parent.width
                tags: ["umbriel", "title bar", "decorations", "buttons"]
                title: I18n.tr("Title bars")
                settingKey: "umbrielTitleBars"
                iconName: "toolbar"

                UmbrielChoiceRow {
                    values: ["off", "negotiated", "on", "forced"]
                    tags: ["umbriel", "title bar", "decorations", "csd", "ssd"]
                    settingKey: "umbrielTitleBarMode"
                    option: "appearance.title_bar.mode"
                    text: I18n.tr("Title bars")
                    model: [I18n.tr("Off"), I18n.tr("On request", "Umbriel title bar mode"), I18n.tr("On"), I18n.tr("Always", "Umbriel title bar mode, also on apps that draw their own")]
                    hint: {
                        switch (titleBarCard.mode) {
                        case "negotiated":
                            return I18n.tr("Only on apps that ask for one", "Umbriel title bar mode description");
                        case "on":
                            return I18n.tr("On every app that does not draw its own", "Umbriel title bar mode description");
                        case "forced":
                            return I18n.tr("On every app, even ones that draw their own", "Umbriel title bar mode description");
                        default:
                            return "";
                        }
                    }
                }

                UmbrielChoiceRow {
                    values: ["left", "right"]
                    tags: ["umbriel", "title bar", "button", "position"]
                    settingKey: "umbrielTitleBarButtons"
                    option: "appearance.title_bar.button_position"
                    shown: titleBarCard.mode !== "off"
                    text: I18n.tr("Button position", "Umbriel title bar setting, side the window buttons sit on")
                    model: [I18n.tr("Left"), I18n.tr("Right")]
                }

                UmbrielChoiceRow {
                    values: ["left", "center", "right"]
                    tags: ["umbriel", "title bar", "title", "align"]
                    settingKey: "umbrielTitleBarAlign"
                    option: "appearance.title_bar.title_align"
                    shown: titleBarCard.mode !== "off"
                    text: I18n.tr("Alignment")
                    model: [I18n.tr("Left"), I18n.tr("Center"), I18n.tr("Right")]
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isNiri || CompositorService.isMango

            SettingsCard {
                width: parent.width
                tags: ["compositor", "toast"]
                title: I18n.tr("Notifications")
                settingKey: "compositorNotifications"
                iconName: "notifications"

                SettingsToggleRow {
                    tags: ["compositor", "toast", "reload"]
                    settingKey: "showConfigReloadToast"
                    text: I18n.tr("Show \"config reloaded\" toast")
                    checked: SessionData.showConfigReloadToast
                    onToggled: checked => SessionData.showConfigReloadToast = checked
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isHyprland

            SettingsCard {
                id: hyprTilingCard
                width: parent.width
                tags: ["hyprland", "layout", "tiling", "dwindle", "master", "scrolling", "monocle", "tile", "right tile", "vertical tile", "center tile", "deck", "general:layout"]
                title: I18n.tr("Tiling layout", "Hyprland settings card title")
                settingKey: "hyprlandTilingLayout"
                iconName: "view_quilt"

                readonly property var layoutIds: ["", "dwindle", "master", "scrolling", "monocle", "tile", "right_tile", "vertical_tile", "center_tile", "deck"]
                readonly property var layoutRows: [
                    {
                        offset: 0,
                        labels: [I18n.tr("Off"), I18n.tr("Dwindle", "Hyprland tiling layout name"), I18n.tr("Master", "Hyprland tiling layout name"), I18n.tr("Scrolling", "Hyprland tiling layout name")]
                    },
                    {
                        offset: 4,
                        labels: [I18n.tr("Monocle", "window tiling layout name in layout picker"), I18n.tr("Tiling", "window tiling layout name in layout picker"), I18n.tr("Right Tiling")]
                    },
                    {
                        offset: 7,
                        labels: [I18n.tr("Vertical Tiling"), I18n.tr("Center Tiling"), I18n.tr("Deck", "window tiling layout name in layout picker")]
                    }
                ]
                readonly property var masterSizeLayouts: ["master", "tile", "right_tile", "vertical_tile", "center_tile", "deck"]

                SettingsRow {
                    tags: ["hyprland", "layout", "tiling", "dwindle", "master", "scrolling", "monocle", "tile", "right tile", "vertical tile", "center tile", "deck"]
                    settingKey: "hyprlandTilingLayout"
                    title: I18n.tr("Layout")

                    body: Item {
                        width: parent.width
                        height: layoutGroups.implicitHeight

                        Column {
                            id: layoutGroups
                            width: parent.width
                            spacing: Theme.spacingS

                            Repeater {
                                model: hyprTilingCard.layoutRows

                                delegate: DButtonGroup {
                                    required property var modelData

                                    readonly property int selectedIndex: hyprTilingCard.layoutIds.indexOf(SettingsData.hyprlandTilingLayout)

                                    anchors.horizontalCenter: parent.horizontalCenter
                                    model: modelData.labels
                                    arrowKeysSelect: false
                                    selectionMode: "single"
                                    currentIndex: selectedIndex >= modelData.offset && selectedIndex < modelData.offset + model.length ? selectedIndex - modelData.offset : -1
                                    maximumWidth: parent.width
                                    onSelectionChanged: (index, selected) => {
                                        if (!selected)
                                            return;
                                        SettingsData.set("hyprlandTilingLayout", hyprTilingCard.layoutIds[modelData.offset + index]);
                                    }
                                }
                            }
                        }
                    }
                }

                SettingsToggleRow {
                    tags: ["hyprland", "dwindle", "preserve", "split"]
                    settingKey: "hyprlandDwindlePreserveSplit"
                    visible: SettingsData.hyprlandTilingLayout === "dwindle"
                    text: I18n.tr("Preserve split", "Hyprland dwindle layout toggle")
                    description: I18n.tr("Split direction stays fixed when the container resizes", "Hyprland preserve split toggle description")
                    checked: SettingsData.hyprlandDwindlePreserveSplit
                    onToggled: checked => SettingsData.set("hyprlandDwindlePreserveSplit", checked)
                }

                SettingsToggleRow {
                    tags: ["hyprland", "dwindle", "smart", "split", "cursor"]
                    settingKey: "hyprlandDwindleSmartSplit"
                    visible: SettingsData.hyprlandTilingLayout === "dwindle"
                    text: I18n.tr("Smart split", "Hyprland dwindle layout toggle")
                    description: I18n.tr("Split direction follows the cursor position in the window", "Hyprland smart split toggle description")
                    checked: SettingsData.hyprlandDwindleSmartSplit
                    onToggled: checked => SettingsData.set("hyprlandDwindleSmartSplit", checked)
                }

                SettingsButtonGroupRow {
                    tags: ["hyprland", "dwindle", "force", "split", "direction"]
                    settingKey: "hyprlandDwindleForceSplit"
                    visible: SettingsData.hyprlandTilingLayout === "dwindle"
                    text: I18n.tr("Force split", "Hyprland dwindle layout dropdown, which side new windows split to")
                    model: [I18n.tr("Follow mouse", "Hyprland force split option, the split side follows the pointer"), I18n.tr("Left"), I18n.tr("Right")]
                    currentIndex: SettingsData.hyprlandDwindleForceSplit
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        SettingsData.set("hyprlandDwindleForceSplit", index);
                    }
                }

                SettingsDropdownRow {
                    readonly property var ids: ["left", "right", "top", "bottom", "center"]
                    tags: ["hyprland", "master", "orientation", "position"]
                    settingKey: "hyprlandMasterOrientation"
                    visible: SettingsData.hyprlandTilingLayout === "master"
                    text: I18n.tr("Master position", "Hyprland master layout dropdown, where the master window sits")
                    options: [I18n.tr("Left"), I18n.tr("Right"), I18n.tr("Top"), I18n.tr("Bottom"), I18n.tr("Center")]
                    currentValue: options[Math.max(0, ids.indexOf(SettingsData.hyprlandMasterOrientation))]
                    onValueChanged: value => SettingsData.set("hyprlandMasterOrientation", ids[Math.max(0, options.indexOf(value))])
                }

                SettingsButtonGroupRow {
                    readonly property var ids: ["slave", "master", "inherit"]
                    tags: ["hyprland", "master", "new", "window", "status", "slave"]
                    settingKey: "hyprlandMasterNewStatus"
                    visible: SettingsData.hyprlandTilingLayout === "master"
                    text: I18n.tr("New windows", "Hyprland master layout dropdown, where new windows go")
                    model: [I18n.tr("Stack", "Hyprland master layout option, new windows join the stack"), I18n.tr("Master", "Hyprland tiling layout name"), I18n.tr("Inherit")]
                    currentIndex: Math.max(0, ids.indexOf(SettingsData.hyprlandMasterNewStatus))
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        SettingsData.set("hyprlandMasterNewStatus", ids[index]);
                    }
                }

                SettingsToggleRow {
                    tags: ["hyprland", "master", "new", "top", "stack"]
                    settingKey: "hyprlandMasterNewOnTop"
                    visible: SettingsData.hyprlandTilingLayout === "master"
                    text: I18n.tr("New windows on top of the stack", "Hyprland master layout toggle")
                    checked: SettingsData.hyprlandMasterNewOnTop
                    onToggled: checked => SettingsData.set("hyprlandMasterNewOnTop", checked)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "master", "tile", "size", "mfact", "ratio"]
                    settingKey: "hyprlandMasterSize"
                    visible: hyprTilingCard.masterSizeLayouts.includes(SettingsData.hyprlandTilingLayout)
                    text: I18n.tr("Master size", "Hyprland master layout slider, share of the screen the master window takes")
                    value: SettingsData.hyprlandMasterSize
                    minimum: 10
                    maximum: 90
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandMasterSize", newValue)
                }

                SettingsButtonGroupRow {
                    readonly property var ids: ["right", "left", "down", "up"]
                    tags: ["hyprland", "scrolling", "direction"]
                    settingKey: "hyprlandScrollingDirection"
                    visible: SettingsData.hyprlandTilingLayout === "scrolling"
                    text: I18n.tr("Direction")
                    model: [I18n.tr("Right"), I18n.tr("Left"), I18n.tr("Down", "Hyprland scrolling layout direction", true), I18n.tr("Up", "Hyprland scrolling layout direction", true)]
                    currentIndex: Math.max(0, ids.indexOf(SettingsData.hyprlandScrollingDirection))
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        SettingsData.set("hyprlandScrollingDirection", ids[index]);
                    }
                }

                SettingsSliderRow {
                    tags: ["hyprland", "scrolling", "column", "width"]
                    settingKey: "hyprlandScrollingColumnWidth"
                    visible: SettingsData.hyprlandTilingLayout === "scrolling"
                    text: I18n.tr("Column Width")
                    value: SettingsData.hyprlandScrollingColumnWidth
                    minimum: 10
                    maximum: 100
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandScrollingColumnWidth", newValue)
                }

                SettingsToggleRow {
                    tags: ["hyprland", "scrolling", "fullscreen", "single", "column"]
                    settingKey: "hyprlandScrollingFullscreenOneColumn"
                    visible: SettingsData.hyprlandTilingLayout === "scrolling"
                    text: I18n.tr("Fullscreen single column", "Hyprland scrolling layout toggle, a lone column fills the screen")
                    checked: SettingsData.hyprlandScrollingFullscreenOneColumn
                    onToggled: checked => SettingsData.set("hyprlandScrollingFullscreenOneColumn", checked)
                }

                SettingsDropdownRow {
                    tags: ["hyprland", "scrolling", "follow", "focus", "scroll", "click", "follow_focus"]
                    settingKey: "hyprlandScrollingFollowFocus"
                    visible: SettingsData.hyprlandTilingLayout === "scrolling"
                    text: I18n.tr("Follow focus")
                    options: {
                        const modes = [I18n.tr("Off"), I18n.tr("On")];
                        if (HyprlandService.hyprIntModes())
                            modes.push(I18n.tr("Not on click", "Hyprland scrolling follow focus option, focus scrolls the view but clicking a window does not"));
                        return modes;
                    }
                    currentValue: options[Math.min(SettingsData.hyprlandScrollingFollowFocus, options.length - 1)] ?? ""
                    onValueChanged: value => {
                        const index = options.indexOf(value);
                        if (index < 0)
                            return;
                        SettingsData.set("hyprlandScrollingFollowFocus", index);
                    }
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isHyprland

            SettingsCard {
                width: parent.width
                tags: ["hyprland", "layout", "gaps", "radius", "window", "border", "rounding"]
                title: I18n.tr("Layout overrides")
                settingKey: "hyprlandLayout"
                iconName: "crop_square"

                SettingsButtonGroupRow {
                    tags: ["hyprland", "gaps", "override", "inner", "outer", "unmanaged"]
                    settingKey: "hyprlandLayoutGapsMode"
                    resetKeys: ["hyprlandLayoutGapsOverride"]
                    text: I18n.tr("Gaps")
                    model: [I18n.tr("Auto"), I18n.tr("Custom"), I18n.tr("Off")]
                    currentIndex: {
                        if (SettingsData.hyprlandLayoutGapsOverride === -2)
                            return 2;
                        return SettingsData.hyprlandLayoutGapsOverride >= 0 ? 1 : 0;
                    }
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        switch (index) {
                        case 1:
                            SettingsData.set("hyprlandLayoutGapsOverride", Math.max(4, (SettingsData.getPrimaryBarConfig()?.spacing ?? 4)));
                            return;
                        case 2:
                            SettingsData.set("hyprlandLayoutGapsOverride", -2);
                            return;
                        default:
                            SettingsData.set("hyprlandLayoutGapsOverride", -1);
                        }
                    }
                }

                SettingsSliderRow {
                    tags: ["hyprland", "gaps", "override", "inner", "gaps_in"]
                    settingKey: "hyprlandLayoutGapsOverride"
                    resetKeys: []
                    text: I18n.tr("Inner gaps")
                    visible: SettingsData.hyprlandLayoutGapsOverride >= 0
                    value: Math.max(0, SettingsData.hyprlandLayoutGapsOverride)
                    minimum: 0
                    maximum: 50
                    unit: "px"
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandLayoutGapsOverride", newValue)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "gaps", "override", "outer", "edge", "gaps_out"]
                    settingKey: "hyprlandLayoutGapsOutOverride"
                    text: I18n.tr("Outer gaps")
                    visible: SettingsData.hyprlandLayoutGapsOverride >= 0
                    value: SettingsData.hyprlandLayoutGapsOutOverride >= 0 ? SettingsData.hyprlandLayoutGapsOutOverride : Math.max(0, SettingsData.hyprlandLayoutGapsOverride)
                    minimum: 0
                    maximum: 50
                    unit: "px"
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandLayoutGapsOutOverride", newValue)
                }

                SettingsControlledBy {
                    target: "surfaces"
                    parentModal: root.parentModal
                    section: "windowRadius"
                    settingLabel: I18n.tr("Window radius")
                    reason: Math.round(Theme.windowRadius) + "px"
                }

                SettingsToggleSliderRow {
                    tags: ["hyprland", "border", "override", "border_size"]
                    settingKey: "hyprlandLayoutBorderSizeEnabled"
                    text: I18n.tr("Override border size")
                    sliderText: I18n.tr("Size")
                    checked: SettingsData.hyprlandLayoutBorderSize >= 0
                    value: Math.max(0, SettingsData.hyprlandLayoutBorderSize)
                    minimum: 0
                    maximum: 10
                    unit: "px"
                    onToggled: checked => SettingsData.set("hyprlandLayoutBorderSize", checked ? 2 : -1)
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandLayoutBorderSize", newValue)
                }

                SettingsToggleSliderRow {
                    tags: ["hyprland", "resize", "border", "mouse", "drag", "grab", "area", "extend_border_grab_area"]
                    settingKey: "hyprlandResizeOnBorder"
                    valueKeys: ["hyprlandBorderGrabArea"]
                    text: I18n.tr("Resize on border")
                    sliderText: I18n.tr("Size")
                    checked: SettingsData.hyprlandResizeOnBorder
                    value: SettingsData.hyprlandBorderGrabArea
                    minimum: 0
                    maximum: 100
                    unit: "px"
                    onToggled: checked => SettingsData.set("hyprlandResizeOnBorder", checked)
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandBorderGrabArea", newValue)
                }

                SettingsToggleRow {
                    tags: ["hyprland", "drag", "float", "center", "cursor", "mouse", "drag_center_window"]
                    settingKey: "hyprlandDragCenterWindow"
                    visible: HyprlandService.hyprSupports("binds:drag_center_window")
                    text: I18n.tr("Center dragged windows", "Hyprland toggle, a tiled or fullscreen window dragged loose centers on the cursor")
                    description: I18n.tr("A tiled or fullscreen window dragged into floating centers on the cursor")
                    checked: SettingsData.hyprlandDragCenterWindow
                    onToggled: checked => SettingsData.set("hyprlandDragCenterWindow", checked)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "opacity", "transparency", "window"]
                    settingKey: "hyprlandWindowOpacity"
                    text: I18n.tr("Window opacity", "Hyprland opacity applied to app windows")
                    value: SettingsData.hyprlandWindowOpacity
                    minimum: 10
                    maximum: 100
                    unit: "%"
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandWindowOpacity", newValue)
                }

                SettingsToggleRow {
                    visible: CompositorService.isHyprland
                    tags: ["hyprland", "xray", "blur", "background-effect", "performance"]
                    settingKey: "hyprlandLayoutXrayEnabled"
                    text: I18n.tr("Xray blur")
                    description: I18n.tr("Blurred surfaces show the wallpaper, not the windows beneath")
                    checked: HyprlandService.layoutXrayEnabled
                    onToggled: checked => HyprlandService.setLayoutXray(checked)
                }

                SettingsToggleRow {
                    visible: CompositorService.isHyprland && !(SettingsData.connectedFrameModeActive && SettingsData.frameCoversEveryScreen() && !SettingsData.dotBarConfig?.enabled)
                    disabledReason: HyprlandService.layoutXrayEnabled ? SettingsReason.disabledBy(I18n.tr("Xray blur")) : ""
                    tags: ["hyprland", "xray", "bar", "frame", "performance"]
                    settingKey: "hyprlandLayoutBarXrayEnabled"
                    text: SettingsData.frameEnabled && !SettingsData.connectedFrameModeActive ? I18n.tr("Frame xray") : I18n.tr("Bar xray")
                    description: I18n.tr("Blur against the wallpaper even with xray off")
                    checked: HyprlandService.layoutBarXrayEnabled
                    onToggled: checked => HyprlandService.setLayoutBarXray(checked)
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isHyprland && (HyprlandService.hyprSupports("decoration:blur:variant") || HyprlandService.hyprSupports("decoration:blur:proportional") || HyprlandService.hyprSupports("decoration:glow:enabled") || HyprlandService.hyprSupports("decoration:wobble:enabled") || HyprlandService.hyprSupports("decoration:motion_blur:enabled"))

            SettingsCard {
                id: hyprEffectsCard
                width: parent.width
                tags: ["hyprland", "effects", "blur", "glow", "wobble", "motion", "decoration"]
                title: I18n.tr("Visual effects")
                settingKey: "hyprlandEffects"
                iconName: "auto_awesome"

                readonly property var blurVariantIds: ["kawase", "frost", "ripple", "drops", "water", "fluid_jar", "prism", "heat_shimmer", "acrylic", "aurora", "haze"]

                SettingsDropdownRow {
                    tags: ["hyprland", "blur", "variant", "style", "acrylic", "aurora", "frost", "glass"]
                    settingKey: "hyprlandBlurVariant"
                    visible: HyprlandService.hyprSupports("decoration:blur:variant")
                    text: I18n.tr("Blur")
                    description: I18n.tr("Styles outside of Default use more GPU", "Hyprland blur variant dropdown description")
                    options: [I18n.tr("Default"), I18n.tr("Frost", "Hyprland blur variant"), I18n.tr("Ripple", "Hyprland blur variant"), I18n.tr("Drops", "Hyprland blur variant"), I18n.tr("Water", "Hyprland blur variant"), I18n.tr("Fluid jar", "Hyprland blur variant"), I18n.tr("Prism", "Hyprland blur variant"), I18n.tr("Heat shimmer", "Hyprland blur variant"), I18n.tr("Acrylic", "Hyprland blur variant"), I18n.tr("Aurora", "Hyprland blur variant"), I18n.tr("Haze", "Hyprland blur variant")]
                    currentValue: options[Math.max(0, hyprEffectsCard.blurVariantIds.indexOf(SettingsData.hyprlandBlurVariant))]
                    onValueChanged: value => SettingsData.set("hyprlandBlurVariant", hyprEffectsCard.blurVariantIds[Math.max(0, options.indexOf(value))])
                }

                SettingsToggleRow {
                    tags: ["hyprland", "blur", "proportional", "opacity", "transparency"]
                    settingKey: "hyprlandBlurProportional"
                    visible: HyprlandService.hyprSupports("decoration:blur:proportional")
                    text: I18n.tr("Blur follows opacity", "Hyprland toggle, blur strength scales with how opaque each pixel is")
                    description: I18n.tr("More transparent areas get less blur")
                    checked: SettingsData.hyprlandBlurProportional
                    onToggled: checked => SettingsData.set("hyprlandBlurProportional", checked)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "blur", "drops", "speed", "animation"]
                    settingKey: "hyprlandBlurDropsSpeed"
                    visible: SettingsData.hyprlandBlurVariant === "drops" && HyprlandService.hyprSupports("decoration:blur:drops:speed")
                    text: I18n.tr("Speed")
                    description: I18n.tr("0 stops the animation and saves GPU", "Hyprland animated blur speed slider description")
                    value: SettingsData.hyprlandBlurDropsSpeed
                    minimum: 0
                    maximum: 10
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandBlurDropsSpeed", newValue)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "blur", "heat", "shimmer", "speed", "animation"]
                    settingKey: "hyprlandBlurHeatShimmerSpeed"
                    visible: SettingsData.hyprlandBlurVariant === "heat_shimmer" && HyprlandService.hyprSupports("decoration:blur:heat_shimmer:speed")
                    text: I18n.tr("Speed")
                    description: I18n.tr("0 stops the animation and saves GPU", "Hyprland animated blur speed slider description")
                    value: SettingsData.hyprlandBlurHeatShimmerSpeed
                    minimum: 0
                    maximum: 10
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandBlurHeatShimmerSpeed", newValue)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "blur", "ripple", "strength", "refraction"]
                    settingKey: "hyprlandBlurRippleStrength"
                    visible: SettingsData.hyprlandBlurVariant === "ripple" && HyprlandService.hyprSupports("decoration:blur:variant")
                    text: I18n.tr("Refraction", "Hyprland blur slider, how far ripple or water waves bend the backdrop")
                    value: SettingsData.hyprlandBlurRippleStrength
                    minimum: 0
                    maximum: 32
                    unit: "px"
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandBlurRippleStrength", newValue)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "blur", "water", "strength", "refraction"]
                    settingKey: "hyprlandBlurWaterStrength"
                    visible: SettingsData.hyprlandBlurVariant === "water" && HyprlandService.hyprSupports("decoration:blur:variant")
                    text: I18n.tr("Refraction", "Hyprland blur slider, how far ripple or water waves bend the backdrop")
                    value: SettingsData.hyprlandBlurWaterStrength
                    minimum: 0
                    maximum: 32
                    unit: "px"
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandBlurWaterStrength", newValue)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "blur", "acrylic", "clarity"]
                    settingKey: "hyprlandBlurAcrylicClarity"
                    visible: SettingsData.hyprlandBlurVariant === "acrylic" && HyprlandService.hyprSupports("decoration:blur:variant")
                    text: I18n.tr("Clarity", "Hyprland acrylic blur slider, how much sharp backdrop shows through")
                    value: SettingsData.hyprlandBlurAcrylicClarity
                    minimum: 0
                    maximum: 100
                    unit: "%"
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandBlurAcrylicClarity", newValue)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "blur", "aurora", "intensity"]
                    settingKey: "hyprlandBlurAuroraIntensity"
                    visible: SettingsData.hyprlandBlurVariant === "aurora" && HyprlandService.hyprSupports("decoration:blur:variant")
                    text: I18n.tr("Intensity")
                    value: SettingsData.hyprlandBlurAuroraIntensity
                    minimum: 0
                    maximum: 100
                    unit: "%"
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandBlurAuroraIntensity", newValue)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "blur", "aurora", "speed", "animation"]
                    settingKey: "hyprlandBlurAuroraSpeed"
                    visible: SettingsData.hyprlandBlurVariant === "aurora" && HyprlandService.hyprSupports("decoration:blur:variant")
                    text: I18n.tr("Speed")
                    value: SettingsData.hyprlandBlurAuroraSpeed
                    minimum: 0
                    maximum: 10
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandBlurAuroraSpeed", newValue)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "blur", "haze", "intensity", "sheen"]
                    settingKey: "hyprlandBlurHazeIntensity"
                    visible: SettingsData.hyprlandBlurVariant === "haze" && HyprlandService.hyprSupports("decoration:blur:variant")
                    text: I18n.tr("Intensity")
                    value: SettingsData.hyprlandBlurHazeIntensity
                    minimum: 0
                    maximum: 100
                    unit: "%"
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandBlurHazeIntensity", newValue)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "blur", "haze", "iridescence", "color"]
                    settingKey: "hyprlandBlurHazeIridescence"
                    visible: SettingsData.hyprlandBlurVariant === "haze" && HyprlandService.hyprSupports("decoration:blur:variant")
                    text: I18n.tr("Iridescence", "Hyprland haze blur slider, strength of the pearlescent color shift")
                    value: SettingsData.hyprlandBlurHazeIridescence
                    minimum: 0
                    maximum: 100
                    unit: "%"
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandBlurHazeIridescence", newValue)
                }

                SettingsToggleSliderRow {
                    tags: ["hyprland", "glow", "inner", "range"]
                    settingKey: "hyprlandGlowEnabled"
                    valueKeys: ["hyprlandGlowRange"]
                    visible: HyprlandService.hyprSupports("decoration:glow:enabled")
                    text: I18n.tr("Glow", "Hyprland toggle, inner glow along window edges in the theme color")
                    sliderText: I18n.tr("Size")
                    checked: SettingsData.hyprlandGlowEnabled
                    value: SettingsData.hyprlandGlowRange
                    minimum: 1
                    maximum: 50
                    unit: "px"
                    onToggled: checked => SettingsData.set("hyprlandGlowEnabled", checked)
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandGlowRange", newValue)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "glow", "falloff", "render_power"]
                    settingKey: "hyprlandGlowRenderPower"
                    visible: SettingsData.hyprlandGlowEnabled && HyprlandService.hyprSupports("decoration:glow:enabled")
                    text: I18n.tr("Glow falloff", "Hyprland slider, higher values fade the glow faster")
                    value: SettingsData.hyprlandGlowRenderPower
                    minimum: 1
                    maximum: 4
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandGlowRenderPower", newValue)
                }

                SettingsToggleSliderRow {
                    tags: ["hyprland", "wobble", "wobbly", "windows", "intensity"]
                    settingKey: "hyprlandWobbleEnabled"
                    valueKeys: ["hyprlandWobbleIntensity"]
                    visible: HyprlandService.hyprSupports("decoration:wobble:enabled")
                    text: I18n.tr("Wobbly windows", "Hyprland toggle, windows flex while moving and resizing")
                    sliderText: I18n.tr("Intensity")
                    checked: SettingsData.hyprlandWobbleEnabled
                    value: SettingsData.hyprlandWobbleIntensity
                    minimum: 0
                    maximum: 200
                    unit: "%"
                    onToggled: checked => SettingsData.set("hyprlandWobbleEnabled", checked)
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandWobbleIntensity", newValue)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "wobble", "stiffness", "spring"]
                    settingKey: "hyprlandWobbleStiffness"
                    visible: SettingsData.hyprlandWobbleEnabled && HyprlandService.hyprSupports("decoration:wobble:enabled")
                    text: I18n.tr("Wobble stiffness", "Hyprland slider, higher values settle wobbly windows faster")
                    value: SettingsData.hyprlandWobbleStiffness
                    minimum: 10
                    maximum: 1000
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandWobbleStiffness", newValue)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "wobble", "damping", "spring"]
                    settingKey: "hyprlandWobbleDamping"
                    visible: SettingsData.hyprlandWobbleEnabled && HyprlandService.hyprSupports("decoration:wobble:damping")
                    text: I18n.tr("Wobble damping", "Hyprland slider, how quickly wobbly windows stop swinging")
                    value: SettingsData.hyprlandWobbleDamping
                    minimum: 0
                    maximum: 1000
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandWobbleDamping", newValue)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "wobble", "mass", "inertia", "weight"]
                    settingKey: "hyprlandWobbleMass"
                    visible: SettingsData.hyprlandWobbleEnabled && HyprlandService.hyprSupports("decoration:wobble:mass")
                    text: I18n.tr("Wobble mass", "Hyprland slider, inertia of the wobble spring")
                    value: SettingsData.hyprlandWobbleMass
                    minimum: 25
                    maximum: 300
                    step: 5
                    decimals: 2
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandWobbleMass", newValue)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "wobble", "mesh", "vertices", "detail"]
                    settingKey: "hyprlandWobbleMesh"
                    visible: SettingsData.hyprlandWobbleEnabled && HyprlandService.hyprSupports("decoration:wobble:mesh")
                    text: I18n.tr("Wobble mesh", "Hyprland slider, mesh vertices per window edge")
                    description: I18n.tr("Higher values flex more smoothly and cost more GPU", "Hyprland wobble mesh description")
                    value: SettingsData.hyprlandWobbleMesh
                    minimum: 2
                    maximum: 32
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandWobbleMesh", newValue)
                }

                SettingsToggleSliderRow {
                    tags: ["hyprland", "motion", "blur", "samples", "move", "resize"]
                    settingKey: "hyprlandMotionBlurEnabled"
                    valueKeys: ["hyprlandMotionBlurSamples"]
                    visible: HyprlandService.hyprSupports("decoration:motion_blur:enabled")
                    text: I18n.tr("Motion blur", "Hyprland toggle, blur windows while they move or resize")
                    sliderText: I18n.tr("Amount")
                    description: I18n.tr("More samples look smoother and cost more GPU", "Hyprland motion blur sample count description")
                    checked: SettingsData.hyprlandMotionBlurEnabled
                    value: SettingsData.hyprlandMotionBlurSamples
                    minimum: 1
                    maximum: 64
                    onToggled: checked => SettingsData.set("hyprlandMotionBlurEnabled", checked)
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandMotionBlurSamples", newValue)
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isHyprland

            SettingsCard {
                width: parent.width
                tags: ["hyprland", "group", "groupbar", "tabs"]
                title: I18n.tr("Window groups", "Hyprland settings card title, tabbed window groups")
                settingKey: "hyprlandGroupbar"
                iconName: "tab"

                SettingsToggleRow {
                    tags: ["hyprland", "groupbar", "blur"]
                    settingKey: "hyprlandGroupbarBlur"
                    text: I18n.tr("Background blur")
                    checked: SettingsData.hyprlandGroupbarBlur
                    onToggled: checked => SettingsData.set("hyprlandGroupbarBlur", checked)
                }

                SettingsSliderRow {
                    tags: ["hyprland", "groupbar", "text", "padding", "text_padding"]
                    settingKey: "hyprlandGroupbarTextPadding"
                    text: I18n.tr("Title padding", "Hyprland groupbar slider, horizontal padding around tab titles")
                    value: SettingsData.hyprlandGroupbarTextPadding
                    minimum: 0
                    maximum: 22
                    unit: "px"
                    onSliderValueChanged: newValue => SettingsData.set("hyprlandGroupbarTextPadding", newValue)
                }

                SettingsToggleRow {
                    tags: ["hyprland", "groupbar", "middle", "click", "close"]
                    settingKey: "hyprlandGroupbarMiddleClickClose"
                    text: I18n.tr("Middle click closes", "Hyprland groupbar toggle, middle clicking a tab closes that window")
                    checked: SettingsData.hyprlandGroupbarMiddleClickClose
                    onToggled: checked => SettingsData.set("hyprlandGroupbarMiddleClickClose", checked)
                }

                SettingsToggleRow {
                    tags: ["hyprland", "groupbar", "single", "hide", "disable_when_only"]
                    settingKey: "hyprlandGroupbarDisableWhenOnly"
                    visible: HyprlandService.hyprSupports("group:groupbar:disable_when_only")
                    text: I18n.tr("Hide with one window", "Hyprland groupbar toggle, no tab bar when the group holds a single window")
                    checked: SettingsData.hyprlandGroupbarDisableWhenOnly
                    onToggled: checked => SettingsData.set("hyprlandGroupbarDisableWhenOnly", checked)
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isHyprland && (HyprlandService.hyprSupports("binds:workspace_back_and_forth") || HyprlandService.hyprSupports("misc:exit_window_retains_fullscreen") || HyprlandService.hyprSupports("misc:bell_sound"))

            SettingsCard {
                width: parent.width
                tags: ["hyprland", "behavior", "workspace", "fullscreen", "bell", "binds", "misc"]
                title: I18n.tr("Behavior")
                settingKey: "hyprlandBehavior"
                iconName: "tune"

                SettingsDropdownRow {
                    tags: ["hyprland", "workspace", "back", "forth", "previous", "toggle", "workspace_back_and_forth"]
                    settingKey: "hyprlandWorkspaceBackAndForth"
                    visible: HyprlandService.hyprSupports("binds:workspace_back_and_forth")
                    text: I18n.tr("Workspace back and forth", "Hyprland option, switching to the current workspace goes to the previous one")
                    description: I18n.tr("Switching to the current workspace returns to the previous one")
                    options: HyprlandService.hyprIntModes() ? [I18n.tr("Off"), I18n.tr("All displays"), I18n.tr("Per display", "Hyprland workspace back and forth option, each display remembers its own previous workspace")] : [I18n.tr("Off"), I18n.tr("On")]
                    currentValue: options[Math.min(SettingsData.hyprlandWorkspaceBackAndForth, options.length - 1)] ?? ""
                    onValueChanged: value => {
                        const index = options.indexOf(value);
                        if (index < 0)
                            return;
                        SettingsData.set("hyprlandWorkspaceBackAndForth", index);
                    }
                }

                SettingsDropdownRow {
                    tags: ["hyprland", "fullscreen", "close", "exit", "retain", "group", "exit_window_retains_fullscreen"]
                    settingKey: "hyprlandExitWindowRetainsFullscreen"
                    visible: HyprlandService.hyprSupports("misc:exit_window_retains_fullscreen")
                    text: I18n.tr("Keep fullscreen on close", "Hyprland option, closing a fullscreen window makes the next focused window fullscreen")
                    options: HyprlandService.hyprIntModes() ? [I18n.tr("Off"), I18n.tr("On"), I18n.tr("Only in groups", "Hyprland keep fullscreen on close option, only inside tabbed window groups"), I18n.tr("Only outside groups", "Hyprland keep fullscreen on close option, only for windows not in a tabbed group")] : [I18n.tr("Off"), I18n.tr("On")]
                    currentValue: options[Math.min(SettingsData.hyprlandExitWindowRetainsFullscreen, options.length - 1)] ?? ""
                    onValueChanged: value => {
                        const index = options.indexOf(value);
                        if (index < 0)
                            return;
                        SettingsData.set("hyprlandExitWindowRetainsFullscreen", index);
                    }
                }

                SettingsToggleRow {
                    tags: ["hyprland", "bell", "sound", "beep", "mute", "bell_sound"]
                    settingKey: "hyprlandBellSound"
                    visible: HyprlandService.hyprSupports("misc:bell_sound")
                    text: I18n.tr("System bell", "Hyprland toggle, play a sound when an app rings the terminal bell")
                    checked: SettingsData.hyprlandBellSound !== "" && SettingsData.hyprlandBellSound !== "none"
                    onToggled: checked => SettingsData.set("hyprlandBellSound", checked ? "default" : "")
                }
            }
        }

        SettingsDeferred {
            when: CompositorService.isMango

            SettingsCard {
                width: parent.width
                tags: ["mangowc", "mango", "dwl", "layout", "gaps", "radius", "window", "border"]
                title: I18n.tr("Layout overrides")
                settingKey: "mangoLayout"
                iconName: "crop_square"

                SettingsButtonGroupRow {
                    tags: ["mangowc", "mango", "gaps", "override", "inner", "outer", "unmanaged"]
                    settingKey: "mangoLayoutGapsMode"
                    resetKeys: ["mangoLayoutGapsOverride"]
                    text: I18n.tr("Gaps")
                    description: I18n.tr("Auto follows bar spacing, Off keeps your %1 config").arg("MangoWC")
                    model: [I18n.tr("Auto"), I18n.tr("Custom"), I18n.tr("Off")]
                    currentIndex: {
                        if (SettingsData.mangoLayoutGapsOverride === -2)
                            return 2;
                        return SettingsData.mangoLayoutGapsOverride >= 0 ? 1 : 0;
                    }
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        switch (index) {
                        case 1:
                            SettingsData.set("mangoLayoutGapsOverride", Math.max(4, (SettingsData.getPrimaryBarConfig()?.spacing ?? 4)));
                            return;
                        case 2:
                            SettingsData.set("mangoLayoutGapsOverride", -2);
                            return;
                        default:
                            SettingsData.set("mangoLayoutGapsOverride", -1);
                        }
                    }
                }

                SettingsSliderRow {
                    tags: ["mangowc", "mango", "gaps", "override", "inner", "gap_inner_horizontal", "gap_inner_vertical", "gappih", "gappiv"]
                    settingKey: "mangoLayoutGapsOverride"
                    resetKeys: []
                    text: I18n.tr("Inner gaps")
                    visible: SettingsData.mangoLayoutGapsOverride >= 0
                    value: Math.max(0, SettingsData.mangoLayoutGapsOverride)
                    minimum: 0
                    maximum: 50
                    unit: "px"
                    onSliderValueChanged: newValue => SettingsData.set("mangoLayoutGapsOverride", newValue)
                }

                SettingsSliderRow {
                    tags: ["mangowc", "mango", "gaps", "override", "outer", "edge", "gap_outer_horizontal", "gap_outer_vertical", "gappoh", "gappov"]
                    settingKey: "mangoLayoutGapsOutOverride"
                    text: I18n.tr("Outer gaps")
                    visible: SettingsData.mangoLayoutGapsOverride >= 0
                    value: SettingsData.mangoLayoutGapsOutOverride >= 0 ? SettingsData.mangoLayoutGapsOutOverride : Math.max(0, SettingsData.mangoLayoutGapsOverride)
                    minimum: 0
                    maximum: 50
                    unit: "px"
                    onSliderValueChanged: newValue => SettingsData.set("mangoLayoutGapsOutOverride", newValue)
                }

                SettingsControlledBy {
                    target: "surfaces"
                    parentModal: root.parentModal
                    section: "windowRadius"
                    settingLabel: I18n.tr("Window radius")
                    reason: Math.round(Theme.windowRadius) + "px"
                }

                SettingsToggleSliderRow {
                    tags: ["mangowc", "mango", "border", "override", "border_px", "borderpx"]
                    settingKey: "mangoLayoutBorderSizeEnabled"
                    text: I18n.tr("Override border size")
                    sliderText: I18n.tr("Size")
                    checked: SettingsData.mangoLayoutBorderSize >= 0
                    value: Math.max(0, SettingsData.mangoLayoutBorderSize)
                    minimum: 0
                    maximum: 10
                    unit: "px"
                    onToggled: checked => SettingsData.set("mangoLayoutBorderSize", checked ? 2 : -1)
                    onSliderValueChanged: newValue => SettingsData.set("mangoLayoutBorderSize", newValue)
                }
            }
        }
    }
}
