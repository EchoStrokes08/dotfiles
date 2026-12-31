// EncabezadoPanel: medalla de cristal teñido, nombre del panel (titulo), sección y botón circular de cerrar.
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts

RowLayout {
    id: cabecera
    property string seccion: ""
    property string titulo: ""
    property string simbolo: ""
    property color tinte: Paleta.acento
    signal cerrar()
    Layout.fillWidth: true
    implicitHeight: 44
    spacing: 12

    // Medalla del panel: cristal teñido con gradiente vertical y halo ambiental
    Item {
        implicitWidth: 40; implicitHeight: 40
        RectangularShadow {
            anchors.fill: parent
            visible: EstiloPanel.profundidad
            radius: EstiloPanel.rControl; offset.y: 2; blur: 14; spread: -4
            color: Qt.alpha(cabecera.tinte, EstiloPanel.fondoClaro ? .18 : .26)
        }
        Rectangle {
            anchors.fill: parent
            radius: EstiloPanel.rControl
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.alpha(cabecera.tinte, EstiloPanel.fondoClaro ? .20 : .24) }
                GradientStop { position: 1; color: Qt.alpha(cabecera.tinte, EstiloPanel.fondoClaro ? .06 : .08) }
            }
            border { width: 1; color: Qt.alpha(cabecera.tinte, EstiloPanel.fondoClaro ? .36 : .42) }
            Text {
                anchors.centerIn: parent
                text: cabecera.simbolo
                color: cabecera.tinte
                font { family: Paleta.fuente; pixelSize: 20 }
            }
        }
    }
    // Nombre del panel y, debajo, dónde estás dentro de él
    ColumnLayout {
        Layout.fillWidth: true
        spacing: 1
        Text {
            Layout.fillWidth: true
            text: cabecera.titulo
            elide: Text.ElideRight
            color: Paleta.texto
            font { family: EstiloPanel.fuente; pixelSize: 20; weight: Font.DemiBold }
        }
        Text {
            Layout.fillWidth: true
            visible: cabecera.seccion !== ""
            text: cabecera.seccion
            elide: Text.ElideRight
            color: EstiloPanel.tenue
            font { family: EstiloPanel.fuente; pixelSize: 12 }
        }
    }
    // Cerrar: botón circular sereno (34×34)
    Button {
        id: cerrar
        Layout.alignment: Qt.AlignVCenter
        implicitWidth: 34; implicitHeight: 34
        hoverEnabled: true
        Accessible.name: "Cerrar panel"
        ToolTip.visible: hovered
        ToolTip.text: "Cerrar · Esc"
        ToolTip.delay: 500
        scale: down ? .92 : 1
        Behavior on scale { NumberAnimation { duration: EstiloPanel.rapido } }
        background: Rectangle {
            radius: width / 2
            color: cerrar.hovered ? Qt.alpha(Paleta.peligro, .16) : EstiloPanel.relleno
            border {
                width: cerrar.activeFocus ? 2 : 1
                color: cerrar.activeFocus ? cabecera.tinte
                    : cerrar.hovered ? Qt.alpha(Paleta.peligro, .38) : EstiloPanel.borde
            }
            Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
            Behavior on border.color { ColorAnimation { duration: EstiloPanel.rapido } }
        }
        contentItem: Text {
            text: "󰅖"
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            color: cerrar.hovered ? Paleta.peligro : EstiloPanel.tenue
            font { family: Paleta.fuente; pixelSize: 16 }
            Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
        }
        onClicked: cabecera.cerrar()
    }
}
