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
        visible: EstiloPanel.profundidad && (f.destacado || f.encima)
        radius: f.radio
        offset.y: 3
        blur: f.destacado ? 18 : 14
        spread: -5
        color: f.destacado ? Qt.alpha(f.tinte, EstiloPanel.fondoClaro ? .22 : .28) : EstiloPanel.sombraSuave
        Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
    }
    Rectangle {
        anchors.fill: parent
        radius: f.radio
        color: f.destacado
            ? (f.pulsado || f.encima ? EstiloPanel.seleccionadoEncima : EstiloPanel.seleccionado)
            : f.pulsado ? EstiloPanel.rellenoActivo
            : f.encima ? EstiloPanel.elevada : EstiloPanel.superficie
        gradient: Gradient {
            GradientStop {
                position: 0
                color: f.destacado
                    ? Qt.tint(f.pulsado || f.encima ? EstiloPanel.seleccionadoEncima : EstiloPanel.seleccionado, Qt.alpha(f.tinte, f.encima ? .16 : .11))
                    : f.pulsado ? EstiloPanel.rellenoActivo
                    : f.encima ? Qt.tint(EstiloPanel.elevada, Qt.alpha(f.tinte, .07))
                    : EstiloPanel.superficie
            }
            GradientStop {
                position: 1
                color: f.destacado
                    ? (f.pulsado || f.encima ? EstiloPanel.seleccionadoEncima : EstiloPanel.seleccionado)
                    : f.pulsado ? EstiloPanel.rellenoActivo
                    : f.encima ? EstiloPanel.elevada : EstiloPanel.superficie
            }
        }
        border.width: f.foco ? 2 : 1
        border.color: f.foco ? f.tinte
            : f.destacado ? Qt.alpha(f.tinte, f.encima ? .70 : .54)
            : f.encima ? Qt.alpha(f.tinte, .32) : EstiloPanel.borde
        Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
        Behavior on border.color { ColorAnimation { duration: EstiloPanel.rapido } }
    }
    // Filo especular superior sutil
    Rectangle {
        visible: EstiloPanel.profundidad
        x: f.radio * .7; y: 1
        width: Math.max(0, parent.width - f.radio * 1.4); height: 1
        opacity: f.destacado ? 1 : f.encima ? .75 : .42
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0;  color: "transparent" }
            GradientStop { position: .5; color: f.destacado || f.encima ? Qt.tint(EstiloPanel.brilloSuperior, Qt.alpha(f.tinte, .26)) : EstiloPanel.brilloSuperior }
            GradientStop { position: 1;  color: "transparent" }
        }
    }
}
