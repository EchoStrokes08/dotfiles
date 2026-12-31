// Modulo: una "caja" limpia de la barra (sin minicápsulas ruidosas; cápsula tenue solo en peligro o hover).
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts

Item {
    id: modulo
    property string icono: ""
    property string texto: ""
    property color color: Paleta.texto
    property color colorTexto: color
    property int tamIcono: 14
    property string ayuda: ""
    property real relleno: 7
    Accessible.role: Accessible.Button
    Accessible.name: (ayuda.split("\n")[0] || texto)

    signal clic(int boton)
    signal rueda(bool arriba)
    property var gestorAyuda: null

    implicitWidth: fila.implicitWidth + relleno * 2
    implicitHeight: 34

    // Solo los estados de peligro/alerta activa llevan cápsula de fondo tenue (sin borde)
    readonly property bool alerta: Qt.colorEqual(color, Paleta.peligro)
    property real destello: 0
    onColorChanged: if (alerta && EstiloPanel.movimiento) animDestello.restart()
    NumberAnimation { id: animDestello; target: modulo; property: "destello"; from: 1; to: 0; duration: 900; easing.type: Easing.OutCubic }
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 4; anchors.bottomMargin: 4
        visible: modulo.alerta
        radius: height / 2
        color: Qt.alpha(modulo.color, .13 + .10 * modulo.destello)
    }
    Rectangle {
        anchors.fill: parent
        anchors.topMargin: 4; anchors.bottomMargin: 4
        radius: height / 2
        color: zona.containsMouse ? EstiloPanel.rellenoActivo : "transparent"
        border { width: zona.containsMouse ? 1 : 0; color: EstiloPanel.borde }
        Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
    }

    RowLayout {
        id: fila
        anchors.centerIn: parent
        height: parent.height
        spacing: 4
        Glifo {
            visible: modulo.icono !== ""
            alto: modulo.height
            text: modulo.icono
            color: modulo.color
            font.pixelSize: modulo.tamIcono
            scale: zona.containsMouse ? 1.06 : 1
            Behavior on scale { NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }
        }
        Glifo {
            visible: modulo.texto !== ""
            alto: modulo.height
            text: modulo.texto
            color: modulo.colorTexto
            font { pixelSize: 12; weight: Font.DemiBold; features: { "tnum": 1 } }
        }
    }

    MouseArea {
        id: zona
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        cursorShape: Qt.PointingHandCursor
        onClicked: (e) => modulo.clic(e.button)
        onWheel: (e) => modulo.rueda(e.angleDelta.y > 0)
        onContainsMouseChanged: {
            if (!modulo.gestorAyuda) return;
            if (containsMouse && modulo.ayuda !== "") modulo.gestorAyuda.mostrar(modulo, modulo.ayuda);
            else modulo.gestorAyuda.ocultar();
        }
    }
}
