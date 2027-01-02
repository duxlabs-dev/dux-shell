import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: dankBarTab

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    property var parentModal: null
    BarSelectionState {
        id: bar
    }

    readonly property string appearancePage: I18n.tr("Appearance", "settings page and section title for visual options")
    readonly property bool selectedIslandEnabled: bar.selectedBarIsIsland && (bar.selectedBarConfig?.enabled ?? false)
    readonly property bool clickThroughActive: SettingsData.barClicksThrough(bar.selectedBarConfig)
    readonly property string clickThroughReason: clickThroughActive ? SettingsReason.disabledBy(I18n.tr("Click through")) : ""
    readonly property string manuallyHiddenReason: bar.selectedBarIsIsland || (bar.selectedBarConfig?.visible ?? true) ? "" : SettingsReason.requires(I18n.tr("Manual show/hide"))
    readonly property bool onOverlayLayer: SettingsData.barLayer(bar.selectedBarConfig) === WlrLayer.Overlay
    // A bar that hides itself keeps a 1px strip at the display edge, which still takes scroll input under Click through
    readonly property bool edgeStripKept: (bar.selectedBarConfig?.autoHide ?? false) || (CompositorService.isNiri && onOverlayLayer && (bar.selectedBarConfig?.hideOnFullscreen ?? false))
    readonly property string layerEnvReason: {
        const name = SettingsData.barLayerEnv(bar.selectedBarConfig);
        return LayerShell.fromEnv(name, null) !== null ? SettingsReason.disabledBy(name) : "";
    }
    readonly property string launcherLayerReason: {
        const name = "DMS_MODAL_LAYER";
        const forced = LayerShell.fromEnv(name, null);
        if (forced !== null)
            return forced === WlrLayer.Overlay ? SettingsReason.disabledBy(name) : "";
        return SettingsData.launcherUseOverlayLayer ? SettingsReason.disabledBy(SettingsReason.path(I18n.tr("Launcher"), I18n.tr("Use overlay layer"))) : "";
    }
    readonly property bool selectedIslandFree: bar.selectedBarIsIsland && SettingsData.islandFreePlacement(bar.selectedBarConfig)
    readonly property bool selectedIslandOverlay: bar.selectedBarIsIsland && bar.islandSetting("islandFloating") && !selectedIslandFree
    readonly property bool selectedIslandDocked: bar.selectedBarIsIsland && !selectedIslandFree
    readonly property bool satellitesOff: bar.selectedBarIsIsland && !bar.selectedSatellitesShown
    readonly property bool freeWithoutSatellites: selectedIslandFree && satellitesOff
    readonly property bool selectedIslandOverviewToggle: bar.selectedBarIsIsland && CompositorService.supportsNativeOverview && !freeWithoutSatellites && !bar.selectedBarFrameStyled
    readonly property bool popoutsConnected: SettingsData.barConnectsPopouts(bar.selectedBarConfig)
    readonly property bool popupGapsZeroed: popoutsConnected || (SettingsData.barUsesConnectedFrameStyle(bar.selectedBarConfig) && bar.selectedBarFrameStyled && !(bar.selectedBarConfig?.useOverlayLayer ?? false))
    readonly property bool selectedBarHasNotch: !bar.selectedBarIsIsland && (bar.selectedBarConfig?.position ?? SettingsData.Position.Top) === SettingsData.Position.Top && bar.selectedBarScreens.some(screen => DMSService.notchCutout(screen, CompositorService.getScreenScale(screen)) !== null)
    readonly property var selectedIslandNotched: SettingsData.islandMeetsNotch(bar.selectedBarConfig) ? bar.selectedBarScreens.map(screen => DMSService.notchCutout(screen, CompositorService.getScreenScale(screen)) !== null) : []
    readonly property bool selectedIslandHasNotch: selectedIslandNotched.includes(true)
    // A notch decides the shape, so Style only matters while a notchless screen shares the island.
    readonly property bool selectedIslandAllNotched: selectedIslandHasNotch && !selectedIslandNotched.includes(false)
    readonly property bool selectedIslandWraps: selectedIslandAllNotched && bar.islandSetting("islandHardwareNotch") !== "below"
    readonly property bool cameraNotchBelow: selectedIslandHasNotch && bar.islandSetting("islandHardwareNotch") === "below"
    readonly property int placementIndex: !bar.islandSetting("islandFloating") ? 0 : (bar.islandSetting("islandPlacement") === "free" ? 2 : 1)

    function setBarScreenPreferences(barId, prefs) {
        SettingsData.updateBarConfig(barId, {
            screenPreferences: prefs
        });
        bar.notifyHorizontalBarChange();
    }

    function setBarShowOnLastDisplay(barId, value) {
        SettingsData.updateBarConfig(barId, value ? {
            showOnLastDisplay: true,
            hideOnLastDisplay: false
        } : {
            showOnLastDisplay: false
        });
        if (Quickshell.screens.length === 1)
            bar.notifyHorizontalBarChange();
    }

    function setBarHideOnLastDisplay(barId, value) {
        SettingsData.updateBarConfig(barId, value ? {
            hideOnLastDisplay: true,
            showOnLastDisplay: false
        } : {
            hideOnLastDisplay: false
        });
        if (Quickshell.screens.length === 1)
            bar.notifyHorizontalBarChange();
    }

    SettingsPage {
        id: mainColumn

        SettingsDeferred {
            when: bar.selectedBarConfig?.enabled

            SettingsCard {
                iconName: "vertical_align_center"
                title: I18n.tr("Position")
                settingKey: "barPosition"

                SettingsButtonGroupRow {
                    settingKey: "islandFreeOrientation"
                    tags: ["island", "free", "orientation", "horizontal", "vertical"]
                    visible: dankBarTab.selectedIslandFree
                    text: I18n.tr("Orientation", "island settings: horizontal or vertical row for a free island")
                    model: [I18n.tr("Horizontal", "island settings: free island orientation"), I18n.tr("Vertical", "island settings: free island orientation")]
                    currentIndex: SettingsData.islandVertical(bar.selectedBarConfig) ? 1 : 0
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        SettingsData.updateBarConfig(bar.selectedBarId, {
                            position: index === 1 ? SettingsData.Position.Left : SettingsData.Position.Top
                        });
                    }
                }

                SettingsLayoutPicker {
                    edgePlacement: true
                    visible: !dankBarTab.selectedIslandFree
                    choices: [SettingsData.Position.Top, SettingsData.Position.Bottom, SettingsData.Position.Left, SettingsData.Position.Right].map(position => ({
                                key: String(position),
                                label: bar.positionLabel(position),
                                enabled: bar.positionChoices.includes(position)
                            }))
                    selectedKey: String(bar.selectedBarConfig?.position ?? SettingsData.Position.Top)
                    onSelected: key => {
                        SettingsData.updateBarConfig(bar.selectedBarId, {
                            position: Number(key)
                        });
                        bar.notifyHorizontalBarChange();
                    }
                }

                SettingsToggleRow {
                    settingKey: "barAvoidNotch"
                    resetStore: bar
                    resetKeys: ["avoidNotch"]
                    tags: ["bar", "notch", "macbook", "cutout", "camera", "apple", "asahi", "center", "exclusive"]
                    visible: dankBarTab.selectedBarHasNotch && !(bar.selectedBarConfig?.notchBlackout ?? false)
                    text: I18n.tr("Clear camera notch", "bar position toggle for MacBook displays with a camera notch")
                    checked: bar.selectedBarConfig?.avoidNotch ?? true
                    onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                            avoidNotch: checked
                        })
                }

                SettingsToggleRow {
                    settingKey: "barNotchBlackout"
                    resetStore: bar
                    resetKeys: ["notchBlackout"]
                    tags: ["bar", "notch", "macbook", "blackout", "black", "menubar", "fullscreen", "apple", "asahi", "hide"]
                    visible: dankBarTab.selectedBarHasNotch
                    text: I18n.tr("Blackout camera notch", "bar position toggle: full-bleed pure black macOS-style menu bar hiding the camera notch")
                    description: I18n.tr("Fills the top bar pure black across the full screen width aligned to the camera notch", "bar position toggle description for MacBook notch blackout")
                    checked: bar.selectedBarConfig?.notchBlackout ?? false
                    onToggled: checked => {
                        SettingsData.updateBarConfig(bar.selectedBarId, {
                            notchBlackout: checked
                        });
                        bar.notifyHorizontalBarChange();
                    }
                }

                SettingsSliderRow {
                    settingKey: "barNotchHeightExtra"
                    resetStore: bar
                    resetKeys: ["notchHeightExtra"]
                    tags: ["bar", "notch", "macbook", "height", "redundancy", "padding", "blackout", "menubar"]
                    visible: dankBarTab.selectedBarHasNotch && (bar.selectedBarConfig?.notchBlackout ?? false)
                    text: I18n.tr("Notch bar extra height", "bar position slider: extra logical pixels added below the camera notch band")
                    unit: "px"
                    minimum: -4
                    maximum: 16
                    step: 1
                    value: bar.selectedBarConfig?.notchHeightExtra ?? 0
                    onSliderDragFinished: value => {
                        SettingsData.updateBarConfig(bar.selectedBarId, {
                            notchHeightExtra: value
                        });
                        bar.notifyHorizontalBarChange();
                    }
                }

                SettingsToggleRow {
                    settingKey: "barNotchScreenCorners"
                    resetStore: bar
                    resetKeys: ["notchScreenCorners"]
                    tags: ["bar", "notch", "macbook", "corners", "rounded", "blackout", "menubar"]
                    visible: dankBarTab.selectedBarHasNotch && (bar.selectedBarConfig?.notchBlackout ?? false)
                    text: I18n.tr("Rounded screen corners", "bar position toggle: pure-black concave rounded corners on all four screen corners under notch blackout")
                    description: I18n.tr("Masks all four display corners pure black, seamlessly meeting the menu bar and bottom edges", "bar position toggle description for MacBook notch screen corners")
                    checked: bar.selectedBarConfig?.notchScreenCorners ?? true
                    onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                            notchScreenCorners: checked
                        })
                }

                SettingsSliderRow {
                    settingKey: "barNotchCornerRadius"
                    resetStore: bar
                    resetKeys: ["notchCornerRadius"]
                    tags: ["bar", "notch", "macbook", "corners", "radius", "rounded", "blackout"]
                    visible: dankBarTab.selectedBarHasNotch && (bar.selectedBarConfig?.notchBlackout ?? false) && (bar.selectedBarConfig?.notchScreenCorners ?? true)
                    text: I18n.tr("Notch corner radius", "bar position slider: radius of the four pure-black screen corners in notch blackout mode")
                    unit: "px"
                    minimum: 4
                    maximum: 32
                    step: 1
                    value: bar.selectedBarConfig?.notchCornerRadius ?? 14
                    onSliderDragFinished: value => SettingsData.updateBarConfig(bar.selectedBarId, {
                            notchCornerRadius: value
                        })
                }

                SettingsButtonGroupRow {
                    settingKey: "islandPlacement"
                    tags: ["island", "placement", "docked", "overlay", "floating", "float", "free", "anywhere", "edge", "drag", "exclusive", "reserve"]
                    visible: bar.selectedBarIsIsland
                    resetStore: bar
                    resetKeys: ["islandFloating", "islandPlacement"]
                    text: I18n.tr("Placement", "island settings: docked, overlay or floating placement row")
                    model: [I18n.tr("Docked", "island settings: island reserves its edge strip"), I18n.tr("Overlay", "island settings: island floats over windows along its edge without reserving space"), I18n.tr("Floating", "island settings: island can be dragged anywhere on the display")]
                    currentIndex: dankBarTab.placementIndex
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        const patch = {
                            islandFloating: index > 0
                        };
                        if (index > 0)
                            patch.islandPlacement = index === 2 ? "free" : "edge";
                        SettingsData.updateBarConfig(bar.selectedBarId, patch);
                        bar.notifyHorizontalBarChange();
                    }
                }

                SettingsRow {
                    settingKey: "islandNotch"
                    tags: ["island", "notch", "pill", "shape", "style", "flush", "attached", "edge", "corners", "macbook"]
                    title: I18n.tr("Style")
                    visible: dankBarTab.selectedIslandDocked && !dankBarTab.selectedIslandAllNotched
                    resetStore: bar
                    resetKeys: ["islandNotch"]

                    body: SettingsLayoutPicker {
                        islandShape: true
                        choices: [
                            {
                                key: "pill",
                                label: I18n.tr("Pill")
                            },
                            {
                                key: "notch",
                                label: I18n.tr("Notch", "island style option, the island is fused to the screen edge like a notch")
                            }
                        ]
                        selectedKey: bar.islandSetting("islandNotch") ? "notch" : "pill"
                        onSelected: key => bar.apply("islandNotch", key === "notch")
                    }
                }

                SettingsButtonGroupRow {
                    settingKey: "islandHardwareNotch"
                    tags: ["island", "notch", "camera", "cutout", "macbook", "apple", "asahi", "aurora", "wrap", "around", "below", "ears"]
                    visible: dankBarTab.selectedIslandHasNotch
                    resetStore: bar
                    resetKeys: ["islandHardwareNotch"]
                    text: I18n.tr("Camera notch", "island settings: how the island meets a MacBook camera notch")
                    model: [I18n.tr("Wrap around", "island settings: the island wraps around the camera notch and uses the space beside it"), I18n.tr("Below", "island settings: the island sits under the camera notch")]
                    currentIndex: bar.islandSetting("islandHardwareNotch") === "below" ? 1 : 0
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        bar.apply("islandHardwareNotch", index === 1 ? "below" : "wrap");
                        bar.notifyHorizontalBarChange();
                    }
                }

                SettingsToggleRow {
                    settingKey: "islandNotchBlend"
                    tags: ["island", "notch", "camera", "macbook", "black", "blend", "color", "fill"]
                    visible: dankBarTab.selectedIslandHasNotch && bar.islandSetting("islandHardwareNotch") !== "below"
                    resetStore: bar
                    resetKeys: ["islandNotchBlend"]
                    text: I18n.tr("Match notch color", "island settings toggle: paint the compact island black around the camera notch")
                    description: I18n.tr("Paints the compact island black so it blends with the camera notch", "island settings: match notch color toggle description")
                    disabledReason: SettingsReason.highContrast(bar.selectedBarConfig, dankBarTab.appearancePage) || (bar.islandSetting("islandCompactColor") ? SettingsReason.disabledBy(SettingsReason.path(dankBarTab.appearancePage, I18n.tr("Collapsed background", "island activity settings"))) : "")
                    checked: bar.islandSetting("islandNotchBlend")
                    onToggled: checked => bar.apply("islandNotchBlend", checked)
                }

                SettingsRow {
                    visible: dankBarTab.selectedIslandFree
                    subtitle: I18n.tr("Drag to move, click to open activities", "island settings: free placement hint")
                }

                SettingsSliderRow {
                    settingKey: "islandFreeEdgeMargin"
                    tags: ["island", "free", "edge", "margin", "gap"]
                    visible: dankBarTab.selectedIslandFree
                    resetStore: bar
                    resetKeys: ["islandFreeEdgeMargin"]
                    text: I18n.tr("Edge margin", "island settings: gap kept from the display edge")
                    unit: "px"
                    minimum: 0
                    maximum: 64
                    step: 1
                    value: bar.islandSetting("islandFreeEdgeMargin")
                    onSliderDragFinished: value => bar.apply("islandFreeEdgeMargin", value)
                }

                SettingsSliderRow {
                    settingKey: "islandOuterGap"
                    tags: ["island", "placement", "gap", "top", "margin"]
                    visible: dankBarTab.selectedIslandDocked && (dankBarTab.cameraNotchBelow || (!dankBarTab.selectedIslandWraps && !bar.islandSetting("islandNotch")))
                    resetStore: bar
                    resetKeys: ["islandOuterGap"]
                    text: I18n.tr("Outer gap", "island settings: gap between screen edge and island")
                    unit: "px"
                    minimum: 0
                    maximum: 48
                    step: 1
                    value: bar.islandSetting("islandOuterGap")
                    onSliderDragFinished: value => bar.apply("islandOuterGap", value)
                }

                SettingsSliderRow {
                    settingKey: "islandAlongOffset"
                    tags: ["island", "placement", "horizontal", "vertical", "offset", "center"]
                    visible: dankBarTab.selectedIslandDocked
                    resetStore: bar
                    resetKeys: ["islandAlongOffset"]
                    text: bar.selectedBarIsVertical ? I18n.tr("Vertical offset", "island settings: vertical offset slider") : I18n.tr("Horizontal offset", "island settings: horizontal offset slider")
                    unit: "px"
                    minimum: -600
                    maximum: 600
                    step: 1
                    value: bar.islandSetting("islandAlongOffset")
                    onSliderDragFinished: value => bar.apply("islandAlongOffset", value)
                }

                SettingsSliderRow {
                    settingKey: "islandReserveThickness"
                    tags: ["island", "placement", "reservation", "exclusive", "height", "width", "thickness"]
                    visible: dankBarTab.selectedIslandDocked && !dankBarTab.selectedIslandOverlay
                    resetStore: bar
                    resetKeys: ["islandReserveThickness"]
                    text: bar.selectedBarIsVertical ? I18n.tr("Reserved width", "island settings: reserved strip width slider") : I18n.tr("Reserved height", "island settings: reserved strip height slider")
                    unit: "px"
                    minimum: 24
                    maximum: 128
                    step: 1
                    value: bar.islandSetting("islandReserveThickness")
                    onSliderDragFinished: value => bar.apply("islandReserveThickness", value)
                }
            }
        }

        SettingsDeferred {
            when: bar.selectedBarConfig?.enabled

            SettingsCard {
                iconName: "display_settings"
                title: I18n.tr("Displays")
                settingKey: "barDisplay"
                collapsible: true
                expanded: true

                SettingsDisplayPicker {
                    displayPreferences: bar.selectedBarConfig?.screenPreferences || ["all"]
                    emptyMeansAll: false
                    allowEmpty: true
                    showLastDisplay: true
                    showOnLastDisplay: bar.selectedBarConfig?.showOnLastDisplay ?? true
                    allowHideOnLastDisplay: true
                    hideOnLastDisplay: bar.selectedBarConfig?.hideOnLastDisplay ?? false
                    preferencesHandler: prefs => dankBarTab.setBarScreenPreferences(bar.selectedBarId, prefs)
                    onLastDisplayToggled: checked => dankBarTab.setBarShowOnLastDisplay(bar.selectedBarId, checked)
                    onHideOnLastDisplayToggled: checked => dankBarTab.setBarHideOnLastDisplay(bar.selectedBarId, checked)
                }
            }
        }

        SettingsDeferred {
            when: (bar.selectedBarConfig?.enabled ?? false) && (!bar.selectedBarIsIsland || dankBarTab.selectedIslandOverlay || dankBarTab.selectedIslandOverviewToggle)

            SettingsCard {
                iconName: "visibility"
                title: I18n.tr("Visibility", "settings card title for bar or dock show and hide behavior")
                settingKey: "barVisibility"
                collapsible: true
                expanded: false

                SettingsToggleSliderRow {
                    resetStore: bar
                    settingKey: "barAutoHide"
                    tags: ["autohide", "auto-hide", "reveal", "intellihide", "delay", "hide"]
                    visible: !bar.selectedBarIsIsland || dankBarTab.selectedIslandOverlay
                    text: I18n.tr("Auto-hide", "toggle to automatically hide the bar or dock")
                    sliderText: I18n.tr("Hide delay")
                    valueKeys: ["autoHideDelay"]
                    checked: bar.selectedBarConfig?.autoHide ?? false
                    value: bar.selectedBarConfig?.autoHideDelay ?? 250
                    minimum: 0
                    maximum: 2000
                    unit: "ms"
                    onToggled: toggled => {
                        SettingsData.updateBarConfig(bar.selectedBarId, {
                            autoHide: toggled
                        });
                        bar.notifyHorizontalBarChange();
                    }
                    onSliderDragFinished: newValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                            autoHideDelay: newValue
                        })
                }

                SettingsToggleRow {
                    settingKey: "barAutoHideStrict"
                    visible: (bar.selectedBarConfig?.autoHide ?? false) && (!bar.selectedBarIsIsland || dankBarTab.selectedIslandOverlay)
                    tags: ["autohide", "strict", "popout"]
                    text: I18n.tr("Strict auto-hide", "Dank bar setting: hide the bar when the pointer leaves even if a menu or bar popover is still open")
                    description: I18n.tr("Hides even while a bar popout or menu is open", "bar strict auto-hide toggle description")
                    disabledReason: dankBarTab.manuallyHiddenReason
                    checked: bar.selectedBarConfig?.autoHideStrict ?? false
                    onToggled: toggled => {
                        SettingsData.updateBarConfig(bar.selectedBarId, {
                            autoHideStrict: toggled
                        });
                        bar.notifyHorizontalBarChange();
                    }
                }

                SettingsToggleRow {
                    settingKey: "barHideWhenWindowsOpen"
                    tags: ["hide", "windows", "empty", "workspace"]
                    visible: (bar.selectedBarConfig?.autoHide ?? false) && (!bar.selectedBarIsIsland || dankBarTab.selectedIslandOverlay) && CompositorService.supportsBarAutoHideReveal
                    text: I18n.tr("Hide when windows open")
                    description: I18n.tr("Stays visible while the workspace has no windows", "bar hide when windows open toggle description")
                    disabledReason: dankBarTab.manuallyHiddenReason
                    checked: bar.selectedBarConfig?.showOnWindowsOpen ?? false
                    onToggled: toggled => SettingsData.updateBarConfig(bar.selectedBarId, {
                            showOnWindowsOpen: toggled
                        })
                }

                SettingsToggleRow {
                    settingKey: "barOpenOnOverview"
                    tags: ["bar", "overview", "niri", "umbriel", "show"]
                    visible: CompositorService.supportsNativeOverview && !dankBarTab.freeWithoutSatellites && !bar.selectedBarFrameStyled
                    text: I18n.tr("Show on overview")
                    checked: bar.selectedBarConfig?.openOnOverview ?? false
                    onToggled: toggled => SettingsData.updateBarConfig(bar.selectedBarId, {
                            openOnOverview: toggled
                        })
                }

                SettingsToggleRow {
                    settingKey: "barManualVisibility"
                    tags: ["manual", "show", "hide", "ipc", "toggle"]
                    visible: !bar.selectedBarIsIsland
                    text: I18n.tr("Manual show/hide")
                    description: I18n.tr("Off keeps the bar hidden until turned back on or shown over IPC", "bar manual visibility toggle description")
                    checked: bar.selectedBarConfig?.visible ?? true
                    onToggled: toggled => {
                        SettingsData.updateBarConfig(bar.selectedBarId, {
                            visible: toggled
                        });
                        bar.notifyHorizontalBarChange();
                    }
                }
            }
        }

        SettingsDeferred {
            when: dankBarTab.selectedIslandEnabled

            IslandBehaviorCard {
                store: bar.islandStore
                docked: dankBarTab.selectedIslandDocked
            }
        }

        SettingsDeferred {
            when: dankBarTab.selectedIslandEnabled

            IslandActivitiesCard {
                store: bar.islandStore
            }
        }

        SettingsDeferred {
            when: dankBarTab.selectedIslandEnabled

            IslandNotificationsCard {
                store: bar.islandStore
            }
        }

        SettingsDeferred {
            when: SettingsData.frameEnabled

            SettingsCard {
                iconName: "border_outer"
                title: I18n.tr("Frame", "noun, bar mode that draws a border around the screen edges")
                settingKey: "frameEnabled"
                tags: ["frame", "mode", "bar", "overview", "connected", "separate", "displays"]

                SettingsButtonGroupRow {
                    settingKey: "frameModeSelector"
                    tags: ["frame", "mode", "connected", "separate", "popout", "flush", "float"]
                    resetKeys: ["frameMode"]
                    text: I18n.tr("Surfaces")
                    model: [I18n.tr("Separate", "adjective, frame surfaces mode option, opposite of connected"), I18n.tr("Connected")]
                    currentIndex: SettingsData.frameMode === "connected" ? 1 : 0
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        switch (index) {
                        case 1:
                            SettingsData.set("frameMode", "connected");
                            break;
                        default:
                            SettingsData.set("frameMode", "separate");
                            break;
                        }
                    }
                }

                SettingsToggleRow {
                    settingKey: "frameShowOnOverview"
                    tags: ["frame", "overview", "show", "hide", "niri", "umbriel"]
                    text: I18n.tr("Show on overview")
                    visible: CompositorService.supportsNativeOverview
                    checked: SettingsData.frameShowOnOverview
                    onToggled: checked => SettingsData.set("frameShowOnOverview", checked)
                }

                SettingsToggleRow {
                    settingKey: "frameCloseGaps"
                    tags: ["frame", "connected", "gap", "edge", "curves", "arcs", "expose", "popout", "notification"]
                    visible: SettingsData.frameMode === "connected"
                    text: I18n.tr("Expose the arcs")
                    checked: !SettingsData.frameCloseGaps
                    onToggled: checked => SettingsData.set("frameCloseGaps", !checked)
                }

                SettingsButtonGroupRow {
                    settingKey: "frameLauncherEmergeSide"
                    tags: ["frame", "connected", "launcher", "modal", "emerge", "direction", "bottom", "top"]
                    visible: SettingsData.frameMode === "connected"
                    text: I18n.tr("Launcher emerge side")
                    model: [I18n.tr("Bottom"), I18n.tr("Top")]
                    currentIndex: SettingsData.frameLauncherEmergeSide === "top" ? 1 : 0
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        SettingsData.set("frameLauncherEmergeSide", index === 1 ? "top" : "bottom");
                    }
                }

                SettingsToggleRow {
                    settingKey: "frameLauncherArcExtender"
                    tags: ["frame", "connected", "launcher", "arc", "extender", "center"]
                    visible: SettingsData.frameMode === "connected"
                    text: I18n.tr("Arc extender")
                    disabledReason: dankBarTab.launcherLayerReason
                    checked: SettingsData.frameLauncherArcExtender
                    onToggled: checked => SettingsData.set("frameLauncherArcExtender", checked)
                }

                SettingsToggleRow {
                    settingKey: "frameLauncherEdgeHover"
                    tags: ["frame", "connected", "launcher", "hover", "edge", "reveal"]
                    visible: SettingsData.frameMode === "connected"
                    text: I18n.tr("Edge hover reveal")
                    description: I18n.tr("Pointer at the launcher edge opens it, unless a bar or dock is there", "frame launcher edge hover toggle description")
                    checked: SettingsData.frameLauncherEdgeHover
                    onToggled: checked => SettingsData.set("frameLauncherEdgeHover", checked)
                }

                SettingsDisplayPicker {
                    displayPreferences: SettingsData.frameScreenPreferences
                    preferencesHandler: prefs => SettingsData.set("frameScreenPreferences", prefs)
                }
            }
        }

        SettingsDeferred {
            when: bar.selectedBarConfig?.enabled ?? false

            SettingsToggleCard {
                id: hoverPopoutsCard

                readonly property string blockedReason: dankBarTab.clickThroughReason || (dankBarTab.satellitesOff ? SettingsReason.requires(SettingsReason.path(dankBarTab.appearancePage, I18n.tr("Satellites", "island settings: satellite widgets card title"))) : "")

                settingKey: "hoverPopouts"
                tags: ["bar", "hover", "popout", "reveal", "widget", "delay"]
                iconName: "touch_app"
                title: I18n.tr("Hover popouts")
                disabledReason: blockedReason
                checked: bar.selectedBarConfig?.hoverPopouts ?? false
                onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                        hoverPopouts: checked
                    })

                SettingsSliderRow {
                    visible: hoverPopoutsCard.checked && hoverPopoutsCard.blockedReason === ""
                    text: I18n.tr("Open delay")
                    resetStore: bar
                    resetKeys: ["hoverPopoutDelay"]
                    value: bar.selectedBarConfig?.hoverPopoutDelay ?? 150
                    minimum: 0
                    maximum: 1000
                    unit: "ms"
                    onSliderDragFinished: newValue => {
                        SettingsData.updateBarConfig(bar.selectedBarId, {
                            hoverPopoutDelay: newValue
                        });
                    }
                }
            }
        }

        SettingsDeferred {
            when: (bar.selectedBarConfig?.enabled ?? false) && (!dankBarTab.freeWithoutSatellites || (bar.widgetsScrollBrightness && BrightnessService.brightnessAvailable))

            Column {
                id: scrollCards

                width: parent?.width ?? 0
                spacing: SettingsMetrics.cardGap

                function widgetScrollActionText(widgetType, entry) {
                    switch (widgetType) {
                    case "workspaceSwitcher":
                        return SettingsData.widgetOption("workspaceSwitcher", entry, "reverseScrolling") ? I18n.tr("Switches workspaces (reversed)", "bar widget scroll action summary") : I18n.tr("Switches workspaces", "bar widget scroll action summary");
                    case "runningApps":
                        return I18n.tr("Cycles open windows", "bar widget scroll action summary");
                    case "music":
                        return SettingsData.widgetOption("music", entry, "audioScrollMode") === "song" ? I18n.tr("Changes song", "bar widget scroll action summary") : I18n.tr("Changes player volume", "bar widget scroll action summary");
                    case "battery":
                        return I18n.tr("Changes display brightness", "bar widget scroll action summary");
                    case "controlCenterButton":
                        {
                            const hasMic = SettingsData.widgetOption("controlCenterButton", entry, "showMicIcon");
                            const hasBrightness = BrightnessService.brightnessAvailable && SettingsData.widgetOption("controlCenterButton", entry, "showBrightnessIcon");
                            if (hasMic && hasBrightness)
                                return I18n.tr("Changes volume, or microphone and brightness over their icons", "bar widget scroll action summary");
                            if (hasBrightness)
                                return I18n.tr("Changes volume, or brightness over its icon", "bar widget scroll action summary");
                            if (hasMic)
                                return I18n.tr("Changes volume, or microphone over its icon", "bar widget scroll action summary");
                            return I18n.tr("Changes volume", "bar widget scroll action summary");
                        }
                    default:
                        return "";
                    }
                }

                function openWidgetSettings(item, keyboard) {
                    const resolvedBarId = bar.selectedBarConfig?.id ?? bar.selectedBarId;
                    SettingsUiState.selectedDockId = "";
                    SettingsUiState.selectedBarId = resolvedBarId;
                    SettingsUiState.selectedWidgetSection = item.sectionId;
                    SettingsUiState.selectedWidgetIndex = item.index;
                    SettingsUiState.selectedWidgetTitle = item.label;
                    SettingsUiState.selectedWidgetDescription = item.catalogDescription;
                    SettingsUiState.selectedWidgetIcon = item.icon;
                    dankBarTab.parentModal?.navigateTo("bar_widget", keyboard);
                }

                function sectionLabelFor(sectionId) {
                    if (bar.selectedBarIsVertical) {
                        if (sectionId === "left")
                            return I18n.tr("Top");
                        if (sectionId === "center")
                            return I18n.tr("Center");
                        return I18n.tr("Bottom");
                    }
                    if (sectionId === "left")
                        return I18n.tr("Left");
                    if (sectionId === "center")
                        return I18n.tr("Center");
                    return I18n.tr("Right");
                }

                readonly property var scrollableWidgets: {
                    const catalogById = {};
                    for (let i = 0; i < BarWidgetCatalog.widgets.length; i++) {
                        const w = BarWidgetCatalog.widgets[i];
                        catalogById[w.id] = w;
                    }
                    const countByType = {};
                    const countByTypeSection = {};
                    for (const match of bar.scrollableEntries) {
                        countByType[match.widgetType] = (countByType[match.widgetType] || 0) + 1;
                        const secKey = match.widgetType + ":" + match.sectionId;
                        countByTypeSection[secKey] = (countByTypeSection[secKey] || 0) + 1;
                    }
                    const seenSectionOrdinal = {};
                    return bar.scrollableEntries.map(item => {
                        const catalog = catalogById[item.widgetType];
                        const baseLabel = catalog?.text ?? item.widgetType;
                        let label = baseLabel;
                        if (countByType[item.widgetType] > 1) {
                            const secKey = item.widgetType + ":" + item.sectionId;
                            const secLabel = scrollCards.sectionLabelFor(item.sectionId);
                            if (countByTypeSection[secKey] > 1) {
                                const n = (seenSectionOrdinal[secKey] || 0) + 1;
                                seenSectionOrdinal[secKey] = n;
                                label = I18n.tr("%1 (%2 %3)", "duplicate bar widget label with section and number").arg(baseLabel).arg(secLabel).arg(n);
                            } else {
                                label = I18n.tr("%1 (%2)", "duplicate bar widget label with section").arg(baseLabel).arg(secLabel);
                            }
                        }
                        const scrollOn = item.widgetType === "music" ? SettingsData.widgetOption("music", item.entry, "audioScrollMode") !== "nothing" : Boolean(SettingsData.widgetOption(item.widgetType, item.entry, "scrollEnabled"));
                        return {
                            "widgetType": item.widgetType,
                            "sectionId": item.sectionId,
                            "index": item.index,
                            "entry": item.entry,
                            "label": label,
                            "catalogDescription": catalog?.description ?? "",
                            "icon": catalog?.icon ?? "widgets",
                            "actionSummary": scrollCards.widgetScrollActionText(item.widgetType, item.entry),
                            "scrollEnabled": scrollOn
                        };
                    });
                }

                readonly property bool scrollWheelShown: !dankBarTab.freeWithoutSatellites && (bar.selectedBarConfig?.scrollEnabled ?? true)
                readonly property bool stepWithWidgets: !scrollWheelShown && bar.widgetsScrollBrightness && BrightnessService.brightnessAvailable

                Component { // search: scrollCards.scrollWheelShown && scrollCard.usesBrightnessScroll || scrollCards.stepWithWidgets
                    id: brightnessStepRow

                    SettingsSliderRow {
                        // In a Loader the row would paint over the card's background
                        paintBackground: false
                        settingKey: "barScrollBrightnessStep"
                        tags: ["bar", "scroll", "wheel", "brightness", "step", "backlight"]
                        text: I18n.tr("Brightness step", "bar scroll wheel brightness step slider")
                        resetStore: bar
                        resetKeys: ["scrollBrightnessStep"]
                        value: bar.selectedBarConfig?.scrollBrightnessStep ?? 5
                        minimum: 1
                        maximum: 25
                        step: 1
                        unit: "%"
                        onSliderDragFinished: newValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                                scrollBrightnessStep: newValue
                            })
                    }
                }

                SettingsToggleCard {
                    id: scrollCard
                    visible: !dankBarTab.freeWithoutSatellites
                    iconName: "mouse"
                    settingKey: "barScrollWheel"
                    tags: ["scroll", "wheel", "workspace", "focus", "window", "axis", "volume", "audio", "brightness", "shift", "edge", "island", "widget"]
                    title: I18n.tr("Scroll wheel")
                    checked: bar.selectedBarConfig?.scrollEnabled ?? true
                    onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                            scrollEnabled: checked
                        })

                    readonly property string effectiveYBehavior: bar.selectedBarConfig?.scrollYBehavior || "workspace"
                    readonly property string effectiveXBehavior: bar.selectedBarConfig?.scrollXBehavior || "focusWindow"
                    readonly property bool showBrightnessOption: BrightnessService.brightnessAvailable || effectiveYBehavior === "brightness" || effectiveXBehavior === "brightness"
                    readonly property bool usesBrightnessScroll: BrightnessService.brightnessAvailable && (effectiveYBehavior === "brightness" || effectiveXBehavior === "brightness" || bar.widgetsScrollBrightness)
                    readonly property var behaviors: {
                        const list = ["none"];
                        if (CompositorService.hasWorkspaceIpc)
                            list.push("workspace");
                        if (CompositorService.canStepWindowFocus)
                            list.push("focusWindow");
                        list.push("volume");
                        if (showBrightnessOption)
                            list.push("brightness");
                        return list;
                    }
                    readonly property var behaviorLabels: {
                        const list = [I18n.tr("None")];
                        if (CompositorService.hasWorkspaceIpc)
                            list.push(I18n.tr("Workspace"));
                        if (CompositorService.canStepWindowFocus)
                            list.push(I18n.tr("Focus window"));
                        list.push(I18n.tr("Volume"));
                        if (showBrightnessOption)
                            list.push(I18n.tr("Brightness"));
                        return list;
                    }

                    function labelForBehavior(behavior, fallback = "none") {
                        const idx = behaviors.indexOf(behavior ?? fallback);
                        return behaviorLabels[idx >= 0 ? idx : 0];
                    }

                    SettingsDropdownRow {
                        text: I18n.tr("Vertical", "bar scroll wheel vertical axis label")
                        resetStore: bar
                        resetKeys: ["scrollYBehavior"]
                        options: scrollCard.behaviorLabels
                        dropdownWidth: Theme.smallBreakpoint / 2
                        currentValue: scrollCard.labelForBehavior(scrollCard.effectiveYBehavior, "workspace")
                        onValueChanged: value => {
                            const idx = scrollCard.behaviorLabels.indexOf(value);
                            SettingsData.updateBarConfig(bar.selectedBarId, {
                                scrollYBehavior: idx >= 0 ? scrollCard.behaviors[idx] : "none"
                            });
                        }
                    }

                    SettingsDropdownRow {
                        text: I18n.tr("Horizontal", "bar scroll wheel horizontal axis label")
                        resetStore: bar
                        resetKeys: ["scrollXBehavior"]
                        options: scrollCard.behaviorLabels
                        dropdownWidth: Theme.smallBreakpoint / 2
                        currentValue: scrollCard.labelForBehavior(scrollCard.effectiveXBehavior, "focusWindow")
                        onValueChanged: value => {
                            const idx = scrollCard.behaviorLabels.indexOf(value);
                            SettingsData.updateBarConfig(bar.selectedBarId, {
                                scrollXBehavior: idx >= 0 ? scrollCard.behaviors[idx] : "none"
                            });
                        }
                    }

                    Loader {
                        readonly property bool isSettingsRow: true

                        width: parent.width
                        // Stays loaded while hidden, so a search result can still find its card
                        active: !scrollCards.stepWithWidgets
                        visible: scrollCards.scrollWheelShown && scrollCard.usesBrightnessScroll
                        sourceComponent: brightnessStepRow
                    }

                    SettingsToggleRow {
                        visible: !bar.selectedBarIsIsland && !bar.selectedBarFrameStyled && !(bar.selectedBarConfig?.attachToScreenEdge ?? false) && (bar.selectedBarConfig?.spacing ?? 4) > 0
                        text: I18n.tr("Extend to screen edge", "bar scroll wheel toggle")
                        description: I18n.tr("Scroll in the gap between the bar and the display edge", "bar extend scroll to screen edge toggle description")
                        disabledReason: dankBarTab.edgeStripKept ? "" : dankBarTab.clickThroughReason
                        settingKey: "barScrollExtendToEdge"
                        tags: ["bar", "scroll", "wheel", "edge", "gap", "top", "margin", "fitts"]
                        checked: bar.selectedBarConfig?.scrollExtendToEdge ?? true
                        onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                                scrollExtendToEdge: checked
                            })
                    }

                    SettingsToggleRow {
                        // An auto-hiding island keeps a 1px strip at the display edge, which still scrolls in Overlay
                        visible: dankBarTab.selectedIslandDocked && (!dankBarTab.selectedIslandOverlay || (bar.selectedBarConfig?.autoHide ?? false))
                        text: I18n.tr("Scroll on empty strip", "island scroll wheel toggle")
                        description: I18n.tr("Scroll in the empty space next to the island and satellite widgets", "island scroll empty strip toggle description")
                        settingKey: "islandScrollEmptyStrip"
                        tags: ["island", "bar", "scroll", "wheel", "empty", "strip", "gap"]
                        checked: bar.islandSetting("islandScrollEmptyStrip")
                        onToggled: checked => bar.apply("islandScrollEmptyStrip", checked)
                    }
                }

                SettingsCard {
                    iconName: "widgets"
                    settingKey: "barScrollableWidgets"
                    tags: ["bar", "scroll", "wheel", "widget", "override", "workspace", "media", "volume", "brightness"]
                    title: I18n.tr("Widget scroll", "bar scroll wheel section header for per-widget scroll toggles")
                    description: scrollCards.scrollWheelShown ? I18n.tr("Turn off a widget to use the bar scroll action over it", "bar widget scroll section subtitle") : ""
                    visible: bar.scrollableEntries.length > 0 || scrollCards.stepWithWidgets

                    Repeater {
                        model: scrollCards.scrollableWidgets

                        delegate: SettingsSplitRow {
                            required property var modelData

                            iconName: modelData.icon
                            iconColor: modelData.scrollEnabled ? Theme.primary : Theme.onSurfaceVariant
                            title: modelData.label
                            subtitle: modelData.actionSummary
                            navigable: true
                            checked: modelData.scrollEnabled
                            onNavigated: keyboard => scrollCards.openWidgetSettings(modelData, keyboard)
                            onToggled: checked => {
                                const patch = modelData.widgetType === "music" ? {
                                    "audioScrollMode": checked ? "volume" : "nothing"
                                } : {
                                    "scrollEnabled": checked
                                };
                                SettingsData.updateBarWidget(bar.selectedBarConfig?.id ?? bar.selectedBarId, modelData.sectionId, modelData.index, patch);
                            }
                        }
                    }

                    Loader {
                        readonly property bool isSettingsRow: true

                        active: scrollCards.stepWithWidgets
                        visible: active
                        sourceComponent: brightnessStepRow
                    }
                }
            }
        }

        SettingsDeferred {
            when: (bar.selectedBarConfig?.enabled ?? false) && !bar.selectedBarIsIsland

            SettingsCard {
                id: clickActionsCard
                iconName: "mouse"
                title: I18n.tr("Click actions")
                settingKey: "barMouseClickAction"
                tags: ["bar", "click", "middle", "right", "mouse", "control center", "launcher", "settings", "mute", "volume", "audio"]

                readonly property var clickActions: ["none", "toggle-mute", "control-center", "spotlight", "close-window", "settings", "edit-widgets"]
                readonly property var clickActionOptions: [I18n.tr("None", "bar click action"), I18n.tr("Toggle Mute", "bar click action"), I18n.tr("Toggle Control Center", "bar click action"), I18n.tr("Toggle Launcher", "bar click action"), I18n.tr("Close Active Window", "bar click action"), I18n.tr("Toggle Settings", "bar click action"), I18n.tr("Edit widgets")]

                function optionForAction(action, fallback = "none") {
                    const idx = clickActions.indexOf(action ?? fallback);
                    return clickActionOptions[idx >= 0 ? idx : 0];
                }

                SettingsDropdownRow {
                    text: I18n.tr("Middle click")
                    description: I18n.tr("Choose what middle-clicking empty bar space does")
                    settingKey: "barMiddleClickAction"
                    tags: ["bar", "middle", "click", "mouse", "control center", "launcher", "settings", "close", "mute", "volume", "audio"]
                    resetStore: bar
                    resetKeys: ["middleClickAction"]
                    options: clickActionsCard.clickActionOptions
                    dropdownWidth: Theme.smallBreakpoint / 2
                    currentValue: clickActionsCard.optionForAction(bar.selectedBarConfig?.middleClickAction, "none")
                    onValueChanged: value => {
                        SettingsData.updateBarConfig(bar.selectedBarId, {
                            middleClickAction: clickActionsCard.clickActions[options.indexOf(value)] ?? "none"
                        });
                    }
                }

                SettingsDropdownRow {
                    text: I18n.tr("Right click")
                    description: I18n.tr("Choose what right-clicking empty bar space does")
                    settingKey: "barRightClickAction"
                    tags: ["bar", "right", "click", "mouse", "control center", "launcher", "settings", "close", "mute", "volume", "audio"]
                    resetStore: bar
                    resetKeys: ["rightClickAction"]
                    options: clickActionsCard.clickActionOptions
                    dropdownWidth: Theme.smallBreakpoint / 2
                    currentValue: clickActionsCard.optionForAction(bar.selectedBarConfig?.rightClickAction, "edit-widgets")
                    onValueChanged: value => {
                        SettingsData.updateBarConfig(bar.selectedBarId, {
                            rightClickAction: clickActionsCard.clickActions[options.indexOf(value)] ?? "none"
                        });
                    }
                }

                SettingsToggleRow {
                    text: I18n.tr("Follow mouse")
                    description: I18n.tr("The Control Center opens at the cursor instead of its widget", "bar click action follow mouse description")
                    settingKey: "barClickActionFollowMouse"
                    visible: bar.selectedBarConfig?.middleClickAction === "control-center" || bar.selectedBarConfig?.rightClickAction === "control-center"
                    tags: ["bar", "click", "mouse", "cursor", "position", "anchor", "popout"]
                    checked: bar.selectedBarConfig?.clickActionFollowMouse ?? false
                    onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                            clickActionFollowMouse: checked
                        })
                }
            }
        }

        SettingsDeferred {
            when: dankBarTab.selectedIslandEnabled

            IslandMotionCard {
                store: bar.islandStore
            }
        }

        SettingsAdvancedSection {
            visible: bar.selectedBarConfig?.enabled ?? false

            SettingsDeferred {
                SettingsCard {
                    iconName: "tune"
                    title: I18n.tr("Advanced")
                    settingKey: "barAdvanced"
                    tags: ["bar", "advanced", "overlay", "layer", "click", "through", "maximize", "island", "spring", "motion", "exclusive", "zone", "popup", "gaps"]

                    SettingsToggleRow {
                        settingKey: "barClickThrough"
                        tags: ["clickthrough", "click", "through", "mouse", "input", "mask", "passthrough"]
                        visible: SettingsData.barCanClickThrough(bar.selectedBarConfig)
                        text: I18n.tr("Click through")
                        description: I18n.tr("Clicks on empty bar space reach the windows below", "bar click through toggle description")
                        checked: dankBarTab.clickThroughActive
                        onToggled: toggled => SettingsData.updateBarConfig(bar.selectedBarId, {
                                clickThrough: toggled
                            })
                    }

                    SettingsToggleRow {
                        settingKey: "barUseOverlayLayer"
                        tags: ["bar", "fullscreen", "overlay", "layer"]
                        visible: !bar.selectedBarIsIsland && (!bar.selectedBarFrameStyled || SettingsData.connectedFrameModeActive)
                        text: I18n.tr("Use overlay layer")
                        // The switch also takes the bar out of a connected frame, which the variable doesn't change
                        disabledReason: SettingsData.connectedFrameModeActive && bar.frameStyledScreenCount > 0 ? "" : dankBarTab.layerEnvReason
                        checked: bar.selectedBarConfig?.useOverlayLayer ?? false
                        onToggled: toggled => {
                            SettingsData.updateBarConfig(bar.selectedBarId, {
                                useOverlayLayer: toggled
                            });
                            bar.notifyHorizontalBarChange();
                        }
                    }

                    SettingsToggleRow {
                        settingKey: "barHideOnFullscreen"
                        resetStore: bar
                        resetKeys: ["hideOnFullscreen"]
                        tags: ["bar", "fullscreen", "hide", "visibility"]
                        visible: CompositorService.isNiri && dankBarTab.onOverlayLayer && !bar.selectedBarIsIsland && !bar.selectedBarFrameStyled && !(bar.selectedBarConfig?.autoHide ?? false)
                        text: I18n.tr("Hide bar on fullscreen", "bar visibility toggle")
                        description: I18n.tr("Slide the bar away over fullscreen applications. Move the pointer to the screen edge to reveal it.", "bar fullscreen auto-hide description")
                        checked: bar.selectedBarConfig?.hideOnFullscreen ?? false
                        onToggled: toggled => SettingsData.updateBarConfig(bar.selectedBarId, {
                                hideOnFullscreen: toggled
                            })
                    }

                    SettingsToggleRow {
                        settingKey: "islandUseOverlayLayer"
                        tags: ["island", "fullscreen", "overlay", "layer"]
                        visible: bar.selectedBarIsIsland
                        text: I18n.tr("Use overlay layer")
                        disabledReason: dankBarTab.layerEnvReason
                        checked: bar.islandSetting("islandUseOverlayLayer")
                        onToggled: checked => bar.apply("islandUseOverlayLayer", checked)
                    }

                    SettingsToggleRow {
                        settingKey: "barMaximizeDetection"
                        tags: ["maximize", "gaps", "border", "fullscreen"]
                        visible: CompositorService.supportsBarAutoHideReveal && !bar.selectedBarIsIsland && (!SettingsData.frameEnabled || (!bar.selectedBarFrameStyled && (bar.selectedBarConfig?.gothCornersEnabled ?? false)))
                        text: I18n.tr("Maximize detection")
                        description: I18n.tr("Drops bar gaps and rounding while a window is maximized", "bar maximize detection toggle description")
                        checked: bar.selectedBarConfig?.maximizeDetection ?? true
                        onToggled: toggled => SettingsData.updateBarConfig(bar.selectedBarId, {
                                maximizeDetection: toggled
                            })
                    }

                    SettingsSliderRow {
                        settingKey: "barExclusiveZone"
                        tags: ["exclusive", "zone", "reserved", "offset"]
                        visible: !bar.selectedBarIsIsland && !bar.selectedBarFrameStyled
                        text: I18n.tr("Exclusive zone offset")
                        description: I18n.tr("Grows or shrinks the space windows keep clear", "bar and dock exclusive zone offset slider description")
                        resetStore: bar
                        resetKeys: ["bottomGap"]
                        value: bar.selectedBarConfig?.bottomGap ?? 0
                        minimum: -50
                        maximum: 50
                        unit: "px"
                        onSliderDragFinished: finalValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                                bottomGap: finalValue
                            })
                    }

                    SettingsToggleRow {
                        text: I18n.tr("Auto popup gaps")
                        description: I18n.tr("Gap between the bar and its popouts follows edge spacing", "bar auto popup gaps toggle description")
                        tags: ["popup", "gaps", "auto"]
                        visible: !dankBarTab.popupGapsZeroed
                        checked: bar.selectedBarConfig?.popupGapsAuto ?? true
                        onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                                popupGapsAuto: checked
                            })
                    }

                    SettingsSliderRow {
                        visible: !dankBarTab.popupGapsZeroed && !(bar.selectedBarConfig?.popupGapsAuto ?? true)
                        text: I18n.tr("Gap size")
                        tags: ["popup", "gaps", "size"]
                        resetStore: bar
                        resetKeys: ["popupGapsManual"]
                        unit: "px"
                        value: bar.selectedBarConfig?.popupGapsManual ?? 4
                        minimum: 0
                        maximum: 50
                        onSliderDragFinished: finalValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                                popupGapsManual: finalValue
                            })
                    }

                    SettingsControlledBy {
                        visible: dankBarTab.popoutsConnected
                        target: "appearance"
                        parentModal: dankBarTab.parentModal
                        section: bar.selectedBarIsIsland ? "islandSatellites" : "barCorners"
                        settingLabel: I18n.tr("Auto popup gaps")
                        reason: SettingsReason.disabledBy(I18n.tr("Connected popouts", "bar settings: popouts join the bar or satellite background"))
                    }
                }
            }
        }
    }
}
