import QtQuick

// Fill this over a shape with a margin of -pad.
ShaderEffect {
    id: root

    required property color fill
    required property real cut
    property real shadow: 0
    property real layers: 1
    property real outerShadow: 0
    property color stroke: "transparent"
    property real borderWidth: 0
    property vector4d cornerRadius: Qt.vector4d(0, 0, 0, 0)
    property vector4d disc: Qt.vector4d(0, 0, 0, 0)
    readonly property real pad: 1

    property real widthPx: width
    property real heightPx: height
    property real padPx: pad
    // A color property would reach the shader premultiplied.
    property vector4d fillColor: Qt.vector4d(root.fill.r, root.fill.g, root.fill.b, root.fill.a)
    property vector4d borderColor: Qt.vector4d(root.stroke.r, root.stroke.g, root.stroke.b, root.stroke.a)

    fragmentShader: Qt.resolvedUrl("../../Shaders/qsb/mask_safe.frag.qsb")
}
