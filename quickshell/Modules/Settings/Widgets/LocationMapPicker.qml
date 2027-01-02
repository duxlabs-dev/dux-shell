pragma ComponentBehavior: Bound

import QtQuick
import qs.Common
import qs.DCommon.Widgets
import "WorldMapData.js" as WorldMapData
import "../../../DCommon/Common/WheelInput.js" as WheelInput

Rectangle {
    id: root

    property real latitude: 0
    property real longitude: 0
    property bool hasCoordinate: false
    property real savedLatitude: 0
    property real savedLongitude: 0
    property bool hasSavedCoordinate: false
    property real zoom: 1.0
    property real centerLat: 0
    property real centerLon: 0

    signal coordinatePicked(real lat, real lon)

    readonly property real minZoom: 1.0
    readonly property real maxZoom: 16.0
    readonly property real zoomSnapThreshold: 1.01
    readonly property real defaultFocusZoom: 3.5
    readonly property real wheelZoomFactor: 1.35
    readonly property real doubleClickZoomFactor: 1.8
    readonly property real buttonZoomFactor: 1.5
    readonly property real dragThresholdPx: 4
    readonly property real meridianKm: 20003.93
    readonly property int scaleBarMaxPx: 96
    readonly property int scaleBarMinPx: 20
    readonly property int scaleBarFallbackPx: 48
    readonly property real scaleBarLineThickness: 1.5
    readonly property int scaleBarTickHeight: 5
    readonly property int pinIconSize: 28
    readonly property int pinTipOffsetY: 4
    readonly property int graticuleStepDeg: 30
    readonly property int cityDotRadius: 2
    readonly property int cityLabelOffsetX: 5
    readonly property int cityCullMarginX: 80
    readonly property int cityCullMarginY: 12
    readonly property real overlayOpacity: 0.9
    readonly property real scaleOverlayOpacity: 0.85
    // Preserve a uniform 2:1 (360° x 180°) projection and fit the full world at zoom=1.0
    readonly property real baseWidth: Math.max(1, Math.min(width, height * 2))
    readonly property real baseHeight: baseWidth / 2
    readonly property color oceanColor: Theme.surfaceContainerHigh
    readonly property color landFillColor: Theme.withAlpha(Theme.onSurface, 0.12)
    readonly property color landStrokeColor: Theme.withAlpha(Theme.onSurface, 0.28)
    readonly property color gridColor: Theme.withAlpha(Theme.outlineVariant, 0.3)
    readonly property color cityDotColor: Theme.withAlpha(Theme.onSurface, 0.45)
    readonly property color cityLabelColor: Theme.surfaceVariantText
    readonly property color crosshairColor: Theme.withAlpha(Theme.primary, 0.35)

    readonly property real pinX: lonToScreenX(longitude)
    readonly property real pinY: latToScreenY(latitude)
    readonly property real savedPinX: lonToScreenX(savedLongitude)
    readonly property real savedPinY: latToScreenY(savedLatitude)
    readonly property bool showSavedPin: hasSavedCoordinate && (!hasCoordinate || Math.abs(savedLatitude - latitude) > 0.0001 || Math.abs(savedLongitude - longitude) > 0.0001)

    // Dynamic scale bar calculation (meridian km/px is constant across latitudes in equirectangular projection)
    readonly property real kmPerPixel: height > 0 ? meridianKm / (baseHeight * zoom) : 0
    readonly property var scaleBarInfo: {
        if (width <= 0 || height <= 0)
            return {
                "width": scaleBarFallbackPx,
                "label": ""
            };
        const maxKm = kmPerPixel * scaleBarMaxPx;
        if (maxKm <= 0 || !isFinite(maxKm))
            return {
                "width": scaleBarFallbackPx,
                "label": ""
            };
        const exp = Math.floor(Math.log10(maxKm));
        const base = Math.pow(10, exp);
        const candidates = [5 * base, 2 * base, base, 0.5 * base];
        let chosenKm = base;
        for (let i = 0; i < candidates.length; i++) {
            if (candidates[i] <= maxKm) {
                chosenKm = candidates[i];
                break;
            }
        }
        const barPx = Math.max(scaleBarMinPx, Math.round(chosenKm / kmPerPixel));
        const label = chosenKm >= 1 ? (Math.round(chosenKm) + " km") : (Math.round(chosenKm * 1000) + " m");
        return {
            "width": barPx,
            "label": label
        };
    }

    function clampLat(lat) {
        return Math.max(-90, Math.min(90, lat));
    }

    function wrapLon(lon) {
        return ((((lon + 180) % 360) + 360) % 360) - 180;
    }

    function clampCenterLat(lat, targetZoom) {
        const z = targetZoom !== undefined ? targetZoom : zoom;
        const halfVisibleLat = (height / (baseHeight * z)) * 90;
        if (halfVisibleLat >= 90)
            return 0;
        return Math.max(-90 + halfVisibleLat, Math.min(90 - halfVisibleLat, lat));
    }

    function lonToScreenX(lon) {
        let dLon = lon - centerLon;
        if (dLon > 180)
            dLon -= 360;
        if (dLon < -180)
            dLon += 360;
        return width / 2 + (dLon / 360) * baseWidth * zoom;
    }

    function latToScreenY(lat) {
        return height / 2 - ((clampLat(lat) - centerLat) / 180) * baseHeight * zoom;
    }

    function screenXToLon(sx) {
        return wrapLon(centerLon + ((sx - width / 2) / (baseWidth * zoom)) * 360);
    }

    function screenYToLat(sy) {
        return clampLat(centerLat - ((sy - height / 2) / (baseHeight * zoom)) * 180);
    }

    function stopMotion() {
        if (!flyAnim.running)
            return;
        flyAnim.stop();
        centerLon = wrapLon(centerLon);
        if (zoom <= zoomSnapThreshold) {
            zoom = minZoom;
            centerLon = 0;
            centerLat = 0;
        }
    }

    function centerOn(lat, lon, targetZoom, animate) {
        stopMotion();
        const rawZoom = targetZoom !== undefined ? Math.max(minZoom, Math.min(maxZoom, targetZoom)) : zoom;
        const nextZoom = rawZoom <= zoomSnapThreshold ? minZoom : rawZoom;
        const nextLon = nextZoom <= zoomSnapThreshold ? 0 : wrapLon(lon);
        const nextLat = nextZoom <= zoomSnapThreshold ? 0 : clampCenterLat(lat, nextZoom);
        if (!animate || Theme.reduceMotion) {
            zoom = nextZoom;
            centerLon = nextLon;
            centerLat = nextLat;
            return;
        }
        const startLon = wrapLon(centerLon);
        centerLon = startLon;
        let dLon = nextLon - startLon;
        if (dLon > 180)
            dLon -= 360;
        if (dLon < -180)
            dLon += 360;
        flyLonAnim.from = startLon;
        flyLonAnim.to = startLon + dLon;
        flyLatAnim.from = centerLat;
        flyLatAnim.to = nextLat;
        flyZoomAnim.from = zoom;
        flyZoomAnim.to = nextZoom;
        flyAnim.restart();
    }

    function zoomBy(factor, anchorX, anchorY) {
        stopMotion();
        const nextZoom = Math.max(minZoom, Math.min(maxZoom, zoom * factor));
        if (Math.abs(nextZoom - zoom) < 0.001)
            return;
        const ax = anchorX !== undefined ? anchorX : width / 2;
        const ay = anchorY !== undefined ? anchorY : height / 2;
        const anchorLon = screenXToLon(ax);
        const anchorLat = screenYToLat(ay);
        zoom = nextZoom;
        if (zoom <= zoomSnapThreshold) {
            zoom = minZoom;
            centerLon = 0;
            centerLat = 0;
            return;
        }
        centerLon = wrapLon(anchorLon - ((ax - width / 2) / (baseWidth * zoom)) * 360);
        centerLat = clampCenterLat(anchorLat + ((ay - height / 2) / (baseHeight * zoom)) * 180, zoom);
    }

    ParallelAnimation {
        id: flyAnim
        onFinished: root.centerLon = root.wrapLon(root.centerLon)

        NumberAnimation {
            id: flyZoomAnim
            target: root
            property: "zoom"
            duration: Theme.expressiveDurations.expressiveDefaultSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
        }

        NumberAnimation {
            id: flyLonAnim
            target: root
            property: "centerLon"
            duration: Theme.expressiveDurations.expressiveDefaultSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
        }

        NumberAnimation {
            id: flyLatAnim
            target: root
            property: "centerLat"
            duration: Theme.expressiveDurations.expressiveDefaultSpatial
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Theme.expressiveCurves.expressiveDefaultSpatial
        }
    }

    onEnabledChanged: {
        if (!enabled) {
            stopMotion();
            mapInput.dragged = false;
        }
    }

    onZoomChanged: mapCanvas.requestPaint()
    onCenterLatChanged: mapCanvas.requestPaint()
    onCenterLonChanged: mapCanvas.requestPaint()
    onWidthChanged: mapCanvas.requestPaint()
    onHeightChanged: mapCanvas.requestPaint()
    onLandFillColorChanged: mapCanvas.requestPaint()
    onLandStrokeColorChanged: mapCanvas.requestPaint()
    onGridColorChanged: mapCanvas.requestPaint()
    onCityDotColorChanged: mapCanvas.requestPaint()
    onCityLabelColorChanged: mapCanvas.requestPaint()

    implicitHeight: 260
    color: oceanColor
    radius: Theme.cornerRadius
    border.color: Theme.outlineVariant
    border.width: 1
    clip: true

    Canvas {
        id: mapCanvas
        anchors.fill: parent
        renderStrategy: Canvas.Immediate

        function paintGraticule(ctx, w, h) {
            ctx.strokeStyle = root.gridColor;
            ctx.lineWidth = 1;
            ctx.beginPath();
            for (let lon = -150; lon <= 180; lon += root.graticuleStepDeg) {
                const x = Math.round(root.lonToScreenX(lon)) + 0.5;
                if (x >= 0 && x <= w) {
                    ctx.moveTo(x, 0);
                    ctx.lineTo(x, h);
                }
            }
            for (let lat = -60; lat <= 60; lat += root.graticuleStepDeg) {
                const y = Math.round(root.latToScreenY(lat)) + 0.5;
                if (y >= 0 && y <= h) {
                    ctx.moveTo(0, y);
                    ctx.lineTo(w, y);
                }
            }
            ctx.stroke();
        }

        function paintCountries(ctx, w, h, offsets, worldPxW, worldPxH) {
            const polys = WorldMapData.COUNTRY_POLYGONS;
            const halfW = w / 2;
            const halfH = h / 2;
            const cLon = root.centerLon;
            const cLat = root.centerLat;

            ctx.fillStyle = root.landFillColor;
            ctx.strokeStyle = root.landStrokeColor;
            ctx.lineWidth = 1;
            ctx.beginPath();

            for (let pi = 0; pi < polys.length; pi++) {
                const poly = polys[pi];
                if (poly.length < 2)
                    continue;
                let minX = Infinity;
                let maxX = -Infinity;
                let minY = Infinity;
                let maxY = -Infinity;
                for (let i = 0; i < poly.length; i++) {
                    const px = halfW + ((poly[i][0] - cLon) / 360) * worldPxW;
                    const py = halfH - ((poly[i][1] - cLat) / 180) * worldPxH;
                    if (px < minX)
                        minX = px;
                    if (px > maxX)
                        maxX = px;
                    if (py < minY)
                        minY = py;
                    if (py > maxY)
                        maxY = py;
                }
                if (maxY < 0 || minY > h)
                    continue;

                for (let oi = 0; oi < offsets.length; oi++) {
                    const ox = offsets[oi];
                    if (maxX + ox < 0 || minX + ox > w)
                        continue;
                    ctx.moveTo(halfW + ((poly[0][0] - cLon) / 360) * worldPxW + ox, halfH - ((poly[0][1] - cLat) / 180) * worldPxH);
                    for (let i = 1; i < poly.length; i++)
                        ctx.lineTo(halfW + ((poly[i][0] - cLon) / 360) * worldPxW + ox, halfH - ((poly[i][1] - cLat) / 180) * worldPxH);
                    ctx.closePath();
                }
            }

            ctx.fill();
            ctx.stroke();
        }

        function paintCities(ctx, w, h, offsets, worldPxW, worldPxH) {
            const cities = WorldMapData.CITIES;
            const halfW = w / 2;
            const halfH = h / 2;
            const cLon = root.centerLon;
            const cLat = root.centerLat;

            ctx.font = Theme.fontSizeXSmall + "px sans-serif";
            ctx.textBaseline = "middle";

            for (let ci = 0; ci < cities.length; ci++) {
                const city = cities[ci];
                if (root.zoom < city[3])
                    continue;
                const cy = halfH - ((city[2] - cLat) / 180) * worldPxH;
                if (cy < -root.cityCullMarginY || cy > h + root.cityCullMarginY)
                    continue;

                const baseCx = halfW + ((city[1] - cLon) / 360) * worldPxW;
                for (let oi = 0; oi < offsets.length; oi++) {
                    const cx = baseCx + offsets[oi];
                    if (cx < -root.cityCullMarginX || cx > w + root.cityCullMarginX)
                        continue;
                    ctx.fillStyle = root.cityDotColor;
                    ctx.beginPath();
                    ctx.arc(cx, cy, root.cityDotRadius, 0, Math.PI * 2);
                    ctx.fill();
                    ctx.fillStyle = root.cityLabelColor;
                    ctx.fillText(city[0], cx + root.cityLabelOffsetX, cy);
                }
            }
        }

        onPaint: {
            const ctx = getContext("2d");
            const w = width;
            const h = height;
            if (w <= 0 || h <= 0)
                return;

            ctx.clearRect(0, 0, w, h);

            const worldPxW = root.baseWidth * root.zoom;
            const worldPxH = root.baseHeight * root.zoom;
            // Wrap across -360, 0, +360 so panning across the antimeridian is seamless
            const offsets = root.zoom > root.zoomSnapThreshold ? [-worldPxW, 0, worldPxW] : [0];

            paintGraticule(ctx, w, h);
            paintCountries(ctx, w, h, offsets, worldPxW, worldPxH);
            paintCities(ctx, w, h, offsets, worldPxW, worldPxH);
        }
    }

    Rectangle {
        x: Math.round(root.pinX)
        y: 0
        width: 1
        height: parent.height
        color: root.crosshairColor
        visible: root.hasCoordinate && x >= 0 && x <= parent.width
    }

    Rectangle {
        x: 0
        y: Math.round(root.pinY)
        width: parent.width
        height: 1
        color: root.crosshairColor
        visible: root.hasCoordinate && y >= 0 && y <= parent.height
    }

    DIcon {
        x: Math.round(root.savedPinX - width / 2)
        y: Math.round(root.savedPinY - height + root.pinTipOffsetY)
        visible: root.showSavedPin && root.savedPinX >= -width && root.savedPinX <= root.width + width && root.savedPinY >= -height && root.savedPinY <= root.height + height
        name: "location_on"
        size: root.pinIconSize
        filled: false
        opacity: 0.7
        color: Theme.surfaceVariantText
    }

    DIcon {
        x: Math.round(root.pinX - width / 2)
        y: Math.round(root.pinY - height + root.pinTipOffsetY)
        visible: root.hasCoordinate && root.pinX >= -width && root.pinX <= root.width + width && root.pinY >= -height && root.pinY <= root.height + height
        name: "location_on"
        size: root.pinIconSize
        filled: true
        color: Theme.primary
    }

    MouseArea {
        id: mapInput
        anchors.fill: parent
        enabled: root.enabled
        acceptedButtons: Qt.LeftButton
        preventStealing: true
        cursorShape: !enabled ? Qt.ArrowCursor : (pressed ? Qt.ClosedHandCursor : Qt.CrossCursor)

        property real pressX: 0
        property real pressY: 0
        property real startLon: 0
        property real startLat: 0
        property bool dragged: false

        onPressed: mouse => {
            root.stopMotion();
            pressX = mouse.x;
            pressY = mouse.y;
            startLon = root.centerLon;
            startLat = root.centerLat;
            dragged = false;
        }

        onPositionChanged: mouse => {
            if (!pressed)
                return;
            const dx = mouse.x - pressX;
            const dy = mouse.y - pressY;
            if (!dragged && Math.hypot(dx, dy) > root.dragThresholdPx)
                dragged = true;
            if (dragged && root.zoom > root.zoomSnapThreshold) {
                root.centerLon = root.wrapLon(startLon - (dx / (root.baseWidth * root.zoom)) * 360);
                root.centerLat = root.clampCenterLat(startLat + (dy / (root.baseHeight * root.zoom)) * 180);
            }
        }

        onReleased: mouse => {
            if (dragged)
                return;
            const pickedLon = root.screenXToLon(mouse.x);
            const pickedLat = root.screenYToLat(mouse.y);
            root.coordinatePicked(pickedLat, pickedLon);
        }

        onDoubleClicked: mouse => {
            root.zoomBy(root.doubleClickZoomFactor, mouse.x, mouse.y);
        }

        property real wheelDistance: 0

        onWheel: wheel => {
            wheel.accepted = true;
            const res = WheelInput.verticalNotchSteps(wheel, wheelDistance);
            wheelDistance = res.distance;
            if (res.steps !== 0)
                root.zoomBy(Math.pow(root.wheelZoomFactor, res.steps), wheel.x, wheel.y);
        }
    }

    component OverlayBox: Rectangle {
        anchors.margins: Theme.spacingS
        color: Theme.withAlpha(Theme.surfaceContainer, root.overlayOpacity)
        border.color: Theme.outlineVariant
        border.width: 1
    }

    OverlayBox {
        anchors.top: parent.top
        anchors.left: parent.left
        width: coordLabel.implicitWidth + Theme.spacingM * 2
        height: coordLabel.implicitHeight + Theme.spacingXS * 2
        radius: Theme.cornerRadiusS

        StyledText {
            id: coordLabel
            anchors.centerIn: parent
            text: root.hasCoordinate ? (root.latitude.toFixed(4) + ", " + root.longitude.toFixed(4)) : I18n.tr("Click map to pick", "map picker hint when no coordinate is selected")
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceText
        }
    }

    OverlayBox {
        anchors.top: parent.top
        anchors.right: parent.right
        width: controlsCol.implicitWidth + Theme.spacingXXS * 2
        height: controlsCol.implicitHeight + Theme.spacingXXS * 2
        radius: Theme.cornerRadius

        Column {
            id: controlsCol
            anchors.centerIn: parent
            spacing: Theme.spacingXXS

            DActionButton {
                iconName: "add"
                Accessible.name: I18n.tr("Zoom in", "map picker zoom in button")
                enabled: root.zoom < root.maxZoom
                onClicked: root.zoomBy(root.buttonZoomFactor)
            }

            DActionButton {
                iconName: "remove"
                Accessible.name: I18n.tr("Zoom out", "map picker zoom out button")
                enabled: root.zoom > root.minZoom
                onClicked: root.zoomBy(1 / root.buttonZoomFactor)
            }

            DActionButton {
                iconName: "my_location"
                tooltipText: I18n.tr("Center on pin", "map picker re-center button")
                visible: root.hasCoordinate
                onClicked: root.centerOn(root.latitude, root.longitude, Math.max(root.zoom, root.defaultFocusZoom), true)
            }
        }
    }

    // Distance scale bar (ShumateScale style)
    OverlayBox {
        anchors.bottom: parent.bottom
        anchors.left: parent.left
        visible: root.scaleBarInfo.label !== ""
        width: scaleCol.implicitWidth + Theme.spacingS * 2
        height: scaleCol.implicitHeight + Theme.spacingXXS * 2
        radius: Theme.cornerRadiusXS
        color: Theme.withAlpha(Theme.surfaceContainer, root.scaleOverlayOpacity)

        Column {
            id: scaleCol
            anchors.centerIn: parent
            spacing: Theme.spacingXXS

            StyledText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: root.scaleBarInfo.label
                font.pixelSize: Theme.fontSizeXSmall
                color: Theme.surfaceText
            }

            Item {
                width: root.scaleBarInfo.width
                height: root.scaleBarTickHeight

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    height: root.scaleBarLineThickness
                    color: Theme.surfaceText
                }

                Repeater {
                    model: [true, false]

                    Rectangle {
                        required property bool modelData
                        anchors.left: modelData ? parent.left : undefined
                        anchors.right: modelData ? undefined : parent.right
                        anchors.top: parent.top
                        anchors.bottom: parent.bottom
                        width: root.scaleBarLineThickness
                        color: Theme.surfaceText
                    }
                }
            }
        }
    }
}
