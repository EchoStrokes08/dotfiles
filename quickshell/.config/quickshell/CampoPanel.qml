import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts

TextField {
    id: campo
    property color tinte: Paleta.acento
    Layout.fillWidth: true
    implicitHeight: 40
    leftPadding: 12
    rightPadding: 12
    Accessible.name: placeholderText
    color: Paleta.texto
    placeholderTextColor: EstiloPanel.tenue
    selectionColor: Qt.alpha(tinte, .32)
    selectedTextColor: Paleta.texto
    font { family: EstiloPanel.fuente; pixelSize: 13 }
    background: Rectangle {
        radius: EstiloPanel.rControl
        color: EstiloPanel.fondoClaro
            ? (campo.activeFocus ? EstiloPanel.elevada : Qt.alpha("black", .035))
            : Qt.alpha(Paleta.fondo, campo.activeFocus ? .70 : .52)
        border.width: 1
        border.color: campo.activeFocus ? Qt.alpha(campo.tinte, .72)
            : campo.hovered ? EstiloPanel.bordeFuerte : EstiloPanel.borde
        Behavior on border.color { ColorAnimation { duration: EstiloPanel.rapido } }
        Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
    }
}
