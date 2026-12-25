import QtQuick
import Quickshell
import qs.Common
import qs.Services

Scope {
    OverviewLauncherOverlay {
        typeInOverview: UmbrielService.focusOnTypeInOverviewRuleActive
        layerNamespace: UmbrielService.overviewLayerNamespace
        overviewOpen: UmbrielService.overviewOpen
        activeOutput: UmbrielService.focusedOutput
        launcherStyle: SettingsData.umbrielOverviewLauncherStyle
        lastMode: SessionData.umbrielOverviewLastMode
        captureOverviewTyping: true
        spreadMode: UmbrielService.overviewSpread
        dismissModalOnOpen: true
        closeOnItemExecuted: SettingsData.closeOverviewOnWindowFocus
        onCloseOverviewRequested: UmbrielService.closeOverview()
        onCancelOverviewRequested: UmbrielService.cancelOverview()
        onFocusLeftRequested: UmbrielService.focusOverviewDirection("left")
        onFocusRightRequested: UmbrielService.focusOverviewDirection("right")
        onFocusUpRequested: UmbrielService.focusOverviewDirection("up")
        onFocusDownRequested: UmbrielService.focusOverviewDirection("down")
        onNextWindowRequested: UmbrielService.sendAction("window-focus-next")
        onCloseWindowRequested: UmbrielService.sendAction("window-close")
        onLastModeChosen: mode => SessionData.setUmbrielOverviewLastMode(mode)
    }
}
