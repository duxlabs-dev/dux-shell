pragma ComponentBehavior: Bound

import QtQuick
import Quickshell
import Quickshell.Wayland
import qs.Common
import qs.Services

Variants {
    model: ShellLayout.realScreens

    Scope {
        id: scope

        required property var modelData
        readonly property string backgroundKey: LockPlacementService.backgroundKey(modelData.name, modelData.width, modelData.height)
        property string failedKey: ""
        property string unbakedKey: ""
        property bool sampling: false
        readonly property bool sampleWanted: LockPlacementService.neededFor(modelData) && failedKey !== backgroundKey && !LockPlacementService.hasSample(modelData.name, backgroundKey)
        readonly property bool bakeWanted: LockPlacementService.bakesBackground(modelData.name) && unbakedKey !== backgroundKey && LockPlacementService.bakedBackgroundFor(modelData.name, backgroundKey) === ""
        onBackgroundKeyChanged: failedKey = ""

        Loader {
            id: preparation
            active: scope.sampling || (!IdleService.isShellLocked && !LockPlacementService.usesScrollAtlas(scope.modelData.name) && (scope.sampleWanted || scope.bakeWanted))
            asynchronous: true

            sourceComponent: PanelWindow {
                screen: scope.modelData
                anchors.top: true
                anchors.bottom: true
                anchors.left: true
                anchors.right: true
                color: "transparent"
                WlrLayershell.namespace: "dms:lock-placement"
                WlrLayershell.layer: WlrLayer.Background
                WlrLayershell.exclusionMode: ExclusionMode.Ignore
                WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
                mask: Region {}

                Item {
                    anchors.fill: parent
                    opacity: 0

                    LockScreenBackground {
                        id: background
                        anchors.fill: parent
                        screenName: scope.modelData.name
                        asynchronous: true
                        allowVideo: false
                    }

                    LockBackgroundSampler {
                        id: sampler
                        sourceItem: background
                        ready: background.ready && !IdleService.isShellLocked && scope.sampleWanted
                        renderKey: scope.backgroundKey
                        onBusyChanged: scope.sampling = busy
                        onFailed: scope.failedKey = scope.backgroundKey
                        onSampled: (luminances, sampleWidth, sampleHeight) => LockPlacementService.storeSample(scope.modelData.name, scope.backgroundKey, luminances, sampleWidth, sampleHeight)
                    }

                    LockBackgroundBaker {
                        sourceItem: background
                        ready: background.ready && !IdleService.isShellLocked && scope.bakeWanted
                        renderKey: scope.backgroundKey
                        path: LockPlacementService.bakedBackgroundPath(scope.modelData.name)
                        onBaked: key => LockPlacementService.storeBakedBackground(scope.modelData.name, key)
                        onFailed: key => scope.unbakedKey = key
                    }
                }
            }
        }
    }
}
