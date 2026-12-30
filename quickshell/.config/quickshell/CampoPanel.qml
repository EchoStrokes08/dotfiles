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
    background: Item {
        // Anillo de foco ambiental suave
        RectangularShadow {
            anchors.fill: parent
            visible: EstiloPanel.profundidad
            opacity: campo.activeFocus ? 1 : 0
            radius: EstiloPanel.rControl
            blur: 14; spread: -3
            color: Qt.alpha(campo.tinte, .22)
            Behavior on opacity { NumberAnimation { duration: EstiloPanel.rapido } }
        }
        Rectangle {
            anchors.fill: parent
            radius: EstiloPanel.rControl
            color: EstiloPanel.fondoClaro
                ? (campo.activeFocus ? EstiloPanel.elevada : Qt.alpha("black", .035))
                : Qt.alpha(Paleta.fondo, campo.activeFocus ? .62 : .46)
            border.width: 1
            border.color: campo.activeFocus ? Qt.alpha(campo.tinte, .65)
                : campo.hovered ? EstiloPanel.bordeFuerte : EstiloPanel.borde
            Behavior on border.color { ColorAnimation { duration: EstiloPanel.rapido } }
            Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
        }
    }
}
