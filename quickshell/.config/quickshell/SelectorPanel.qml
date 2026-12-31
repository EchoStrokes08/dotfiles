// SelectorPanel: desplegable con estética Obsidian Atelier (cristal redondeado, hover y selección sutiles).
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import QtQuick.Shapes
import QtQuick.Window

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

    function etiquetaItem(dato) {
        if (dato === null || dato === undefined) return "";
        if (selector.textRole && typeof dato === "object") return String(dato[selector.textRole] ?? "");
        return String(dato);
    }

    FontMetrics { id: metricas; font: selector.font }

    readonly property real anchoOpciones: {
        const n = selector.count;
        let maxAncho = 0;
        for (let i = 0; i < n; i++) {
            const t = selector.textAt(i);
            const w = metricas.advanceWidth(t);
            if (w > maxAncho) maxAncho = w;
        }
        return maxAncho;
    }

    indicator: Item {
        anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
        width: 12; height: 8
        rotation: selector.popup.visible ? 180 : 0
        Behavior on rotation { NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }
        Shape {
            anchors.fill: parent
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeColor: selector.hovered || selector.popup.visible ? Paleta.acento : EstiloPanel.tenue
                strokeWidth: 1.8
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                startX: 1.5; startY: 2
                PathLine { x: 6; y: 6.2 }
                PathLine { x: 10.5; y: 2 }
                Behavior on strokeColor { ColorAnimation { duration: EstiloPanel.rapido } }
            }
        }
    }
    contentItem: Text {
        text: selector.displayText
        color: selector.enabled ? Paleta.texto : EstiloPanel.apagado
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
        font: selector.font
    }
    background: Item {
        RectangularShadow {
            anchors.fill: parent
            visible: EstiloPanel.profundidad && (selector.hovered || selector.popup.visible || selector.activeFocus)
            radius: EstiloPanel.rControl; offset.y: 2; blur: 12; spread: -4
            color: selector.popup.visible || selector.activeFocus ? EstiloPanel.brilloAcento : EstiloPanel.sombraSuave
            Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
        }
        Rectangle {
            anchors.fill: parent
            radius: EstiloPanel.rControl
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: selector.popup.visible ? EstiloPanel.elevadaFuerte
                        : selector.hovered ? EstiloPanel.elevada
                        : Qt.tint(EstiloPanel.superficie, Qt.alpha(EstiloPanel.fondoClaro ? "white" : Paleta.texto, EstiloPanel.fondoClaro ? .35 : .03))
                }
                GradientStop {
                    position: 1
                    color: selector.popup.visible ? EstiloPanel.elevada
                        : selector.hovered ? EstiloPanel.rellenoActivo : EstiloPanel.superficie
                }
            }
            border {
                width: selector.activeFocus ? 2 : 1
                color: selector.activeFocus || selector.popup.visible ? Qt.alpha(Paleta.acento, .55)
                    : selector.hovered ? EstiloPanel.bordeFuerte : EstiloPanel.borde
            }
            Behavior on border.color { ColorAnimation { duration: EstiloPanel.rapido } }
        }
        Rectangle {
            visible: EstiloPanel.profundidad
            x: EstiloPanel.rControl * .7; y: 1
            width: Math.max(0, parent.width - EstiloPanel.rControl * 1.4); height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: .5; color: selector.popup.visible || selector.hovered ? EstiloPanel.brilloSuperior : Qt.alpha(EstiloPanel.fondoClaro ? "white" : Paleta.texto, .14) }
                GradientStop { position: 1; color: "transparent" }
            }
        }
    }
    delegate: ItemDelegate {
        id: opcion
        required property var modelData
        required property int index
        readonly property bool elegido: selector.currentIndex === opcion.index
        width: ListView.view ? ListView.view.width : selector.width - 8
        height: 34
        leftPadding: 12
        rightPadding: 12
        topPadding: 0
        bottomPadding: 0
        hoverEnabled: true
        highlighted: selector.highlightedIndex === index
        contentItem: RowLayout {
            spacing: 8
            Text {
                Layout.fillWidth: true
                text: selector.etiquetaItem(opcion.modelData)
                color: opcion.highlighted || opcion.elegido ? Paleta.texto : EstiloPanel.secundario
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                font {
                    family: Paleta.fuente
                    pixelSize: 12
                    weight: opcion.elegido ? Font.DemiBold : Font.Medium
                }
            }
            Text {
                visible: opcion.elegido
                text: String.fromCodePoint(0xF012C)
                color: Paleta.acento
                verticalAlignment: Text.AlignVCenter
                font { family: Paleta.mono; pixelSize: 12; bold: true }
            }
        }
        background: Item {
            Rectangle {
                anchors.fill: parent
                radius: EstiloPanel.rChip
                color: opcion.elegido ? EstiloPanel.seleccionado
                    : opcion.highlighted ? EstiloPanel.rellenoActivo : "transparent"
                border {
                    width: opcion.elegido ? 1 : 0
                    color: EstiloPanel.bordeSeleccion
                }
                Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
            }
            Rectangle {
                visible: opcion.elegido
                width: 3; height: Math.max(0, parent.height - 16); radius: 4
                anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
                color: Paleta.acento
            }
        }
    }
    popup: Popup {
        id: desplegable
        z: 100
        y: selector.height + 4
        width: Math.min(Math.max(selector.width, selector.anchoOpciones + 56), Math.max(selector.width, 280))
        implicitHeight: Math.min(Math.max(listaOpciones.contentHeight, Math.max(1, selector.count) * 34) + 8, 260)
        padding: 4
        margins: 8
        transformOrigin: desplegable.y < 0 ? Item.Bottom : Item.Top

        onAboutToShow: {
            const p = selector.mapToItem(null, 0, 0);
            const win = selector.Window.window;
            const wWin = win?.width ?? 1280;
            const hWin = win?.height ?? 720;
            const wPop = width;
            const hPop = implicitHeight;
            if (p.x + wPop > wWin - 12)
                x = Math.max(-p.x + 12, selector.width - wPop);
            else
                x = 0;
            if (p.y + selector.height + 4 + hPop > hWin - 12 && p.y - 4 - hPop >= 12)
                y = -hPop - 4;
            else
                y = selector.height + 4;
        }

        enter: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: EstiloPanel.rapido; easing.type: Easing.OutCubic }
                NumberAnimation { property: "scale"; from: 0.96; to: 1; duration: EstiloPanel.rapido; easing.type: Easing.OutCubic }
            }
        }
        exit: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 1; to: 0; duration: EstiloPanel.rapido; easing.type: Easing.InCubic }
                NumberAnimation { property: "scale"; from: 1; to: 0.96; duration: EstiloPanel.rapido; easing.type: Easing.InCubic }
            }
        }

        contentItem: ListView {
            id: listaOpciones
            clip: true
            implicitHeight: contentHeight
            spacing: 2
            model: selector.popup.visible ? selector.delegateModel : null
            currentIndex: selector.highlightedIndex
            boundsBehavior: Flickable.StopAtBounds
            ScrollIndicator.vertical: ScrollIndicator { }
        }
        background: Item {
            RectangularShadow {
                anchors.fill: parent
                visible: EstiloPanel.profundidad
                radius: EstiloPanel.rTarjeta; offset.y: 12; blur: 32; spread: -6
                color: EstiloPanel.sombra
            }
            RectangularShadow {
                anchors.fill: parent
                visible: EstiloPanel.profundidad
                radius: EstiloPanel.rTarjeta; offset.y: 3; blur: 12; spread: -4
                color: EstiloPanel.sombraSuave
            }
            Rectangle {
                anchors.fill: parent
                radius: EstiloPanel.rTarjeta
                color: EstiloPanel.elevadaFuerte
                border { width: 1; color: Qt.alpha(Paleta.acento, EstiloPanel.fondoClaro ? .36 : .34) }
            }
            Rectangle {
                visible: EstiloPanel.profundidad
                x: EstiloPanel.rTarjeta * .7; y: 1
                width: Math.max(0, parent.width - EstiloPanel.rTarjeta * 1.4); height: 1
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: .5; color: EstiloPanel.brilloSuperior }
                    GradientStop { position: 1; color: "transparent" }
                }
            }
        }
    }
}
