import QtQuick
import QtQuick.Shapes
import qs.Common

Item {
    id: root

    property color smokeColor: Theme.surfaceText
    readonly property real artScale: height / art.height

    width: art.width * artScale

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

        width: 400
        height: 460
        scale: root.artScale
        transformOrigin: Item.TopLeft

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
                strokeColor: root.smokeColor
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
                strokeColor: root.smokeColor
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
