// Tecla: una tecla con relieve fino, para mostrar atajos (Obsidian Atelier).
//   Tecla { texto: "Esc" }        Tecla { texto: "SUPER+Q"; tinte: Paleta.aviso; anchoMax: 120 }
import QtQuick
import QtQuick.Effects

Item {
    id: t
    property string texto: ""
    property color tinte: Paleta.texto
    property int tam: 11
    property real anchoMax: 0          // > 0: el texto se parte en varias líneas a partir de ese ancho
    readonly property color cara: EstiloPanel.elevada
    implicitWidth: Math.max(etiqueta.width + 14, implicitHeight)
    implicitHeight: etiqueta.height + 8

    RectangularShadow {
        anchors.fill: parent
        visible: EstiloPanel.profundidad
        radius: EstiloPanel.rChip; offset.y: 1; blur: 5; spread: -1
        color: EstiloPanel.sombraSuave
    }
    Rectangle {   // canto inferior discreto
        anchors.fill: parent
        radius: EstiloPanel.rChip
        color: EstiloPanel.fondoClaro ? Qt.tint(t.cara, Qt.alpha("black", .10)) : Qt.darker(t.cara, 1.45)
        border { width: 1; color: EstiloPanel.borde }
    }
    Rectangle {   // cara
        anchors { fill: parent; bottomMargin: 2 }
        radius: EstiloPanel.rChip
        color: Qt.tint(t.cara, Qt.alpha(t.tinte, .04))
        border { width: 1; color: EstiloPanel.bordeFuerte }
        Rectangle {   // brillo superior sutil
            x: parent.radius * .6; y: 1
            width: Math.max(0, parent.width - parent.radius * 1.2); height: 1
            color: Qt.alpha(EstiloPanel.fondoClaro ? "white" : Paleta.texto, EstiloPanel.fondoClaro ? .75 : .14)
        }
        Text {
            id: etiqueta
            anchors.centerIn: parent
            width: t.anchoMax > 0 ? Math.min(implicitWidth, t.anchoMax) : implicitWidth
            text: t.texto
            wrapMode: t.anchoMax > 0 ? Text.WordWrap : Text.NoWrap
            horizontalAlignment: Text.AlignHCenter
            color: t.tinte
            font { family: Paleta.mono; pixelSize: t.tam; weight: Font.DemiBold }
        }
    }
}
