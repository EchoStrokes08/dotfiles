// SelectorPanel: desplegable con estética Obsidian Atelier (cristal redondeado, hover y selección sutiles).
import QtQuick
import QtQuick.Controls
import QtQuick.Effects

ComboBox {
    id: selector
    implicitHeight: 34
    leftPadding: 12
    rightPadding: 32
    hoverEnabled: true
    font { family: Paleta.fuente; pixelSize: 12; weight: Font.Medium }
    palette {
        window: Paleta.fondo; base: Paleta.fondo; text: Paleta.texto
        buttonText: Paleta.texto; highlight: Paleta.acento; highlightedText: Paleta.sobreAcento
    }
    indicator: Text {
        anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
        text: "⌄"
        color: selector.hovered || selector.popup.visible ? Paleta.texto : EstiloPanel.tenue
        font { family: Paleta.fuente; pixelSize: 13; bold: true }
        rotation: selector.popup.visible ? 180 : 0
        Behavior on rotation { NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }
        Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
    }
    contentItem: Text {
        text: selector.displayText
        color: selector.enabled ? Paleta.texto : EstiloPanel.apagado
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        font: selector.font
    }
    background: Rectangle {
        radius: EstiloPanel.rControl
        color: selector.popup.visible ? EstiloPanel.elevada
            : selector.hovered ? EstiloPanel.rellenoActivo : EstiloPanel.superficie
        border {
            width: selector.activeFocus ? 2 : 1
            color: selector.activeFocus ? Paleta.acento
                : selector.hovered || selector.popup.visible ? EstiloPanel.bordeFuerte : EstiloPanel.borde
        }
        Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
        Behavior on border.color { ColorAnimation { duration: EstiloPanel.rapido } }
    }
    delegate: ItemDelegate {
        id: opcion
        required property var modelData
        required property int index
        width: selector.width - 8
        height: 32
        hoverEnabled: true
        highlighted: selector.highlightedIndex === index
        contentItem: Text {
            text: selector.textRole ? (Array.isArray(selector.model) ? opcion.modelData[selector.textRole] : opcion.modelData) : opcion.modelData
            color: opcion.highlighted || selector.currentIndex === opcion.index ? Paleta.texto : EstiloPanel.secundario
            verticalAlignment: Text.AlignVCenter
            elide: Text.ElideRight
            font {
                family: Paleta.fuente
                pixelSize: 12
                weight: selector.currentIndex === opcion.index ? Font.DemiBold : Font.Normal
            }
        }
        background: Rectangle {
            radius: EstiloPanel.rChip
            color: selector.currentIndex === opcion.index ? EstiloPanel.seleccionado
                : opcion.highlighted ? EstiloPanel.rellenoActivo : "transparent"
            border {
                width: selector.currentIndex === opcion.index ? 1 : 0
                color: EstiloPanel.bordeSeleccion
            }
        }
    }
    popup: Popup {
        y: selector.height + 4
        width: selector.width
        implicitHeight: Math.min(contentItem.implicitHeight + 8, 280)
        padding: 4
        contentItem: ListView {
            clip: true
            implicitHeight: contentHeight
            model: selector.popup.visible ? selector.delegateModel : null
            currentIndex: selector.highlightedIndex
            boundsBehavior: Flickable.StopAtBounds
            ScrollIndicator.vertical: ScrollIndicator { }
        }
        background: Item {
            RectangularShadow {
                anchors.fill: parent
                visible: EstiloPanel.profundidad
                radius: EstiloPanel.rTarjeta; offset.y: 8; blur: 24; spread: -6
                color: EstiloPanel.sombra
            }
            Rectangle {
                anchors.fill: parent
                radius: EstiloPanel.rTarjeta
                color: EstiloPanel.elevada
                border { width: 1; color: EstiloPanel.bordeFuerte }
            }
        }
    }
}
