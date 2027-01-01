// Ayuda: el tooltip de la barra en cristal óptico (Obsidian Atelier).
// Una sola ventana emergente que se recoloca bajo el módulo que tenga el ratón encima.
import QtQuick
import Quickshell

PopupWindow {
    id: ayuda
    property var ventana: null
    property string texto: ""
    property bool textoPlano: false
    property real centroX: 0

    function mostrar(item, txt) {
        const p = item.mapToItem(null, item.width / 2, 0);
        centroX = p.x;
        texto = txt;
        espera.restart();
    }
    function ocultar() {
        espera.stop();
        visible = false;
    }

    Timer { id: espera; interval: 420; onTriggered: ayuda.visible = true }

    anchor.window: ventana
    anchor.rect.x: Math.max(4, Math.min(centroX - implicitWidth / 2, (ventana?.width ?? 0) - implicitWidth - 4))
    anchor.rect.y: (ventana?.height ?? 34) + 4
    implicitWidth: Math.min(Math.max(1, (ventana?.width ?? 460) - 8), etiqueta.implicitWidth + 48)
    implicitHeight: etiqueta.implicitHeight + 32
    color: "transparent"
    visible: false

    Item {
        anchors { fill: parent; leftMargin: 8; rightMargin: 8; topMargin: 2; bottomMargin: 12 }
        opacity: ayuda.visible ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }

        FondoPanel {
            anchors.fill: parent
            radio: EstiloPanel.rControl
            opacidad: 0.92
        }
        Text {
            id: etiqueta
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 12 }
            text: ayuda.texto
            textFormat: ayuda.textoPlano ? Text.PlainText : Text.AutoText
            horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            color: Paleta.texto
            lineHeight: 1.2
            font { family: Paleta.fuente; pixelSize: 12 }
        }
    }
}
