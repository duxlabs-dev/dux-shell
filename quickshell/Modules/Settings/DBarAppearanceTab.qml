import QtQuick
import qs.Common
import qs.Services
import qs.DCommon.Widgets
import qs.Modules.Settings.Widgets

Item {
    id: root

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    Component.onCompleted: BlurService.probe()

    property var parentModal: null
    readonly property var outlineColors: ["surfaceText", "secondary", "primary"]
    readonly property var outlineColorLabels: [I18n.tr("Surface"), I18n.tr("Secondary"), I18n.tr("Primary")]
    readonly property var paletteValues: ["default", "bright", "dim"]
    readonly property var satellitePositionValues: ["island", "edges"]
    readonly property bool selectedIslandEnabled: bar.selectedBarIsIsland && (bar.selectedBarConfig?.enabled ?? false)
    readonly property bool selectedIslandFree: bar.selectedBarIsIsland && SettingsData.islandFreePlacement(bar.selectedBarConfig)
    readonly property bool selectedIslandNotch: bar.selectedBarIsIsland && !root.selectedIslandFree && bar.islandSetting("islandNotch")
    readonly property int frameInsetPaddingDisplay: Math.round(SettingsData.frameBarContentGap)
    readonly property var frameBar: SettingsData.frameBarConfig
    readonly property bool satelliteBackgroundShown: bar.selectedSatellitesShown && bar.islandSetting("islandSatelliteBackground")
    // A free island is drawn outside the bar's window, so satellites at the display edges keep no gap to it.
    readonly property bool satelliteGapUsed: bar.selectedSatellitesShown && !(root.selectedIslandFree && bar.islandSetting("islandSatellitePosition") === "edges")
    readonly property bool barSectionsShown: !bar.selectedBarIsIsland || bar.selectedSatellitesShown
    readonly property bool insetPaddingUsed: !bar.selectedBarFrameStyled && root.barSectionsShown
    // The island takes its own corners from the widget style unless Pill shape is on.
    readonly property bool widgetStyleUsed: bar.showsBarWidgets || !bar.islandSetting("islandPillShape")
    readonly property string backgroundReason: {
        const highContrast = SettingsReason.highContrast(bar.selectedBarConfig);
        if (highContrast !== "" || !bar.selectedBarIsIsland)
            return highContrast;
        return ["bright", "dim"].includes(bar.islandSetting("islandPalette")) ? SettingsReason.disabledBy(I18n.tr("Palette", "island settings: surface tone choice")) : "";
    }
    // Satellites and floating widget pills without an opacity of their own take the island's, also under High contrast.
    readonly property bool islandOpacityInherited: (root.satelliteBackgroundShown && bar.islandSetting("islandSatelliteFollowInterfaceStyle")) || (bar.widgetPillsShown && SettingsData.islandPillsFloat(bar.selectedBarConfig) && bar.selectedBarConfig?.widgetFollowInterfaceStyle !== false)
    // A flush bar with goth corners rounds nothing while it spans the whole edge.
    readonly property string cornerStyleReason: {
        const config = bar.selectedBarConfig;
        if (!config?.attachToScreenEdge || !config.gothCornersEnabled)
            return "";
        if ((config.barLengthMode ?? "full") !== "full" || (config.barLengthPadding ?? 0) > 0)
            return "";
        return SettingsReason.disabledBy(I18n.tr("Goth corners"));
    }
    readonly property string connectedPopoutsReason: {
        switch (SettingsData.barPopoutsBlocker(bar.selectedBarConfig)) {
        case "frame":
            return SettingsReason.disabledBy(I18n.tr("Frame"));
        case "disabled":
            return SettingsReason.requires(bar.selectedBarName);
        case "hidden":
            return SettingsReason.requires(SettingsReason.path(I18n.tr("General", "adjective, settings page and section title for general options"), I18n.tr("Manual show/hide")));
        case "layerEnv":
            return SettingsReason.disabledBy(SettingsData.barLayerEnv(bar.selectedBarConfig));
        case "opacity":
            return SettingsReason.disabledBy(I18n.tr("Opacity"));
        case "noSatellites":
            return SettingsReason.requires(I18n.tr("Satellites", "island settings: satellite widgets card title"));
        case "background":
            return SettingsReason.requires(I18n.tr("Background", "island settings: satellite background toggle"));
        default:
            return "";
        }
    }

    function updateFrameBar(updates) {
        if (!frameBar)
            return;
        SettingsData.updateBarConfig(frameBar.id, updates);
    }

    BarSelectionState {
        id: bar
    }

    // Satellites shows and hides rows above its own card. The page scrolls along meanwhile, so the switch stays in place.
    Timer {
        id: satellitesHold

        property real lastY: 0

        interval: Timing.settleShort
    }

    SettingsPage {
        id: mainColumn

        SettingsDeferred {
            when: SettingsData.frameEnabled

            SettingsCard {
                iconName: "border_outer"
                title: I18n.tr("Frame")
                settingKey: "frameBorder"
                collapsible: true

                SettingsToggleSliderRow {
                    settingKey: "frameRounding"
                    tags: ["frame", "border", "rounding", "radius", "corner", "window", "match", "follow", "strength"]
                    text: I18n.tr("Override frame radius", "toggle: stop the frame radius following the window radius")
                    sliderText: I18n.tr("Radius", "corner radius slider label")
                    checked: SettingsData.frameRounding >= 0
                    value: Theme.frameRadius
                    minimum: 0
                    maximum: Math.min(100, Math.floor(Theme.windowCornerLimit))
                    unit: "px"
                    onToggled: checked => SettingsData.set("frameRounding", checked ? Math.round(Theme.frameRadius) : -1)
                    onSliderDragFinished: v => SettingsData.set("frameRounding", v)
                }

                SettingsSliderRow {
                    settingKey: "frameThickness"
                    tags: ["frame", "border", "thickness", "size", "width"]
                    text: I18n.tr("Thickness")
                    unit: "px"
                    minimum: 2
                    maximum: 100
                    step: 1
                    value: SettingsData.frameThickness
                    onSliderDragFinished: v => SettingsData.set("frameThickness", v)
                }

                SettingsSliderRow {
                    settingKey: "frameBarSize"
                    tags: ["frame", "bar", "thickness", "size", "height", "width"]
                    text: I18n.tr("Bar size")
                    unit: "px"
                    minimum: 24
                    maximum: 100
                    step: 1
                    value: SettingsData.frameBarSize
                    onSliderDragFinished: v => SettingsData.set("frameBarSize", v)
                }

                SettingsSliderRow {
                    settingKey: "frameBarInsetPadding"
                    tags: ["frame", "bar", "edge", "inset", "padding", "corner", "end"]
                    text: I18n.tr("Bar inset padding")
                    description: I18n.tr("Gap between the bar ends and the outermost widgets", "bar inset padding slider description")
                    minimumLabel: I18n.tr("Edge to edge", "slider minimum label, bar touches the screen edges")
                    unit: "px"
                    minimum: 0
                    maximum: 100
                    step: 1
                    value: root.frameInsetPaddingDisplay
                    onSliderDragFinished: v => SettingsData.set("frameBarInsetPadding", v)
                }

                SettingsToggleRow {
                    id: frameBlurToggle
                    settingKey: "frameBlurEnabled"
                    tags: ["frame", "blur", "background", "glass", "transparency", "frosted"]
                    text: I18n.tr("Blur")
                    checked: SettingsData.frameBlurEnabled
                    onToggled: checked => SettingsData.set("frameBlurEnabled", checked)
                    disabledReason: SettingsData.blurEnabled ? "" : SettingsReason.requires(I18n.tr("Background blur"))
                    visible: BlurService.available
                }

                SettingsControlledBy {
                    visible: BlurService.available && !SettingsData.blurEnabled
                    target: "surfaces"
                    parentModal: root.parentModal
                    section: "blurEnabled"
                    settingLabel: I18n.tr("Background blur")
                }

                SurfaceColorRow {
                    settingKey: "frameSurfaceColor"
                    tags: ["frame", "background", "color", "surface"]
                    visible: !!root.frameBar
                    text: I18n.tr("Background")
                    defaultColor: Theme.hostSurface
                    currentMode: root.frameBar?.surfaceColor ?? "default"
                    customColor: root.frameBar?.surfaceCustomColor ?? SettingsData.barConfigDefault("surfaceCustomColor")
                    pickerTitle: I18n.tr("Background")
                    modified: (root.frameBar?.surfaceColor ?? "default") !== "default"
                    resetByKeys: false
                    onResetRequested: root.updateFrameBar({
                        surfaceColor: "default",
                        surfaceCustomColor: SettingsData.barConfigDefault("surfaceCustomColor")
                    })
                    onModeSelected: mode => root.updateFrameBar({
                            surfaceColor: mode
                        })
                    onCustomColorSelected: selectedColor => root.updateFrameBar({
                            surfaceCustomColor: selectedColor.toString()
                        })
                }

                OpacityOverrideRow {
                    settingKey: "frameSurfaceOpacity"
                    tags: ["frame", "opacity", "transparency", "override", "interface", "style"]
                    visible: !!root.frameBar
                    config: root.frameBar
                }
            }
        }

        SettingsDeferred {
            when: (bar.selectedBarConfig?.enabled ?? false) && (!bar.selectedBarFrameStyled || bar.selectedBarIsIsland)

            SettingsCard {
                iconName: "rounded_corner"
                title: I18n.tr("Surface")
                settingKey: "barCorners"
                tags: ["background", "opacity", "corners", "rounded", "goth", "shadow", "palette", "contrast"]

                SettingsButtonGroupRow {
                    settingKey: "islandPalette"
                    tags: ["island", "appearance", "palette", "surface", "bright", "dim"]
                    visible: bar.selectedBarIsIsland
                    disabledReason: SettingsReason.highContrast(bar.selectedBarConfig)
                    resetStore: bar
                    resetKeys: ["islandPalette"]
                    text: I18n.tr("Palette", "island settings: surface tone choice")
                    model: [I18n.tr("Default", "island settings: default surface tone"), I18n.tr("Bright", "island settings: bright surface tone"), I18n.tr("Dim", "island settings: dim surface tone")]
                    values: root.paletteValues
                    value: bar.islandSetting("islandPalette")
                    fallbackValue: "default"
                    onValueSelected: value => bar.apply("islandPalette", value)
                }

                SettingsToggleRow {
                    settingKey: "islandHighContrast"
                    tags: ["island", "appearance", "contrast", "accessibility", "outline"]
                    visible: bar.selectedBarIsIsland
                    text: I18n.tr("High contrast", "island settings: high contrast toggle")
                    checked: bar.islandSetting("islandHighContrast")
                    onToggled: checked => bar.apply("islandHighContrast", checked)
                }

                SurfaceColorRow {
                    settingKey: "barSurfaceColor"
                    tags: ["background", "color", "surface", "bar", "material"]
                    resetStore: bar
                    resetKeys: ["surfaceColor", "surfaceCustomColor"]
                    text: I18n.tr("Background")
                    disabledReason: root.backgroundReason
                    defaultColor: Theme.hostSurface
                    currentMode: bar.selectedBarConfig?.surfaceColor ?? "default"
                    customColor: bar.selectedBarConfig?.surfaceCustomColor ?? SettingsData.barConfigDefault("surfaceCustomColor")
                    pickerTitle: I18n.tr("Background")
                    onModeSelected: mode => bar.apply("surfaceColor", mode)
                    onCustomColorSelected: selectedColor => bar.apply("surfaceCustomColor", selectedColor.toString())
                }

                OpacityOverrideRow {
                    settingKey: "barOpacity"
                    tags: ["opacity", "transparency", "override", "interface", "style", "island"]
                    config: bar.selectedBarConfig
                    disabledReason: root.islandOpacityInherited ? "" : SettingsReason.highContrast(bar.selectedBarConfig)
                }

                SettingsButtonGroupRow {
                    settingKey: "barCornerStyle"
                    tags: ["rounded", "square", "corners"]
                    text: I18n.tr("Corner style")
                    visible: !bar.selectedBarFrameSanitized && !bar.selectedBarIsIsland
                    disabledReason: root.cornerStyleReason
                    resetStore: bar
                    resetKeys: ["squareCorners"]
                    model: [I18n.tr("Rounded", "bar corner style option"), I18n.tr("Square", "bar corner style option")]
                    values: [false, true]
                    value: bar.selectedBarConfig?.squareCorners ?? false
                    onValueSelected: value => SettingsData.updateBarConfig(bar.selectedBarId, {
                            squareCorners: value
                        })
                }

                SettingsButtonGroupRow {
                    settingKey: "barEdgePlacement"
                    tags: ["attached", "edge", "screen", "flush", "floating", "gap"]
                    text: I18n.tr("Placement", "bar settings: floating off the screen edge or flush against it")
                    visible: !bar.selectedBarFrameSanitized && !bar.selectedBarIsIsland
                    resetStore: bar
                    resetKeys: ["attachToScreenEdge"]
                    model: [I18n.tr("Floating", "bar placement option: gap between the bar and the screen edge"), I18n.tr("Flush", "bar placement option: bar touches the screen edge")]
                    values: [false, true]
                    value: bar.selectedBarConfig?.attachToScreenEdge ?? false
                    onValueSelected: value => SettingsData.updateBarConfig(bar.selectedBarId, {
                            attachToScreenEdge: value
                        })
                }

                SettingsToggleRow {
                    settingKey: "barGothCorners"
                    tags: ["goth", "corners", "concave", "cutout"]
                    text: I18n.tr("Goth corners")
                    description: I18n.tr("Adds concave curves where the bar meets the screen edge", "bar goth corners toggle description")
                    visible: !bar.selectedBarFrameSanitized && !bar.selectedBarIsIsland
                    checked: bar.selectedBarConfig?.gothCornersEnabled ?? false
                    onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                            gothCornersEnabled: checked
                        })
                }

                SettingsToggleSliderRow {
                    settingKey: "barGothCornerRadius"
                    resetStore: bar
                    text: I18n.tr("Custom radius")
                    sliderText: I18n.tr("Radius")
                    tags: ["goth", "corners", "radius"]
                    visible: (bar.selectedBarConfig?.gothCornersEnabled ?? false) && !bar.selectedBarFrameSanitized && !bar.selectedBarIsIsland
                    valueKeys: ["gothCornerRadiusValue"]
                    checked: bar.selectedBarConfig?.gothCornerRadiusOverride ?? false
                    unit: "px"
                    value: bar.selectedBarConfig?.gothCornerRadiusValue ?? 12
                    minimum: 0
                    maximum: 64
                    onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                            gothCornerRadiusOverride: checked
                        })
                    onSliderDragFinished: finalValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                            gothCornerRadiusValue: finalValue
                        })
                }

                SettingsToggleRow {
                    settingKey: "connectedPopouts"
                    tags: ["connected", "popout", "popup", "gaps"]
                    text: I18n.tr("Connected popouts", "bar settings: popouts join the bar or satellite background")
                    visible: !SettingsData.frameEnabled && !bar.selectedBarIsIsland
                    disabledReason: root.connectedPopoutsReason
                    checked: bar.selectedBarConfig?.connectedPopouts ?? false
                    onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                            connectedPopouts: checked
                        })
                }

                SettingsControlledBy {
                    visible: !bar.selectedBarFrameSanitized && !bar.selectedBarIsIsland
                    target: "shadows"
                    parentModal: root.parentModal
                    section: "barShadow"
                    settingLabel: I18n.tr("Shadow", "bar shadow settings card")
                }

                SettingsControlledBy {
                    visible: bar.selectedBarFrameSanitized && !bar.selectedBarFrameStyled && !bar.selectedBarIsIsland
                    parentModal: root.parentModal
                    section: "frameBorder"
                    settingLabel: [I18n.tr("Corner style"), I18n.tr("Border", "noun, settings toggle card title for an outline around a surface"), I18n.tr("Shadow", "bar shadow settings card")].join(" · ")
                    reason: I18n.tr("Disabled by Frame Mode")
                }
            }
        }

        SettingsDeferred {
            when: (bar.selectedBarConfig?.enabled ?? false) && !bar.selectedBarFrameSanitized && !bar.selectedBarIsIsland

            SettingsToggleCard {
                settingKey: "barBorder"
                iconName: "border_style"
                title: I18n.tr("Border", "noun, settings toggle card title for an outline around a surface")
                checked: bar.selectedBarConfig?.borderEnabled ?? false
                onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                        borderEnabled: checked
                    })

                SettingsButtonGroupRow {
                    settingKey: "barBorderColor"
                    text: I18n.tr("Color")
                    resetStore: bar
                    resetKeys: ["borderColor"]
                    model: root.outlineColorLabels
                    currentIndex: Math.max(0, root.outlineColors.indexOf(bar.selectedBarConfig?.borderColor || "surfaceText"))
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        SettingsData.updateBarConfig(bar.selectedBarId, {
                            borderColor: root.outlineColors[index]
                        });
                    }
                }

                SettingsSliderRow {
                    settingKey: "barBorderOpacity"
                    text: I18n.tr("Opacity")
                    resetStore: bar
                    resetKeys: ["borderOpacity"]
                    value: (bar.selectedBarConfig?.borderOpacity ?? 1.0) * 100
                    minimum: 0
                    maximum: 100
                    onSliderDragFinished: finalValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                            borderOpacity: finalValue / 100
                        })
                }

                SettingsSliderRow {
                    settingKey: "barBorderThickness"
                    text: I18n.tr("Thickness")
                    resetStore: bar
                    resetKeys: ["borderThickness"]
                    value: bar.selectedBarConfig?.borderThickness ?? 1
                    minimum: 1
                    maximum: 10
                    unit: "px"
                    onSliderDragFinished: finalValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                            borderThickness: finalValue
                        })
                }
            }
        }

        SettingsDeferred {
            when: bar.selectedBarConfig?.enabled ?? false

            SettingsCard {
                iconName: "space_bar"
                title: I18n.tr("Size & spacing")
                settingKey: "barSpacing"
                tags: ["size", "scale", "font", "icon", "spacing", "padding", "inset", "length"]

                SettingsSliderRow {
                    settingKey: "islandCompactThickness"
                    tags: ["island", "placement", "compact", "height", "width", "thickness", "size", "satellite"]
                    visible: bar.selectedBarIsIsland
                    resetStore: bar
                    resetKeys: ["islandCompactThickness"]
                    text: bar.selectedBarIsVertical ? I18n.tr("Width") : I18n.tr("Height")
                    unit: "px"
                    minimum: 24
                    maximum: 72
                    step: 1
                    value: bar.islandSetting("islandCompactThickness")
                    onSliderValueChanged: value => bar.apply("islandCompactThickness", value)
                }

                SettingsSliderRow {
                    settingKey: "barSize"
                    tags: ["size", "thickness", "height", "inner"]
                    visible: root.barSectionsShown
                    text: I18n.tr("Size")
                    resetStore: bar
                    resetKeys: ["innerPadding"]
                    value: bar.selectedBarConfig?.innerPadding ?? SettingsData.barInnerPaddingDefault
                    minimum: -8
                    maximum: 24
                    unit: "px"
                    onSliderDragFinished: finalValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                            innerPadding: finalValue
                        })
                }

                SettingsSliderRow {
                    settingKey: "barFontScale"
                    tags: ["font", "text", "scale", "size"]
                    visible: bar.showsBarWidgets
                    text: I18n.tr("Font scale")
                    resetStore: bar
                    resetKeys: ["fontScale"]
                    value: Math.round((bar.selectedBarConfig?.fontScale ?? 1.0) * 100)
                    minimum: 50
                    maximum: 200
                    onSliderValueChanged: newValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                            fontScale: newValue / 100
                        })
                }

                SettingsSliderRow {
                    settingKey: "barIconScale"
                    tags: ["icon", "scale", "size"]
                    visible: bar.showsBarWidgets
                    text: I18n.tr("Icon scale")
                    resetStore: bar
                    resetKeys: ["iconScale"]
                    value: Math.round((bar.selectedBarConfig?.iconScale ?? 1.0) * 100)
                    minimum: 50
                    maximum: 200
                    onSliderValueChanged: newValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                            iconScale: newValue / 100
                        })
                }

                SettingsSliderRow {
                    settingKey: "barEdgeSpacing"
                    visible: !bar.selectedBarFrameStyled && !bar.selectedBarIsIsland
                    text: I18n.tr("Edge spacing")
                    tags: ["edge", "spacing", "gap", "margin"]
                    resetStore: bar
                    resetKeys: ["spacing"]
                    value: bar.selectedBarConfig?.spacing ?? 4
                    minimum: 0
                    maximum: 32
                    unit: "px"
                    onSliderDragFinished: finalValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                            spacing: finalValue
                        })
                }

                SettingsRow {
                    settingKey: "barLengthMode"
                    tags: ["bar", "width", "height", "length", "fit", "full", "custom", "percent", "compact", "widgets", "hug", "shrink"]
                    title: bar.selectedBarIsVertical ? I18n.tr("Height") : I18n.tr("Width")
                    visible: !bar.selectedBarFrameStyled && !bar.selectedBarIsIsland
                    resetStore: bar
                    resetKeys: ["barLengthMode", "barLengthPercent"]

                    body: SettingsLayoutPicker {
                        barLength: true
                        vertical: bar.selectedBarIsVertical
                        choices: [
                            {
                                key: "full",
                                label: I18n.tr("Full", "bar length option, the bar spans the whole edge")
                            },
                            {
                                key: "percent",
                                label: I18n.tr("Custom", "bar length option, the bar spans a percentage of the edge")
                            },
                            {
                                key: "fit",
                                label: I18n.tr("Fit", "bar length option, the bar spans only its widgets")
                            }
                        ]
                        selectedKey: bar.selectedBarConfig?.barLengthMode ?? "full"
                        onSelected: key => SettingsData.updateBarConfig(bar.selectedBarId, {
                                barLengthMode: key
                            })
                    }
                }

                SettingsSliderRow {
                    settingKey: "barLengthPercent"
                    tags: ["bar", "width", "height", "length", "percent", "custom"]
                    visible: !bar.selectedBarFrameStyled && !bar.selectedBarIsIsland && (bar.selectedBarConfig?.barLengthMode ?? "full") === "percent"
                    text: I18n.tr("Percentage")
                    resetStore: bar
                    resetKeys: ["barLengthPercent"]
                    unit: "%"
                    minimum: 10
                    maximum: 100
                    value: bar.selectedBarConfig?.barLengthPercent ?? 80
                    onSliderDragFinished: finalValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                            barLengthPercent: finalValue
                        })
                }

                SettingsSliderRow {
                    settingKey: "barLengthPadding"
                    visible: !bar.selectedBarFrameStyled && !bar.selectedBarIsIsland && (bar.selectedBarConfig?.barLengthMode ?? "full") === "full"
                    text: I18n.tr("Length padding")
                    description: I18n.tr("Shortens the bar at both ends", "bar length padding slider description")
                    tags: ["bar", "length", "padding", "size", "shorter", "ends"]
                    resetStore: bar
                    resetKeys: ["barLengthPadding"]
                    unit: "px"
                    minimum: 0
                    maximum: 512
                    value: bar.selectedBarConfig?.barLengthPadding ?? 0
                    onSliderDragFinished: finalValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                            barLengthPadding: finalValue
                        })
                }

                SettingsSliderRow {
                    settingKey: "barInsetPadding"
                    visible: root.insetPaddingUsed
                    text: I18n.tr("Inset padding")
                    description: I18n.tr("Gap between the bar ends and the outermost widgets", "bar inset padding slider description")
                    tags: ["bar", "padding", "inset", "edge", "corner", "end", "gap"]
                    minimumLabel: I18n.tr("Edge to edge", "slider minimum label, bar touches the screen edges")
                    resetStore: SettingsData.barInsetPaddingSyncAll ? SettingsData : bar
                    resetKeys: SettingsData.barInsetPaddingSyncAll ? ["barInsetPaddingShared"] : ["barInsetPadding"]
                    unit: "px"
                    minimum: 0
                    maximum: 48
                    value: bar.insetPadDisplayValue
                    onSliderDragFinished: finalValue => {
                        if (SettingsData.barInsetPaddingSyncAll) {
                            SettingsData.set("barInsetPaddingShared", finalValue);
                            return;
                        }
                        SettingsData.updateBarConfig(bar.selectedBarId, {
                            barInsetPadding: finalValue
                        });
                    }
                }

                SettingsToggleRow {
                    settingKey: "barInsetPaddingSyncAll"
                    visible: root.insetPaddingUsed && SettingsData.edgeBarConfigCount > 1
                    text: I18n.tr("Sync inset padding")
                    tags: ["bar", "padding", "inset", "edge", "sync", "all", "global"]
                    checked: SettingsData.barInsetPaddingSyncAll
                    onToggled: checked => SettingsData.set("barInsetPaddingSyncAll", checked)
                }
            }
        }

        SettingsDeferred {
            when: root.selectedIslandEnabled

            IslandHomeCard {
                store: bar.islandStore
                parentModal: root.parentModal
            }
        }

        SettingsDeferred {
            when: root.selectedIslandEnabled

            IslandWidgetsCard {
                store: bar.islandStore
            }
        }

        SettingsDeferred {
            when: root.selectedIslandEnabled

            IslandAppearanceCard {
                store: bar.islandStore
            }
        }

        SettingsDeferred {
            id: satellitesSlot

            when: root.selectedIslandEnabled
            onYChanged: {
                if (!satellitesHold.running)
                    return;
                mainColumn.contentY += y - satellitesHold.lastY;
                satellitesHold.lastY = y;
            }

            SettingsCard {
                iconName: "widgets"
                title: I18n.tr("Satellites", "island settings: satellite widgets card title")
                settingKey: "islandSatellites"
                collapsible: true
                expanded: true

                SettingsToggleRow {
                    settingKey: "islandSatellitesEnabled"
                    tags: ["island", "satellite", "widgets", "left", "right"]
                    text: I18n.tr("Show", "island settings: satellite widgets toggle")
                    checked: bar.islandSetting("islandSatellitesEnabled")
                    onToggled: checked => {
                        satellitesHold.lastY = satellitesSlot.y;
                        satellitesHold.restart();
                        bar.apply("islandSatellitesEnabled", checked);
                    }
                }

                SettingsButtonGroupRow {
                    settingKey: "islandSatellitePosition"
                    tags: ["island", "satellite", "widgets", "position", "edges", "center"]
                    resetStore: bar
                    resetKeys: ["islandSatellitePosition"]
                    text: I18n.tr("Position", "island settings: position card title")
                    model: [I18n.tr("Near island", "island settings: satellites hug the island"), I18n.tr("Display edges", "island settings: satellites sit at screen edges")]
                    values: root.satellitePositionValues
                    value: bar.islandSetting("islandSatellitePosition")
                    fallbackValue: "island"
                    visible: bar.selectedSatellitesShown
                    onValueSelected: value => bar.apply("islandSatellitePosition", value)
                }

                SettingsToggleRow {
                    settingKey: "islandSatelliteBackground"
                    tags: ["island", "satellite", "widgets", "background", "chrome"]
                    text: I18n.tr("Background", "island settings: satellite background toggle")
                    checked: bar.islandSetting("islandSatelliteBackground")
                    visible: bar.selectedSatellitesShown
                    onToggled: checked => bar.apply("islandSatelliteBackground", checked)
                }

                SettingsToggleRow {
                    settingKey: "islandSatelliteGothCorners"
                    tags: ["island", "satellite", "goth", "corners", "wing", "sweep"]
                    text: I18n.tr("Goth corners", "island settings: satellite goth corners toggle")
                    checked: bar.islandSetting("islandSatelliteGothCorners")
                    visible: root.satelliteBackgroundShown
                    onToggled: checked => bar.apply("islandSatelliteGothCorners", checked)
                }

                SettingsToggleSliderRow {
                    resetStore: bar
                    settingKey: "islandGothCornerRadius"
                    tags: ["island", "satellite", "notch", "goth", "corners", "radius", "sweep", "size"]
                    valueKeys: ["gothCornerRadiusValue"]
                    text: I18n.tr("Custom radius")
                    sliderText: I18n.tr("Radius")
                    checked: bar.selectedBarConfig?.gothCornerRadiusOverride ?? false
                    unit: "px"
                    minimum: 0
                    maximum: 64
                    step: 1
                    value: bar.selectedBarConfig?.gothCornerRadiusValue ?? SettingsData.barConfigDefault("gothCornerRadiusValue")
                    visible: (root.satelliteBackgroundShown && bar.islandSetting("islandSatelliteGothCorners")) || root.selectedIslandNotch
                    onToggled: checked => bar.apply("gothCornerRadiusOverride", checked)
                    onSliderDragFinished: finalValue => bar.apply("gothCornerRadiusValue", finalValue)
                }

                SettingsToggleRow {
                    settingKey: "connectedPopoutsSatellites"
                    tags: ["island", "satellite", "connected", "popout", "popup", "widgets"]
                    text: I18n.tr("Connected popouts", "bar settings: popouts join the bar or satellite background")
                    checked: bar.selectedBarConfig?.connectedPopouts ?? false
                    visible: !SettingsData.frameEnabled && bar.selectedSatellitesShown
                    disabledReason: root.connectedPopoutsReason
                    onToggled: checked => bar.apply("connectedPopouts", checked)
                }

                SettingsToggleSliderRow {
                    resetStore: bar
                    settingKey: "islandSatelliteTransparency"
                    tags: ["island", "satellite", "background", "opacity", "transparency", "blur", "override", "interface", "style"]
                    valueKeys: ["islandSatelliteTransparency"]
                    text: I18n.tr("Override", "verb, toggle to override the global setting for this item")
                    sliderText: I18n.tr("Opacity")
                    description: I18n.tr("Opacity", "island settings: satellite background opacity slider")
                    checked: !bar.islandSetting("islandSatelliteFollowInterfaceStyle")
                    minimum: 0
                    maximum: 100
                    step: 1
                    value: Math.round(SettingsData.islandSatelliteTransparency(bar.selectedBarConfig) * 100)
                    visible: root.satelliteBackgroundShown
                    onToggled: checked => bar.apply("islandSatelliteFollowInterfaceStyle", !checked)
                    onSliderValueChanged: value => bar.apply("islandSatelliteTransparency", value / 100)
                }

                SettingsSliderRow {
                    settingKey: "islandSatelliteGap"
                    tags: ["island", "satellite", "widgets", "gap", "spacing"]
                    resetStore: bar
                    resetKeys: ["islandSatelliteGap"]
                    text: I18n.tr("Gap", "island settings: satellite to island gap slider")
                    unit: "px"
                    minimum: 0
                    maximum: 48
                    step: 1
                    value: bar.islandSetting("islandSatelliteGap")
                    visible: root.satelliteGapUsed
                    onSliderValueChanged: value => bar.apply("islandSatelliteGap", value)
                }
            }
        }

        SettingsDeferred {
            when: (bar.selectedBarConfig?.enabled ?? false) && root.widgetStyleUsed

            SettingsCard {
                iconName: "widgets"
                title: I18n.tr("Widgets")
                settingKey: "barWidgets"
                tags: ["widget", "style", "pills", "segments", "opacity", "padding", "maximize"]

                SettingsRow {
                    settingKey: "barWidgetStyle"
                    tags: ["widget", "style", "segments", "pills", "flat", "connected", "group"]
                    title: I18n.tr("Widget style")
                    resetStore: bar
                    resetKeys: ["widgetStyle"]

                    body: SettingsLayoutPicker {
                        widgetStyle: true
                        choices: [
                            {
                                key: "pills",
                                label: I18n.tr("Pills", "bar widget style option")
                            },
                            {
                                key: "segments",
                                label: I18n.tr("Segments", "bar widget style option")
                            },
                            {
                                key: "flat",
                                label: I18n.tr("Flat", "adjective, bar widget style option")
                            }
                        ]
                        selectedKey: bar.selectedBarConfig?.widgetStyle ?? "pills"
                        onSelected: key => SettingsData.updateBarConfig(bar.selectedBarId, {
                                widgetStyle: key
                            })
                    }
                }

                SettingsToggleRow {
                    settingKey: "barNoBackground"
                    tags: ["transparent", "background", "invisible"]
                    visible: root.barSectionsShown
                    text: I18n.tr("Background")
                    checked: !(bar.selectedBarConfig?.noBackground ?? false)
                    onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                            noBackground: !checked
                        })
                }

                SettingsToggleSliderRow {
                    settingKey: "barWidgetTransparency"
                    resetStore: bar
                    text: I18n.tr("Override", "verb, toggle to override the global setting for this item")
                    sliderText: I18n.tr("Opacity")
                    description: I18n.tr("Opacity")
                    tags: ["widget", "opacity", "transparency", "override", "foreground", "interface", "style"]
                    visible: bar.widgetPillsShown
                    valueKeys: ["widgetTransparency"]
                    checked: bar.selectedBarConfig?.widgetFollowInterfaceStyle === false
                    value: Math.round(SettingsData.barWidgetTransparency(bar.selectedBarConfig) * 100)
                    minimum: 0
                    maximum: 100
                    onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                            widgetFollowInterfaceStyle: !checked
                        })
                    onSliderDragFinished: finalValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                            widgetTransparency: finalValue / 100
                        })
                }

                SettingsSliderRow {
                    settingKey: "barWidgetPadding"
                    visible: bar.showsBarWidgets
                    text: I18n.tr("Padding")
                    tags: ["widget", "padding", "spacing", "compact", "remove"]
                    resetStore: bar
                    resetKeys: ["widgetPadding"]
                    value: bar.selectedBarConfig?.widgetPadding ?? SettingsData.barWidgetPaddingDefault
                    minimum: 0
                    maximum: 32
                    unit: "px"
                    onSliderValueChanged: newValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                            widgetPadding: newValue
                        })
                }

                SettingsToggleRow {
                    settingKey: "barMaximizeWidgetIcons"
                    tags: ["maximize", "icons", "stretch"]
                    visible: bar.showsBarWidgets
                    text: I18n.tr("Maximize widget icons")
                    checked: bar.selectedBarConfig?.maximizeWidgetIcons ?? false
                    onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                            maximizeWidgetIcons: checked
                        })
                }

                SettingsToggleRow {
                    settingKey: "barMaximizeWidgetText"
                    tags: ["maximize", "text", "stretch"]
                    visible: bar.showsBarWidgets
                    text: I18n.tr("Maximize widget text")
                    checked: bar.selectedBarConfig?.maximizeWidgetText ?? false
                    onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                            maximizeWidgetText: checked
                        })
                }
            }
        }

        SettingsDeferred {
            when: (bar.selectedBarConfig?.enabled ?? false) && bar.showsBarWidgets

            SettingsToggleCard {
                settingKey: "barWidgetOutline"
                iconName: "highlight"
                title: I18n.tr("Widget outline")
                disabledReason: bar.widgetPillsShown ? "" : SettingsReason.requires(SettingsReason.path(root.barSectionsShown ? I18n.tr("Widgets") : I18n.tr("Island widgets", "bar widget settings: widgets in the collapsed island"), I18n.tr("Background")))
                checked: bar.selectedBarConfig?.widgetOutlineEnabled ?? false
                onToggled: checked => SettingsData.updateBarConfig(bar.selectedBarId, {
                        widgetOutlineEnabled: checked
                    })

                SettingsButtonGroupRow {
                    settingKey: "barWidgetOutlineColor"
                    text: I18n.tr("Color")
                    resetStore: bar
                    resetKeys: ["widgetOutlineColor"]
                    model: root.outlineColorLabels
                    currentIndex: {
                        const index = root.outlineColors.indexOf(bar.selectedBarConfig?.widgetOutlineColor || "primary");
                        return index >= 0 ? index : 2;
                    }
                    onSelectionChanged: (index, selected) => {
                        if (!selected)
                            return;
                        SettingsData.updateBarConfig(bar.selectedBarId, {
                            widgetOutlineColor: root.outlineColors[index]
                        });
                    }
                }

                SettingsSliderRow {
                    settingKey: "barWidgetOutlineOpacity"
                    text: I18n.tr("Opacity")
                    resetStore: bar
                    resetKeys: ["widgetOutlineOpacity"]
                    value: (bar.selectedBarConfig?.widgetOutlineOpacity ?? 1.0) * 100
                    minimum: 0
                    maximum: 100
                    onSliderDragFinished: finalValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                            widgetOutlineOpacity: finalValue / 100
                        })
                }

                SettingsSliderRow {
                    settingKey: "barWidgetOutlineThickness"
                    text: I18n.tr("Thickness")
                    resetStore: bar
                    resetKeys: ["widgetOutlineThickness"]
                    value: bar.selectedBarConfig?.widgetOutlineThickness ?? 1
                    minimum: 1
                    maximum: 10
                    unit: "px"
                    onSliderDragFinished: finalValue => SettingsData.updateBarConfig(bar.selectedBarId, {
                            widgetOutlineThickness: finalValue
                        })
                }
            }
        }

        SettingsDeferred {
            SettingsCard {
                iconName: "format_color_fill"
                title: I18n.tr("Widget colors")
                settingKey: "widgetStyling"
                tags: ["widget", "background", "color", "colorful", "text", "all", "bars"]

                WidgetTextStyleRow {}

                ColorDropdownRow {
                    tags: ["widget", "icon", "color", "tint", "accent", "primary", "plugin"]
                    settingKey: "widgetIconColor"
                    resetKeys: ["widgetIconColor", "widgetIconCustomColor"]
                    text: I18n.tr("Icons")
                    pickerTitle: I18n.tr("Choose color", "color picker title")
                    defaultColor: Theme.surfaceText
                    options: [({
                                "value": "default",
                                "label": I18n.tr("Default")
                            }), ({
                                "value": "primary",
                                "label": I18n.tr("Primary")
                            }), ({
                                "value": "secondary",
                                "label": I18n.tr("Secondary")
                            }), ({
                                "value": "tertiary",
                                "label": I18n.tr("Tertiary")
                            }), ({
                                "value": "custom",
                                "label": I18n.tr("Custom")
                            })]
                    currentMode: SettingsData.widgetIconColor
                    customColor: SettingsData.widgetIconCustomColor
                    onModeSelected: mode => SettingsData.set("widgetIconColor", mode)
                    onCustomColorSelected: selectedColor => SettingsData.set("widgetIconCustomColor", selectedColor.toString())
                }

                ColorDropdownRow {
                    tags: ["widget", "icon", "active", "state", "color", "accent", "connected", "enabled", "plugin"]
                    settingKey: "widgetActiveColor"
                    resetKeys: ["widgetActiveColor", "widgetActiveCustomColor"]
                    text: I18n.tr("Active color")
                    options: [({
                                "value": "primary",
                                "label": I18n.tr("Primary")
                            }), ({
                                "value": "secondary",
                                "label": I18n.tr("Secondary")
                            }), ({
                                "value": "tertiary",
                                "label": I18n.tr("Tertiary")
                            }), ({
                                "value": "none",
                                "label": I18n.tr("None")
                            }), ({
                                "value": "custom",
                                "label": I18n.tr("Custom")
                            })]
                    currentMode: SettingsData.widgetActiveColor
                    customColor: SettingsData.widgetActiveCustomColor
                    onModeSelected: mode => SettingsData.set("widgetActiveColor", mode)
                    onCustomColorSelected: selectedColor => SettingsData.set("widgetActiveCustomColor", selectedColor.toString())
                }

                WidgetBackgroundRow {}

                WidgetBackgroundStrengthRow {}
            }
        }
    }
}
