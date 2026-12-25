pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.Services

DLauncherV2ModalRouted {
    id: root

    readonly property var router: PopoutService.dankIslandRouter

    hostOpen: router?.launcherOpen ?? false
    // Last-used routing already went through PopoutService, so a standard bar owns the launcher here.
    shouldBypassHost: () => SettingsData.sharedShortcutsFollowLastUsed(CompositorService.getFocusedScreen())
    openHost: (query, mode) => router?.openLauncher?.(query, mode) ?? false
    toggleHost: (query, mode) => router?.toggleLauncher?.(query, mode) ?? false
    closeHost: () => PopoutService.closeIslandActivity("launcher")
}
