pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts

Rectangle {
    id: nav
    property var opciones: []
    property int actual: 0
    property bool vertical: false
    property color tinte: Paleta.acento
    signal elegir(int indice)
    Accessible.role: Accessible.PageTabList
    Accessible.name: "Secciones"
    Accessible.description: opciones[actual] ? opciones[actual].texto + " seleccionada" : ""
    readonly property real paso: vertical ? 48 : (width - 8) / Math.max(1, opciones.length)
    Layout.fillWidth: true
    implicitHeight: vertical ? opciones.length * 48 + 8 : 44
    radius: EstiloPanel.rTarjeta
    // Carril de cristal ahumado
    color: Qt.alpha(Paleta.fondo, EstiloPanel.fondoClaro ? .08 : .42)
    border { width: 1; color: EstiloPanel.bordeFuerte }

    // Píldora elevada con lavado superior sutil del acento
    Item {
        id: pildora
        visible: nav.actual >= 0 && nav.actual < nav.opciones.length
        x: nav.vertical ? 4 : 4 + nav.actual * nav.paso
        y: nav.vertical ? 4 + nav.actual * 48 : 4
        width: nav.vertical ? nav.width - 8 : nav.paso
        height: nav.vertical ? 44 : nav.height - 8
        Behavior on x { NumberAnimation { duration: EstiloPanel.normal; easing.type: Easing.OutCubic } }
        Behavior on y { NumberAnimation { duration: EstiloPanel.normal; easing.type: Easing.OutCubic } }
        RectangularShadow {
            anchors.fill: parent
            visible: EstiloPanel.profundidad
            radius: EstiloPanel.rControl
            offset.y: 2; blur: 12; spread: -4
            color: Qt.alpha(nav.tinte, .24)
        }
        Rectangle {
            anchors.fill: parent
            radius: EstiloPanel.rControl
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.tint(EstiloPanel.elevada, Qt.alpha(nav.tinte, EstiloPanel.fondoClaro ? .14 : .18)) }
                GradientStop { position: 1; color: EstiloPanel.elevada }
            }
            border { width: 1; color: Qt.alpha(nav.tinte, .48) }
        }
        Rectangle {
            visible: EstiloPanel.profundidad
            x: 8; y: 1; width: Math.max(0, parent.width - 16); height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: .5; color: Qt.tint(EstiloPanel.brilloSuperior, Qt.alpha(nav.tinte, .28)) }
                GradientStop { position: 1; color: "transparent" }
            }
        }
    }
    Repeater {
        id: pestanas
        model: nav.opciones
        BotonPanel {
            required property var modelData
            required property int index
            x: nav.vertical ? 4 : 4 + index * nav.paso
            y: nav.vertical ? 4 + index * 48 : 4
            width: nav.vertical ? nav.width - 8 : nav.paso
            height: nav.vertical ? 44 : nav.height - 8
            text: modelData.texto
            simbolo: modelData.icono || ""
            tinte: nav.tinte
            destacado: nav.actual === index
            background: Rectangle {
                radius: EstiloPanel.rControl
                color: parent.hovered && !parent.destacado ? EstiloPanel.relleno : "transparent"
                border.width: parent.activeFocus ? 2 : 0
                border.color: nav.tinte
                Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
            }
            Accessible.role: Accessible.PageTab
            Accessible.selected: destacado
            Keys.onPressed: event => {
                const anterior = nav.vertical ? Qt.Key_Up : Qt.Key_Left;
                const siguiente = nav.vertical ? Qt.Key_Down : Qt.Key_Right;
                let destino;
                switch (event.key) {
                case anterior: destino = (index + pestanas.count - 1) % pestanas.count; break;
                case siguiente: destino = (index + 1) % pestanas.count; break;
                case Qt.Key_Home: destino = 0; break;
                case Qt.Key_End: destino = pestanas.count - 1; break;
                default: return;
                }
                if (event.modifiers !== Qt.NoModifier) return;
                event.accepted = true;
                nav.elegir(destino);
                pestanas.itemAt(destino)?.forceActiveFocus(Qt.TabFocusReason);
            }
            onClicked: nav.elegir(index)
        }
    }
}
