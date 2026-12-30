// FondoSeleccion: el fondo de cualquier elemento elegido (pestaña activa, fila actual, botón destacado).
// Jerarquía tonal elevada con un susurro del acento, borde fino y halo ambiental suave (Obsidian Atelier).
//   · marca: true añade la barra vertical de 3 px a la izquierda y un velo lateral muy sutil.
import QtQuick
import QtQuick.Effects

Rectangle {
    id: s
    property bool encima: false
    property bool marca: false        // barra de 3 px a la izquierda (filas de lista)
    property color tinte: Paleta.acento
    radius: EstiloPanel.rControl
    color: encima ? EstiloPanel.seleccionadoEncima : EstiloPanel.seleccionado
    border { width: 1; color: Qt.alpha(s.tinte, EstiloPanel.fondoClaro ? .44 : .38) }
    Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }

    RectangularShadow {
        anchors.fill: parent
        z: -1
        visible: EstiloPanel.profundidad
        radius: s.radius
        blur: 18
        spread: -5
        color: Qt.alpha(s.tinte, s.encima ? .18 : .12)
        Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
    }
    Rectangle {   // velo lateral muy sutil acompañando a la marca
        visible: EstiloPanel.profundidad && s.marca
        anchors { fill: parent; margins: 1 }
        radius: Math.max(0, s.radius - 1)
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0;   color: Qt.alpha(s.tinte, .06) }
            GradientStop { position: .42; color: "transparent" }
        }
    }
    Rectangle {   // filo especular superior delicado
        visible: EstiloPanel.profundidad
        x: s.radius * .7; y: 1
        width: Math.max(0, s.width - s.radius * 1.4); height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0;  color: "transparent" }
            GradientStop { position: .5; color: Qt.alpha(EstiloPanel.fondoClaro ? "white" : Qt.lighter(s.tinte, 1.25), EstiloPanel.fondoClaro ? .65 : .28) }
            GradientStop { position: 1;  color: "transparent" }
        }
    }
    Item {
        visible: s.marca
        width: 3; height: Math.max(0, parent.height - 20)
        anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
        RectangularShadow {
            anchors.fill: parent
            visible: EstiloPanel.profundidad
            radius: width / 2; blur: 8; spread: 0
            color: Qt.alpha(s.tinte, .55)
        }
        Rectangle { anchors.fill: parent; radius: EstiloPanel.rPunto; color: s.tinte }
    }
}
