// FondoBoton: el fondo común de los botones de los paneles (Grafito Editorial).
//   background: FondoBoton { tinte: …; destacado: …; encima: control.hovered; foco: control.activeFocus }
import QtQuick

Item {
    id: f
    property color tinte: Paleta.acento
    property bool destacado: false
    property bool encima: false
    property bool pulsado: false
    property bool foco: false
    property real radio: EstiloPanel.rControl
    // alerta: el botón pide confirmar algo irreversible. Pulso sobrio en el borde.
    property bool alerta: false
    property real latido: .5
    SequentialAnimation on latido {
        running: f.alerta && f.visible && EstiloPanel.movimiento
        loops: Animation.Infinite
        onRunningChanged: if (!running) f.latido = .5
        NumberAnimation { to: 1;  duration: 700; easing.type: Easing.InOutSine }
        NumberAnimation { to: .35; duration: 700; easing.type: Easing.InOutSine }
    }

    implicitWidth: 80
    implicitHeight: 38

    Rectangle {
        anchors.fill: parent
        radius: f.radio
        color: f.destacado
            ? (f.pulsado || f.encima ? EstiloPanel.seleccionadoEncima : EstiloPanel.seleccionado)
            : f.pulsado ? EstiloPanel.rellenoActivo
            : f.encima ? EstiloPanel.elevada : EstiloPanel.superficie
        border.width: f.foco ? 2 : 1
        border.color: f.alerta ? Qt.alpha(Paleta.peligro, .55 + .40 * f.latido)
            : f.foco ? f.tinte
            : f.destacado ? Qt.alpha(f.tinte, f.encima ? .68 : .52)
            : f.encima ? EstiloPanel.bordeFuerte : EstiloPanel.borde
        Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
        Behavior on border.color { ColorAnimation { duration: EstiloPanel.rapido } }
    }
    // Filo superior monocromático discreto
    Rectangle {
        visible: EstiloPanel.profundidad
        x: Math.max(6, f.radio * .75); y: 1
        width: Math.max(0, parent.width - Math.max(12, f.radio * 1.5)); height: 1
        color: EstiloPanel.brilloSuperior
        opacity: f.destacado || f.encima ? .85 : .45
    }
}
