// Interruptor: el conmutador sí/no de los paneles (Grafito Editorial).
//   Interruptor { activo: …; acento: Paleta.exito; onAlternado: … }
import QtQuick

Item {
    id: sw
    property bool activo: false
    property color acento: Paleta.exito
    signal alternado()
    implicitWidth: 38; implicitHeight: 20
    Accessible.role: Accessible.CheckBox
    Accessible.checked: activo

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
        scale: area.pressed ? .92 : 1
        Behavior on x { NumberAnimation { duration: EstiloPanel.normal; easing.type: Easing.OutCubic } }
        Behavior on scale { NumberAnimation { duration: EstiloPanel.rapido } }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: sw.activo ? Paleta.sobreAcento : Paleta.gris
            Behavior on color { ColorAnimation { duration: EstiloPanel.normal } }
        }
    }
    MouseArea { id: area; anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: sw.alternado() }
}
