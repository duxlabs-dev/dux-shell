import QtQuick
import QtQuick.Shapes
import qs.Common
import qs.Services
import qs.DCommon.Widgets

DShapeHero {
    id: root

    readonly property string version: {
        const semver = ShellVersionService.semverVersion.replace(/^v/, "");
        const base = semver.match(/^\d+\.\d+/);
        return base ? base[0] : semver || SystemUpdateService.shellRunning.replace(/^v/, "");
    }
    readonly property real titleBaseSize: Theme.fontSizeDisplayLarge * 0.8
    readonly property real lockupWidth: availableWidth - bear.width - Theme.spacingL
    readonly property real titleSize: titleBaseSize * Math.min(1, lockupWidth / Math.max(1, titleMetrics.width))

    width: parent?.width ?? 0
    accentSize: titleBaseSize * 2
    paddingV: Theme.spacingL

    component RuntimeChip: StyledRect {
        id: chip

        property alias text: chipLabel.text
        property bool retired: false
        property color ink: Theme.onPrimary

        implicitWidth: chipLabel.implicitWidth + Theme.spacingL * 2
        implicitHeight: Theme.buttonHeightXS
        radius: Theme.fullRadius(width, height)
        color: retired ? "transparent" : Theme.primary
        border.width: retired ? Theme.outlineWidth : 0
        border.color: Theme.withAlpha(ink, 0.5)

        StyledText {
            id: chipLabel
            anchors.centerIn: parent
            font.family: Theme.monoFontFamily
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Theme.fontWeightBold
            font.strikeout: chip.retired
            color: chip.retired ? Theme.withAlpha(chip.ink, 0.7) : Theme.onPrimary
        }
    }

    StyledTextMetrics {
        id: titleMetrics
        text: "dms " + root.version
        font.pixelSize: root.titleBaseSize
        font.weight: Theme.fontWeightBold
    }

    Item {
        width: parent.width
        height: Math.max(lockup.implicitHeight, bear.height)
        LayoutMirroring.enabled: I18n.isRtl
        LayoutMirroring.childrenInherit: true

        Column {
            id: lockup
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            width: root.lockupWidth
            spacing: Theme.spacingS

            Row {
                spacing: root.titleSize * 0.25
                LayoutMirroring.enabled: false

                StyledText {
                    text: "dms"
                    font.pixelSize: root.titleSize
                    font.weight: Theme.fontWeightBold
                    color: root.contentColor
                }

                StyledText {
                    text: root.version
                    font.pixelSize: root.titleSize
                    font.weight: Theme.fontWeightBold
                    color: root.accentColor
                }
            }

            StyledText {
                width: parent.width
                text: ShellVersionService.shellCodename.toUpperCase()
                font.pixelSize: Theme.fontSizeLarge
                font.weight: Theme.fontWeightBold
                font.letterSpacing: Theme.fontSizeLarge * 0.3
                color: root.contentColor
                elide: Text.ElideRight
                visible: text !== ""
            }

            Row {
                topPadding: Theme.spacingM
                spacing: Theme.spacingM
                scale: Math.min(1, lockup.width / Math.max(1, implicitWidth))
                transformOrigin: I18n.isRtl ? Item.Right : Item.Left
                LayoutMirroring.enabled: false

                RuntimeChip {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "quickshell"
                    retired: true
                    ink: root.contentColor
                }

                DIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: "arrow_forward"
                    size: Theme.iconSize
                    color: root.contentColor
                }

                RuntimeChip {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "dux-qt-runtime"
                }
            }
        }

        Item {
            id: bear

            readonly property real artScale: height / art.height

            height: root.titleBaseSize * 3
            width: art.width * artScale
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter

            Image {
                anchors.fill: parent
                source: "file://" + Theme.shellDir + "/assets/teddy-bear.svg"
                sourceSize: Qt.size(width, height)
                fillMode: Image.PreserveAspectFit
                asynchronous: true
            }

            Item {
                id: art

                readonly property int cycle: 9000
                readonly property color damageOverlayRed: "#ff0000"

                width: 400
                height: 460
                scale: bear.artScale
                transformOrigin: Item.TopLeft

                Shape {
                    id: damage
                    opacity: 0
                    preferredRendererType: Shape.CurveRenderer

                    ShapePath {
                        fillColor: Theme.withAlpha(art.damageOverlayRed, 0.3)
                        strokeColor: art.damageOverlayRed
                        strokeWidth: 1 / bear.artScale
                        PathSvg {
                            path: "M281 68h70v116h-70z"
                        }
                    }
                }

                Shape {
                    id: smokeA
                    x: -24
                    y: -17
                    opacity: Theme.reduceMotion ? 0.5 : 0
                    preferredRendererType: Shape.CurveRenderer
                    transform: Translate {
                        id: driftA
                    }

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: root.contentColor
                        strokeWidth: 4
                        capStyle: ShapePath.RoundCap
                        PathSvg {
                            path: "M315 192c-9-12 21-16 12-31s-10-19 2-30"
                        }
                    }
                }

                Shape {
                    id: smokeB
                    x: -24
                    y: -17
                    opacity: Theme.reduceMotion ? 0.5 : 0
                    preferredRendererType: Shape.CurveRenderer
                    transform: Translate {
                        id: driftB
                    }

                    ShapePath {
                        fillColor: "transparent"
                        strokeColor: root.contentColor
                        strokeWidth: 4
                        capStyle: ShapePath.RoundCap
                        PathSvg {
                            path: "M323 174c21-14 4-23 13-36s20-24 8-38"
                        }
                    }
                }

                Timer {
                    interval: art.cycle * 0.25
                    repeat: true
                    running: root.visible && !Theme.reduceMotion
                    onTriggered: {
                        interval = art.cycle;
                        puff.restart();
                    }
                }

                ParallelAnimation {
                    id: puff

                    SequentialAnimation {
                        PropertyAction {
                            target: damage
                            property: "opacity"
                            value: 0
                        }
                        PauseAnimation {
                            duration: art.cycle * 0.03
                        }
                        NumberAnimation {
                            target: damage
                            property: "opacity"
                            to: 1
                            duration: art.cycle * 0.01
                        }
                        PauseAnimation {
                            duration: art.cycle * 0.36
                        }
                        NumberAnimation {
                            target: damage
                            property: "opacity"
                            to: 0
                            duration: art.cycle * 0.03
                        }
                    }

                    SequentialAnimation {
                        PropertyAction {
                            target: smokeA
                            property: "opacity"
                            value: 0
                        }
                        PropertyAction {
                            target: driftA
                            properties: "x,y"
                            value: 0
                        }
                        PauseAnimation {
                            duration: art.cycle * 0.03
                        }
                        NumberAnimation {
                            target: smokeA
                            property: "opacity"
                            to: 0.65
                            duration: art.cycle * 0.04
                        }
                        ParallelAnimation {
                            NumberAnimation {
                                target: smokeA
                                property: "opacity"
                                to: 0
                                duration: art.cycle * 0.33
                            }
                            NumberAnimation {
                                target: driftA
                                property: "x"
                                to: 14
                                duration: art.cycle * 0.33
                            }
                            NumberAnimation {
                                target: driftA
                                property: "y"
                                to: -35
                                duration: art.cycle * 0.33
                            }
                        }
                    }

                    SequentialAnimation {
                        PropertyAction {
                            target: smokeB
                            property: "opacity"
                            value: 0
                        }
                        PropertyAction {
                            target: driftB
                            properties: "x,y"
                            value: 0
                        }
                        PauseAnimation {
                            duration: art.cycle * 0.08
                        }
                        NumberAnimation {
                            target: smokeB
                            property: "opacity"
                            to: 0.45
                            duration: art.cycle * 0.04
                        }
                        ParallelAnimation {
                            NumberAnimation {
                                target: smokeB
                                property: "opacity"
                                to: 0
                                duration: art.cycle * 0.28
                            }
                            NumberAnimation {
                                target: driftB
                                property: "x"
                                to: 10
                                duration: art.cycle * 0.28
                            }
                            NumberAnimation {
                                target: driftB
                                property: "y"
                                to: -12
                                duration: art.cycle * 0.28
                            }
                        }
                    }
                }
            }
        }
    }
}
