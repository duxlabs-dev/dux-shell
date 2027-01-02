pragma ComponentBehavior: Bound

import QtQuick
import qs.Services

DLauncherV2ModalRouted {
    hostOpen: PopoutService.dockLauncherOpen
    openHost: (query, mode) => PopoutService.openDockLauncher(query, mode, CompositorService.getFocusedScreen())
    toggleHost: (query, mode) => PopoutService.toggleDockLauncher(query, mode, CompositorService.getFocusedScreen())
    closeHost: () => PopoutService.closeDockLauncher()
    onBeforeFallback: () => PopoutService.closeDockLauncher()
}
