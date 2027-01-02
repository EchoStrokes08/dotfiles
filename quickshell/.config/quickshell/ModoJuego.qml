// ModoJuego: centro de control moderno de juegos, rendimiento, biblioteca Steam/Sober
// y gestor de procesos pesados (RAM/VRAM reales). Se carga bajo demanda desde shell.qml.
pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

Superpuesta {
    id: mj
    espacio: "modojuego"
    anchoTarjeta: Math.min(1000, (screen?.width ?? 1280) - 48)
    alturaRelativa: 0.03
    panelCuidado: true
    acentoPanel: mj.activo ? Paleta.exito : Paleta.acento

    property int pagina: 0
    property var datos: ({})
    property string mensaje: ""
    property string error: ""
    property string filtroJuego: ""
    property string juegoSelId: ""
    property string filtroProc: "cerrables"      // cerrables | recomendados | pausados | todos
    property string filtroProcTexto: ""
    property string ordenProc: "ram"             // ram | vram | nombre
    property string confirmarCerrar: ""
    property string confirmarForzar: ""
    property bool confirmarCerrarPesados: false
    property bool confirmarLote: false
    property var seleccionProc: ({})
    property bool cargando: false

    readonly property bool ocupado: accion.running
    readonly property bool activo: datos.modo_juego?.activo === true
    readonly property var hw: datos.hardware ?? ({})
    readonly property var cpu: hw.cpu ?? ({})
    readonly property var gpu: hw.gpu ?? ({})
    readonly property var vram: hw.vram ?? ({})
    readonly property var ram: hw.ram ?? ({})
    readonly property var energia: datos.energia ?? ({})
    readonly property var scx: datos.scx ?? ({})
    readonly property var salud: datos.salud ?? []
    readonly property var resumenProc: datos.resumen_procesos ?? ({})
    readonly property var prefs: datos.prefs ?? ({})
    readonly property string presetActual: datos.preset_actual ?? "personalizado"
    readonly property string script: Quickshell.env("HOME") + "/.config/hypr/scripts/modo_juego.py"

    readonly property var juegosFiltrados: {
        const lista = datos.juegos ?? [];
        const q = filtroJuego.trim().toLowerCase();
        if (!q) return lista;
        return lista.filter(j => (j.nombre ?? "").toLowerCase().includes(q)
            || (j.plataforma ?? "").toLowerCase().includes(q));
    }
    readonly property var juegoSeleccionado: {
        const lista = datos.juegos ?? [];
        if (lista.length === 0) return null;
        return lista.find(j => j.id === juegoSelId) ?? lista[0];
    }
    readonly property var procesosFiltrados: {
        const base = (datos.procesos ?? []).slice();
        const q = filtroProcTexto.trim().toLowerCase();
        let out = base;
        if (filtroProc === "cerrables") out = base.filter(p => p.puede_cerrar === true || p.pausado === true);
        else if (filtroProc === "recomendados") out = base.filter(p => p.recomendado === true || p.pausado === true);
        else if (filtroProc === "pausados") out = base.filter(p => p.pausado === true);
        if (q) {
            out = out.filter(p => (p.nombre ?? "").toLowerCase().includes(q)
                || (p.id ?? "").toLowerCase().includes(q)
                || (p.flatpak_id ?? "").toLowerCase().includes(q));
        }
        out.sort((a, b) => {
            if (ordenProc === "vram") return (b.vram_mb - a.vram_mb) || (b.ram_mb - a.ram_mb);
            if (ordenProc === "nombre") return (a.nombre ?? "").localeCompare(b.nombre ?? "");
            return (b.ram_mb - a.ram_mb) || (b.vram_mb - a.vram_mb);
        });
        return out;
    }
    readonly property var resumenSeleccion: {
        const sel = seleccionProc ?? ({});
        const lista = datos.procesos ?? [];
        let count = 0;
        let ram_mb = 0;
        let vram_mb = 0;
        for (let i = 0; i < lista.length; i++) {
            const p = lista[i];
            if (sel[p.id] && p.puede_cerrar === true) {
                count++;
                ram_mb += Number(p.ram_mb ?? 0);
                vram_mb += Number(p.vram_mb ?? 0);
            }
        }
        return { count: count, ram_mb: ram_mb, vram_mb: vram_mb };
    }

    // Opciones del configurador por juego
    readonly property var opcionesRes: [
        { label: "1080p Nativo", value: "native" },
        { label: "720p FSR", value: "1280x720" },
        { label: "576p FSR", value: "1024x576" },
        { label: "540p Máx.", value: "960x540" }
    ]
    readonly property var opcionesFps: [
        { label: "Sin límite", value: "0" },
        { label: "60 FPS", value: "60" },
        { label: "45 FPS", value: "45" },
        { label: "40 FPS", value: "40" },
        { label: "30 FPS", value: "30" }
    ]
    readonly property var opcionesNitidez: [
        { label: "Auto", value: "" },
        { label: "2", value: "2" },
        { label: "5", value: "5" },
        { label: "10", value: "10" }
    ]
    property string edRes: "1280x720"
    property string edFps: "0"
    property string edNitidez: ""
    property bool edHud: false
    property bool edOverlay: true
    property bool edVrr: true

    function sincronizarEditor() {
        const j = juegoSeleccionado;
        if (!j) return;
        const p = j.perfil ?? {};
        edRes = p.FSR_RES || "1280x720";
        edFps = String(p.FSR_FPS ?? "0");
        edNitidez = String(p.FSR_SHARPNESS ?? "");
        edHud = String(p.FSR_HUD ?? "0") === "1";
        edOverlay = String(p.FSR_OVERLAY ?? "1") !== "0";
        edVrr = String(p.FSR_VRR ?? "auto") !== "0";
    }

    function indicePorValor(arr, val) {
        const i = arr.findIndex(o => o.value === val);
        return i >= 0 ? i : 0;
    }

    function fmtMb(mb) {
        const n = Number(mb ?? 0);
        if (n >= 1024) return (n / 1024).toFixed(1) + " GiB";
        return Math.round(n) + " MiB";
    }

    function abrir(nombre) {
        const mapa = { resumen: 0, biblioteca: 1, procesos: 2, ajustes: 3 };
        if (nombre in mapa) pagina = mapa[nombre];
        abierto = true;
        refrescar();
    }

    function refrescar() {
        if (lector.running || accion.running) return;
        cargando = true;
        lector.command = ["python3", script, "estado"];
        lector.running = true;
    }

    function limpiarConfirmaciones() {
        confirmarCerrar = "";
        confirmarForzar = "";
        confirmarCerrarPesados = false;
        confirmarLote = false;
    }

    function toggleSelProc(id) {
        const copia = Object.assign({}, seleccionProc ?? ({}));
        if (copia[id]) delete copia[id];
        else copia[id] = true;
        seleccionProc = copia;
        confirmarLote = false;
    }

    function limpiarSelProc() {
        seleccionProc = ({});
        confirmarLote = false;
    }

    function idsSeleccionados() {
        const sel = seleccionProc ?? ({});
        const lista = datos.procesos ?? [];
        const out = [];
        for (let i = 0; i < lista.length; i++) {
            const p = lista[i];
            if (sel[p.id] && p.puede_cerrar === true) out.push(p.id);
        }
        return out;
    }

    function ejecutar(args) {
        if (accion.running) return;
        error = "";
        limpiarConfirmaciones();
        if (args[0] === "cerrar-lote" || args[0] === "cerrar-pesados") {
            seleccionProc = ({});
        } else if (args[0] === "proceso" && (args[1] === "cerrar" || args[1] === "forzar")) {
            const copia = Object.assign({}, seleccionProc ?? ({}));
            if (copia[args[2]]) {
                delete copia[args[2]];
                seleccionProc = copia;
            }
        }
        accion.command = ["python3", script, ...args];
        accion.running = true;
    }

    function guardarPerfilJuego() {
        const j = juegoSeleccionado;
        if (!j) return;
        ejecutar([
            "juego", "guardar", j.appid,
            "--res=" + edRes,
            "--fps=" + edFps,
            "--sharpness=" + edNitidez,
            "--hud=" + (edHud ? "1" : "0"),
            "--overlay=" + (edOverlay ? "1" : "0"),
            "--vrr=" + (edVrr ? "auto" : "0")
        ]);
    }

    onAbriendose: {
        error = "";
        limpiarConfirmaciones();
        refrescar();
        Qt.callLater(() => contenidoPrincipal.forceActiveFocus());
    }
    onAbiertoChanged: {
        if (!abierto) {
            lector.running = false;
            limpiarConfirmaciones();
            seleccionProc = ({});
        }
    }
    onJuegoSelIdChanged: sincronizarEditor()
    onPaginaChanged: {
        limpiarConfirmaciones();
        if (abierto) entradaPagina.restart();
    }
    onDatosChanged: {
        if (!juegoSelId && (datos.juegos ?? []).length > 0) {
            juegoSelId = datos.juegos[0].id;
        } else {
            sincronizarEditor();
        }
    }

    NumberAnimation {
        id: entradaPagina
        target: areaPaginas
        property: "opacity"
        from: 0.72; to: 1
        duration: EstiloPanel.normal
        easing.type: Easing.OutCubic
    }

    Timer {
        interval: 2500
        repeat: true
        running: mj.abierto && !mj.ocupado
        onTriggered: mj.refrescar()
    }

    Process {
        id: lector
        stdout: StdioCollector {
            onStreamFinished: {
                mj.cargando = false;
                try {
                    const d = JSON.parse(text);
                    if (d && d.hardware) mj.datos = d;
                } catch (e) {
                    mj.error = "No se pudo leer la telemetría de Modo Juego.";
                }
            }
        }
    }

    Process {
        id: accion
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text);
                    if (d && d.hardware) mj.datos = d;
                    if (d && d.mensaje) mj.mensaje = d.mensaje;
                } catch (e) {}
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                const t = text.trim();
                if (!t) return;
                try {
                    const d = JSON.parse(t);
                    mj.error = d.error || "No se pudo completar la acción.";
                } catch (e) {
                    mj.error = "No se pudo completar la acción.";
                }
            }
        }
    }

    // Espacio lógico en 1920×1080 @ 1.5x = 1280×720.
    // Altura total: 44 (encabezado) + 44 (tabs) + altoPagina + 28 (pie) + 3×12 (espacios) <= 628 px.
    readonly property int altoPagina: Math.min(476, Math.max(320, (screen?.height ?? 720) - 216))

    ColumnLayout {
        id: contenidoPrincipal
        width: parent.width
        spacing: EstiloPanel.e3
        focus: true
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Escape) {
                event.accepted = true;
                if (mj.confirmarCerrar || mj.confirmarForzar || mj.confirmarCerrarPesados || mj.confirmarLote) {
                    mj.limpiarConfirmaciones();
                } else {
                    mj.abierto = false;
                }
                return;
            }
            if ((event.modifiers & Qt.ControlModifier) && !event.isAutoRepeat) {
                if (event.key === Qt.Key_1) { mj.pagina = 0; event.accepted = true; }
                else if (event.key === Qt.Key_2) { mj.pagina = 1; event.accepted = true; }
                else if (event.key === Qt.Key_3) { mj.pagina = 2; event.accepted = true; }
                else if (event.key === Qt.Key_4) { mj.pagina = 3; event.accepted = true; }
                else if (event.key === Qt.Key_T) { mj.ejecutar(["turbo"]); event.accepted = true; }
                else if (event.key === Qt.Key_R) { mj.refrescar(); event.accepted = true; }
            }
        }

        EncabezadoPanel {
            titulo: "Modo Juego"
            simbolo: "󰊗"
            tinte: mj.activo ? Paleta.exito : Paleta.acento
            seccion: (mj.activo ? "Activo · rendimiento priorizado" : "En espera · listo para optimizar")
                + " · RAM libre: " + mj.fmtMb(mj.ram.disponible_mb)
                + (mj.cpu.temp ? " · CPU " + mj.cpu.temp + "°C" : "")
            onCerrar: mj.abierto = false
        }

        NavegacionPanel {
            actual: mj.pagina
            tinte: mj.activo ? Paleta.exito : Paleta.acento
            opciones: [
                { texto: "Resumen", icono: "󰊗" },
                { texto: "Biblioteca", icono: "󰮂" },
                { texto: "Procesos", icono: "󰍛" },
                { texto: "Ajustes", icono: "󰒓" }
            ]
            onElegir: idx => mj.pagina = idx
        }

        // Contenedor estricto con clip: ninguna pestaña puede desbordar ni pisar el pie
        Item {
            id: areaPaginas
            Layout.fillWidth: true
            Layout.preferredHeight: mj.altoPagina
            clip: true

            // ── Pestaña 0: Resumen ────────────────────────────────────────
            Flickable {
                anchors.fill: parent
                visible: mj.pagina === 0
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                contentWidth: width
                contentHeight: resumenCol.implicitHeight
                ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                ColumnLayout {
                    id: resumenCol
                    width: parent.width
                    spacing: EstiloPanel.e3

                    // Hero compacto
                    TarjetaPanel {
                        Layout.fillWidth: true
                        acento: mj.activo ? Paleta.exito : Paleta.acento
                        relleno: EstiloPanel.e3
                        espaciado: EstiloPanel.e2

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: EstiloPanel.e3

                            Rectangle {
                                implicitWidth: 8; implicitHeight: 8
                                radius: height / 2
                                color: mj.activo ? Paleta.exito : Paleta.acento
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text {
                                    text: mj.activo ? "Modo Juego activo" : "Optimización para juegos"
                                    color: Paleta.texto
                                    font { family: EstiloPanel.fuente; pixelSize: 16; weight: Font.DemiBold }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: mj.activo
                                        ? "Sin efectos, GPU DPM alta, scx_lavd en Gaming y alertas pausadas."
                                        : "Activa el modo juego y pausa apps pesadas con un clic antes de jugar."
                                    color: EstiloPanel.tenue
                                    font { family: EstiloPanel.fuente; pixelSize: 12 }
                                }
                            }

                            Interruptor {
                                activo: mj.activo
                                acento: Paleta.exito
                                onAlternado: mj.ejecutar([mj.activo ? "desactivar" : "activar"])
                            }
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: EstiloPanel.e2
                            BotonPanel {
                                text: "Optimizar PC ahora (Turbo)"
                                simbolo: "󰓅"
                                tinte: Paleta.exito
                                destacado: true
                                enabled: !mj.ocupado
                                onClicked: mj.ejecutar(["turbo"])
                            }
                            BotonPanel {
                                text: "Restaurar todo"
                                simbolo: "󰑐"
                                tinte: Paleta.acento2
                                visible: mj.activo || (mj.resumenProc.num_pausados ?? 0) > 0
                                enabled: !mj.ocupado
                                onClicked: mj.ejecutar(["restaurar"])
                            }
                        }

                        Flow {
                            Layout.fillWidth: true
                            spacing: EstiloPanel.e2
                            Repeater {
                                model: [
                                    { t: "Energía: " + (mj.energia.perfil ?? "n/d"), ok: mj.energia.perfil === "performance" },
                                    { t: "GPU DPM: " + (mj.gpu.nivel ?? "n/d"), ok: mj.gpu.nivel === "high" },
                                    { t: "scx: " + (mj.scx.modo ?? "n/d"), ok: mj.scx.modo === "Gaming" },
                                    { t: mj.energia.cargador ? "Cargador" : "Batería", ok: mj.energia.cargador === true },
                                    { t: mj.datos.modo_juego?.no_molestar ? "No molestar" : "Alertas activas", ok: mj.datos.modo_juego?.no_molestar === true }
                                ]
                                Rectangle {
                                    required property var modelData
                                    radius: EstiloPanel.rChip
                                    implicitHeight: 24
                                    implicitWidth: chipTxt.implicitWidth + 16
                                    color: modelData.ok ? Qt.alpha(Paleta.exito, 0.16) : EstiloPanel.relleno
                                    border { width: 1; color: modelData.ok ? Qt.alpha(Paleta.exito, 0.45) : EstiloPanel.borde }
                                    Text {
                                        id: chipTxt
                                        anchors.centerIn: parent
                                        text: modelData.t
                                        color: modelData.ok ? Paleta.exito : EstiloPanel.tenue
                                        font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.Medium }
                                    }
                                }
                            }
                        }
                    }

                    // Alerta compacta de RAM / VRAM
                    TarjetaPanel {
                        visible: mj.ram.alerta_baja === true || mj.ram.alerta_vram === true
                        Layout.fillWidth: true
                        acento: mj.ram.alerta_baja ? Paleta.peligro : Paleta.aviso
                        relleno: EstiloPanel.e2
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: EstiloPanel.e2
                            Text {
                                text: "󰀦"
                                color: mj.ram.alerta_baja ? Paleta.peligro : Paleta.aviso
                                font { family: Paleta.fuente; pixelSize: 16 }
                            }
                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: (mj.ram.alerta_baja ? "Poca RAM (" + mj.fmtMb(mj.ram.disponible_mb) + " libre)" : "VRAM alta (" + (mj.vram.pct ?? 0) + "%)")
                                    + " · Recuperable: ~" + mj.fmtMb(mj.resumenProc.recuperable_ram_mb)
                                    + " RAM / " + mj.fmtMb(mj.resumenProc.recuperable_vram_mb) + " VRAM"
                                color: Paleta.texto
                                font { family: EstiloPanel.fuente; pixelSize: 12; weight: Font.Medium }
                            }
                            BotonCompacto {
                                text: "Liberar →"
                                acento: mj.ram.alerta_baja ? Paleta.peligro : Paleta.aviso
                                destacado: true
                                onClicked: mj.pagina = 2
                            }
                        }
                    }

                    // Bento 4 anillos de telemetría
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: EstiloPanel.e3

                        TarjetaPanel {
                            Layout.fillWidth: true
                            acento: Paleta.acento2
                            relleno: EstiloPanel.e3
                            espaciado: EstiloPanel.e1
                            Anillo {
                                Layout.alignment: Qt.AlignHCenter
                                implicitWidth: 76; implicitHeight: 76
                                grosor: 6
                                valor: (mj.cpu.uso_pct ?? 0) / 100
                                color: (mj.cpu.temp ?? 0) >= 82 ? Paleta.peligro : Paleta.acento2
                                texto: (mj.cpu.uso_pct ?? 0) + "%"
                                etiqueta: "CPU"
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: (mj.cpu.mhz ?? 0) + " MHz · " + (mj.cpu.temp ?? 0) + "°C"
                                color: EstiloPanel.tenue
                                font { family: Paleta.mono; pixelSize: 11 }
                            }
                        }

                        TarjetaPanel {
                            Layout.fillWidth: true
                            acento: Paleta.acento
                            relleno: EstiloPanel.e3
                            espaciado: EstiloPanel.e1
                            Anillo {
                                Layout.alignment: Qt.AlignHCenter
                                implicitWidth: 76; implicitHeight: 76
                                grosor: 6
                                valor: (mj.gpu.uso_pct ?? 0) / 100
                                color: (mj.gpu.temp ?? 0) >= 82 ? Paleta.peligro : Paleta.acento
                                texto: (mj.gpu.uso_pct ?? 0) + "%"
                                etiqueta: "GPU"
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: (mj.gpu.sclk ?? "n/d") + " · " + (mj.gpu.ppt_w ?? 0) + "W"
                                color: EstiloPanel.tenue
                                font { family: Paleta.mono; pixelSize: 11 }
                            }
                        }

                        TarjetaPanel {
                            Layout.fillWidth: true
                            acento: (mj.vram.pct ?? 0) >= 75 ? Paleta.peligro : Paleta.aviso
                            relleno: EstiloPanel.e3
                            espaciado: EstiloPanel.e1
                            Anillo {
                                Layout.alignment: Qt.AlignHCenter
                                implicitWidth: 76; implicitHeight: 76
                                grosor: 6
                                valor: (mj.vram.pct ?? 0) / 100
                                color: (mj.vram.pct ?? 0) >= 75 ? Paleta.peligro : Paleta.aviso
                                texto: (mj.vram.pct ?? 0) + "%"
                                etiqueta: "VRAM"
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: mj.fmtMb(mj.vram.usada_mb) + " / " + mj.fmtMb(mj.vram.total_mb)
                                color: EstiloPanel.tenue
                                font { family: Paleta.mono; pixelSize: 11 }
                            }
                        }

                        TarjetaPanel {
                            Layout.fillWidth: true
                            acento: (mj.ram.pct ?? 0) >= 80 ? Paleta.peligro : Paleta.exito
                            relleno: EstiloPanel.e3
                            espaciado: EstiloPanel.e1
                            Anillo {
                                Layout.alignment: Qt.AlignHCenter
                                implicitWidth: 76; implicitHeight: 76
                                grosor: 6
                                valor: (mj.ram.pct ?? 0) / 100
                                color: (mj.ram.pct ?? 0) >= 80 ? Paleta.peligro : Paleta.exito
                                texto: (mj.ram.pct ?? 0) + "%"
                                etiqueta: "RAM"
                            }
                            Text {
                                Layout.alignment: Qt.AlignHCenter
                                text: mj.fmtMb(mj.ram.usada_mb) + " · z" + mj.fmtMb(mj.ram.zram_mb)
                                color: EstiloPanel.tenue
                                font { family: Paleta.mono; pixelSize: 11 }
                            }
                        }
                    }

                    // Fila inferior en 2 columnas equilibradas
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: EstiloPanel.e3

                        TarjetaPanel {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.alignment: Qt.AlignTop
                            relleno: EstiloPanel.e3
                            espaciado: EstiloPanel.e2
                            Etiqueta { text: "PERFIL RÁPIDO GLOBAL" }
                            GridLayout {
                                Layout.fillWidth: true
                                columns: 2
                                rowSpacing: EstiloPanel.e2
                                columnSpacing: EstiloPanel.e2
                                BotonPanel {
                                    text: "Máx. FPS · 540p"
                                    simbolo: "󰓅"
                                    tinte: Paleta.peligro
                                    destacado: mj.presetActual === "max_fps"
                                    enabled: !mj.ocupado
                                    onClicked: mj.ejecutar(["preset", "max_fps"])
                                }
                                BotonPanel {
                                    text: "Equilibrado · 720p"
                                    simbolo: "󰗑"
                                    tinte: Paleta.acento
                                    destacado: mj.presetActual === "equilibrado"
                                    enabled: !mj.ocupado
                                    onClicked: mj.ejecutar(["preset", "equilibrado"])
                                }
                                BotonPanel {
                                    text: "Nativo · 1080p"
                                    simbolo: "󰍹"
                                    tinte: Paleta.acento2
                                    destacado: mj.presetActual === "nativo"
                                    enabled: !mj.ocupado
                                    onClicked: mj.ejecutar(["preset", "nativo"])
                                }
                                BotonPanel {
                                    text: "Fresco · 40 FPS"
                                    simbolo: "󰔏"
                                    tinte: Paleta.exito
                                    destacado: mj.presetActual === "fresco"
                                    enabled: !mj.ocupado
                                    onClicked: mj.ejecutar(["preset", "fresco"])
                                }
                            }
                        }

                        TarjetaPanel {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.alignment: Qt.AlignTop
                            relleno: EstiloPanel.e3
                            espaciado: EstiloPanel.e2
                            Etiqueta { text: "SALUD DE LA PILA" }
                            Flow {
                                Layout.fillWidth: true
                                spacing: EstiloPanel.e2
                                Repeater {
                                    model: mj.salud
                                    Rectangle {
                                        required property var modelData
                                        radius: EstiloPanel.rChip
                                        implicitHeight: 24
                                        implicitWidth: sTxt.implicitWidth + 16
                                        color: modelData.ok ? Qt.alpha(Paleta.exito, 0.14) : Qt.alpha(Paleta.aviso, 0.16)
                                        border { width: 1; color: modelData.ok ? Qt.alpha(Paleta.exito, 0.42) : Qt.alpha(Paleta.aviso, 0.45) }
                                        Text {
                                            id: sTxt
                                            anchors.centerIn: parent
                                            text: (modelData.ok ? "✓ " : "! ") + modelData.nombre
                                            color: modelData.ok ? Paleta.exito : Paleta.aviso
                                            font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.Medium }
                                        }
                                        ToolTip.visible: sMa.containsMouse
                                        ToolTip.text: modelData.detalle || ""
                                        MouseArea { id: sMa; anchors.fill: parent; hoverEnabled: true }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── Pestaña 1: Biblioteca ─────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: mj.pagina === 1
                spacing: EstiloPanel.e3

                RowLayout {
                    Layout.fillWidth: true
                    spacing: EstiloPanel.e2
                    CampoPanel {
                        Layout.fillWidth: true
                        placeholderText: "Buscar juego en tu biblioteca…"
                        onTextChanged: mj.filtroJuego = text
                    }
                    Rectangle {
                        radius: height / 2
                        implicitHeight: 28
                        implicitWidth: cntTxt.implicitWidth + 16
                        color: EstiloPanel.relleno
                        border { width: 1; color: EstiloPanel.borde }
                        Text {
                            id: cntTxt
                            anchors.centerIn: parent
                            text: mj.juegosFiltrados.length + " juegos"
                            color: EstiloPanel.tenue
                            font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.Medium }
                        }
                    }
                    BotonCompacto {
                        text: "Actualizar"
                        enabled: !mj.ocupado
                        onClicked: mj.refrescar()
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: EstiloPanel.e3

                    // Lista de juegos
                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: EstiloPanel.e2
                        model: mj.juegosFiltrados
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        delegate: Item {
                            id: cardJuego
                            required property var modelData
                            readonly property bool sel: mj.juegoSeleccionado?.id === modelData.id
                            width: ListView.view.width
                            implicitHeight: 92

                            FondoSeleccion {
                                anchors.fill: parent
                                visible: cardJuego.sel
                                marca: true
                                tinte: Paleta.acento
                                encima: cardMa.containsMouse
                            }
                            Rectangle {
                                anchors.fill: parent
                                visible: !cardJuego.sel
                                radius: EstiloPanel.rControl
                                color: cardMa.containsMouse ? EstiloPanel.rellenoActivo : EstiloPanel.relleno
                                border { width: 1; color: EstiloPanel.borde }
                                Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
                            }
                            MouseArea {
                                id: cardMa
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mj.juegoSelId = cardJuego.modelData.id
                            }

                            RowLayout {
                                anchors { fill: parent; margins: EstiloPanel.e2; leftMargin: EstiloPanel.e3 }
                                spacing: EstiloPanel.e3

                                // Portada con badge de plataforma
                                Item {
                                    Layout.preferredWidth: 140
                                    Layout.preferredHeight: 76
                                    Rectangle {
                                        anchors.fill: parent
                                        radius: EstiloPanel.rChip
                                        clip: true
                                        color: EstiloPanel.rellenoActivo
                                        Image {
                                            anchors.fill: parent
                                            visible: (cardJuego.modelData.portada ?? "") !== ""
                                            source: cardJuego.modelData.portada ? "file://" + cardJuego.modelData.portada : ""
                                            fillMode: Image.PreserveAspectCrop
                                            asynchronous: true
                                        }
                                        Text {
                                            anchors.centerIn: parent
                                            visible: (cardJuego.modelData.portada ?? "") === ""
                                            text: "󰊗"
                                            color: Paleta.acento
                                            font { family: Paleta.fuente; pixelSize: 26 }
                                        }
                                        Rectangle {
                                            anchors { left: parent.left; bottom: parent.bottom; margins: 4 }
                                            radius: EstiloPanel.rPunto
                                            implicitHeight: 16
                                            implicitWidth: platTxt.implicitWidth + 8
                                            color: Qt.alpha(Paleta.fondo, 0.85)
                                            Text {
                                                id: platTxt
                                                anchors.centerIn: parent
                                                text: cardJuego.modelData.plataforma
                                                color: Paleta.texto
                                                font { family: EstiloPanel.fuente; pixelSize: 11 }
                                            }
                                        }
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: EstiloPanel.e1
                                    Text {
                                        Layout.fillWidth: true
                                        text: cardJuego.modelData.nombre
                                        elide: Text.ElideRight
                                        color: Paleta.texto
                                        font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold }
                                    }
                                    Text {
                                        text: (cardJuego.modelData.horas > 0 ? cardJuego.modelData.horas + " h jugadas" : "Sin registro")
                                            + (cardJuego.modelData.tamano_gb > 0 ? " · " + cardJuego.modelData.tamano_gb + " GB" : "")
                                        color: EstiloPanel.tenue
                                        font { family: Paleta.mono; pixelSize: 11 }
                                    }
                                    Flow {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        Rectangle {
                                            radius: EstiloPanel.rChip
                                            implicitHeight: 20
                                            implicitWidth: bRes.implicitWidth + 12
                                            color: Qt.alpha(Paleta.acento2, 0.16)
                                            Text {
                                                id: bRes
                                                anchors.centerIn: parent
                                                text: cardJuego.modelData.perfil?.FSR_RES === "native" ? "Nativo" : (cardJuego.modelData.perfil?.FSR_RES ?? "720p")
                                                color: Paleta.acento2
                                                font { family: EstiloPanel.fuente; pixelSize: 11 }
                                            }
                                        }
                                        Rectangle {
                                            visible: String(cardJuego.modelData.perfil?.FSR_FPS ?? "0") !== "0"
                                            radius: EstiloPanel.rChip
                                            implicitHeight: 20
                                            implicitWidth: bFps.implicitWidth + 12
                                            color: EstiloPanel.rellenoActivo
                                            Text {
                                                id: bFps
                                                anchors.centerIn: parent
                                                text: cardJuego.modelData.perfil?.FSR_FPS + " FPS"
                                                color: EstiloPanel.secundario
                                                font { family: EstiloPanel.fuente; pixelSize: 11 }
                                            }
                                        }
                                        Rectangle {
                                            visible: cardJuego.modelData.personalizado === true
                                            radius: EstiloPanel.rChip
                                            implicitHeight: 20
                                            implicitWidth: bPers.implicitWidth + 12
                                            color: Qt.alpha(Paleta.exito, 0.16)
                                            Text {
                                                id: bPers
                                                anchors.centerIn: parent
                                                text: "Personalizado"
                                                color: Paleta.exito
                                                font { family: EstiloPanel.fuente; pixelSize: 11 }
                                            }
                                        }
                                    }
                                }

                                BotonCompacto {
                                    text: "Jugar"
                                    destacado: true
                                    acento: Paleta.exito
                                    onClicked: mj.ejecutar(["lanzar", cardJuego.modelData.id])
                                }
                            }
                        }
                    }

                    // Configurador en caliente SIN desborde (cabecera fija + Flickable central + pie fijo)
                    TarjetaPanel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 368
                        Layout.minimumWidth: 320
                        clip: true
                        acento: Paleta.acento2
                        relleno: EstiloPanel.e3
                        espaciado: EstiloPanel.e2
                        visible: mj.juegoSeleccionado !== null

                        // Cabecera visual del juego (56 px)
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 56
                            Rectangle {
                                anchors.fill: parent
                                radius: EstiloPanel.rControl
                                clip: true
                                color: EstiloPanel.rellenoActivo
                                Image {
                                    anchors.fill: parent
                                    visible: (mj.juegoSeleccionado?.portada ?? "") !== ""
                                    source: mj.juegoSeleccionado?.portada ? "file://" + mj.juegoSeleccionado.portada : ""
                                    fillMode: Image.PreserveAspectCrop
                                    opacity: 0.42
                                    asynchronous: true
                                }
                                Rectangle {
                                    anchors.fill: parent
                                    gradient: Gradient {
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0; color: Qt.alpha(Paleta.fondo, 0.90) }
                                        GradientStop { position: 1; color: Qt.alpha(Paleta.fondo, 0.45) }
                                    }
                                }
                                ColumnLayout {
                                    anchors { fill: parent; leftMargin: EstiloPanel.e3; rightMargin: EstiloPanel.e3; topMargin: EstiloPanel.e2; bottomMargin: EstiloPanel.e2 }
                                    spacing: 0
                                    Text {
                                        Layout.fillWidth: true
                                        text: mj.juegoSeleccionado?.nombre ?? ""
                                        elide: Text.ElideRight
                                        color: Paleta.texto
                                        font { family: EstiloPanel.fuente; pixelSize: 16; weight: Font.DemiBold }
                                    }
                                    Text {
                                        text: "Perfil en caliente · sin cerrar Steam"
                                        color: EstiloPanel.secundario
                                        font { family: EstiloPanel.fuente; pixelSize: 11 }
                                    }
                                }
                            }
                        }

                        // Controles centrales con scroll seguro
                        Flickable {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            contentWidth: width
                            contentHeight: cfgCol.implicitHeight
                            ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                            ColumnLayout {
                                id: cfgCol
                                width: parent.width
                                spacing: EstiloPanel.e2

                                // Resolución y FPS en 2 columnas
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: EstiloPanel.e2
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        Etiqueta { text: "RESOLUCIÓN" }
                                        SelectorPanel {
                                            Layout.fillWidth: true
                                            model: mj.opcionesRes
                                            textRole: "label"
                                            currentIndex: mj.indicePorValor(mj.opcionesRes, mj.edRes)
                                            onActivated: idx => mj.edRes = mj.opcionesRes[idx].value
                                        }
                                    }
                                    ColumnLayout {
                                        Layout.fillWidth: true
                                        spacing: 4
                                        Etiqueta { text: "LÍMITE FPS" }
                                        SelectorPanel {
                                            Layout.fillWidth: true
                                            model: mj.opcionesFps
                                            textRole: "label"
                                            currentIndex: mj.indicePorValor(mj.opcionesFps, mj.edFps)
                                            onActivated: idx => mj.edFps = mj.opcionesFps[idx].value
                                        }
                                    }
                                }

                                // Nitidez FSR en chips seleccionables
                                Etiqueta { text: "NITIDEZ FSR" }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: EstiloPanel.e2
                                    Repeater {
                                        model: mj.opcionesNitidez
                                        BotonCompacto {
                                            required property var modelData
                                            Layout.fillWidth: true
                                            text: modelData.label
                                            destacado: mj.edNitidez === modelData.value
                                            acento: Paleta.acento2
                                            onClicked: mj.edNitidez = modelData.value
                                        }
                                    }
                                }

                                Rectangle { Layout.fillWidth: true; height: 1; color: EstiloPanel.borde }

                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { Layout.fillWidth: true; text: "MangoHud (FPS y temps)"; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 12 } }
                                    Interruptor { activo: mj.edHud; acento: Paleta.acento2; onAlternado: mj.edHud = !mj.edHud }
                                }
                                Rectangle { Layout.fillWidth: true; height: 1; color: EstiloPanel.borde }
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { Layout.fillWidth: true; text: "Steam Overlay"; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 12 } }
                                    Interruptor { activo: mj.edOverlay; acento: Paleta.acento; onAlternado: mj.edOverlay = !mj.edOverlay }
                                }
                                Rectangle { Layout.fillWidth: true; height: 1; color: EstiloPanel.borde }
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { Layout.fillWidth: true; text: "VRR (Adaptive Sync)"; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 12 } }
                                    Interruptor { activo: mj.edVrr; acento: Paleta.exito; onAlternado: mj.edVrr = !mj.edVrr }
                                }
                            }
                        }

                        // Barra de acciones FIJA abajo dentro de la tarjeta
                        Rectangle { Layout.fillWidth: true; height: 1; color: EstiloPanel.borde }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: EstiloPanel.e2
                            BotonPanel {
                                text: "Guardar perfil"
                                destacado: true
                                tinte: Paleta.acento2
                                enabled: !mj.ocupado
                                onClicked: mj.guardarPerfilJuego()
                            }
                            BotonCompacto {
                                text: "Restablecer"
                                enabled: !mj.ocupado && mj.juegoSeleccionado?.personalizado === true
                                onClicked: mj.ejecutar(["juego", "reset", mj.juegoSeleccionado.appid])
                            }
                        }
                        BotonPanel {
                            Layout.fillWidth: true
                            text: "Lanzar con Turbo"
                            simbolo: "󰓅"
                            destacado: true
                            tinte: Paleta.exito
                            enabled: !mj.ocupado
                            onClicked: mj.ejecutar(["lanzar", mj.juegoSeleccionado.id, "--turbo"])
                        }
                    }
                }
            }

            // ── Pestaña 2: Procesos ───────────────────────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: mj.pagina === 2
                spacing: EstiloPanel.e2

                TarjetaPanel {
                    id: tarjetaProcResumen
                    Layout.fillWidth: true
                    acento: Paleta.aviso
                    relleno: EstiloPanel.e3
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: EstiloPanel.e2
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: "Memoria recuperable: " + mj.fmtMb(mj.resumenProc.recuperable_ram_mb)
                                    + " RAM · " + mj.fmtMb(mj.resumenProc.recuperable_vram_mb) + " VRAM"
                                color: Paleta.texto
                                font { family: Paleta.mono; pixelSize: 13; bold: true }
                            }
                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: (mj.resumenProc.num_cerrables ?? 0) + " cerrables · "
                                    + (mj.resumenProc.num_recomendados ?? 0) + " pesados · "
                                    + (mj.resumenProc.num_pausados ?? 0) + " pausadas"
                                color: EstiloPanel.tenue
                                font { family: EstiloPanel.fuente; pixelSize: 11 }
                            }
                        }
                        BotonCompacto {
                            text: "Pausar pesados"
                            destacado: true
                            acento: Paleta.aviso
                            enabled: !mj.ocupado && (mj.resumenProc.num_recomendados ?? 0) > 0
                            onClicked: mj.ejecutar(["pausar-pesados"])
                        }
                        BotonCompacto {
                            text: mj.confirmarCerrarPesados ? "Confirmar cierre" : "Cerrar pesados"
                            acento: Paleta.peligro
                            confirmando: mj.confirmarCerrarPesados
                            enabled: !mj.ocupado && (mj.resumenProc.num_recomendados ?? 0) > 0
                            onClicked: {
                                if (!mj.confirmarCerrarPesados) {
                                    mj.limpiarConfirmaciones();
                                    mj.confirmarCerrarPesados = true;
                                } else {
                                    mj.ejecutar(["cerrar-pesados"]);
                                }
                            }
                        }
                        BotonCompacto {
                            text: "Reanudar"
                            acento: Paleta.exito
                            visible: (mj.resumenProc.num_pausados ?? 0) > 0
                            enabled: !mj.ocupado
                            onClicked: mj.ejecutar(["reanudar-todos"])
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: EstiloPanel.e2
                    CampoPanel {
                        id: campoFiltroProc
                        Layout.fillWidth: true
                        text: mj.filtroProcTexto
                        placeholderText: "Filtrar procesos o apps (ej. zapzap, discord)…"
                        onTextChanged: mj.filtroProcTexto = text
                    }
                    Etiqueta { text: "ORDEN" }
                    BotonCompacto { text: "RAM"; destacado: mj.ordenProc === "ram"; onClicked: mj.ordenProc = "ram" }
                    BotonCompacto { text: "VRAM"; destacado: mj.ordenProc === "vram"; onClicked: mj.ordenProc = "vram" }
                    BotonCompacto { text: "Nombre"; destacado: mj.ordenProc === "nombre"; onClicked: mj.ordenProc = "nombre" }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: EstiloPanel.e2
                    BotonCompacto { text: "Cerrables"; destacado: mj.filtroProc === "cerrables"; acento: Paleta.acento; onClicked: mj.filtroProc = "cerrables" }
                    BotonCompacto { text: "Pesados"; destacado: mj.filtroProc === "recomendados"; acento: Paleta.aviso; onClicked: mj.filtroProc = "recomendados" }
                    BotonCompacto { text: "Pausados"; destacado: mj.filtroProc === "pausados"; acento: Paleta.acento2; onClicked: mj.filtroProc = "pausados" }
                    BotonCompacto { text: "Todos"; destacado: mj.filtroProc === "todos"; onClicked: mj.filtroProc = "todos" }
                    Item { Layout.fillWidth: true }
                    Rectangle {
                        radius: height / 2
                        implicitHeight: 24
                        implicitWidth: cntProcTxt.implicitWidth + 16
                        color: EstiloPanel.relleno
                        border { width: 1; color: EstiloPanel.borde }
                        Text {
                            id: cntProcTxt
                            anchors.centerIn: parent
                            text: mj.procesosFiltrados.length + " visibles"
                            color: EstiloPanel.tenue
                            font { family: Paleta.mono; pixelSize: 11 }
                        }
                    }
                }

                Rectangle {
                    visible: mj.resumenSeleccion.count > 0
                    Layout.fillWidth: true
                    implicitHeight: 40
                    radius: EstiloPanel.rControl
                    color: Qt.alpha(Paleta.acento2, 0.14)
                    border { width: 1; color: Qt.alpha(Paleta.acento2, 0.42) }
                    RowLayout {
                        anchors { fill: parent; leftMargin: EstiloPanel.e3; rightMargin: EstiloPanel.e2 }
                        spacing: EstiloPanel.e2
                        Text {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            text: mj.resumenSeleccion.count + " seleccionadas · ~"
                                + mj.fmtMb(mj.resumenSeleccion.ram_mb) + " RAM / "
                                + mj.fmtMb(mj.resumenSeleccion.vram_mb) + " VRAM"
                            color: Paleta.texto
                            font { family: Paleta.mono; pixelSize: 12; weight: Font.Medium }
                        }
                        BotonCompacto {
                            text: mj.confirmarLote ? "Confirmar lote" : "Cerrar selección"
                            acento: Paleta.peligro
                            destacado: true
                            confirmando: mj.confirmarLote
                            enabled: !mj.ocupado
                            onClicked: {
                                if (!mj.confirmarLote) {
                                    mj.limpiarConfirmaciones();
                                    mj.confirmarLote = true;
                                } else {
                                    const ids = mj.idsSeleccionados();
                                    if (ids.length > 0) mj.ejecutar(["cerrar-lote", ...ids]);
                                }
                            }
                        }
                        BotonCompacto {
                            text: "Limpiar"
                            onClicked: mj.limpiarSelProc()
                        }
                    }
                }

                ListView {
                    visible: mj.procesosFiltrados.length > 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: EstiloPanel.e2
                    model: mj.procesosFiltrados
                    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                    delegate: Rectangle {
                        id: filaProc
                        required property var modelData
                        readonly property bool marcada: !!(mj.seleccionProc && mj.seleccionProc[modelData.id])
                        readonly property bool esManual: modelData.solo_manual === true
                        readonly property bool esJuego: modelData.es_juego === true
                        width: ListView.view.width
                        implicitHeight: 64
                        radius: EstiloPanel.rControl
                        color: filaProc.marcada ? Qt.alpha(Paleta.acento2, 0.16)
                            : modelData.pausado ? Qt.alpha(Paleta.acento2, 0.12)
                            : modelData.recomendado ? Qt.alpha(Paleta.aviso, 0.08)
                            : EstiloPanel.relleno
                        border {
                            width: 1
                            color: filaProc.marcada ? Qt.alpha(Paleta.acento2, 0.55)
                                : modelData.pausado ? Qt.alpha(Paleta.acento2, 0.40)
                                : modelData.recomendado ? Qt.alpha(Paleta.aviso, 0.30)
                                : EstiloPanel.borde
                        }
                        Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }

                        RowLayout {
                            anchors { fill: parent; leftMargin: EstiloPanel.e3; rightMargin: EstiloPanel.e3 }
                            spacing: EstiloPanel.e2

                            Rectangle {
                                visible: filaProc.modelData.puede_cerrar === true
                                Layout.preferredWidth: 20
                                Layout.preferredHeight: 20
                                radius: EstiloPanel.rPunto
                                color: filaProc.marcada ? Paleta.acento2
                                    : chkMa.containsMouse ? EstiloPanel.rellenoActivo
                                    : EstiloPanel.superficie
                                border {
                                    width: 1
                                    color: filaProc.marcada ? Paleta.acento2
                                        : chkMa.containsMouse ? EstiloPanel.bordeFuerte
                                        : EstiloPanel.borde
                                }
                                Text {
                                    anchors.centerIn: parent
                                    visible: filaProc.marcada
                                    text: String.fromCodePoint(0xF012C)
                                    color: Paleta.fondo
                                    font { family: Paleta.mono; pixelSize: 12; bold: true }
                                }
                                MouseArea {
                                    id: chkMa
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: mj.toggleSelProc(filaProc.modelData.id)
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: EstiloPanel.e1
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: EstiloPanel.e2
                                    Text {
                                        Layout.maximumWidth: 220
                                        elide: Text.ElideRight
                                        text: filaProc.modelData.nombre
                                        color: Paleta.texto
                                        font { family: EstiloPanel.fuente; pixelSize: 13; weight: Font.DemiBold }
                                    }
                                    Text {
                                        text: filaProc.modelData.num_procesos + " proc · nice " + filaProc.modelData.nice
                                        color: EstiloPanel.tenue
                                        font { family: Paleta.mono; pixelSize: 11 }
                                    }
                                    Rectangle {
                                        visible: filaProc.modelData.pausado
                                            || filaProc.esJuego
                                            || filaProc.modelData.protegido
                                            || filaProc.modelData.recomendado
                                            || filaProc.esManual
                                        radius: EstiloPanel.rChip
                                        implicitHeight: 20
                                        implicitWidth: badgeTxt.implicitWidth + 12
                                        color: filaProc.modelData.pausado ? Qt.alpha(Paleta.acento2, 0.22)
                                            : filaProc.esJuego ? Qt.alpha(Paleta.exito, 0.18)
                                            : filaProc.modelData.protegido ? EstiloPanel.rellenoActivo
                                            : filaProc.modelData.recomendado ? Qt.alpha(Paleta.aviso, 0.22)
                                            : Qt.alpha(Paleta.acento, 0.18)
                                        Text {
                                            id: badgeTxt
                                            anchors.centerIn: parent
                                            text: filaProc.modelData.pausado ? "Pausado"
                                                : filaProc.esJuego ? "Juego"
                                                : filaProc.modelData.protegido ? "Protegido"
                                                : filaProc.modelData.recomendado ? "Alto consumo"
                                                : "Manual"
                                            color: filaProc.modelData.pausado ? Paleta.acento2
                                                : filaProc.esJuego ? Paleta.exito
                                                : filaProc.modelData.protegido ? EstiloPanel.tenue
                                                : filaProc.modelData.recomendado ? Paleta.aviso
                                                : Paleta.acento
                                            font { family: EstiloPanel.fuente; pixelSize: 11 }
                                        }
                                    }
                                    Rectangle {
                                        visible: (filaProc.modelData.flatpak_id ?? "") !== ""
                                        radius: EstiloPanel.rChip
                                        implicitHeight: 20
                                        implicitWidth: fpTxt.implicitWidth + 12
                                        color: EstiloPanel.rellenoActivo
                                        border { width: 1; color: EstiloPanel.borde }
                                        Text {
                                            id: fpTxt
                                            anchors.centerIn: parent
                                            text: "Flatpak"
                                            color: EstiloPanel.tenue
                                            font { family: EstiloPanel.fuente; pixelSize: 11 }
                                        }
                                    }
                                }
                                Rectangle {
                                    Layout.fillWidth: true
                                    Layout.maximumWidth: 320
                                    implicitHeight: 4
                                    radius: height / 2
                                    color: EstiloPanel.rellenoActivo
                                    Rectangle {
                                        height: parent.height
                                        width: Math.max(4, parent.width * Math.min(1, (filaProc.modelData.ram_mb ?? 0) / Math.max(1024, mj.ram.total_mb ?? 13312)))
                                        radius: height / 2
                                        color: filaProc.esJuego ? Paleta.exito
                                            : filaProc.modelData.recomendado ? Paleta.aviso
                                            : Paleta.acento2
                                    }
                                }
                            }

                            ColumnLayout {
                                Layout.preferredWidth: 104
                                spacing: 0
                                Text {
                                    Layout.alignment: Qt.AlignRight
                                    text: mj.fmtMb(filaProc.modelData.ram_mb)
                                    color: Paleta.texto
                                    font { family: Paleta.mono; pixelSize: 12; bold: true }
                                }
                                Text {
                                    Layout.alignment: Qt.AlignRight
                                    text: "VRAM " + mj.fmtMb(filaProc.modelData.vram_mb)
                                    color: (filaProc.modelData.vram_mb ?? 0) >= 80 ? Paleta.aviso : EstiloPanel.tenue
                                    font { family: Paleta.mono; pixelSize: 11 }
                                }
                            }

                            RowLayout {
                                spacing: EstiloPanel.e1
                                BotonCompacto {
                                    visible: filaProc.modelData.pausado || !filaProc.modelData.protegido
                                    text: filaProc.modelData.pausado ? "Reanudar" : "Pausar"
                                    acento: filaProc.modelData.pausado ? Paleta.exito : Paleta.acento2
                                    enabled: !mj.ocupado
                                    onClicked: mj.ejecutar(["proceso", filaProc.modelData.pausado ? "reanudar" : "pausar", filaProc.modelData.id])
                                }
                                BotonCompacto {
                                    visible: filaProc.modelData.puede_cerrar === true
                                    text: mj.confirmarCerrar === filaProc.modelData.id ? "Confirmar" : "Cerrar"
                                    acento: Paleta.peligro
                                    confirmando: mj.confirmarCerrar === filaProc.modelData.id
                                    enabled: !mj.ocupado
                                    onClicked: {
                                        if (mj.confirmarCerrar !== filaProc.modelData.id) {
                                            mj.limpiarConfirmaciones();
                                            mj.confirmarCerrar = filaProc.modelData.id;
                                        } else {
                                            mj.ejecutar(["proceso", "cerrar", filaProc.modelData.id]);
                                        }
                                    }
                                }
                                BotonCompacto {
                                    visible: filaProc.modelData.puede_cerrar === true
                                    text: mj.confirmarForzar === filaProc.modelData.id ? "Confirmar" : "Forzar"
                                    acento: Paleta.peligro
                                    confirmando: mj.confirmarForzar === filaProc.modelData.id
                                    enabled: !mj.ocupado
                                    onClicked: {
                                        if (mj.confirmarForzar !== filaProc.modelData.id) {
                                            mj.limpiarConfirmaciones();
                                            mj.confirmarForzar = filaProc.modelData.id;
                                        } else {
                                            mj.ejecutar(["proceso", "forzar", filaProc.modelData.id]);
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                TarjetaPanel {
                    id: tarjetaProcVacio
                    visible: mj.procesosFiltrados.length === 0
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    acento: Paleta.acento2
                    relleno: EstiloPanel.e4
                    ColumnLayout {
                        Layout.alignment: Qt.AlignCenter
                        spacing: EstiloPanel.e2
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: String.fromCodePoint(0xF035B)
                            color: EstiloPanel.tenue
                            font { family: Paleta.mono; pixelSize: 26 }
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: mj.filtroProcTexto.trim()
                                ? "Sin coincidencias para \"" + mj.filtroProcTexto.trim() + "\""
                                : "No hay procesos en este filtro"
                            color: Paleta.texto
                            font { family: EstiloPanel.fuente; pixelSize: 13; weight: Font.Medium }
                        }
                        RowLayout {
                            Layout.alignment: Qt.AlignHCenter
                            spacing: EstiloPanel.e2
                            BotonCompacto {
                                visible: mj.filtroProcTexto.trim() !== ""
                                text: "Limpiar filtro"
                                onClicked: campoFiltroProc.text = ""
                            }
                            BotonCompacto {
                                visible: mj.filtroProc !== "todos"
                                text: "Ver todos"
                                destacado: true
                                acento: Paleta.acento2
                                onClicked: {
                                    mj.filtroProc = "todos";
                                    campoFiltroProc.text = "";
                                }
                            }
                        }
                    }
                }
            }

            // ── Pestaña 3: Ajustes (2 columnas equilibradas) ──────────────
            RowLayout {
                anchors.fill: parent
                visible: mj.pagina === 3
                spacing: EstiloPanel.e3

                TarjetaPanel {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 58
                    clip: true
                    acento: Paleta.acento
                    relleno: EstiloPanel.e3
                    espaciado: EstiloPanel.e2

                    Etiqueta { text: "AUTOMATIZACIÓN AL JUGAR" }

                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        contentWidth: width
                        contentHeight: autoCol.implicitHeight
                        ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

                        ColumnLayout {
                            id: autoCol
                            width: parent.width
                            spacing: EstiloPanel.e2

                            Repeater {
                                model: [
                                    { clave: "AUTO_AVISO_JUEGO", titulo: "Aviso al abrir juego", desc: "Pregunta si cerrar apps abiertas para optimizar al máximo." },
                                    { clave: "AUTO_CONGELAR_NAVEGADORES", titulo: "Congelar navegadores sin audio", desc: "Pausa Opera GX / Firefox si no reproducen sonido." },
                                    { clave: "AUTO_CONGELAR_SPOTIFY", titulo: "Congelar Spotify en pausa", desc: "Si estás escuchando música, se mantiene activo." },
                                    { clave: "AUTO_CONGELAR_SYNCTHING", titulo: "Congelar Syncthing", desc: "Evita picos de CPU e I/O durante la partida." },
                                    { clave: "AUTO_EASYEFFECTS_BYPASS", titulo: "Bypass de EasyEffects", desc: "Baja latencia de audio y CPU (el sonido sigue)." },
                                    { clave: "FSR_HUD", titulo: "MangoHud global por defecto", desc: "Muestra FPS, frametimes y temperaturas." },
                                    { clave: "FSR_OVERLAY", titulo: "Steam Overlay global", desc: "Apagarlo puede dar +3 a +8% FPS y VRAM." }
                                ]
                                ColumnLayout {
                                    required property var modelData
                                    required property int index
                                    Layout.fillWidth: true
                                    spacing: EstiloPanel.e2
                                    Rectangle {
                                        visible: index > 0
                                        Layout.fillWidth: true
                                        height: 1
                                        color: EstiloPanel.borde
                                    }
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: EstiloPanel.e3
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            Text {
                                                text: modelData.titulo
                                                color: Paleta.texto
                                                font { family: EstiloPanel.fuente; pixelSize: 13; weight: Font.Medium }
                                            }
                                            Text {
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                text: modelData.desc
                                                color: EstiloPanel.tenue
                                                font { family: EstiloPanel.fuente; pixelSize: 11 }
                                            }
                                        }
                                        Interruptor {
                                            readonly property bool on: String(mj.prefs[modelData.clave] ?? "0") === "1"
                                            activo: on
                                            acento: Paleta.exito
                                            onAlternado: mj.ejecutar(["prefs", "guardar", "--" + modelData.clave + "=" + (on ? "0" : "1")])
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredWidth: 42
                    spacing: EstiloPanel.e3

                    TarjetaPanel {
                        Layout.fillWidth: true
                        acento: Paleta.acento2
                        relleno: EstiloPanel.e3
                        espaciado: EstiloPanel.e2
                        Etiqueta { text: "PERFIL DE ENERGÍA" }
                        Text {
                            text: mj.energia.cargador ? "Cargador conectado · potencia disponible" : "En batería · se prioriza autonomía"
                            color: EstiloPanel.tenue
                            font { family: EstiloPanel.fuente; pixelSize: 11 }
                        }
                        BotonPanel {
                            Layout.fillWidth: true
                            text: "Rendimiento"
                            simbolo: "󰓅"
                            tinte: Paleta.peligro
                            destacado: mj.energia.perfil === "performance"
                            onClicked: mj.ejecutar(["energia", "performance"])
                        }
                        BotonPanel {
                            Layout.fillWidth: true
                            text: "Equilibrado"
                            simbolo: "󰗑"
                            tinte: Paleta.acento2
                            destacado: mj.energia.perfil === "balanced"
                            onClicked: mj.ejecutar(["energia", "balanced"])
                        }
                        BotonPanel {
                            Layout.fillWidth: true
                            text: "Ahorro"
                            simbolo: "󰌪"
                            tinte: Paleta.exito
                            destacado: mj.energia.perfil === "power-saver"
                            onClicked: mj.ejecutar(["energia", "power-saver"])
                        }
                    }

                    TarjetaPanel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        acento: Paleta.exito
                        relleno: EstiloPanel.e3
                        espaciado: EstiloPanel.e2
                        Etiqueta { text: "MANTENIMIENTO Y STEAM" }
                        BotonPanel {
                            Layout.fillWidth: true
                            text: "Descongelar todo"
                            simbolo: "󰑐"
                            tinte: Paleta.exito
                            enabled: !mj.ocupado
                            onClicked: mj.ejecutar(["reanudar-todos"])
                        }
                        Text {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            text: "En Steam → Parámetros → Interfaz / Biblioteca, desactiva la aceleración por GPU en vistas web y activa Modo de bajo rendimiento para recuperar ~250 MiB de VRAM."
                            color: EstiloPanel.tenue
                            font { family: EstiloPanel.fuente; pixelSize: 11 }
                        }
                        Item { Layout.fillHeight: true }
                    }
                }
            }
        }

        // Pie de estado moderno con Teclas (nunca se superpone al contenido)
        RowLayout {
            Layout.fillWidth: true
            implicitHeight: 28
            spacing: EstiloPanel.e2
            Text {
                Layout.fillWidth: true
                text: mj.error ? mj.error : mj.mensaje
                elide: Text.ElideRight
                color: mj.error ? Paleta.peligro : EstiloPanel.tenue
                font { family: EstiloPanel.fuente; pixelSize: 11 }
            }
            PieAtajos {
                atajos: [
                    ["SUPER+ALT+G", "panel"],
                    ["SUPER+SHIFT+G", "rápido"],
                    ["Ctrl+1–4", "pestañas"],
                    ["Esc", "cerrar"]
                ]
            }
        }
    }
}
