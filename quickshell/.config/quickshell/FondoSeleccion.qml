// FondoSeleccion: elemento elegido (pestaña activa, fila actual, botón destacado · Grafito Editorial).
// Fondo neutro elevado con borde fino 1px y marca lateral arquitectónica de 2px sin resplandor.
import QtQuick

Rectangle {
    id: s
    property bool encima: false
    property bool marca: false        // barra lateral de 2 px a la izquierda (filas de lista)
    property color tinte: Paleta.acento
    radius: EstiloPanel.rControl
    color: encima ? EstiloPanel.seleccionadoEncima : Paleta.seleccion
    border { width: 1; color: Qt.alpha(s.tinte, EstiloPanel.fondoClaro ? .48 : .45) }
    Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }

    Rectangle {   // marca lateral sobria de 2px
        visible: s.marca
        width: 2; height: Math.max(0, parent.height - 16)
        anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
        radius: height / 2
        color: s.tinte
    }
}
