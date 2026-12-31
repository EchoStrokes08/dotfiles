// Deslizador (volumen, brillo…). valor de 0 a 1; emite "movido" al arrastrar o con la rueda.
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts

RowLayout {
    id: raiz
    property real valor: 0
    property string icono: ""
    property string etiqueta: ""            // nombre a la izquierda (volumen por app)
    property bool apagado: false
    property color acento: Paleta.acento
    property string nombre: etiqueta        // lo que lee un lector de pantalla («Volumen», «Brillo»…)
    Accessible.role: Accessible.Slider
    Accessible.name: nombre + (apagado ? ", silenciado" : "")
    Accessible.description: Math.round(v * 100) + " %"
    activeFocusOnTab: true
    function ajustar(pasos) { movido(Math.max(0, Math.min(1, Math.round((v + pasos * 0.05) * 100) / 100))); }
    Keys.onLeftPressed: ajustar(-1)
    Keys.onRightPressed: ajustar(1)
    Keys.onDownPressed: ajustar(-1)
    Keys.onUpPressed: ajustar(1)
    Accessible.onIncreaseAction: ajustar(1)
    Accessible.onDecreaseAction: ajustar(-1)
    signal movido(real v)
    signal iconoPulsado()
    spacing: 8
    readonly property real v: Math.max(0, Math.min(1, valor))
    readonly property color tono: apagado ? Paleta.gris : acento

    // Medallón de icono con borde reactivo y brillo proporcional al nivel
    Rectangle {
        implicitWidth: 32; implicitHeight: 32; radius: height / 2
        color: raiz.apagado
            ? (zonaIcono.containsMouse ? EstiloPanel.rellenoActivo : EstiloPanel.relleno)
            : Qt.alpha(raiz.tono, (zonaIcono.containsMouse ? .26 : .14) + .08 * raiz.v)
        border {
            width: 1
            color: raiz.apagado ? EstiloPanel.borde
                : Qt.alpha(raiz.tono, zonaIcono.containsMouse ? .58 : .30 + .16 * raiz.v)
        }
        Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
        Behavior on border.color { ColorAnimation { duration: EstiloPanel.rapido } }
        Text {
            anchors.centerIn: parent
            text: raiz.icono
            color: raiz.tono
            font { family: Paleta.fuente; pixelSize: 14 }
        }
        MouseArea { id: zonaIcono; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: raiz.iconoPulsado() }
    }
    Text {
        visible: raiz.etiqueta !== ""
        Layout.preferredWidth: 90
        text: raiz.etiqueta
        color: Paleta.texto
        elide: Text.ElideRight
        font { family: Paleta.fuente; pixelSize: 11 }
    }
    Item {
        id: pista
        Layout.fillWidth: true
        implicitHeight: 24
        Rectangle {
            id: carril
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width; height: zona.containsMouse || zona.pressed ? 12 : 8; radius: height / 2
            color: EstiloPanel.rellenoActivo
            border { width: raiz.activeFocus ? 2 : 1; color: raiz.activeFocus ? Paleta.acento : EstiloPanel.borde }
            Behavior on height { NumberAnimation { duration: EstiloPanel.rapido } }
            RectangularShadow {   // resplandor suave bajo la parte llena
                width: relleno.width; height: parent.height
                visible: EstiloPanel.profundidad && !raiz.apagado && raiz.v > 0
                radius: parent.radius; blur: 12; spread: -1
                color: Qt.alpha(raiz.tono, .36)
            }
            Rectangle {
                id: relleno
                height: parent.height; radius: parent.radius
                width: Math.max(height, parent.width * raiz.v)
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: raiz.apagado ? Paleta.gris : Paleta.acento2 }
                    GradientStop { position: 1; color: raiz.tono }
                }
            }
        }
        Item {   // tirador circular luminoso con anillo de color
            width: 16; height: 16
            anchors.verticalCenter: parent.verticalCenter
            x: (pista.width - width) * raiz.v
            scale: zona.pressed ? 1.18 : zona.containsMouse ? 1.08 : 1
            Behavior on scale { NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }
            RectangularShadow {
                anchors.fill: parent
                visible: EstiloPanel.profundidad
                radius: width / 2; offset.y: 1; blur: 8; spread: -1
                color: raiz.apagado ? Qt.alpha("black", .35) : Qt.alpha(raiz.tono, .48)
            }
            Rectangle {
                anchors.fill: parent; radius: height / 2
                color: "white"
                border { width: 2; color: raiz.tono }
            }
        }
        MouseArea {
            id: zona
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            function mover(x) { raiz.movido(Math.max(0, Math.min(1, x / pista.width))); }
            onPressed: (e) => mover(e.x)
            onPositionChanged: (e) => { if (pressed) mover(e.x); }
            onWheel: (e) => raiz.ajustar(e.angleDelta.y > 0 ? 1 : -1)
        }
    }
    Text {
        Layout.preferredWidth: 38
        horizontalAlignment: Text.AlignRight
        text: raiz.apagado ? "mudo" : Math.round(raiz.valor * 100) + "%"
        color: raiz.apagado ? Paleta.gris : Paleta.texto
        font { family: Paleta.fuente; pixelSize: 11; bold: true; features: { "tnum": 1 } }
    }
}
