pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Shapes
import Quickshell.Widgets
import qs.Common
import "MarkupHelpers.js" as Helpers
import "../../DCommon/Common/WheelInput.js" as WheelInput

// Drawing surface sized to the content in content units. Hosts supply the content and handle export.
Item {
    id: root

    property string tool: "pen"
    property color strokeColor: Theme.error
    property real strokeSize: 4
    // On-screen pixels per content unit, so sizes and hit slop stay constant on screen.
    property real viewScale: 1
    // Exported pixels per on-screen pixel, above 1 when the host shows its content scaled down.
    property real exportScale: 1
    // Presses outside this rect fall through to whatever is beneath; null accepts everywhere.
    property var drawArea: null
    // Image that pixelate and zoom sample, laid out one to one with this layer; without one those tools are hidden.
    property Item source: null
    readonly property real pixelRatio: Window.window?.devicePixelRatio ?? Screen.devicePixelRatio

    // Undoable state, replaced as a whole so undo/redo are snapshot swaps.
    property var shapes: []
    property var crop: null
    property var undoStack: []
    property var redoStack: []
    property int revision: 0
    // Revision of the last size edit, so one slider drag or wheel run is one undo step.
    property int sizeEditRevision: -1
    // Same for a wheel run over one zoom's magnified copy: {revision, index}.
    property var zoomEdit: null

    property var draft: null
    property var textAnchor: null
    property int selectedIndex: -1

    readonly property bool editingText: textAnchor !== null
    readonly property bool canUndo: undoStack.length > 0
    readonly property bool canRedo: redoStack.length > 0
    readonly property real strokeWidth: strokeSize / viewScale
    readonly property real fontSize: Math.max(12, strokeSize * 4) / viewScale
    // Selected shape mid-drag, kept out of shapes so the Repeater isn't rebuilt per mouse move.
    property var moving: null
    readonly property var selectedShape: moving ?? (selectedIndex >= 0 && selectedIndex < shapes.length ? shapes[selectedIndex] : null)
    readonly property var selectionBox: shapeBounds(selectedShape)

    function changeStrokeSize(delta) {
        strokeSize = Math.max(1, Math.min(32, strokeSize + delta));
    }

    property bool syncingSelection: false

    onStrokeSizeChanged: {
        if (syncingSelection)
            return;
        if (draft) {
            draft = Object.assign({}, draft, {
                width: draft.type === "highlighter" ? strokeWidth * 4 : strokeWidth
            });
        }
        if (tool !== "select" || selectedIndex < 0 || selectedIndex >= shapes.length)
            return;
        const shape = shapes[selectedIndex];
        const targetWidth = shape.type === "highlighter" ? strokeWidth * 4 : strokeWidth;
        if (shape.width === undefined || shape.width === targetWidth)
            return;
        const next = shapes.slice();
        next[selectedIndex] = Object.assign({}, shape, {
            width: targetWidth
        });
        if (revision === sizeEditRevision) {
            shapes = next;
            return;
        }
        commit(next, crop);
        sizeEditRevision = revision;
    }

    onStrokeColorChanged: {
        if (syncingSelection)
            return;
        if (tool === "select" && selectedIndex >= 0 && selectedIndex < shapes.length) {
            const shape = shapes[selectedIndex];
            const updated = Object.assign({}, shape, {
                color: strokeColor.toString()
            });
            const newShapes = shapes.slice();
            newShapes[selectedIndex] = updated;
            commit(newShapes, crop);
        }
    }

    onToolChanged: {
        if (tool === "select") {
            selectedIndex = shapes.length > 0 ? shapes.length - 1 : -1;
        } else {
            selectedIndex = -1;
        }
    }

    onSelectedIndexChanged: {
        sizeEditRevision = -1;
        syncSelection();
    }

    // Points the size and color controls at the selected mark without editing it.
    function syncSelection() {
        if (tool !== "select" || selectedIndex < 0 || selectedIndex >= shapes.length)
            return;
        const shape = shapes[selectedIndex];
        syncingSelection = true;
        if (shape.width !== undefined) {
            const baseWidth = shape.type === "highlighter" ? shape.width / 4 : shape.width;
            strokeSize = Math.max(1, Math.min(32, baseWidth * viewScale));
        }
        if (shape.color)
            strokeColor = shape.color;
        syncingSelection = false;
    }

    function reset() {
        tool = "pen";
        textAnchor = null;
        draft = null;
        moving = null;
        selectedIndex = -1;
        shapes = [];
        crop = null;
        undoStack = [];
        redoStack = [];
        revision = 0;
        sizeEditRevision = -1;
        zoomEdit = null;
    }

    function commit(nextShapes, nextCrop) {
        undoStack = undoStack.concat([
            {
                shapes: shapes,
                crop: crop
            }
        ]);
        redoStack = [];
        shapes = nextShapes;
        crop = nextCrop;
        revision++;
    }

    function undo() {
        commitText();
        if (!canUndo)
            return;
        moving = null;
        redoStack = redoStack.concat([
            {
                shapes: shapes,
                crop: crop
            }
        ]);
        const prev = undoStack[undoStack.length - 1];
        undoStack = undoStack.slice(0, -1);
        shapes = prev.shapes;
        crop = prev.crop;
        revision++;
        syncSelection();
    }

    function redo() {
        commitText();
        if (!canRedo)
            return;
        moving = null;
        undoStack = undoStack.concat([
            {
                shapes: shapes,
                crop: crop
            }
        ]);
        const next = redoStack[redoStack.length - 1];
        redoStack = redoStack.slice(0, -1);
        shapes = next.shapes;
        crop = next.crop;
        revision++;
        syncSelection();
    }

    function commitMove() {
        const moved = moving;
        moving = null;
        if (!moved || selectedIndex < 0 || selectedIndex >= shapes.length)
            return;
        const next = shapes.slice();
        next[selectedIndex] = moved;
        commit(next, crop);
    }

    function commitText() {
        if (!textAnchor)
            return;
        const text = textInput.text;
        const anchor = textAnchor;
        textAnchor = null;
        if (text.trim() === "")
            return;
        commit(shapes.concat([
            {
                type: "text",
                color: root.strokeColor.toString(),
                size: fontSize,
                text: text,
                x: anchor.x,
                y: anchor.y,
                w: textInput.contentWidth,
                h: textInput.contentHeight
            }
        ]), crop);
    }

    function hits(shape, p, tolerance) {
        return Helpers.hits(shape, p, tolerance, viewScale);
    }

    function shapeBounds(shape) {
        const b = Helpers.shapeBounds(shape, viewScale, fontSize);
        return b ? Qt.rect(b.x, b.y, b.width, b.height) : null;
    }

    function translateShape(shape, dx, dy) {
        return Helpers.translateShape(shape, dx, dy);
    }

    function resizeShape(shape, origBox, newBox) {
        return Helpers.resizeShape(shape, origBox, newBox, fontSize);
    }

    function hitIndexAt(p) {
        const tolerance = Theme.spacingS / viewScale;
        for (let i = shapes.length - 1; i >= 0; i--) {
            if (hits(shapes[i], p, tolerance))
                return i;
        }
        return -1;
    }

    function zoomViewIndexAt(p) {
        for (let i = shapes.length - 1; i >= 0; i--) {
            const s = shapes[i];
            if (s.type === "zoom" && s.points.length === 4 && Helpers.inBox(p, s.points[2], s.points[3], 0))
                return i;
        }
        return -1;
    }

    // Quarter steps from 1x to 5x.
    function stepZoom(index, step) {
        const shape = shapes[index];
        const current = Helpers.zoomFactor(shape);
        const factor = Math.max(1, Math.min(5, Math.round((current + step * 0.25) * 4) / 4));
        if (factor === current)
            return;
        const next = shapes.slice();
        next[index] = Helpers.withZoomFactor(shape, factor);
        if (zoomEdit?.revision === revision && zoomEdit.index === index) {
            shapes = next;
            return;
        }
        commit(next, crop);
        zoomEdit = {
            revision: revision,
            index: index
        };
    }

    function eraseAt(p) {
        const i = hitIndexAt(p);
        if (i !== -1)
            commit(shapes.slice(0, i).concat(shapes.slice(i + 1)), crop);
    }

    function outline(shape) {
        const pts = Helpers.outline(shape, viewScale);
        return pts.map(p => Qt.point(p.x, p.y));
    }

    function svgPath(shape) {
        return Helpers.svgPath(shape, viewScale);
    }

    function arrowHead(shape) {
        const pts = Helpers.arrowHead(shape, viewScale);
        return pts.map(p => Qt.point(p.x, p.y));
    }

    function snapPointToAngle(point, fixed) {
        const pt = Helpers.snapPointToAngle(point, fixed);
        return Qt.point(pt.x, pt.y);
    }

    function constrainSquarePoint(start, point) {
        const pt = Helpers.constrainSquarePoint(start, point);
        return Qt.point(pt.x, pt.y);
    }

    function normalizedRect(a, b) {
        const r = Helpers.normalizedRect(a, b, width, height);
        return Qt.rect(r.x, r.y, r.width, r.height);
    }

    function contains(area, p) {
        return !area || (p.x >= area.x && p.x <= area.x + area.width && p.y >= area.y && p.y <= area.y + area.height);
    }

    component Annotation: Item {
        id: annotation

        required property var shape
        readonly property bool isText: shape.type === "text"
        readonly property bool isRect: shape.type === "rect"
        readonly property bool isRedact: shape.type === "redact"
        readonly property bool isPixelate: shape.type === "pixelate"
        readonly property bool isZoom: shape.type === "zoom"
        readonly property bool isStamp: shape.type === "stamp"
        readonly property int pointCount: shape.points?.length ?? 0
        // A placed zoom also holds the corners of its magnified copy.
        readonly property var p0: shape.points?.[0]
        readonly property var p1: shape.points?.[isZoom ? 1 : pointCount - 1]
        readonly property real rectX: Math.min(p0?.x ?? 0, p1?.x ?? 0)
        readonly property real rectY: Math.min(p0?.y ?? 0, p1?.y ?? 0)
        readonly property real rectW: Math.abs((p1?.x ?? 0) - (p0?.x ?? 0))
        readonly property real rectH: Math.abs((p1?.y ?? 0) - (p0?.y ?? 0))
        readonly property real boxRadius: Math.min((Theme.cornerRadius + (shape.width ?? 1) / 2) / root.viewScale, Math.min(rectW, rectH) / 2)
        readonly property string svgPath: isText || isRect || isRedact || isPixelate || isStamp || !pointCount ? "" : root.svgPath(shape)
        readonly property real headRounding: Math.max(2, (shape.width ?? 1) * 0.6)

        Rectangle {
            visible: annotation.isRedact && (annotation.shape.points?.length ?? 0) >= 2
            x: annotation.rectX
            y: annotation.rectY
            width: annotation.rectW
            height: annotation.rectH
            color: annotation.shape.color ?? "transparent"
        }

        Loader {
            active: annotation.isPixelate && root.source !== null && annotation.rectW >= 1 && annotation.rectH >= 1
            x: annotation.rectX
            y: annotation.rectY
            width: annotation.rectW
            height: annotation.rectH

            // One texel per block, drawn back unfiltered.
            sourceComponent: ShaderEffectSource {
                readonly property real block: Math.max(6 / root.viewScale, (annotation.shape.width ?? 1) * 3)

                sourceItem: root.source
                sourceRect: Qt.rect(annotation.rectX, annotation.rectY, annotation.rectW, annotation.rectH)
                textureSize: Qt.size(Math.max(1, Math.ceil(annotation.rectW / block)), Math.max(1, Math.ceil(annotation.rectH / block)))
                smooth: false
            }
        }

        Rectangle {
            visible: (annotation.isRect || annotation.isZoom) && annotation.pointCount >= 2
            x: annotation.rectX
            y: annotation.rectY
            width: annotation.rectW
            height: annotation.rectH
            color: "transparent"
            border.color: annotation.shape.color ?? "transparent"
            border.width: annotation.shape.width ?? 1
            radius: annotation.boxRadius
        }

        Shape {
            anchors.fill: parent
            visible: annotation.svgPath !== ""
            preferredRendererType: Shape.CurveRenderer
            opacity: annotation.shape.type === "highlighter" ? 0.4 : 1

            ShapePath {
                strokeColor: annotation.shape.color ?? "transparent"
                strokeWidth: annotation.shape.width ?? 1
                fillColor: "transparent"
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin

                PathSvg {
                    path: annotation.svgPath
                }
            }

            ShapePath {
                strokeColor: annotation.shape.type === "arrow" ? (annotation.shape.color ?? "transparent") : "transparent"
                strokeWidth: annotation.headRounding
                fillColor: annotation.shape.type === "arrow" ? (annotation.shape.color ?? "transparent") : "transparent"
                joinStyle: ShapePath.RoundJoin
                capStyle: ShapePath.RoundCap

                PathPolyline {
                    path: annotation.shape.type === "arrow" ? root.arrowHead(annotation.shape) : []
                }
            }
        }

        Loader {
            readonly property var v0: annotation.shape.points?.[2]
            readonly property var v1: annotation.shape.points?.[3]

            active: annotation.isZoom && annotation.pointCount === 4 && root.source !== null && annotation.rectW >= 1 && annotation.rectH >= 1
            x: Math.min(v0?.x ?? 0, v1?.x ?? 0)
            y: Math.min(v0?.y ?? 0, v1?.y ?? 0)
            width: Math.abs((v1?.x ?? 0) - (v0?.x ?? 0))
            height: Math.abs((v1?.y ?? 0) - (v0?.y ?? 0))

            // Laid out at export size and scaled back, because ClippingRectangle renders through a texture of its own size.
            sourceComponent: Item {
                ClippingRectangle {
                    width: parent.width * root.exportScale
                    height: parent.height * root.exportScale
                    scale: 1 / root.exportScale
                    transformOrigin: Item.TopLeft
                    color: "transparent"
                    radius: Math.min((Theme.cornerRadius + (annotation.shape.width ?? 1) / 2) / root.viewScale * root.exportScale, Math.min(width, height) / 2)
                    border.color: annotation.shape.color ?? "transparent"
                    border.width: (annotation.shape.width ?? 1) * root.exportScale
                    contentUnderBorder: true

                    ShaderEffectSource {
                        anchors.fill: parent
                        sourceItem: root.source
                        sourceRect: Qt.rect(annotation.rectX, annotation.rectY, annotation.rectW, annotation.rectH)
                        textureSize: Qt.size(Math.ceil(width * root.viewScale * root.pixelRatio), Math.ceil(height * root.viewScale * root.pixelRatio))
                    }
                }
            }
        }

        Rectangle {
            readonly property real r: Helpers.stampRadius(annotation.shape, root.viewScale)

            visible: annotation.isStamp && annotation.pointCount > 0
            x: (annotation.p0?.x ?? 0) - r
            y: (annotation.p0?.y ?? 0) - r
            width: r * 2
            height: r * 2
            radius: r
            color: annotation.shape.color ?? "transparent"

            Text {
                anchors.centerIn: parent
                text: annotation.shape.number ?? ""
                color: annotation.isStamp ? Theme.readableOnContainer(Qt.color(annotation.shape.color)) : "transparent"
                font.family: Theme.fontFamily
                font.pixelSize: parent.r * (text.length > 1 ? 0.95 : 1.15)
                font.weight: Font.Bold
            }
        }

        Text {
            visible: annotation.isText
            x: annotation.shape.x ?? 0
            y: annotation.shape.y ?? 0
            text: annotation.shape.text ?? ""
            color: annotation.shape.color ?? "transparent"
            font.family: Theme.fontFamily
            font.pixelSize: annotation.shape.size ?? 1
            font.weight: Font.Medium
        }
    }

    Repeater {
        model: root.shapes

        delegate: Annotation {
            required property var modelData
            required property int index
            anchors.fill: parent
            visible: root.moving === null || index !== root.selectedIndex
            shape: modelData
        }
    }

    Loader {
        anchors.fill: parent
        active: root.draft !== null || root.moving !== null
        sourceComponent: Annotation {
            shape: root.moving ?? root.draft ?? {}
        }
    }

    TextInput {
        id: textInput

        visible: root.editingText
        enabled: root.editingText
        x: root.textAnchor?.x ?? 0
        y: root.textAnchor?.y ?? 0
        color: root.strokeColor
        font.family: Theme.fontFamily
        font.pixelSize: root.fontSize
        font.weight: Font.Medium
        cursorDelegate: Rectangle {
            width: Theme.outlineWidthFocused / root.viewScale
            color: root.strokeColor
        }

        Keys.onReturnPressed: root.commitText()
        Keys.onEnterPressed: root.commitText()
        Keys.onEscapePressed: {
            textInput.text = "";
            root.textAnchor = null;
        }
    }

    Rectangle {
        id: selectionIndicator

        readonly property var box: root.selectionBox

        visible: box !== null && root.tool === "select"
        x: box?.x ?? 0
        y: box?.y ?? 0
        width: box?.width ?? 0
        height: box?.height ?? 0
        color: "transparent"
        border.color: Theme.primary
        border.width: Theme.outlineWidthFocused / root.viewScale
        radius: Theme.cornerRadiusXXS / root.viewScale
        z: 20

        Repeater {
            model: [Qt.point(0, 0), Qt.point(1, 0), Qt.point(0, 1), Qt.point(1, 1)]
            delegate: Rectangle {
                id: cornerHandle
                required property point modelData

                x: modelData.x * parent.width - width / 2
                y: modelData.y * parent.height - height / 2
                width: Theme.spacingM / root.viewScale
                height: width
                radius: width / 2
                color: Theme.primary
                border.color: Theme.onPrimary
                border.width: Theme.outlineWidthFocused / root.viewScale
                scale: cornerMouse.pressed ? 1.25 : (cornerMouse.containsMouse ? 1.15 : 1)

                Behavior on scale {
                    NumberAnimation {
                        duration: Theme.shortDuration
                        easing.type: Easing.OutCubic
                    }
                }

                MouseArea {
                    id: cornerMouse

                    property var startShape: null
                    property var startBox: null

                    anchors.fill: parent
                    anchors.margins: -Theme.spacingXS / root.viewScale
                    hoverEnabled: true
                    cursorShape: (cornerHandle.modelData.x === cornerHandle.modelData.y) ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor

                    onPressed: mouse => {
                        mouse.accepted = true;
                        root.forceActiveFocus(Qt.MouseFocusReason);
                        if (root.selectedIndex >= 0 && root.selectedIndex < root.shapes.length) {
                            startShape = root.shapes[root.selectedIndex];
                            startBox = root.shapeBounds(startShape);
                        }
                    }

                    onPositionChanged: mouse => {
                        // Undo or redo mid-drag can put another shape at this index.
                        if (!pressed || !startBox || root.shapes[root.selectedIndex] !== startShape)
                            return;
                        const p = mapToItem(root, mouse.x, mouse.y);
                        const f = cornerHandle.modelData;
                        const left = f.x === 0 ? p.x : startBox.x;
                        const right = f.x === 1 ? p.x : startBox.x + startBox.width;
                        const top = f.y === 0 ? p.y : startBox.y;
                        const bottom = f.y === 1 ? p.y : startBox.y + startBox.height;
                        const newBox = root.normalizedRect(Qt.point(left, top), Qt.point(right, bottom));

                        if (newBox.width >= 4 && newBox.height >= 4)
                            root.moving = root.resizeShape(startShape, startBox, newBox);
                    }

                    onReleased: {
                        root.commitMove();
                        startShape = null;
                        startBox = null;
                    }

                    onCanceled: {
                        root.moving = null;
                        startShape = null;
                        startBox = null;
                    }
                }
            }
        }
    }

    MouseArea {
        property point start
        property var dragStartShape: null
        property bool draggingShape: false
        property real wheelDistance: 0
        // Moves only the magnified copy of a zoom.
        property bool draggingView: false

        function startDrag(shape, p) {
            draggingShape = true;
            dragStartShape = shape;
            draggingView = shape.type === "zoom" && shape.points.length === 4 && Helpers.inBox(p, shape.points[2], shape.points[3], 0);
        }

        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.BackButton | Qt.ForwardButton
        hoverEnabled: true

        onWheel: wheel => {
            const p = Qt.point(wheel.x, wheel.y);
            if (!root.contains(root.drawArea, p)) {
                wheelDistance = 0;
                wheel.accepted = false;
                return;
            }
            // A size change mid-drag would be overwritten by the move on release.
            if (root.moving)
                return;
            wheel.accepted = true;
            const res = WheelInput.verticalNotchSteps(wheel, wheelDistance);
            wheelDistance = res.distance;
            if (res.steps === 0)
                return;
            const zoomIndex = root.draft ? -1 : root.zoomViewIndexAt(p);
            if (zoomIndex !== -1) {
                root.stepZoom(zoomIndex, res.steps);
                return;
            }
            root.changeStrokeSize(res.steps);
        }

        cursorShape: {
            if (root.tool === "text")
                return Qt.IBeamCursor;
            if (root.tool === "eraser")
                return Qt.PointingHandCursor;
            if (root.tool === "select")
                return draggingShape ? Qt.ClosedHandCursor : (root.selectedIndex !== -1 ? Qt.OpenHandCursor : Qt.ArrowCursor);
            return Qt.CrossCursor;
        }

        onPressed: mouse => {
            if (mouse.button === Qt.BackButton) {
                root.undo();
                mouse.accepted = true;
                return;
            }
            if (mouse.button === Qt.ForwardButton) {
                root.redo();
                mouse.accepted = true;
                return;
            }
            const p = Qt.point(mouse.x, mouse.y);
            root.commitText();
            root.forceActiveFocus(Qt.MouseFocusReason);
            if (!root.contains(root.drawArea, p)) {
                mouse.accepted = false;
                return;
            }
            start = p;
            if (root.tool === "select") {
                if (root.selectedIndex !== -1) {
                    const selBox = root.selectionBox;
                    const onBox = selBox && p.x >= selBox.x && p.x <= selBox.x + selBox.width && p.y >= selBox.y && p.y <= selBox.y + selBox.height;
                    const hitIdx = root.hitIndexAt(p);
                    if (hitIdx === root.selectedIndex || (hitIdx === -1 && onBox)) {
                        startDrag(root.shapes[root.selectedIndex], p);
                        return;
                    }
                }
                const hit = root.hitIndexAt(p);
                root.selectedIndex = hit;
                if (hit !== -1)
                    startDrag(root.shapes[hit], p);
                return;
            }
            switch (root.tool) {
            case "text":
                textInput.text = "";
                root.textAnchor = Qt.point(p.x, p.y - root.fontSize / 2);
                textInput.forceActiveFocus();
                return;
            case "eraser":
                root.eraseAt(p);
                return;
            case "stamp":
                root.draft = {
                    type: "stamp",
                    color: root.strokeColor.toString(),
                    width: root.strokeWidth,
                    number: Helpers.nextStampNumber(root.shapes),
                    points: [p]
                };
                return;
            }
            root.draft = {
                type: root.tool,
                color: root.strokeColor.toString(),
                width: root.tool === "highlighter" ? root.strokeWidth * 4 : root.strokeWidth,
                points: [p]
            };
        }

        onPositionChanged: mouse => {
            let p = Qt.point(mouse.x, mouse.y);
            if (root.tool === "select") {
                if (draggingShape && root.shapes[root.selectedIndex] === dragStartShape) {
                    const dx = p.x - start.x;
                    const dy = p.y - start.y;
                    root.moving = draggingView ? Helpers.translateZoomView(dragStartShape, dx, dy) : root.translateShape(dragStartShape, dx, dy);
                }
                return;
            }
            if (root.tool === "eraser") {
                if (pressed && (mouse.buttons & Qt.LeftButton))
                    root.eraseAt(p);
                return;
            }
            if (!root.draft)
                return;
            const pts = root.draft.points;
            const first = pts[0];
            const isShift = mouse.modifiers & Qt.ShiftModifier;
            // Dragging places the stamp.
            if (root.draft.type === "stamp") {
                root.draft = Object.assign({}, root.draft, {
                    width: root.strokeWidth,
                    points: [p]
                });
                return;
            }

            const currentWidth = root.draft.type === "highlighter" ? root.strokeWidth * 4 : root.strokeWidth;
            if (root.draft.type === "pen") {
                if (isShift) {
                    root.draft = Object.assign({}, root.draft, {
                        width: currentWidth,
                        points: [first, root.snapPointToAngle(p, first)]
                    });
                    return;
                }
                const last = pts[pts.length - 1];
                if (Math.hypot(p.x - last.x, p.y - last.y) < 4 / root.viewScale) {
                    if (root.draft.width !== currentWidth) {
                        root.draft = Object.assign({}, root.draft, {
                            width: currentWidth
                        });
                    }
                    return;
                }
                root.draft = Object.assign({}, root.draft, {
                    width: currentWidth,
                    points: pts.concat([p])
                });
                return;
            }

            if (isShift) {
                if (root.draft.type === "line" || root.draft.type === "arrow" || root.draft.type === "highlighter") {
                    p = root.snapPointToAngle(p, first);
                } else if (Helpers.isBox(root.draft.type)) {
                    p = root.constrainSquarePoint(first, p);
                }
            }

            root.draft = Object.assign({}, root.draft, {
                width: currentWidth,
                points: [first, p]
            });
        }

        function endGesture(moved) {
            if (draggingShape) {
                draggingShape = false;
                draggingView = false;
                if (moved)
                    root.commitMove();
                root.moving = null;
                dragStartShape = null;
            }
            if (!root.draft)
                return;
            let shape = root.draft;
            root.draft = null;
            if (shape.type === "pixelate" || shape.type === "zoom") {
                const a = shape.points[0];
                const b = shape.points[shape.points.length - 1];
                if (Math.abs(b.x - a.x) * root.viewScale < 4 || Math.abs(b.y - a.y) * root.viewScale < 4)
                    return;
            }
            if (shape.type === "zoom") {
                const area = root.drawArea ?? Qt.rect(0, 0, root.width, root.height);
                shape = Object.assign({}, shape, {
                    points: Helpers.zoomPoints(shape.points[0], shape.points[shape.points.length - 1], 2, area, Theme.spacingL / root.viewScale)
                });
            }
            root.commit(root.shapes.concat([shape]), root.crop);
        }

        onReleased: mouse => {
            if (mouse.button !== Qt.LeftButton)
                return;
            endGesture(Math.hypot(mouse.x - start.x, mouse.y - start.y) > 1);
        }
        // Click-through disables the layer mid-gesture, which cancels the press instead of releasing it.
        onCanceled: endGesture(true)
    }
}
