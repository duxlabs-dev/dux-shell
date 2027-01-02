pragma ComponentBehavior: Bound
import Quickshell

Region {
    id: root
    required property DockBody dockBody
    item: dockBody?.inputMaskItem ?? null

    Region {
        item: root.dockBody?.revealMaskItem ?? null
    }
}
