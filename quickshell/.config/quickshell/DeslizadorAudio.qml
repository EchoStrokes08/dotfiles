// DeslizadorAudio: control de nivel tipo estudio (0–150% con muesca e imán en 100%, o balance I/D).
// Rueda del ratón suave, teclado accesible y cambio sutil a Paleta.aviso sobre 100%.
import QtQuick
import QtQuick.Layouts

RowLayout {
    id: raiz
    property int valor: 0
    property int minValor: 0
    property int maxValor: 150
    property int pasoRueda: 3
    property bool apagado: false
    property string icono: ""
    property string etiqueta: ""
    property bool mostrarValor: true
    property string formatoValor: "%"          // "%" | "bal"
    property color acento: Paleta.acento
    property string nombre: etiqueta || "Nivel"

    property bool arrastrando: false
    property int valorLocal: valor
    readonly property int valorActual: arrastrando ? valorLocal : Math.max(minValor, Math.min(maxValor, valor))
    readonly property real rango: Math.max(1, maxValor - minValor)
    readonly property real fraccion: Math.max(0, Math.min(1, (valorActual - minValor) / rango))
    readonly property bool enBoost: formatoValor === "%" && maxValor > 100 && valorActual > 100
    readonly property bool enCeroCentro: formatoValor === "bal"
    readonly property color tono: apagado ? Paleta.gris : enBoost ? Paleta.aviso : acento
    readonly property string textoValor: {
        if (apagado) return "mudo";
        if (formatoValor === "bal") {
            if (valorActual === 0) return "C";
            return valorActual < 0 ? "I " + Math.abs(valorActual) : "D " + valorActual;
        }
        return valorActual + "%";
    }

    signal movido(int v)
    signal soltado(int v)
    signal iconoPulsado()

    spacing: 8
    activeFocusOnTab: true
    Accessible.role: Accessible.Slider
    Accessible.name: nombre + (apagado ? ", silenciado" : "")
    Accessible.description: textoValor

    onValorChanged: if (!arrastrando) valorLocal = Math.max(minValor, Math.min(maxValor, valor))

    function conIman(raw) {
        let v = Math.max(minValor, Math.min(maxValor, Math.round(raw)));
        if (formatoValor === "%" && maxValor > 100 && Math.abs(v - 100) <= 3) return 100;
        if (formatoValor === "bal" && Math.abs(v) <= 5) return 0;
        return v;
    }

    function ajustar(pasos) {
        let base = valorActual;
        let siguiente = Math.max(minValor, Math.min(maxValor, base + pasos * pasoRueda));
        // Al subir desde abajo de 100%, detenerse una vez en 100% para evitar boost accidental
        if (formatoValor === "%" && maxValor > 100 && base < 100 && siguiente > 100) siguiente = 100;
        if (formatoValor === "bal" && ((base < 0 && siguiente > 0) || (base > 0 && siguiente < 0))) siguiente = 0;
        valorLocal = siguiente;
        movido(siguiente);
        soltado(siguiente);
    }

    Keys.onLeftPressed: ajustar(-1)
    Keys.onRightPressed: ajustar(1)
    Keys.onDownPressed: ajustar(-1)
    Keys.onUpPressed: ajustar(1)
    Accessible.onIncreaseAction: ajustar(1)
    Accessible.onDecreaseAction: ajustar(-1)

    // Botón circular de silencio opcional
    Rectangle {
        visible: raiz.icono !== ""
        implicitWidth: 32; implicitHeight: 32; radius: height / 2
        color: raiz.apagado
            ? (zonaIcono.containsMouse ? EstiloPanel.rellenoActivo : EstiloPanel.relleno)
            : Qt.alpha(raiz.tono, zonaIcono.containsMouse ? .24 : .14)
        border {
            width: 1
            color: raiz.apagado ? EstiloPanel.borde
                : Qt.alpha(raiz.tono, zonaIcono.containsMouse ? .58 : .34)
        }
        Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
        Behavior on border.color { ColorAnimation { duration: EstiloPanel.rapido } }
        Text {
            anchors.centerIn: parent
            text: raiz.icono
            color: raiz.tono
            font { family: Paleta.fuente; pixelSize: 14 }
        }
        MouseArea {
            id: zonaIcono
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: raiz.iconoPulsado()
        }
    }

    Text {
        visible: raiz.etiqueta !== ""
        Layout.preferredWidth: 100
        text: raiz.etiqueta
        color: EstiloPanel.secundario
        elide: Text.ElideRight
        font { family: EstiloPanel.fuente; pixelSize: 12 }
    }

    Item {
        id: pista
        Layout.fillWidth: true
        implicitHeight: 24

        Rectangle {
            id: carril
            anchors.verticalCenter: parent.verticalCenter
            width: parent.width
            height: zona.containsMouse || zona.pressed ? 8 : 6
            radius: height / 2
            color: EstiloPanel.rellenoActivo
            border {
                width: raiz.activeFocus ? 2 : 1
                color: raiz.activeFocus ? Paleta.acento : EstiloPanel.borde
            }
            Behavior on height { NumberAnimation { duration: EstiloPanel.rapido } }

            // Relleno normal o centrado (balance)
            Rectangle {
                visible: !raiz.enCeroCentro
                height: parent.height
                radius: parent.radius
                x: 0
                width: Math.max(raiz.fraccion > 0 ? height : 0, parent.width * raiz.fraccion)
                color: raiz.tono
                Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
            }
            Rectangle {
                visible: raiz.enCeroCentro
                readonly property real centro: parent.width / 2
                readonly property real pos: parent.width * raiz.fraccion
                height: parent.height
                radius: parent.radius
                x: Math.min(centro, pos)
                width: Math.max(height, Math.abs(pos - centro))
                color: raiz.tono
            }
        }

        // Muesca visual en 100% (cuando admite amplificación) o centro (balance)
        Rectangle {
            visible: (raiz.formatoValor === "%" && raiz.maxValor > 100) || raiz.enCeroCentro
            width: 2
            height: 12
            radius: 0
            anchors.verticalCenter: parent.verticalCenter
            x: Math.round(pista.width * (raiz.enCeroCentro ? 0.5 : (100 - raiz.minValor) / raiz.rango)) - 1
            color: raiz.enBoost ? Qt.alpha(Paleta.aviso, .72) : EstiloPanel.velo
        }

        // Tirador circular
        Item {
            width: 14; height: 14
            anchors.verticalCenter: parent.verticalCenter
            x: (pista.width - width) * raiz.fraccion
            scale: zona.pressed ? 1.14 : zona.containsMouse ? 1.06 : 1
            Behavior on scale { NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: Paleta.texto
                border { width: 2; color: raiz.tono }
                Behavior on border.color { ColorAnimation { duration: EstiloPanel.rapido } }
            }
        }

        MouseArea {
            id: zona
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            function valorDesdeX(px) {
                const f = Math.max(0, Math.min(1, px / Math.max(1, pista.width)));
                return raiz.conIman(raiz.minValor + f * raiz.rango);
            }
            onPressed: (e) => {
                raiz.arrastrando = true;
                raiz.valorLocal = valorDesdeX(e.x);
                raiz.movido(raiz.valorLocal);
            }
            onPositionChanged: (e) => {
                if (!pressed) return;
                const nv = valorDesdeX(e.x);
                if (nv !== raiz.valorLocal) {
                    raiz.valorLocal = nv;
                    raiz.movido(nv);
                }
            }
            onReleased: {
                const fin = raiz.valorLocal;
                raiz.arrastrando = false;
                raiz.soltado(fin);
            }
            onCanceled: {
                raiz.arrastrando = false;
            }
            onWheel: (e) => {
                raiz.ajustar(e.angleDelta.y > 0 ? 1 : -1);
                e.accepted = true;
            }
        }
    }

    Text {
        visible: raiz.mostrarValor
        Layout.preferredWidth: 40
        horizontalAlignment: Text.AlignRight
        text: raiz.textoValor
        color: raiz.apagado ? Paleta.gris : raiz.enBoost ? Paleta.aviso : Paleta.texto
        font { family: Paleta.mono; pixelSize: 11; weight: Font.DemiBold; features: { "tnum": 1 } }
        Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
    }
}
