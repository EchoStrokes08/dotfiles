// FondoBoton: el fondo común de los botones de los paneles (Obsidian Atelier).
//   background: FondoBoton { tinte: …; destacado: …; encima: control.hovered; foco: control.activeFocus }
import QtQuick
import QtQuick.Effects

Item {
    id: f
    property color tinte: Paleta.acento
    property bool destacado: false
    property bool encima: false
    property bool pulsado: false
    property bool foco: false
    property real radio: EstiloPanel.rControl
    // alerta: el botón pide confirmar algo irreversible. Halo de peligro que late hasta que se decide.
    property bool alerta: false
    property real latido: .5
    SequentialAnimation on latido {
        running: f.alerta && f.visible && EstiloPanel.movimiento
        loops: Animation.Infinite
        onRunningChanged: if (!running) f.latido = .5
        NumberAnimation { to: 1;  duration: 700; easing.type: Easing.InOutSine }
        NumberAnimation { to: .3; duration: 700; easing.type: Easing.InOutSine }
    }
    RectangularShadow {
        anchors.fill: parent
        visible: f.alerta
        radius: f.radio
        blur: 18
        spread: -2
        color: Qt.alpha(Paleta.peligro, .18 + .26 * f.latido)
    }

    implicitWidth: 80
    implicitHeight: 38

    RectangularShadow {
        anchors.fill: parent
        visible: EstiloPanel.profundidad && f.destacado
        radius: f.radio
        offset.y: 3
        blur: 14
        spread: -6
        color: EstiloPanel.sombraSuave
    }
    Rectangle {
        anchors.fill: parent
        radius: f.radio
        color: f.destacado
            ? (f.pulsado || f.encima ? EstiloPanel.seleccionadoEncima : EstiloPanel.seleccionado)
            : f.pulsado ? EstiloPanel.rellenoActivo
            : f.encima ? EstiloPanel.elevada : EstiloPanel.superficie
        border.width: f.foco ? 2 : 1
        border.color: f.foco ? f.tinte
            : f.destacado ? Qt.alpha(f.tinte, f.encima ? .62 : .48)
            : f.encima ? EstiloPanel.bordeFuerte : EstiloPanel.borde
        Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
        Behavior on border.color { ColorAnimation { duration: EstiloPanel.rapido } }
    }
    // Filo especular superior sutil
    Rectangle {
        visible: EstiloPanel.profundidad
        x: f.radio * .7; y: 1
        width: Math.max(0, parent.width - f.radio * 1.4); height: 1
        opacity: f.destacado ? .9 : f.encima ? .65 : .38
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0;  color: "transparent" }
            GradientStop { position: .5; color: EstiloPanel.brilloSuperior }
            GradientStop { position: 1;  color: "transparent" }
        }
    }
}
