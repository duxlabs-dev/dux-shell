pragma Singleton

import QtQuick
import Quickshell

Singleton {
    readonly property real shellOffset: [0.75, 0.5, 0, -0.5][1 - Math.max(-2, Math.min(1, Theme.densityLevel))]
    readonly property int tileColumns: 2
    readonly property real stepXS: Math.round(shellOffset * Theme.spacingXXS)
    readonly property real stepS: Math.round(shellOffset * Theme.spacingXS)
    readonly property real stepM: Math.round(shellOffset * Theme.spacingS)

    readonly property real pad: Theme.spacingL + stepS
    readonly property real gap: Theme.spacingS + Theme.spacingXXS + stepXS
    readonly property real sectionGap: Math.max(Theme.spacingS, Theme.spacingM + stepS)
    readonly property real warningPaddingH: Theme.spacingL + Theme.spacingXS + stepS
    readonly property real warningPaddingV: Theme.spacingL + stepS
    readonly property real warningMinHeight: Theme.listItemTwoLineHeight + stepM

    readonly property real tile: Theme.spacingM + stepS
    readonly property real button: Theme.iconButtonSize + stepM
    readonly property real row: Theme.buttonHeightM - Theme.spacingXS + stepS
    readonly property real innerGap: Theme.spacingM
    readonly property real boltCircle: Theme.iconSizeSmall + Theme.spacingS
    readonly property real icon: Theme.iconSize
    readonly property real iconLarge: Theme.iconSizeLarge
    readonly property real fontMedium: Theme.fontSizeMedium
    readonly property real fontSmall: Theme.fontSizeSmall
    readonly property real labelFont: Appearance.fontSize.normal
    readonly property real powerButton: Theme.buttonHeightS + stepM
    readonly property real segmentIcon: Theme.iconSizeSmall + Theme.spacingXS

    readonly property real heroRing: Theme.iconButtonSize * 4 + Math.round(shellOffset * Theme.spacingXL)
    readonly property real cardFill: Theme.iconButtonSize * 3 + Theme.spacingL + Math.round(shellOffset * Theme.spacingXL)
    readonly property real gaugeStroke: Theme.spacingXS
    readonly property real ringGap: Theme.spacingS
    readonly property real heroStroke: Theme.spacingS
    readonly property real heroActionsInset: Theme.spacingXS
    readonly property real wavelength: 40
    readonly property real waveAmp: 3
    readonly property real trackGap: 5
    // The cookie shape draws into a texture this many times its size, which keeps its edges smooth.
    readonly property int shapeSupersampling: 4

    readonly property real barFillMix: 0.45
    readonly property real circlePressScale: 0.9
    readonly property real popScale: 0.7
    readonly property real popRotation: -40
    readonly property real pastLimitShade: 0.28
    readonly property real trackTintAmount: 0.26

    // A spanning last cell ends its row.
    function cornerRadii(index, count, columns, outerTop, outerBottom) {
        const inner = Theme.groupedListInnerRadius;
        const row = Math.floor(index / columns);
        const atStart = index % columns === 0;
        const atEnd = index % columns === columns - 1 || index === count - 1;
        const top = row === 0 ? outerTop : inner;
        const bottom = row === Math.floor((count - 1) / columns) ? outerBottom : inner;
        const left = I18n.isRtl ? atEnd : atStart;
        const right = I18n.isRtl ? atStart : atEnd;
        return {
            topLeft: left ? top : inner,
            topRight: right ? top : inner,
            bottomLeft: left ? bottom : inner,
            bottomRight: right ? bottom : inner
        };
    }
}
