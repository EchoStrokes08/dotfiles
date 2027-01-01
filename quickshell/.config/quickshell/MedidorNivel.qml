// MedidorNivel: barra VU de estudio en tiempo real con retención de pico (peak hold).
import QtQuick
import QtQuick.Layouts

RowLayout {
    id: vu
    property real nivel: 0
    property bool silenciado: false
    property string etiqueta: ""
    property real pico: 0

    readonly property real v: silenciado ? 0 : Math.max(0, Math.min(1, nivel))
    readonly property color colorNivel: silenciado ? Paleta.gris
        : v > 0.90 ? Paleta.peligro
        : v > 0.72 ? Paleta.aviso
        : Paleta.exito

    spacing: 8
    onVisibleChanged: if (!visible) { recaerPico.stop(); bajarPico.stop(); pico = 0; }
    onVChanged: {
        if (v >= pico) {
            pico = v;
            recaerPico.restart();
        }
    }

    Timer {
        id: recaerPico
        interval: 600
        onTriggered: bajarPico.restart()
    }
    Timer {
        id: bajarPico
        interval: 55
        repeat: true
        onTriggered: {
            if (vu.pico <= vu.v) { vu.pico = vu.v; stop(); }
            else vu.pico = Math.max(vu.v, vu.pico - 0.035);
        }
    }

    Text {
        visible: vu.etiqueta !== ""
        text: vu.etiqueta
        color: EstiloPanel.tenue
        font { family: Paleta.mono; pixelSize: 11 }
    }

    Item {
        Layout.fillWidth: true
        implicitHeight: 6

        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: EstiloPanel.rellenoActivo
        }

        Rectangle {
            id: barra
            height: parent.height
            radius: height / 2
            width: Math.max(vu.v > 0.01 ? height : 0, parent.width * vu.v)
            color: vu.colorNivel
            Behavior on width { NumberAnimation { duration: 60; easing.type: Easing.OutQuad } }
            Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
        }

        Rectangle {
            visible: vu.pico > 0.03 && !vu.silenciado
            width: 2
            height: parent.height + 2
            anchors.verticalCenter: parent.verticalCenter
            x: Math.max(0, Math.min(parent.width - width, parent.width * vu.pico - width))
            color: vu.pico > 0.90 ? Paleta.peligro : vu.pico > 0.72 ? Paleta.aviso : Paleta.texto
            opacity: 0.78
            Behavior on x { NumberAnimation { duration: 60 } }
        }
    }
}
