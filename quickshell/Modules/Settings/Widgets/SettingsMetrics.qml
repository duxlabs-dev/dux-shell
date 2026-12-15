pragma Singleton

import QtQuick
import qs.Common
import qs.DCommon.Settings as DSettings

DSettings.SettingsTokens {
    readonly property real sidebarWidth: 336
    readonly property real compactBreakpoint: 700
    readonly property real splitBreakpoint: sidebarWidth + windowMinWidth
    readonly property real mediaMaxWidth: 720
    readonly property real lockPreviewMaxWidth: 1080
    readonly property real windowWidth: 1100
    readonly property real windowHeight: 940
    readonly property real windowMinWidth: 500
    readonly property real windowMinHeight: 400
    readonly property real formDialogWidth: 640
    readonly property real searchSheetHeightRatio: 0.85
    readonly property real pagePaddingH: Theme.spacingXL + Theme.spacingL
    readonly property real paneMargin: Theme.windowInset
    readonly property real panePadding: Theme.spacingXL
    readonly property real paneRadius: Theme.cornerRadiusL
    // Centers the page title on the sidebar search field
    readonly property real pageHeaderHeight: Theme.fieldHeightLarge + paneMargin * 2
    readonly property real heroPadding: rowPaddingV
    readonly property real navIconSize: Theme.avatarSize
    readonly property bool navIconBadges: !Theme.classicStyle
    readonly property real navItemMinHeight: rowMinHeight
    readonly property real sidebarGroupGap: Theme.spacingM
    readonly property real searchBarGap: Theme.spacingM
    readonly property real avatarSize: 64
    readonly property real ownAvatarSize: 80
    readonly property real splitDividerHeight: Theme.iconSize
    readonly property real choiceCardPreviewRatio: 10 / 16
    readonly property real positionPickerMaxWidth: 360
    readonly property real tileMinWidth: 300
    readonly property real tileGap: Theme.spacingS
    readonly property real wallpaperThumbRatio: 10 / 16
    readonly property int wallpaperThumbCache: 1024
    readonly property int wallpaperGridColumns: 5
    readonly property real wallpaperHeroLockShare: 0.3
    readonly property int wallpaperStripColumns: 4
    readonly property real wallpaperStripTileMinWidth: 110
    readonly property int wallpaperPoolRows: 2
    readonly property real bannerTextMinWidth: 100
    readonly property real fontMenuExtraWidth: 100
    readonly property real swatchTileMinWidth: 96
    readonly property real previewTileMinWidth: 140
    readonly property real emptyStateHeight: 100
    readonly property real noteMaxHeight: 160
    // On light surfaces the rows are the white cards, so the pane stays at the host tone, the sidebar recesses under it and controls step down to chips
    readonly property color sidebarColor: Theme.lightSurfaces ? Theme.foregroundColor(Theme.hostRecessSurface, true) : "transparent"
    // Pure black keeps the window itself on the black host
    readonly property color paneColor: Theme.lightSurfaces || Theme.pureBlackSurfaces ? "transparent" : Theme.floatingWindowNestedSurface
    readonly property bool sidebarTwoTone: SettingsData.settingsWindowSidebarTone === "two"
    // One tone runs the pane surface under the sidebar too
    readonly property color windowSidebarColor: sidebarTwoTone ? sidebarColor : paneColor
    readonly property color windowPaneColor: paneColor
    readonly property real windowGripWidth: Theme.spacingXL + Theme.spacingS
    readonly property real windowGripActiveWidth: Theme.spacingXL * 2
    readonly property real windowGripThickness: Theme.spacingXS
    readonly property real windowGripHitWidth: windowGripActiveWidth * 3
    readonly property real windowGripHitHeight: paneMargin
    readonly property real windowLayoutTileMinWidth: 150
    readonly property real windowLayoutPreviewRatio: 0.4
    readonly property real windowLayoutPreviewSplit: 0.3
    readonly property color sidebarRowColor: rowColor
    readonly property color selectedRowColor: Theme.selectedContainer
    readonly property int transitionDuration: Theme.expressiveDurations.expressiveFastSpatial
    // M3 transitions stay on the legacy emphasized easing: MaterialFadeThrough and MaterialSharedAxis in material-components-android
    readonly property int pageTransitionDuration: Theme.motionMs(450)
    readonly property var pageTransitionCurve: [0.05, 0, 0.133333, 0.06, 0.166666, 0.4, 0.208333, 0.82, 0.25, 1, 1, 1]
    readonly property real pageFadeThreshold: 0.35
    readonly property real pageEnterScale: 0.92
    readonly property real pageSlideDistance: 30
    readonly property int pageCacheLimit: 6
    // A hub's header cards sit in a loader and a column below the page's own column
    readonly property int deferredCardSearchDepth: 3
    readonly property int pageBuildSlice: 4
    // Cards past the first screen handed to the incubator at once; it still builds them one after another
    readonly property int pageIncubationDepth: 3
    readonly property int pageAnticipationDelay: 90
    readonly property int pageTeardownInterval: 50
    readonly property int pageSpinnerDelay: 500
    readonly property real fieldWidthXS: Theme.iconButtonSize * 1.5
    readonly property real fieldWidthS: Theme.iconButtonSize * 2
    readonly property real fieldWidthM: Theme.iconButtonSize * 5
    readonly property real fieldWidthL: Theme.iconButtonSize * 8
    readonly property real fieldWidthXL: Theme.iconButtonSize * 10
}
