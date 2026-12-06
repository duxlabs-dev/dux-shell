pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import qs.Common
import qs.Services
import qs.Widgets
import qs.DCommon.Common as DCommon
import qs.Modules.Sysmon
import "Layout.js" as Planner
import "../../Services/SysmonCatalog.js" as Catalog

Item {
    id: root

    property var config: ({})
    property bool active: false
    property color accentColor: Theme.primary
    property color tileColor: Theme.surfaceContainer
    property color contentColor: Theme.surfaceText
    property color mutedColor: Theme.surfaceVariantText
    property color trendSecondaryColor: mutedColor
    property real tileRadius: Theme.cornerRadiusL
    property bool halo: false
    property string headerTitle: config.title || Catalog.shortCpuName(DgopService.cpuModel) || DgopService.hostname

    readonly property string layout: config.layout ?? "tiles"
    // Rows and panels sit straight on the wallpaper without a card; tiles always keep their surface.
    readonly property color panelColor: config.background === "none" ? "transparent" : tileColor
    readonly property bool tiled: Catalog.paintsTiles(config)
    readonly property bool listCards: layout === "list" && tiled
    readonly property bool listCardsStacked: width > height
    readonly property real listGap: listCards ? gap : Theme.groupedListGap
    readonly property real listGapZoomed: listCards ? zoomed.spacingS : zoomed.groupedListGap
    readonly property real listLabelWidth: {
        if (!listCards)
            return 0;
        let w = 0;
        for (const type of Object.keys(Catalog.TYPES)) {
            for (const def of Catalog.TYPES[type])
                w = Math.max(w, DCommon.Fonts.textWidth(labelProbe.font, SysmonService.shortValueLabel(type, def.id)));
        }
        return Math.ceil(w);
    }
    readonly property string listValueReserve: listCards ? MonitorMetrics.widestReserve(rows, true) : ""
    readonly property var rows: source.rows
    readonly property int count: rows.length
    readonly property bool showProcesses: config.showTopProcesses === true
    readonly property bool showHeader: config.showHeader === true && (count > 0 || showProcesses)
    readonly property real gap: Theme.spacingS
    readonly property real headerSpace: showHeader ? MonitorMetrics.headerHeight + gap : 0
    readonly property int processCount: config.topProcessCount ?? 3
    readonly property real processesHeight: showProcesses ? processCount * MonitorMetrics.processRowHeight + (processCount - 1) * Theme.groupedListGap : 0
    readonly property real processesWidth: MonitorMetrics.processesWidth
    readonly property real reservedHeight: headerSpace + (showProcesses && !beside ? gap + processesHeight : 0)

    readonly property bool solo: count === 1
    readonly property real tileW: solo ? MonitorMetrics.tileSoloMinWidth : MonitorMetrics.tileMinWidth
    readonly property real tileH: solo ? MonitorMetrics.tileSoloMinHeight : MonitorMetrics.tileMinHeight
    readonly property real listRowHeight: listMax("naturalHeight", zoomed.listRowMinHeight)
    readonly property real listColumnWidth: listMax("implicitWidth", 0)
    readonly property int lineCount: {
        let n = 0;
        for (const r of rows)
            n += (r.values ?? []).length;
        return n;
    }
    // Upright width at scaleFloor doesn't depend on the box, so auto orientation lays bars flat until the card is that wide.
    property string barsUprightKey: ""
    property real barsUprightNeed: 0
    readonly property string barsKey: [JSON.stringify(config), rowShape, Theme.fontFamily, Theme.fontScale, Theme.fontWeight].join("|")
    readonly property bool barsVertical: config.barOrientation === "vertical" || (config.barOrientation !== "horizontal" && !(barsUprightKey === barsKey && width + 1 < barsUprightNeed) && height > width * MonitorMetrics.verticalBarsRatio)
    readonly property var box: ({
            "w": width,
            "h": height
        })
    readonly property var frame: ({
            "gap": gap,
            "headerH": headerSpace,
            "processesW": processesWidth,
            "processesH": processesHeight
        })
    readonly property var placements: !showProcesses ? [false] : width > height ? [true, false] : [false, true]

    readonly property var plan: {
        if (count === 0)
            return Planner.measure(box, frame, 0, 0, false);
        switch (layout) {
        case "tiles":
            return Planner.tilePlan(count, box, Object.assign({
                "tileW": tileW,
                "tileH": tileH
            }, frame));
        case "list":
            {
                const candidates = [];
                for (let c = 1; c <= count; c++) {
                    const r = Math.ceil(count / c);
                    for (const beside of placements)
                        candidates.push(Planner.measure(box, frame, c * listColumnWidth / zoom + (c - 1) * gap, r * listRowHeight / zoom + (r - 1) * listGap, beside, {
                            "cols": c
                        }));
                }
                return Planner.choose(candidates);
            }
        case "graphs":
            {
                const candidates = [];
                const pad = Theme.spacingM * 2;
                const legend = config.legend ?? "list";
                const listH = lineCount * MonitorMetrics.processRowHeight + (lineCount - 1) * Theme.groupedListGap;
                const legendH = w => legend === "list" ? listH : legend === "inline" ? graphs.inlineLegendHeight(w * zoom) / zoom : 0;
                const legendSides = legend === "off" ? [false] : width > height ? [true, false] : [false, true];
                for (const legendBeside of legendSides) {
                    for (const beside of placements) {
                        if (legendBeside) {
                            candidates.push(Planner.measure(box, frame, pad + MonitorMetrics.chartMinWidth + Theme.spacingM + processesWidth, pad + Math.max(MonitorMetrics.chartMinHeight, legendH(processesWidth)), beside, {
                                "legendBeside": true
                            }));
                        } else {
                            const legendW = width / zoom - (beside ? processesWidth + gap : 0) - pad;
                            const h = legend === "off" ? 0 : legendH(legendW) + Theme.spacingS;
                            candidates.push(Planner.measure(box, frame, processesWidth, pad + MonitorMetrics.chartMinHeight + h, beside, {
                                "legendBeside": false
                            }));
                        }
                    }
                }
                return Planner.choose(candidates);
            }
        }
        const candidates = [];
        for (let c = 1; c <= (barsVertical ? 1 : count); c++) {
            const r = Math.ceil(count / c);
            const w = barsVertical ? bars.implicitWidth : c * bars.groupWidth + (c - 1) * bars.minGap;
            const h = barsVertical ? bars.implicitHeight : c === 1 ? bars.stackLength : r * bars.groupHeight + (r - 1) * bars.minGap;
            for (const beside of placements)
                candidates.push(Planner.measure(box, frame, w / zoom, h / zoom, beside, {
                    "cols": c
                }));
        }
        return Planner.choose(candidates);
    }
    readonly property bool beside: plan.beside
    readonly property int cols: plan.cols ?? 1
    readonly property int gridRows: Math.ceil(count / cols)
    readonly property real fit: Planner.fitScale(plan.w, plan.h, box, MonitorMetrics.scaleFloor)

    property real zoom: 1
    // Once a zoom overflowed, growth stops there until layoutKey changes, so rounding can't make it bounce.
    property real zoomCeiling: Infinity
    property bool settling: false
    readonly property MonitorZoom zoomed: MonitorZoom {
        zoom: root.zoom
    }
    readonly property MonitorRepeater rowRepeater: listCards ? cardRepeater : listRepeater
    readonly property bool built: {
        switch (layout) {
        case "tiles":
            return tileRepeater.built;
        case "list":
            return rowRepeater.built;
        case "graphs":
            return graphs.built;
        }
        return bars.built;
    }
    // Paused (dash closed, widget hidden) or empty, settle keeps the last zoom, so a reopen lays out once.
    readonly property bool idle: !active || (count === 0 && !showProcesses)
    // A string, so it only signals when a device's shape changes and not on every sample.
    readonly property string rowShape: rows.map(r => (r.asleep ? "z" : String((r.values ?? []).length)) + (r.missing ? "m" : "") + ((r.detail ?? "") !== "" ? "d" : "")).join(",")
    readonly property string layoutKey: [width, height, JSON.stringify(config), active, rowShape, Theme.fontFamily, Theme.fontScale, Theme.fontWeight, I18n.translationsLoaded].join("|")
    onLayoutKeyChanged: Qt.callLater(resetZoom)
    // Deferred: writing zoom while fit's bindings update is a binding loop.
    onFitChanged: Qt.callLater(settle)
    onBuiltChanged: settle()
    // ensurePolished on a Shape outside a window dereferences a null window in Qt.
    readonly property bool windowed: !!Window.window
    onWindowedChanged: settle()
    Component.onCompleted: settle()
    // A torn-down host can still run calls queued before its context went away.
    property bool alive: true
    Component.onDestruction: alive = false

    function resetZoom() {
        zoomCeiling = Infinity;
        settle();
    }

    function settle() {
        if (!alive || settling || idle || !built || !Window.window || width <= 0 || height <= 0)
            return;
        settling = true;
        try {
            polishLayouts(body);
            for (let i = 0; i < MonitorMetrics.settlePasses; i++) {
                const target = Math.max(MonitorMetrics.scaleFloor, Math.floor(fit * MonitorMetrics.scaleSteps) / MonitorMetrics.scaleSteps);
                if (target < zoom)
                    zoomCeiling = zoom;
                else if (target === zoom || target >= zoomCeiling)
                    break;
                zoom = target;
                polishLayouts(body);
            }
        } finally {
            settling = false;
        }
        if (layout === "bars" && barsVertical && config.barOrientation !== "vertical" && zoom <= MonitorMetrics.scaleFloor && plan.w * zoom > width + 1) {
            // Deferred: settle runs from onBuiltChanged, where flipping orientation re-enters the built bindings.
            Qt.callLater(layFlat, barsKey, plan.w * zoom);
        }
    }

    function layFlat(key, need) {
        if (!alive)
            return;
        barsUprightKey = key;
        barsUprightNeed = need;
        zoomCeiling = Infinity;
        settle();
    }

    // Layouts and positioners only update their implicit size when polished. Nothing else is forced:
    // a Shape (gauges, rings, sparklines) dereferences its window on polish.
    function polishLayouts(item) {
        for (const child of item.children)
            polishLayouts(child);
        if (item instanceof RowLayout || item instanceof ColumnLayout || item instanceof GridLayout || item instanceof Row || item instanceof Column || item instanceof Grid || item instanceof Flow)
            item.ensurePolished();
    }

    function listMax(prop, floor) {
        void rowRepeater.revision;
        let v = floor;
        for (let i = 0; i < rowRepeater.count; i++)
            v = Math.max(v, rowRepeater.itemAt(i)?.[prop] ?? 0);
        return v;
    }

    LayoutMirroring.enabled: I18n.isRtl
    LayoutMirroring.childrenInherit: true

    SysmonSource {
        id: source

        metrics: {
            const list = root.config.metrics ?? [];
            if (root.layout !== "tiles" || root.config.style !== "graph")
                return list;
            return list.map(m => Object.assign({}, m, {
                    "graph": true
                }));
        }
        rangeSeconds: root.config.graphInterval ?? 60
        charts: root.layout === "graphs" || (root.layout === "tiles" && root.config.style === "graph" && root.solo) ? "all" : root.layout === "bars" || root.listCards ? "none" : "graph"
        processes: root.showProcesses
        processSort: root.config.topProcessSortBy ?? "cpu"
        processCount: root.processCount
        system: root.config.showHeader === true
        active: root.active
    }

    Item {
        id: content

        width: Math.max(root.plan.w * root.zoom, root.width)
        height: Math.max(root.plan.h * root.zoom, root.height)
        x: Math.round((root.width - width) / 2)
        y: Math.round((root.height - height) / 2)
        // Opacity rather than visible: hidden renderers empty their rows and would never build.
        opacity: root.built ? 1 : 0

        Item {
            id: header

            anchors.left: parent.left
            anchors.right: parent.right
            height: root.zoomed.headerHeight
            visible: root.showHeader

            MonitorText {
                anchors.left: parent.left
                anchors.right: uptime.left
                anchors.leftMargin: root.zoomed.spacingXS
                anchors.rightMargin: root.zoomed.spacingS
                anchors.verticalCenter: parent.verticalCenter
                text: root.headerTitle
                halo: root.halo
                color: root.contentColor
                font.pixelSize: root.zoomed.fontSizeMedium
                font.weight: Theme.fontWeightMedium
                horizontalAlignment: Text.AlignLeft
                wrapMode: Text.NoWrap
                elide: Text.ElideRight
            }

            MonitorText {
                id: uptime

                anchors.right: parent.right
                anchors.rightMargin: root.zoomed.spacingXS
                anchors.verticalCenter: parent.verticalCenter
                text: DgopService.shortUptime
                halo: root.halo
                color: root.mutedColor
                font.pixelSize: root.zoomed.fontSizeSmall
            }
        }

        Item {
            id: body

            readonly property real freeHeight: parent.height - root.reservedHeight * root.zoom

            anchors.left: parent.left
            anchors.top: parent.top
            anchors.topMargin: Math.round(root.headerSpace * root.zoom)
            width: parent.width - (root.beside ? root.zoomed.processesWidth + root.zoomed.spacingS : 0)
            height: freeHeight
            visible: root.count > 0

            MonitorRepeater {
                id: tileRepeater

                model: root.layout === "tiles" ? root.count : 0

                MonitorTile {
                    required property int index
                    readonly property int rest: root.count % root.cols
                    readonly property int span: rest > 0 && index === root.count - 1 ? root.cols - rest + 1 : 1
                    readonly property real cellWidth: (body.width - (root.cols - 1) * root.zoomed.spacingS) / root.cols
                    readonly property real cellHeight: (body.height - (root.gridRows - 1) * root.zoomed.spacingS) / root.gridRows
                    readonly property real startX: (index % root.cols) * (cellWidth + root.zoomed.spacingS)

                    x: I18n.isRtl ? body.width - startX - width : startX
                    y: Math.floor(index / root.cols) * (cellHeight + root.zoomed.spacingS)
                    width: span * cellWidth + (span - 1) * root.zoomed.spacingS
                    height: cellHeight
                    row: root.rows[index] ?? ({})
                    reserveExtras: {
                        const start = index - index % root.cols;
                        return root.rows.slice(start, start + root.cols).some(r => !r.asleep && (r.values ?? []).length > 1);
                    }
                    style: root.config.style ?? "icon"
                    solo: root.solo
                    size: !root.solo || width < root.zoomed.wideThreshold ? "sm" : height < root.zoomed.wideThreshold ? "wide" : "big"
                    accentColor: root.accentColor
                    tileColor: root.tileColor
                    contentColor: root.contentColor
                    mutedColor: root.mutedColor
                    trendSecondaryColor: root.trendSecondaryColor
                    radius: root.tileRadius
                    zoomed: root.zoomed
                    halo: root.halo
                }
            }

            // Columns fill top to bottom, so each one reads as its own grouped list.
            GridLayout {
                anchors.fill: parent
                visible: root.layout === "list"
                flow: GridLayout.TopToBottom
                rows: root.gridRows
                rowSpacing: root.listGapZoomed
                columnSpacing: root.zoomed.spacingS

                MonitorRepeater {
                    id: listRepeater

                    model: root.layout === "list" && !root.listCards ? root.count : 0

                    MonitorListRow {
                        required property int index

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: root.listColumnWidth
                        Layout.minimumHeight: root.listRowHeight
                        row: root.rows[index] ?? ({})
                        first: index % root.gridRows === 0
                        last: index % root.gridRows === root.gridRows - 1 || index === root.count - 1
                        accentColor: root.accentColor
                        tileColor: root.panelColor
                        contentColor: root.contentColor
                        mutedColor: root.mutedColor
                        zoomed: root.zoomed
                        halo: root.halo
                    }
                }

                MonitorRepeater {
                    id: cardRepeater

                    model: root.listCards ? root.count : 0

                    MonitorListCard {
                        required property int index

                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: root.listColumnWidth
                        Layout.minimumHeight: root.listRowHeight
                        row: root.rows[index] ?? ({})
                        stacked: root.listCardsStacked
                        labelWidth: root.listLabelWidth
                        valueReserve: root.listValueReserve
                        accentColor: root.accentColor
                        cardColor: root.tileColor
                        cardRadius: root.tileRadius
                        contentColor: root.contentColor
                        mutedColor: root.mutedColor
                        zoomed: root.zoomed
                        halo: root.halo
                    }
                }
            }

            MonitorText {
                id: labelProbe
                visible: false
                font.pixelSize: root.zoomed.fontSizeSmall
            }

            MonitorBars {
                id: bars

                anchors.fill: parent
                visible: root.layout === "bars"
                rows: visible ? root.rows : []
                // The card's height, not body's: body grows with plan, which reads the bars' size.
                availableHeight: root.height - root.reservedHeight * root.zoom
                barNames: root.config.barNames === true
                vertical: root.barsVertical
                columns: root.barsVertical ? 1 : root.cols
                style: root.config.barStyle ?? "tiles"
                tileColor: root.tileColor
                tileRadius: root.tileRadius
                zoomed: root.zoomed
                accentColor: root.accentColor
                contentColor: root.contentColor
                mutedColor: root.mutedColor
                halo: root.halo
            }

            MonitorGraphs {
                id: graphs

                anchors.fill: parent
                visible: root.layout === "graphs"
                rows: visible ? root.rows : []
                legend: root.config.legend ?? "list"
                legendBeside: root.plan.legendBeside === true
                rangeSeconds: root.config.graphInterval ?? 60
                tileColor: root.panelColor
                contentColor: root.contentColor
                mutedColor: root.mutedColor
                zoomed: root.zoomed
                halo: root.halo
            }
        }

        MonitorProcesses {
            anchors.right: parent.right
            y: root.beside ? body.y + (body.height - height) / 2 : body.y + body.height + root.zoomed.spacingS
            width: root.beside ? root.zoomed.processesWidth : parent.width
            height: root.processesHeight * root.zoom
            visible: root.showProcesses
            processes: source.topProcesses
            sortBy: root.config.topProcessSortBy ?? "cpu"
            tileColor: root.panelColor
            contentColor: root.contentColor
            mutedColor: root.mutedColor
            zoomed: root.zoomed
            halo: root.halo
        }
    }
}
