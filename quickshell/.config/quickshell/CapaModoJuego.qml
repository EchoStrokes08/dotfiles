// CapaModoJuego: tarjeta flotante Obsidian Atelier al abrir un juego.
// Pregunta si cerrar las apps abiertas para optimizar el PC al máximo,
// ver los procesos en el panel Modo Juego o dejarlas abiertas.
// No roba el foco de teclado del juego; los clics fuera atraviesan la capa.
//   qs ipc call avisoJuego mostrar      (la llama juego-energia.sh)
//   qs ipc call avisoJuego actualizar   (refresca el título si tardó en mapear)
//   qs ipc call avisoJuego ocultar      (al cerrar el juego)
//   qs ipc call avisoJuego muestra      (vista previa)
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: c

    readonly property string script: Quickshell.env("HOME") + "/.config/hypr/scripts/modo_juego.py"
    readonly property int duracionAutoMs: 18000

    property bool sesionMostrada: false
    property bool abierta: false
    property bool ocupada: false
    property bool esMuestra: false
    property real p: 0
    property int restanteMs: duracionAutoMs
    property var datos: ({
        juego_nombre: "Juego detectado",
        energia_perfil: "performance",
        gpu_nivel: "high",
        scx_modo: "Gaming",
        cargador: true,
        spotify_sonando: false,
        cerrables: [],
        pausables_extra: [],
        total_ram_mb: 0,
        total_vram_mb: 0,
        extra_ram_mb: 0,
        extra_vram_mb: 0
    })

    readonly property var cerrables: datos.cerrables ?? []
    readonly property var pausablesExtra: datos.pausables_extra ?? []
    readonly property var chipsVisibles: cerrables.slice(0, 4)
    readonly property int chipsOcultos: Math.max(0, cerrables.length - 4)
    readonly property string resumenBoost: {
        const partes = [];
        if (datos.energia_perfil === "performance") partes.push("Rendimiento");
        else if (datos.energia_perfil && datos.energia_perfil !== "n/d") partes.push(datos.energia_perfil);
        if (datos.gpu_nivel === "high") partes.push("GPU alta");
        if (datos.scx_modo === "Gaming") partes.push("scx Gaming");
        return partes.length > 0 ? partes.join(" · ") : "PC optimizado";
    }
    readonly property string resumenImpacto: {
        let s = "Liberarías ~" + fmtMb(datos.total_ram_mb) + " RAM";
        if ((datos.total_vram_mb ?? 0) > 0) s += " · " + fmtMb(datos.total_vram_mb) + " VRAM";
        return s;
    }
    readonly property string notaExtra: {
        const notas = [];
        if (pausablesExtra.length > 0) {
            const nombres = pausablesExtra.map(x => x.nombre).join(", ");
            notas.push(nombres + " se pausará y volverá al cerrar");
        }
        if (datos.spotify_sonando === true) notas.push("Spotify sonando se respeta");
        return notas.join(" · ");
    }

    function fmtMb(mb) {
        const n = Number(mb ?? 0);
        if (n >= 1024) return (n / 1024).toFixed(1).replace(".", ",") + " GiB";
        return Math.round(n) + " MiB";
    }

    function iconoJuego() {
        return String.fromCodePoint(0xF0297);
    }

    function mostrarTarjeta() {
        screen = Quickshell.screens.find(s => s.name === Isla.enfocado) ?? Quickshell.screens[0];
        restanteMs = duracionAutoMs;
        abierta = true;
        visible = true;
    }

    function ocultarTarjeta() {
        abierta = false;
        ocupada = false;
        esperaInicio.stop();
    }

    function cargarAviso(modo) {
        lector.modo = modo;
        if (!lector.running) {
            lector.command = ["python3", script, "aviso-inicio"];
            lector.running = true;
        }
    }

    function cerrarYOptimizar() {
        if (ocupada) return;
        if (esMuestra) {
            ocultarTarjeta();
            Isla.mostrar(iconoJuego(), -1, "Vista previa · Cerrar y optimizar", false, 2400);
            return;
        }
        ocupada = true;
        ejecutor.accion = "cerrar";
        ejecutor.command = ["python3", script, "cerrar-optimizar"];
        ejecutor.running = true;
    }

    function verProcesos() {
        if (ocupada) return;
        ocultarTarjeta();
        Quickshell.execDetached(["qs", "ipc", "call", "modojuego", "abrir", "procesos"]);
    }

    function dejarAbierto() {
        if (ocupada) return;
        if (esMuestra) {
            ocultarTarjeta();
            Isla.mostrar(iconoJuego(), -1, "Vista previa · Apps abiertas conservadas", false, 2400);
            return;
        }
        ocultarTarjeta();
        if (!ejecutor.running) {
            ejecutor.accion = "silencioso";
            ejecutor.command = ["python3", script, "optimizar-silencioso"];
            ejecutor.running = true;
        } else {
            Isla.mostrar(iconoJuego(), -1, "Modo Juego activo · PC optimizado", false, 2800);
        }
    }

    Timer {
        id: esperaInicio
        interval: 500
        onTriggered: c.cargarAviso("inicio")
    }

    Timer {
        id: cuentaAtras
        interval: 100
        repeat: true
        running: c.abierta && !c.ocupada && !zonaTarjeta.containsMouse
        onTriggered: {
            c.restanteMs = Math.max(0, c.restanteMs - interval);
            if (c.restanteMs === 0) c.dejarAbierto();
        }
    }

    Process {
        id: lector
        property string modo: "inicio"
        stdout: StdioCollector {
            onStreamFinished: {
                let d = null;
                try { d = JSON.parse(text); } catch (e) {}
                if (!d) {
                    if (lector.modo === "muestra") c.usarDatosMuestra();
                    return;
                }
                if (lector.modo === "actualizar") {
                    if (c.abierta) c.datos = d;
                    return;
                }
                if (lector.modo === "muestra") {
                    if ((d.cerrables ?? []).length > 0) {
                        c.esMuestra = true;
                        c.datos = d;
                        c.mostrarTarjeta();
                    } else {
                        c.usarDatosMuestra();
                    }
                    return;
                }
                // modo === "inicio"
                c.esMuestra = false;
                if ((d.cerrables ?? []).length > 0) {
                    c.datos = d;
                    c.mostrarTarjeta();
                } else if (!ejecutor.running) {
                    ejecutor.accion = "silencioso";
                    ejecutor.command = ["python3", c.script, "optimizar-silencioso"];
                    ejecutor.running = true;
                }
            }
        }
    }

    Process {
        id: ejecutor
        property string accion: ""
        stdout: StdioCollector {
            onStreamFinished: {
                let d = {};
                try { d = JSON.parse(text); } catch (e) {}
                c.ocupada = false;
                if (ejecutor.accion === "cerrar") {
                    c.ocultarTarjeta();
                    const ram = Number(d.ram_liberada_mb ?? 0);
                    const msg = d.mensaje
                        || ("PC optimizado al máximo" + (ram > 0 ? " · ~" + c.fmtMb(ram) + " liberados" : ""));
                    Isla.mostrar(c.iconoJuego(), -1, msg, false, 3600);
                } else {
                    const msg = d.mensaje || "Modo Juego activo · PC optimizado al máximo";
                    Isla.mostrar(c.iconoJuego(), -1, msg, false, 3200);
                }
            }
        }
        onExited: (codigo) => {
            if (codigo !== 0) {
                c.ocupada = false;
                if (ejecutor.accion === "cerrar") {
                    c.ocultarTarjeta();
                    Isla.mostrar(c.iconoJuego(), -1, "No se pudieron cerrar todas las apps", false, 3000);
                }
            }
        }
    }

    function usarDatosMuestra() {
        esMuestra = true;
        datos = {
            juego_nombre: "Geometry Dash",
            energia_perfil: "performance",
            gpu_nivel: "high",
            scx_modo: "Gaming",
            cargador: true,
            spotify_sonando: false,
            cerrables: [
                { id: "opera", nombre: "Opera GX", ram_mb: 3840, vram_mb: 164, num_procesos: 16 },
                { id: "zapzap", nombre: "ZapZap (WhatsApp)", ram_mb: 1420, vram_mb: 68, num_procesos: 6 },
                { id: "vesktop", nombre: "Discord / Vesktop", ram_mb: 680, vram_mb: 42, num_procesos: 5 }
            ],
            pausables_extra: [
                { id: "steamwebhelper", nombre: "Steam WebHelper", ram_mb: 1200, vram_mb: 180 }
            ],
            total_ram_mb: 5940,
            total_vram_mb: 274,
            extra_ram_mb: 1200,
            extra_vram_mb: 180
        };
        mostrarTarjeta();
    }

    IpcHandler {
        target: "avisoJuego"
        function mostrar(): void {
            if (c.sesionMostrada) return;
            c.sesionMostrada = true;
            c.esMuestra = false;
            esperaInicio.restart();
        }
        function actualizar(): void {
            if (c.abierta && !c.esMuestra) c.cargarAviso("actualizar");
        }
        function ocultar(): void {
            c.sesionMostrada = false;
            c.esMuestra = false;
            c.ocultarTarjeta();
        }
        function muestra(): void {
            c.cargarAviso("muestra");
        }
    }

    Behavior on p {
        NumberAnimation {
            duration: EstiloPanel.lento
            easing.type: c.abierta ? Easing.OutBack : Easing.InCubic
            easing.overshoot: 1.05
        }
    }
    Binding { target: c; property: "p"; value: c.abierta ? 1 : 0 }
    onPChanged: if (p === 0 && !abierta) visible = false

    visible: false
    color: "transparent"
    anchors.top: true
    implicitWidth: 620
    implicitHeight: tarjeta.height + 96
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-aviso-juego"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region { item: tarjeta }

    Item {
        id: tarjeta
        width: 556
        height: columna.implicitHeight + 32
        anchors.horizontalCenter: parent.horizontalCenter
        y: 48 + (1 - c.p) * -32
        opacity: Math.min(1, c.p * 1.5)
        scale: 0.90 + 0.10 * c.p
        transformOrigin: Item.Top

        FondoPanel {
            anchors.fill: parent
            radio: EstiloPanel.rPanel
            acento: Paleta.exito
            acento2: Paleta.acento
        }

        // Borde luminoso sutil del acento gaming
        Rectangle {
            anchors.fill: parent
            radius: EstiloPanel.rPanel
            color: "transparent"
            border { width: 1; color: Qt.alpha(Paleta.exito, 0.34) }
        }

        MouseArea { id: zonaTarjeta; anchors.fill: parent; hoverEnabled: true }

        ColumnLayout {
            id: columna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: EstiloPanel.e4 }
            spacing: EstiloPanel.e3

            // ── Cabecera ──────────────────────────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                spacing: EstiloPanel.e3

                Rectangle {
                    implicitWidth: 40; implicitHeight: 40
                    radius: height / 2
                    color: Qt.alpha(Paleta.exito, 0.16)
                    border { width: 1; color: Qt.alpha(Paleta.exito, 0.44) }
                    Text {
                        anchors.centerIn: parent
                        text: c.iconoJuego()
                        color: Paleta.exito
                        font { family: Paleta.mono; pixelSize: 20 }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: EstiloPanel.e2
                        Text {
                            text: "Modo Juego activado"
                            color: Paleta.texto
                            font { family: EstiloPanel.fuente; pixelSize: 16; weight: Font.DemiBold }
                        }
                        Rectangle {
                            visible: c.esMuestra
                            radius: EstiloPanel.rChip
                            implicitHeight: 20
                            implicitWidth: tagMuestra.implicitWidth + 12
                            color: Qt.alpha(Paleta.aviso, 0.18)
                            border { width: 1; color: Qt.alpha(Paleta.aviso, 0.42) }
                            Text {
                                id: tagMuestra
                                anchors.centerIn: parent
                                text: "Vista previa"
                                color: Paleta.aviso
                                font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.Medium }
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: (c.datos.juego_nombre || "Juego detectado") + " · " + c.resumenBoost
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 12 }
                    }
                }

                Rectangle {
                    implicitWidth: 28; implicitHeight: 28
                    radius: height / 2
                    color: zonaCerrar.containsMouse ? EstiloPanel.rellenoActivo : EstiloPanel.relleno
                    border { width: 1; color: zonaCerrar.containsMouse ? EstiloPanel.bordeFuerte : EstiloPanel.borde }
                    Text {
                        anchors.centerIn: parent
                        text: String.fromCodePoint(0xF0156)
                        color: zonaCerrar.containsMouse ? Paleta.texto : EstiloPanel.tenue
                        font { family: Paleta.mono; pixelSize: 13 }
                    }
                    MouseArea {
                        id: zonaCerrar
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: c.dejarAbierto()
                    }
                }
            }

            // ── Tarjeta central de apps abiertas ──────────────────────────
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: cajaApps.implicitHeight + 24
                radius: EstiloPanel.rTarjeta
                color: EstiloPanel.relleno
                border { width: 1; color: EstiloPanel.borde }

                ColumnLayout {
                    id: cajaApps
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: EstiloPanel.e3 }
                    spacing: EstiloPanel.e2

                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: "¿Cerrar programas abiertos para optimizar al máximo?"
                        color: Paleta.texto
                        font { family: EstiloPanel.fuente; pixelSize: 13; weight: Font.DemiBold }
                    }

                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: c.resumenImpacto
                        color: Paleta.exito
                        font { family: Paleta.mono; pixelSize: 12; weight: Font.DemiBold }
                    }

                    Text {
                        visible: c.notaExtra !== ""
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: c.notaExtra
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 11 }
                    }

                    Flow {
                        Layout.fillWidth: true
                        spacing: EstiloPanel.e2

                        Repeater {
                            model: c.chipsVisibles
                            Rectangle {
                                required property var modelData
                                radius: EstiloPanel.rChip
                                implicitHeight: 26
                                implicitWidth: filaChip.implicitWidth + 16
                                color: EstiloPanel.superficie
                                border { width: 1; color: EstiloPanel.borde }

                                Row {
                                    id: filaChip
                                    anchors.centerIn: parent
                                    spacing: EstiloPanel.e1
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: String(modelData.nombre ?? modelData.id ?? "")
                                        color: Paleta.texto
                                        font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.Medium }
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "· " + c.fmtMb(modelData.ram_mb)
                                        color: EstiloPanel.tenue
                                        font { family: Paleta.mono; pixelSize: 11 }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            visible: c.chipsOcultos > 0
                            radius: EstiloPanel.rChip
                            implicitHeight: 26
                            implicitWidth: masTxt.implicitWidth + 16
                            color: Qt.alpha(Paleta.acento2, 0.14)
                            border { width: 1; color: Qt.alpha(Paleta.acento2, 0.36) }
                            Text {
                                id: masTxt
                                anchors.centerIn: parent
                                text: "+" + c.chipsOcultos + " más"
                                color: Paleta.acento2
                                font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.Medium }
                            }
                        }
                    }
                }
            }

            // ── Acciones ──────────────────────────────────────────────────
            RowLayout {
                Layout.fillWidth: true
                spacing: EstiloPanel.e2

                BotonPanel {
                    text: c.ocupada ? "Optimizando…" : "Cerrar y optimizar"
                    simbolo: String.fromCodePoint(0xF04C5)
                    tinte: Paleta.exito
                    destacado: true
                    enabled: !c.ocupada
                    onClicked: c.cerrarYOptimizar()
                }
                BotonPanel {
                    text: "Ver procesos"
                    simbolo: String.fromCodePoint(0xF035B)
                    tinte: Paleta.acento2
                    enabled: !c.ocupada
                    onClicked: c.verProcesos()
                }
                BotonPanel {
                    text: "Dejar abierto"
                    simbolo: String.fromCodePoint(0xF073A)
                    tinte: Paleta.acento
                    enabled: !c.ocupada
                    onClicked: c.dejarAbierto()
                }
            }

            // ── Barra de cuenta atrás ─────────────────────────────────────
            ColumnLayout {
                Layout.fillWidth: true
                spacing: EstiloPanel.e1
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 4
                    radius: height / 2
                    color: EstiloPanel.rellenoActivo
                    Rectangle {
                        height: parent.height
                        width: Math.max(0, parent.width * (c.restanteMs / c.duracionAutoMs))
                        radius: height / 2
                        color: zonaTarjeta.containsMouse ? Paleta.acento2 : Paleta.exito
                    }
                }
                Text {
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignRight
                    text: zonaTarjeta.containsMouse
                        ? "En pausa mientras revisas"
                        : "Si no eliges, se quedan abiertas en " + Math.ceil(c.restanteMs / 1000) + " s"
                    color: EstiloPanel.tenue
                    font { family: EstiloPanel.fuente; pixelSize: 11 }
                }
            }
        }
    }
}
