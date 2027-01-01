// Workspaces de la barra: números, con una píldora de color que se DESLIZA hasta el activo
// y un punto bajo los que tienen ventanas. Rueda del ratón = siguiente/anterior. Clic = ir.
// Ratón quieto encima de un espacio con ventanas (no el activo) = miniatura debajo (PreviaEspacio.qml).
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland

Item {
    id: raiz
    property var ayuda: null
    property var previa: null            // PreviaEspacio de esta barra
    property var monitor: null           // HyprlandMonitor de la pantalla de esta barra

    readonly property int anchoBoton: 28
    implicitWidth: fila.implicitWidth
    implicitHeight: 32

    function ir(destino) {
        Hyprland.dispatch(`hl.dsp.focus({ workspace = ${destino} })`);
    }

    // Workspaces normales de ESTE monitor, en orden
    readonly property var lista: Hyprland.workspaces.values
        .filter(w => w.id > 0 && (!raiz.monitor || w.monitor?.name === raiz.monitor.name))
        .sort((a, b) => a.id - b.id)
    readonly property int activo: lista.findIndex(w => w.active)

    // La píldora: se coloca tras el botón activo y se anima al cambiar
    // (todos los botones miden lo mismo → su posición sale del índice; itemAt() no sería reactivo)
    // Es «líquida»: sus dos bordes se mueven por separado. El delantero sale enseguida y el trasero
    // lo sigue con retraso, así se estira como una gota hacia el destino y se recoge al llegar.
    // sin enlaces a «activo»: si los tuvieran, saltarían al instante antes de que empiece la gota
    property real izq: 2
    property real der: anchoBoton - 2
    property int previo: -1
    Component.onCompleted: { previo = activo; izq = Math.max(0, activo) * anchoBoton + 2; der = izq + anchoBoton - 4; }
    onActivoChanged: {
        const x0 = activo * anchoBoton + 2, x1 = x0 + anchoBoton - 4;
        if (!EstiloPanel.movimiento || previo < 0 || activo < 0) { gota.stop(); izq = x0; der = x1; previo = activo; return; }
        const avanza = activo > previo;
        bordeDelantero.target = raiz; bordeDelantero.property = avanza ? "der" : "izq"; bordeDelantero.to = avanza ? x1 : x0;
        bordeTrasero.target = raiz;   bordeTrasero.property   = avanza ? "izq" : "der"; bordeTrasero.to   = avanza ? x0 : x1;
        previo = activo;
        gota.restart();
    }
    ParallelAnimation {
        id: gota
        NumberAnimation { id: bordeDelantero; duration: EstiloPanel.normal; easing.type: Easing.OutCubic }
        SequentialAnimation {
            PauseAnimation { duration: 60 }
            NumberAnimation { id: bordeTrasero; duration: EstiloPanel.lento; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
        }
    }
    Item {
        id: pildora
        visible: raiz.activo >= 0
        x: raiz.izq
        width: Math.max(0, raiz.der - raiz.izq)
        height: 24
        anchors.verticalCenter: parent.verticalCenter
        Rectangle {
            anchors.fill: parent
            radius: 6
            color: Paleta.seleccion
            border { width: 1; color: Qt.alpha(Paleta.acento, .55) }
            // Indicador editorial puntual bajo el espacio activo
            Rectangle {
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 2 }
                width: 10; height: 2; radius: height / 2
                color: Paleta.acento
            }
        }
    }

    Row {
        id: fila
        anchors.verticalCenter: parent.verticalCenter

        Repeater {
            id: botones
            model: raiz.lista

            Item {
                id: boton
                required property var modelData
                readonly property int ventanas: modelData.toplevels.values.length
                readonly property bool ocupado: ventanas > 0
                readonly property string nombre: modelData.name && modelData.name !== String(modelData.id)
                    ? modelData.name : "Espacio " + modelData.id
                readonly property string detalle: nombre + " · " + ventanas + (ventanas === 1 ? " ventana" : " ventanas")
                width: raiz.anchoBoton
                height: raiz.height
                Accessible.role: Accessible.Button
                Accessible.name: detalle + (modelData.active ? ", activo" : "")
                Accessible.onPressAction: raiz.ir(modelData.id)

                Rectangle {   // fondo al pasar el ratón (radio anidado 10 - 4 = 6)
                    anchors.centerIn: parent
                    width: raiz.anchoBoton - 4; height: 24
                    radius: 6
                    color: zona.containsMouse && !boton.modelData.active ? EstiloPanel.rellenoActivo : "transparent"
                    Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
                }
                Text {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: boton.modelData.active || boton.ocupado ? -1 : 0
                    text: boton.modelData.id
                    color: boton.modelData.active ? Paleta.texto
                         : boton.modelData.urgent ? Paleta.peligro
                         : boton.ocupado ? EstiloPanel.secundario : EstiloPanel.apagado
                    font { family: Paleta.mono; pixelSize: 12; weight: boton.modelData.active ? Font.DemiBold : Font.Medium; features: { "tnum": 1 } }
                    Behavior on color { ColorAnimation { duration: EstiloPanel.normal } }
                }
                // Indicador de espacio ocupado: misma línea base (y=24..26) que el subrayado activo
                Item {
                    visible: boton.ocupado && !boton.modelData.active
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 6 }
                    width: boton.modelData.urgent ? 4 : 6; height: boton.modelData.urgent ? 4 : 2
                    property real latido: 0
                    SequentialAnimation on latido {
                        running: boton.modelData.urgent && EstiloPanel.movimiento
                        loops: Animation.Infinite
                        NumberAnimation { to: 1; duration: 600; easing.type: Easing.InOutSine }
                        NumberAnimation { to: 0; duration: 600; easing.type: Easing.InOutSine }
                    }
                    Rectangle {
                        anchors.fill: parent; radius: height / 2
                        color: boton.modelData.urgent ? Paleta.peligro : EstiloPanel.tenue
                        opacity: boton.modelData.urgent ? .65 + .35 * parent.latido : .75
                    }
                }
                MouseArea {
                    id: zona
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: { raiz.previa?.ocultar(); raiz.ir(boton.modelData.id); }
                    onEntered: {
                        if (raiz.previa && boton.ocupado && !boton.modelData.active) {
                            raiz.ayuda?.ocultar();
                            raiz.previa.mostrar(boton, boton.modelData);
                        } else {
                            raiz.previa?.ocultar();
                            raiz.ayuda?.mostrar(boton, boton.detalle);
                        }
                    }
                    onPositionChanged: if (raiz.previa && boton.ocupado && !boton.modelData.active) raiz.previa.mostrar(boton, boton.modelData)
                    onExited: { raiz.ayuda?.ocultar(); salida.restart(); }
                }
            }
        }
    }

    // al salir de un número la previa espera un poco: si entras en otro, cambia sin cerrarse
    Timer {
        id: salida
        interval: 90
        onTriggered: if (!botones.count || !raiz.dentro()) raiz.previa?.ocultar()
    }
    function dentro() {
        for (let i = 0; i < botones.count; i++) {
            const b = botones.itemAt(i);
            if (b && b.children.some(c => c.containsMouse === true)) return true;
        }
        return false;
    }

    WheelHandler {
        onWheel: (e) => raiz.ir(e.angleDelta.y > 0 ? '"e-1"' : '"e+1"')
    }
}
