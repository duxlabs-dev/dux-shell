import QtQuick

// Brings its content out from behind an edge, like MUI's Slide with a container. The content keeps its own size and is
// pinned to the edge opposite `from`, so as the box grows the content moves out from behind `from`, and only the
// part inside the box shows. While `sliding`, `overhang` reaches the box past `from` so the hidden part tucks under
// whatever is there rather than ending in a gap. Size the box as any item; it animates nothing itself.
Item {
    id: root

    property bool vertical: false
    // "start" (left or top) or "end".
    property string from: "start"
    property bool sliding: false
    property real overhang: 0
    default property alias content: pin.data

    readonly property bool fromStart: from === "start"
    readonly property real reach: sliding ? overhang : 0
    readonly property Item contentItem: pin.children.length > 0 ? pin.children[0] : null

    Item {
        id: box

        x: !root.vertical && root.fromStart ? -root.reach : 0
        y: root.vertical && root.fromStart ? -root.reach : 0
        width: root.width + (root.vertical ? 0 : root.reach)
        height: root.height + (root.vertical ? root.reach : 0)
        // Past the box the content is cut off, which also stops it taking input there.
        clip: root.sliding

        Item {
            id: pin

            width: root.contentItem?.width ?? 0
            height: root.contentItem?.height ?? 0
            // Constant per orientation and side: changing the anchor set, even for one evaluation, makes Qt
            // re-resolve the geometry mid-change.
            anchors.left: !root.vertical && !root.fromStart ? parent.left : undefined
            anchors.right: !root.vertical && root.fromStart ? parent.right : undefined
            anchors.verticalCenter: root.vertical ? undefined : parent.verticalCenter
            anchors.top: root.vertical && !root.fromStart ? parent.top : undefined
            anchors.bottom: root.vertical && root.fromStart ? parent.bottom : undefined
            anchors.horizontalCenter: root.vertical ? parent.horizontalCenter : undefined
        }
    }
}
