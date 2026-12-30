// TarjetaPanel: una sección dentro de un panel (estilo "bento", Obsidian Atelier).
//   TarjetaPanel { acento: Paleta.acento2; Text { … } Otra { Layout.fillWidth: true } }
// Superficie satinada con borde hairline, sombra de contacto calibrada y brillo direccional
// cuando la tarjeta lleva un color de estado o sección propio.
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts

Rectangle {
    id: t
    property color acento: Paleta.texto
    readonly property bool conTinte: !Qt.colorEqual(acento, Paleta.texto)
    property real relleno: 14
    property alias espaciado: interior.spacing
    default property alias contenido: interior.data
    implicitWidth: interior.implicitWidth + relleno * 2
    implicitHeight: interior.implicitHeight + relleno * 2
    radius: EstiloPanel.rTarjeta
    color: EstiloPanel.superficie
    gradient: Gradient {
        GradientStop {
            position: 0
            color: EstiloPanel.profundidad
                ? Qt.tint(EstiloPanel.superficie, Qt.alpha(EstiloPanel.fondoClaro ? "white" : Paleta.texto, EstiloPanel.fondoClaro ? .35 : .022))
                : EstiloPanel.superficie
        }
        GradientStop { position: 1; color: EstiloPanel.superficie }
    }
    border { width: 1; color: EstiloPanel.borde }

    RectangularShadow {
        anchors.fill: parent
        z: -1
        visible: EstiloPanel.profundidad
        radius: t.radius
        offset.y: 3
        blur: 14
        spread: -6
        color: EstiloPanel.sombraSuave
    }
    Rectangle {   // brillo de esquina solo cuando se asigna un acento específico
        visible: EstiloPanel.profundidad && t.conTinte
        anchors { fill: parent; margins: 1 }
        radius: Math.max(0, t.radius - 1)
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0;   color: Qt.alpha(t.acento, EstiloPanel.fondoClaro ? .045 : .055) }
            GradientStop { position: .42; color: "transparent" }
        }
    }
    Rectangle {   // filo especular superior sutil
        visible: EstiloPanel.profundidad
        x: t.radius * .8; y: 1
        width: Math.max(0, t.width - t.radius * 1.6); height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0;   color: "transparent" }
            GradientStop { position: .35; color: Qt.alpha(EstiloPanel.fondoClaro ? "white" : Paleta.texto, EstiloPanel.fondoClaro ? .75 : .13) }
            GradientStop { position: 1;   color: "transparent" }
        }
    }
    ColumnLayout {
        id: interior
        anchors { fill: parent; margins: t.relleno }
        spacing: 8
    }
}
