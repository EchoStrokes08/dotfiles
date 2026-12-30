// Interruptor: el conmutador sí/no de los paneles (Obsidian Atelier).
//   Interruptor { activo: …; acento: Paleta.exito; onAlternado: … }
import QtQuick
import QtQuick.Effects

Item {
    id: sw
    property bool activo: false
    property color acento: Paleta.exito
    signal alternado()
    implicitWidth: 40; implicitHeight: 22
    Accessible.role: Accessible.CheckBox
    Accessible.checked: activo

    RectangularShadow {
        anchors.fill: pista
        visible: EstiloPanel.profundidad && sw.activo
        radius: pista.radius
        blur: 12; spread: -4
        color: Qt.alpha(sw.acento, .32)
    }
    Rectangle {
        id: pista
        anchors.fill: parent
        radius: height / 2
        color: sw.activo ? sw.acento : EstiloPanel.rellenoActivo
        border { width: 1; color: sw.activo ? Qt.alpha(sw.acento, .85) : EstiloPanel.bordeFuerte }
        Behavior on color { ColorAnimation { duration: EstiloPanel.normal } }
        Behavior on border.color { ColorAnimation { duration: EstiloPanel.normal } }
    }
    Item {
        id: perilla
        width: sw.height - 6; height: width
        y: 3
        x: sw.activo ? sw.width - width - 3 : 3
        scale: area.pressed ? .9 : 1
        Behavior on x { NumberAnimation { duration: EstiloPanel.normal; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: EstiloPanel.rapido } }
        RectangularShadow {
            anchors.fill: parent
            visible: EstiloPanel.profundidad
            radius: width / 2; offset.y: 1; blur: 4; spread: -1
            color: Qt.alpha("black", .32)
        }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: sw.activo ? "white" : EstiloPanel.fondoClaro ? "white" : Paleta.gris
            Behavior on color { ColorAnimation { duration: EstiloPanel.normal } }
        }
    }
    MouseArea { id: area; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sw.alternado() }
}
