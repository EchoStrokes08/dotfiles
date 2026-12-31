// Control rápido: el estado solo cambia después de confirmar la orden en el servicio.
// Medallón circular de icono (acento sólido si activo, neutro si apagado) sin badge redundante.
import QtQuick
import QtQuick.Controls
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

Button {
    id: control
    property string nombre: ""
    property string simbolo: ""
    property string cosa: ""
    property var dato: null
    property string error: ""
    property bool compacto: false       // fila de 52 px: medallón, nombre y estado en horizontal
    property string subtitulo: ""       // sustituye a «Activado» (p. ej. la red o el dispositivo conectado)
    property bool conDetalle: false     // flecha dentro de la tarjeta que abre la lista de dispositivos
    property bool pendiente: false
    readonly property bool disponible: dato?.disponible ?? false
    readonly property bool activo: dato?.activo === true
    readonly property bool ocupado: pendiente || orden.running
    readonly property string estadoTexto: ocupado ? "Aplicando…" : error ? "Reintentar"
        : !dato ? "Consultando…" : !disponible ? "No disponible" : (activo && subtitulo) ? subtitulo : dato.etiqueta || (activo ? "Activado" : "Desactivado")
    signal accionar()
    signal detalle()
    signal consultar()
    signal confirmado(var estado)
    signal fallo(string mensaje)

    Layout.fillWidth: true
    implicitHeight: compacto ? 52 : 84
    leftPadding: compacto ? 12 : 0; rightPadding: compacto && conDetalle ? 36 : compacto ? 12 : 0
    topPadding: 4; bottomPadding: 4
    enabled: !ocupado
    hoverEnabled: true
    focusPolicy: Qt.StrongFocus
    scale: down ? .97 : 1
    Behavior on scale { NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }
    Accessible.checkable: cosa !== "" && disponible
    Accessible.checked: activo
    Accessible.name: nombre
    Accessible.description: cosa ? estadoTexto + ". " + (error || dato?.error || dato?.detalle || "") : nombre
    onDatoChanged: if (!ocupado) error = ""
    onClicked: {
        if (ocupado) return;
        if (!cosa) { accionar(); return; }
        error = "";
        if (!disponible) {
            consultar();
            fallo(dato?.error || "Consultando el servicio. Vuelve a intentarlo cuando termine.");
            return;
        }
        orden.respuesta = null;
        pendiente = true;
        orden.command = [Quickshell.env("HOME") + "/.config/hypr/scripts/conmutadores.sh", cosa, activo ? "off" : "on"];
        orden.running = true;
    }
    background: FondoBoton {
        radio: EstiloPanel.rTarjeta
        destacado: control.disponible && control.activo
        Rectangle {
            visible: control.disponible && control.activo
            anchors { fill: parent; margins: 1 }
            radius: Math.max(0, EstiloPanel.rTarjeta - 1)
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0;   color: Qt.alpha(Paleta.acento, .20) }
                GradientStop { position: 1;   color: Qt.alpha(Paleta.acento2, .06) }
            }
            border { width: 1; color: Qt.alpha(Paleta.acento, .55) }
        }
        Rectangle {
            visible: EstiloPanel.profundidad && control.disponible && control.activo
            x: EstiloPanel.rTarjeta * .7; y: 1
            width: Math.max(0, parent.width - EstiloPanel.rTarjeta * 1.4); height: 1
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: "transparent" }
                GradientStop { position: .5; color: Qt.alpha(EstiloPanel.fondoClaro ? "white" : Paleta.texto, .35) }
                GradientStop { position: 1; color: "transparent" }
            }
        }
        encima: control.hovered
        foco: control.activeFocus
        tinte: control.error ? Paleta.peligro : Paleta.acento
    }
    contentItem: compacto ? filaCompacta : columna
    Row {
        id: filaCompacta
        visible: control.compacto
        spacing: 8
        Item {
            anchors.verticalCenter: parent.verticalCenter
            width: 32; height: 32
            RectangularShadow {
                anchors.fill: parent
                visible: EstiloPanel.profundidad && control.disponible && control.activo && !control.error
                radius: width / 2; blur: 14; spread: -2
                color: Qt.alpha(Paleta.acento, .48)
            }
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: control.error ? Qt.alpha(Paleta.peligro, .16)
                    : control.disponible && control.activo ? Paleta.acento
                    : EstiloPanel.rellenoActivo
                border {
                    width: control.disponible && control.activo ? 0 : 1
                    color: control.error ? Qt.alpha(Paleta.peligro, .42) : EstiloPanel.borde
                }
                Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
                Text {
                    anchors.centerIn: parent
                    text: control.ocupado ? "…" : control.simbolo
                    color: control.error ? Paleta.peligro
                        : control.disponible && control.activo ? Paleta.sobreAcento
                        : EstiloPanel.secundario
                    font { family: Paleta.fuente; pixelSize: 16 }
                }
            }
        }
        Column {
            anchors.verticalCenter: parent.verticalCenter
            width: Math.max(0, filaCompacta.width - 40)
            Text {
                width: parent.width; elide: Text.ElideRight
                text: control.nombre
                color: Paleta.texto
                font { family: Paleta.fuente; pixelSize: 13; weight: Font.DemiBold }
            }
            Text {
                width: parent.width; elide: Text.ElideRight
                visible: control.cosa !== ""
                text: control.estadoTexto
                color: control.error ? Paleta.peligro : EstiloPanel.tenue
                font { family: Paleta.fuente; pixelSize: 11 }
            }
        }
    }
    Column {
        id: columna
        visible: !control.compacto
        spacing: 4
        Item {
            anchors.horizontalCenter: parent.horizontalCenter
            width: 32; height: 32
            RectangularShadow {
                anchors.fill: parent
                visible: EstiloPanel.profundidad && control.disponible && control.activo && !control.error
                radius: width / 2; blur: 14; spread: -2
                color: Qt.alpha(Paleta.acento, .48)
            }
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: control.error ? Qt.alpha(Paleta.peligro, .16)
                    : control.disponible && control.activo ? Paleta.acento
                    : EstiloPanel.rellenoActivo
                border {
                    width: control.disponible && control.activo ? 0 : 1
                    color: control.error ? Qt.alpha(Paleta.peligro, .42) : EstiloPanel.borde
                }
                Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
                Text {
                    anchors.centerIn: parent
                    text: control.ocupado ? "…" : control.simbolo
                    color: control.error ? Paleta.peligro
                        : control.disponible && control.activo ? Paleta.sobreAcento
                        : EstiloPanel.secundario
                    font { family: Paleta.fuente; pixelSize: 16 }
                }
            }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: control.nombre
            color: Paleta.texto
            font { family: Paleta.fuente; pixelSize: 11; bold: true }
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: control.cosa !== ""
            text: control.estadoTexto
            color: control.error ? Paleta.peligro : EstiloPanel.tenue
            font { family: Paleta.fuente; pixelSize: 11 }
        }
    }
    ToolTip.visible: hovered && cosa !== ""
    ToolTip.text: error || dato?.error || dato?.detalle || (nombre + " · " + estadoTexto)
    ToolTip.delay: 500
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.RightButton
        onClicked: control.detalle()
    }
    // Flecha integrada: abre los dispositivos sin conmutar (clic principal en el resto = conmutar)
    MouseArea {
        id: zonaDetalle
        visible: control.compacto && control.conDetalle
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom; margins: 4; leftMargin: 0 }
        width: 32
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: control.detalle()
        Accessible.role: Accessible.Button
        Accessible.name: "Dispositivos de " + control.nombre
        Rectangle {
            anchors.fill: parent
            radius: EstiloPanel.rControl
            color: zonaDetalle.containsMouse ? EstiloPanel.rellenoActivo : "transparent"
            Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
        }
        Rectangle {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            width: 1; height: Math.max(0, parent.height - 16)
            color: EstiloPanel.borde
        }
        Text {
            anchors.centerIn: parent
            text: "›"
            color: zonaDetalle.containsMouse ? Paleta.acento : EstiloPanel.tenue
            font { family: Paleta.fuente; pixelSize: 16; weight: Font.DemiBold }
            Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
        }
    }
    Process {
        id: orden
        property var respuesta: null
        stdout: StdioCollector {
            onStreamFinished: {
                try { orden.respuesta = JSON.parse(text); }
                catch (e) { orden.respuesta = null; }
            }
        }
        onExited: (codigo, estadoSalida) => {
            control.pendiente = false;
            const r = respuesta;
            if (r?.estado) control.confirmado(r.estado);
            if (codigo !== 0 || estadoSalida !== 0 || r?.ok !== true) {
                control.error = r?.error || "No se pudo confirmar el cambio. Reintenta o revisa el servicio.";
                control.fallo(control.error);
            } else control.error = "";
        }
    }
    Timer {
        interval: 30000
        running: control.ocupado
        onTriggered: {
            orden.running = false;
            control.pendiente = false;
            control.error = "El servicio no respondió a tiempo. Consulta su estado antes de reintentar.";
            control.fallo(control.error);
        }
    }
}
