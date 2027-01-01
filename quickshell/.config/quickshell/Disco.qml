// Estudio de almacenamiento (SUPER+CTRL+A): discos físicos y temperaturas, explorador jerárquico
// interactivo, limpieza segura por categorías y análisis de salud (archivos gigantes, duplicados, SMART).
//   Backend: ~/.config/hypr/scripts/disco_estudio.py (0% CPU y 0% I/O cuando el panel está cerrado)
//   Atajos: 1–4 pestañas · R refrescar · Retroceso subir carpeta · Esc cancelar confirmación / cerrar
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

Superpuesta {
    id: panel
    espacio: "disco"
    anchoTarjeta: 840
    alturaRelativa: 0.06
    panelCuidado: true
    acentoPanel: panel.colorAlerta(panel.principal?.alerta ?? "normal")

    readonly property string script: Quickshell.env("HOME") + "/.config/hypr/scripts/disco_estudio.py"

    property int pagina: 0                          // 0 Discos · 1 Explorador · 2 Limpieza · 3 Salud
    property var resumen: ({})
    property var desglose: ({})
    property bool cargado: false
    property bool cargandoResumen: false
    property bool cargandoDesglose: false
    property bool cargandoExplorar: false
    property bool cargandoLimpieza: false
    property bool cargandoSalud: false
    property bool cargandoDuplicados: false
    property string ocupacion: ""
    property string aviso: ""
    property bool avisoError: false

    // Explorador
    property string rutaActual: Quickshell.env("HOME")
    property var datosExplorador: null
    property var cacheExplorador: ({})              // cache en memoria mientras el panel esté abierto
    property bool vistaPesados: false               // false: carpetas/elementos · true: archivos más pesados
    property string rutaPendiente: ""
    property string errorExplorador: ""

    // Limpieza
    property var datosLimpieza: null
    property var seleccionados: ({})                // id -> bool
    property bool confirmandoLimpieza: false

    // Salud y análisis profundo
    property var datosSalud: null
    property var datosDuplicados: null
    property string errorDuplicados: ""

    // Confirmación para enviar a papelera (evita borrados accidentales)
    property string confirmandoPapelera: ""

    readonly property var principal: resumen.principal ?? null
    readonly property var sistema: resumen.sistema ?? null
    readonly property var discos: resumen.discos ?? []
    readonly property var entorno: resumen.entorno ?? ({ gestor_archivos: "xdg-open", terminal: "kitty", accesos_rapidos: [] })
    readonly property var accesos: entorno.accesos_rapidos ?? []
    readonly property var segmentos: desglose.segmentos ?? []

    readonly property var itemsLimpieza: datosLimpieza?.items ?? []
    readonly property real totalSeleccionado: {
        let sum = 0;
        for (const it of itemsLimpieza) {
            if (seleccionados[it.id]) sum += (it.bytes || 0);
        }
        return sum;
    }
    readonly property int countSeleccionados: {
        let n = 0;
        for (const it of itemsLimpieza) {
            if (seleccionados[it.id]) n++;
        }
        return n;
    }
    readonly property bool seleccionRequiereClave: {
        for (const it of itemsLimpieza) {
            if (seleccionados[it.id] && it.requiere_pkexec) return true;
        }
        return false;
    }

    function g(cp) { return String.fromCodePoint(cp); }

    function fmtBytes(b) {
        const v = Number(b || 0);
        if (v >= 1e12) return (v / 1e12).toFixed(2).replace(".", ",") + " TB";
        if (v >= 1e9) return (v / 1e9).toFixed(v >= 1e11 ? 0 : 1).replace(".", ",") + " GB";
        if (v >= 1e6) return (v / 1e6).toFixed(v >= 1e8 ? 0 : 1).replace(".", ",") + " MB";
        if (v >= 1e3) return Math.round(v / 1e3) + " KB";
        return Math.round(v) + " B";
    }

    function colorAlerta(alerta) {
        if (alerta === "peligro") return Paleta.peligro;
        if (alerta === "aviso") return Paleta.aviso;
        return Paleta.acento;
    }

    function colorSegmento(id) {
        if (id === "sistema") return Paleta.serie[0];
        if (id === "personal") return Paleta.serie[1];
        if (id === "caches") return Paleta.serie[3];
        return EstiloPanel.rellenoActivo;
    }

    function colorNivel(nivel) {
        if (nivel === "clave") return Paleta.aviso;
        if (nivel === "revisar") return Paleta.acento2;
        return Paleta.exito;
    }

    function etiquetaNivel(nivel) {
        if (nivel === "clave") return "Requiere clave";
        if (nivel === "revisar") return "Revisar";
        return "Seguro";
    }

    function iconoBus(bus) {
        if (bus === "NVMe") return g(0xF02CA);
        if (bus === "USB") return g(0xF129E);
        if (bus === "SD/MMC") return g(0xF07DC);
        return g(0xF02CA);
    }

    function iconoAcceso(kind) {
        if (kind === "home") return g(0xF02DC);
        if (kind === "root") return g(0xF02CA);
        if (kind === "downloads") return g(0xF01DA);
        if (kind === "cache") return g(0xF01B4);
        if (kind === "docs") return g(0xF0219);
        return g(0xF024B);
    }

    function rutaCorta(r) {
        if (!r) return "";
        const h = Quickshell.env("HOME");
        if (r === h) return "~";
        if (r.startsWith(h + "/")) return "~" + r.slice(h.length);
        return r;
    }

    function mostrarAviso(msg, esError) {
        if (!msg) return;
        aviso = msg;
        avisoError = !!esError;
        limpiarAviso.restart();
    }

    function abrirCarpetaExterna(ruta) {
        if (!ruta) return;
        const fm = entorno.gestor_archivos || "xdg-open";
        Quickshell.execDetached([fm, ruta]);
    }

    function abrirTerminalEn(ruta) {
        if (!ruta) return;
        const term = entorno.terminal || "kitty";
        if (term === "kitty") Quickshell.execDetached([term, "--directory", ruta]);
        else if (term === "alacritty" || term === "foot") Quickshell.execDetached([term, "--working-directory", ruta]);
        else Quickshell.execDetached([term, "-e", "sh", "-c", 'cd "$1" && exec "${SHELL:-sh}"', "_", ruta]);
    }

    function copiarRuta(ruta) {
        if (!ruta) return;
        Quickshell.execDetached(["wl-copy", "--", ruta]);
        mostrarAviso("Ruta copiada al portapapeles.", false);
    }

    function abrirEn(nombrePagina) {
        const mapa = { discos: 0, unidades: 0, explorador: 1, espacio: 1, limpieza: 2, limpiar: 2, salud: 3 };
        if (nombrePagina !== undefined && mapa[nombrePagina] !== undefined) pagina = mapa[nombrePagina];
        abierto = true;
    }

    function detenerTodo() {
        timerExplorar.stop();
        limpiarAviso.stop();
        procResumen.running = false;
        procDesglose.running = false;
        procExplorar.running = false;
        procLimpieza.running = false;
        procSalud.running = false;
        procDuplicados.running = false;
        procAccion.running = false;
        cargandoResumen = false;
        cargandoDesglose = false;
        cargandoExplorar = false;
        cargandoLimpieza = false;
        cargandoSalud = false;
        cargandoDuplicados = false;
        ocupacion = "";
        confirmandoLimpieza = false;
        confirmandoPapelera = "";
        rutaPendiente = "";
    }

    function cargarResumen() {
        if (!abierto || procResumen.running) return;
        cargandoResumen = true;
        procResumen.command = [script, "resumen"];
        procResumen.running = true;
    }

    function cargarDesglose() {
        if (!abierto || procDesglose.running) return;
        cargandoDesglose = true;
        procDesglose.command = [script, "desglose"];
        procDesglose.running = true;
    }

    function explorar(ruta, forzar) {
        if (!abierto || !ruta) return;
        rutaActual = ruta;
        errorExplorador = "";
        confirmandoPapelera = "";
        if (!forzar && cacheExplorador[ruta]) {
            if (procExplorar.running) procExplorar.running = false;
            cargandoExplorar = false;
            datosExplorador = cacheExplorador[ruta];
            return;
        }
        rutaPendiente = ruta;
        cargandoExplorar = true;
        if (procExplorar.running) {
            procExplorar.running = false;
            timerExplorar.restart();
        } else {
            lanzarExplorador(ruta);
        }
    }

    function lanzarExplorador(ruta) {
        if (!abierto || !ruta) return;
        procExplorar.rutaSolicitada = ruta;
        procExplorar.command = [script, "explorar", ruta];
        procExplorar.running = true;
    }

    function cargarLimpieza(forzar) {
        if (!abierto) return;
        if (!forzar && datosLimpieza) return;
        if (procLimpieza.running) procLimpieza.running = false;
        cargandoLimpieza = true;
        confirmandoLimpieza = false;
        procLimpieza.command = [script, "escanear-limpieza"];
        procLimpieza.running = true;
    }

    function cargarSalud(smartElevado, forzar) {
        if (!abierto) return;
        if (!forzar && !smartElevado && datosSalud) return;
        if (procSalud.running) procSalud.running = false;
        cargandoSalud = true;
        const cmd = [script, "salud"];
        if (smartElevado) cmd.push("--smart-elevado");
        procSalud.command = cmd;
        procSalud.running = true;
    }

    function buscarDuplicados() {
        if (!abierto) return;
        if (procDuplicados.running) {
            procDuplicados.running = false;
            cargandoDuplicados = false;
            mostrarAviso("Búsqueda de duplicados cancelada.", false);
            return;
        }
        errorDuplicados = "";
        cargandoDuplicados = true;
        procDuplicados.command = [script, "duplicados", Quickshell.env("HOME")];
        procDuplicados.running = true;
    }

    function refrescarTodo() {
        cacheExplorador = ({});
        confirmandoLimpieza = false;
        confirmandoPapelera = "";
        cargarResumen();
        cargarDesglose();
        if (pagina === 1) explorar(rutaActual, true);
        else if (pagina === 2) cargarLimpieza(true);
        else if (pagina === 3) cargarSalud(false, true);
    }

    function ejecutarAccion(args, etiqueta, postCallback) {
        if (procAccion.running) {
            mostrarAviso("Espera a que termine la operación actual…", false);
            return;
        }
        ocupacion = etiqueta || "Procesando…";
        procAccion.postCb = postCallback || null;
        procAccion.command = [script].concat(args);
        procAccion.running = true;
    }

    function pedirPapelera(ruta, nombre) {
        if (!ruta) return;
        if (confirmandoPapelera !== ruta) {
            confirmandoPapelera = ruta;
            return;
        }
        confirmandoPapelera = "";
        ejecutarAccion(["papelera", ruta], "Moviendo «" + (nombre || ruta) + "» a la Papelera…", (res) => {
            if (res && res.ok) {
                cacheExplorador = ({});
                cargarResumen();
                cargarDesglose();
                if (pagina === 1) explorar(rutaActual, true);
                if (pagina === 2) cargarLimpieza(true);
                if (pagina === 3) {
                    cargarSalud(false, true);
                    if (datosDuplicados) {
                        const gruposFiltrados = (datosDuplicados.grupos || []).map(g => {
                            const arch = (g.archivos || []).filter(a => a.ruta !== ruta);
                            return Object.assign({}, g, { archivos: arch, copias: arch.length, ahorro: g.bytes * Math.max(0, arch.length - 1) });
                        }).filter(g => g.copias >= 2);
                        const ahorro = gruposFiltrados.reduce((s, g) => s + g.ahorro, 0);
                        datosDuplicados = Object.assign({}, datosDuplicados, { grupos: gruposFiltrados, total_grupos: gruposFiltrados.length, ahorro_potencial: ahorro });
                    }
                }
            }
        });
    }

    function alternarSeleccion(id) {
        const copia = Object.assign({}, seleccionados);
        copia[id] = !copia[id];
        seleccionados = copia;
        confirmandoLimpieza = false;
    }

    function seleccionarSoloSeguros() {
        const copia = {};
        for (const it of itemsLimpieza) {
            copia[it.id] = (it.nivel === "seguro" && (it.bytes > 0 || it.elementos > 0) && it.id !== "papelera");
        }
        seleccionados = copia;
        confirmandoLimpieza = false;
    }

    function limpiarSeleccion() {
        seleccionados = ({});
        confirmandoLimpieza = false;
    }

    function ejecutarLimpiezaSeleccionada() {
        const ids = itemsLimpieza.filter(it => seleccionados[it.id]).map(it => it.id);
        if (ids.length === 0) return;
        confirmandoLimpieza = false;
        const etq = seleccionRequiereClave ? "Esperando autorización y limpiando…" : "Limpiando elementos seleccionados…";
        ejecutarAccion(["limpiar", ids.join(",")], etq, () => {
            cacheExplorador = ({});
            cargarResumen();
            cargarDesglose();
            cargarLimpieza(true);
        });
    }

    onPaginaChanged: {
        confirmandoPapelera = "";
        confirmandoLimpieza = false;
        if (!abierto) return;
        if (pagina === 1 && !datosExplorador) explorar(rutaActual, false);
        else if (pagina === 2 && !datosLimpieza) cargarLimpieza(false);
        else if (pagina === 3 && !datosSalud) cargarSalud(false, false);
    }

    onAbiertoChanged: {
        if (!abierto) {
            detenerTodo();
            aviso = "";
            avisoError = false;
        }
    }

    onAbriendose: {
        aviso = "";
        avisoError = false;
        confirmandoLimpieza = false;
        confirmandoPapelera = "";
        cargarResumen();
        cargarDesglose();
        if (pagina === 1) explorar(rutaActual, false);
        else if (pagina === 2) cargarLimpieza(false);
        else if (pagina === 3) cargarSalud(false, false);
        Qt.callLater(() => contenidoPrincipal.forceActiveFocus());
    }

    Timer {
        id: limpiarAviso
        interval: 4000
        onTriggered: { panel.aviso = ""; panel.avisoError = false; }
    }

    Timer {
        id: timerExplorar
        interval: 25
        onTriggered: if (panel.abierto && panel.rutaPendiente !== "") panel.lanzarExplorador(panel.rutaPendiente)
    }

    Process {
        id: procResumen
        stdout: StdioCollector { id: outResumen }
        onExited: (codigo) => {
            panel.cargandoResumen = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outResumen.text.trim());
                if (obj && obj.ok) {
                    panel.resumen = obj;
                    panel.cargado = true;
                }
            } catch (e) {
                if (codigo !== 0) panel.mostrarAviso("No se pudo leer la lista de discos.", true);
            }
        }
    }

    Process {
        id: procDesglose
        stdout: StdioCollector { id: outDesglose }
        onExited: () => {
            panel.cargandoDesglose = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outDesglose.text.trim());
                if (obj && obj.ok) panel.desglose = obj;
            } catch (e) {}
        }
    }

    Process {
        id: procExplorar
        property string rutaSolicitada: ""
        stdout: StdioCollector { id: outExplorar }
        onExited: (codigo) => {
            if (procExplorar.rutaSolicitada !== panel.rutaActual) return;
            panel.cargandoExplorar = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outExplorar.text.trim());
                if (obj && obj.ok) {
                    panel.datosExplorador = obj;
                    panel.errorExplorador = "";
                    const copia = Object.assign({}, panel.cacheExplorador);
                    copia[obj.ruta] = obj;
                    panel.cacheExplorador = copia;
                } else if (obj && !obj.cancelado) {
                    panel.errorExplorador = obj.error || "No se pudo explorar esta ruta.";
                }
            } catch (e) {
                if (codigo !== 0 && codigo !== 143) panel.errorExplorador = "Error al analizar la carpeta.";
            }
        }
    }

    Process {
        id: procLimpieza
        stdout: StdioCollector { id: outLimpieza }
        onExited: () => {
            panel.cargandoLimpieza = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outLimpieza.text.trim());
                if (obj && obj.ok) {
                    panel.datosLimpieza = obj;
                    const sel = {};
                    for (const it of (obj.items || [])) {
                        if (it.seleccionado) sel[it.id] = true;
                    }
                    panel.seleccionados = sel;
                }
            } catch (e) {
                panel.mostrarAviso("No se pudo escanear el espacio recuperable.", true);
            }
        }
    }

    Process {
        id: procSalud
        stdout: StdioCollector { id: outSalud }
        onExited: () => {
            panel.cargandoSalud = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outSalud.text.trim());
                if (obj && obj.smart) {
                    panel.datosSalud = obj;
                    if (obj.cancelado && obj.mensaje) panel.mostrarAviso(obj.mensaje, false);
                }
            } catch (e) {
                panel.mostrarAviso("No se pudo analizar la salud del almacenamiento.", true);
            }
        }
    }

    Process {
        id: procDuplicados
        stdout: StdioCollector { id: outDuplicados }
        onExited: (codigo) => {
            panel.cargandoDuplicados = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outDuplicados.text.trim());
                if (obj && obj.ok) {
                    panel.datosDuplicados = obj;
                    panel.errorDuplicados = "";
                } else if (obj && !obj.cancelado) {
                    panel.errorDuplicados = obj.error || "No se pudo completar la búsqueda.";
                }
            } catch (e) {
                if (codigo !== 0 && codigo !== 143) panel.errorDuplicados = "Error al buscar archivos duplicados.";
            }
        }
    }

    Process {
        id: procAccion
        property var postCb: null
        stdout: StdioCollector { id: outAccion }
        stderr: StdioCollector { id: errAccion }
        onExited: (codigo) => {
            const cb = procAccion.postCb;
            procAccion.postCb = null;
            panel.ocupacion = "";
            if (!panel.abierto) return;
            let parsed = null;
            const raw = outAccion.text.trim();
            if (raw) {
                try { parsed = JSON.parse(raw.split("\n").pop()); } catch (e) {}
            }
            if (parsed) {
                if (parsed.cancelado) panel.mostrarAviso(parsed.mensaje || "Operación cancelada.", false);
                else if (parsed.ok) panel.mostrarAviso(parsed.mensaje || "Completado.", false);
                else panel.mostrarAviso(parsed.error || parsed.mensaje || "No se pudo completar la operación.", true);
                if (cb) cb(parsed);
            } else if (codigo !== 0) {
                panel.mostrarAviso(errAccion.text.trim() || "No se pudo completar la operación.", true);
            }
        }
    }

    ColumnLayout {
        id: contenidoPrincipal
        width: parent.width
        spacing: 12
        focus: true

        Keys.onPressed: (e) => {
            if (e.key === Qt.Key_Escape) {
                if (panel.confirmandoLimpieza) { panel.confirmandoLimpieza = false; e.accepted = true; return; }
                if (panel.confirmandoPapelera !== "") { panel.confirmandoPapelera = ""; e.accepted = true; return; }
                panel.abierto = false;
                e.accepted = true;
                return;
            }
            if (e.isAutoRepeat) return;
            if (e.key === Qt.Key_1 || e.text === "1") { panel.pagina = 0; e.accepted = true; }
            else if (e.key === Qt.Key_2 || e.text === "2") { panel.pagina = 1; e.accepted = true; }
            else if (e.key === Qt.Key_3 || e.text === "3") { panel.pagina = 2; e.accepted = true; }
            else if (e.key === Qt.Key_4 || e.text === "4") { panel.pagina = 3; e.accepted = true; }
            else if (e.key === Qt.Key_R) { panel.refrescarTodo(); e.accepted = true; }
            else if (e.key === Qt.Key_Backspace && panel.pagina === 1 && panel.datosExplorador?.padre) {
                panel.explorar(panel.datosExplorador.padre, false);
                e.accepted = true;
            }
        }

        // ── Cabecera del estudio ───────────────────────────────────────
        EncabezadoPanel {
            titulo: "Estudio de almacenamiento"
            seccion: panel.cargado
                ? (panel.principal?.modelo || "Almacenamiento") + (panel.principal?.fstype ? " · " + panel.principal.fstype : "") + (panel.entorno?.distro ? " · " + panel.entorno.distro : "")
                : "Analizando discos y particiones…"
            simbolo: panel.g(0xF02CA)
            tinte: panel.colorAlerta(panel.principal?.alerta ?? "normal")
            onCerrar: panel.abierto = false
        }

        // ── Punto focal: estado vivo + barra apilada por categorías ────
        TarjetaPanel {
            Layout.fillWidth: true
            relleno: EstiloPanel.e4
            espaciado: 12
            acento: panel.colorAlerta(panel.principal?.alerta ?? "normal")

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    implicitWidth: 40; implicitHeight: 40
                    radius: EstiloPanel.rControl
                    readonly property color tono: panel.colorAlerta(panel.principal?.alerta ?? "normal")
                    color: Qt.alpha(tono, .14)
                    border { width: 1; color: Qt.alpha(tono, .40) }
                    Text {
                        anchors.centerIn: parent
                        text: panel.g(0xF02CA)
                        color: parent.tono
                        font { family: Paleta.mono; pixelSize: 20 }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            text: panel.principal ? panel.fmtBytes(panel.principal.libre) + " libres" : "Midiendo…"
                            color: panel.principal?.alerta === "peligro" ? Paleta.peligro
                                : panel.principal?.alerta === "aviso" ? Paleta.aviso
                                : Paleta.texto
                            font { family: Paleta.mono; pixelSize: 20; weight: Font.DemiBold; features: { "tnum": 1 } }
                        }
                        Rectangle {
                            visible: !!panel.principal && (panel.principal.alerta === "aviso" || panel.principal.alerta === "peligro")
                            implicitHeight: 20; radius: height / 2
                            implicitWidth: lblAlertaHero.implicitWidth + 16
                            readonly property color tono: panel.colorAlerta(panel.principal?.alerta ?? "normal")
                            color: Qt.alpha(tono, .16)
                            border { width: 1; color: Qt.alpha(tono, .45) }
                            Text {
                                id: lblAlertaHero
                                anchors.centerIn: parent
                                text: panel.principal?.alerta === "peligro" ? "Espacio crítico" : "Espacio justo"
                                color: parent.tono
                                font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.DemiBold }
                            }
                        }
                        Rectangle {
                            visible: panel.principal?.temperatura_c !== null && panel.principal?.temperatura_c !== undefined
                            implicitHeight: 20; radius: height / 2
                            implicitWidth: lblTempHero.implicitWidth + 16
                            color: EstiloPanel.rellenoActivo
                            border { width: 1; color: EstiloPanel.borde }
                            Text {
                                id: lblTempHero
                                anchors.centerIn: parent
                                text: Math.round(panel.principal?.temperatura_c ?? 0) + " °C"
                                color: (panel.principal?.temperatura_c ?? 0) >= 70 ? Paleta.peligro
                                    : (panel.principal?.temperatura_c ?? 0) >= 58 ? Paleta.aviso
                                    : EstiloPanel.secundario
                                font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                            }
                        }
                    }
                    Text {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: panel.principal
                            ? panel.fmtBytes(panel.principal.usado) + " usados de " + panel.fmtBytes(panel.principal.total)
                              + " (" + panel.principal.porcentaje.toFixed(1).replace(".", ",") + "%) · "
                              + (panel.principal.mountpoint || "/")
                            : "Calculando capacidad disponible…"
                        color: EstiloPanel.tenue
                        font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                    }
                }

                Row {
                    spacing: 8
                    BotonCompacto {
                        text: panel.cargandoResumen || panel.cargandoDesglose ? "Escaneando…" : "Reescanear"
                        enabled: !panel.cargandoResumen && !panel.cargandoDesglose
                        onClicked: panel.refrescarTodo()
                    }
                    BotonCompacto {
                        text: "Limpiar"
                        destacado: true
                        onClicked: panel.pagina = 2
                    }
                }
            }

            // Barra apilada por categorías (Sistema/Apps · Personal · Cachés · Disponible)
            Rectangle {
                id: pistaHero
                Layout.fillWidth: true
                implicitHeight: 12
                radius: height / 2
                color: EstiloPanel.relleno
                border { width: 1; color: EstiloPanel.borde }
                clip: true
                Row {
                    anchors { fill: parent; margins: 1 }
                    Repeater {
                        model: panel.segmentos.length > 0 ? panel.segmentos : (panel.principal ? [
                            { id: "sistema", bytes: panel.principal.usado },
                            { id: "libre", bytes: panel.principal.libre }
                        ] : [])
                        Rectangle {
                            required property var modelData
                            readonly property real totalRef: panel.desglose.total || panel.principal?.total || 1
                            height: pistaHero.height - 2
                            width: Math.max(0, (pistaHero.width - 2) * (modelData.bytes / totalRef))
                            color: panel.colorSegmento(modelData.id)
                            Behavior on width { NumberAnimation { duration: EstiloPanel.lento; easing.type: Easing.OutCubic } }
                        }
                    }
                }
            }

            // Leyenda compacta tabular
            Flow {
                Layout.fillWidth: true
                spacing: 16
                visible: panel.segmentos.length > 0 || panel.cargandoDesglose
                Text {
                    visible: panel.cargandoDesglose && panel.segmentos.length === 0
                    text: "Calculando desglose por categorías…"
                    color: EstiloPanel.tenue
                    font { family: EstiloPanel.fuente; pixelSize: 11 }
                }
                Repeater {
                    model: panel.segmentos
                    Row {
                        required property var modelData
                        spacing: 6
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 8; height: 8; radius: height / 2
                            color: panel.colorSegmento(modelData.id)
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: modelData.nombre
                            color: EstiloPanel.tenue
                            font { family: EstiloPanel.fuente; pixelSize: 11 }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: panel.fmtBytes(modelData.bytes)
                            color: Paleta.texto
                            font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                        }
                    }
                }
            }
        }

        // ── Banner de operación asíncrona o aviso ──────────────────────
        Rectangle {
            Layout.fillWidth: true
            visible: panel.ocupacion !== "" || panel.aviso !== ""
            implicitHeight: 32
            radius: EstiloPanel.rControl
            color: panel.ocupacion !== "" ? Qt.alpha(Paleta.acento, .12)
                : panel.avisoError ? Qt.alpha(Paleta.peligro, .14)
                : Qt.alpha(Paleta.exito, .12)
            border {
                width: 1
                color: panel.ocupacion !== "" ? Qt.alpha(Paleta.acento, .36)
                    : panel.avisoError ? Qt.alpha(Paleta.peligro, .42)
                    : Qt.alpha(Paleta.exito, .36)
            }
            RowLayout {
                anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                spacing: 8
                Text {
                    text: panel.ocupacion !== "" ? panel.g(0xF0450) : panel.avisoError ? panel.g(0xF0026) : panel.g(0xF012C)
                    color: panel.ocupacion !== "" ? Paleta.acento : panel.avisoError ? Paleta.peligro : Paleta.exito
                    font { family: Paleta.mono; pixelSize: 13 }
                }
                Text {
                    Layout.fillWidth: true
                    text: panel.ocupacion !== "" ? panel.ocupacion : panel.aviso
                    color: Paleta.texto
                    elide: Text.ElideRight
                    font { family: EstiloPanel.fuente; pixelSize: 12 }
                }
            }
        }

        // ── Navegación por 4 pestañas ──────────────────────────────────
        NavegacionPanel {
            actual: panel.pagina
            opciones: [
                { texto: "Discos", icono: panel.g(0xF02CA) },
                { texto: "Explorador", icono: panel.g(0xF024B) },
                { texto: "Limpieza", icono: panel.g(0xF01B4) },
                { texto: "Salud", icono: panel.g(0xF05E0) }
            ]
            onElegir: (i) => panel.pagina = i
        }

        // ── Contenido de pestañas ──────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            // ═══ PESTAÑA 0: DISCOS Y UNIDADES ═════════════════════════
            ColumnLayout {
                Layout.fillWidth: true
                visible: panel.pagina === 0
                spacing: 8

                TarjetaPanel {
                    Layout.fillWidth: true
                    visible: panel.discos.length === 0
                    relleno: EstiloPanel.e5
                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        text: panel.cargado ? "No se detectaron unidades físicas." : "Cargando unidades físicas…"
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 13 }
                    }
                }

                Repeater {
                    model: panel.pagina === 0 ? panel.discos : []
                    TarjetaPanel {
                        id: discoCard
                        required property var modelData
                        Layout.fillWidth: true
                        relleno: EstiloPanel.e3
                        espaciado: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Rectangle {
                                implicitWidth: 32; implicitHeight: 32
                                radius: EstiloPanel.rControl
                                color: discoCard.modelData.removible ? Qt.alpha(Paleta.acento2, .14) : EstiloPanel.rellenoActivo
                                Text {
                                    anchors.centerIn: parent
                                    text: panel.iconoBus(discoCard.modelData.bus)
                                    color: discoCard.modelData.removible ? Paleta.acento2 : Paleta.acento
                                    font { family: Paleta.mono; pixelSize: 16 }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                RowLayout {
                                    spacing: 8
                                    Text {
                                        text: discoCard.modelData.modelo
                                        color: Paleta.texto
                                        elide: Text.ElideRight
                                        font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold }
                                    }
                                    Rectangle {
                                        implicitHeight: 20; radius: height / 2
                                        implicitWidth: lblBus.implicitWidth + 12
                                        color: EstiloPanel.rellenoActivo
                                        border { width: 1; color: EstiloPanel.borde }
                                        Text {
                                            id: lblBus
                                            anchors.centerIn: parent
                                            text: discoCard.modelData.tipo_medio || discoCard.modelData.bus
                                            color: EstiloPanel.secundario
                                            font { family: Paleta.mono; pixelSize: 11 }
                                        }
                                    }
                                    Rectangle {
                                        visible: discoCard.modelData.temperatura_c !== null && discoCard.modelData.temperatura_c !== undefined
                                        implicitHeight: 20; radius: height / 2
                                        implicitWidth: lblTempD.implicitWidth + 12
                                        color: EstiloPanel.relleno
                                        border { width: 1; color: EstiloPanel.borde }
                                        Text {
                                            id: lblTempD
                                            anchors.centerIn: parent
                                            text: Math.round(discoCard.modelData.temperatura_c ?? 0) + " °C"
                                            color: (discoCard.modelData.temperatura_c ?? 0) >= 70 ? Paleta.peligro
                                                : (discoCard.modelData.temperatura_c ?? 0) >= 58 ? Paleta.aviso
                                                : EstiloPanel.tenue
                                            font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                                        }
                                    }
                                }
                                Text {
                                    text: discoCard.modelData.path + " · " + panel.fmtBytes(discoCard.modelData.size)
                                    color: EstiloPanel.tenue
                                    font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                                }
                            }
                            BotonCompacto {
                                visible: !!discoCard.modelData.puede_expulsar
                                text: "Expulsar"
                                acento: Paleta.aviso
                                enabled: panel.ocupacion === ""
                                onClicked: panel.ejecutarAccion(["expulsar", discoCard.modelData.path], "Expulsando " + discoCard.modelData.modelo + "…", () => panel.cargarResumen())
                            }
                        }

                        // Particiones
                        Repeater {
                            model: discoCard.modelData.particiones ?? []
                            Rectangle {
                                id: partRow
                                required property var modelData
                                readonly property color tono: panel.colorAlerta(modelData.alerta)
                                Layout.fillWidth: true
                                implicitHeight: partCol.implicitHeight + 16
                                radius: EstiloPanel.rControl
                                color: EstiloPanel.relleno
                                border { width: 1; color: EstiloPanel.borde }

                                ColumnLayout {
                                    id: partCol
                                    anchors { fill: parent; margins: 8 }
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 2
                                            RowLayout {
                                                spacing: 8
                                                Text {
                                                    text: partRow.modelData.mountpoint || partRow.modelData.label || partRow.modelData.name
                                                    color: Paleta.texto
                                                    elide: Text.ElideRight
                                                    font { family: EstiloPanel.fuente; pixelSize: 13; weight: Font.DemiBold }
                                                }
                                                Text {
                                                    visible: !!partRow.modelData.fstype
                                                    text: partRow.modelData.fstype
                                                    color: EstiloPanel.tenue
                                                    font { family: Paleta.mono; pixelSize: 11 }
                                                }
                                                Text {
                                                    text: partRow.modelData.path
                                                    color: EstiloPanel.apagado
                                                    font { family: Paleta.mono; pixelSize: 11 }
                                                }
                                            }
                                            Text {
                                                text: partRow.modelData.montada
                                                    ? panel.fmtBytes(partRow.modelData.usado) + " / " + panel.fmtBytes(partRow.modelData.total)
                                                      + " · " + panel.fmtBytes(partRow.modelData.libre) + " libres (" + partRow.modelData.porcentaje.toFixed(1).replace(".", ",") + "%)"
                                                    : partRow.modelData.es_swap ? "Espacio de intercambio"
                                                    : "Sin montar · " + panel.fmtBytes(partRow.modelData.size)
                                                color: EstiloPanel.tenue
                                                font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                                            }
                                        }

                                        Row {
                                            spacing: 4
                                            BotonCompacto {
                                                visible: !!partRow.modelData.montada
                                                text: "Explorar"
                                                onClicked: { panel.pagina = 1; panel.explorar(partRow.modelData.mountpoint, false); }
                                            }
                                            BotonCompacto {
                                                visible: !!partRow.modelData.montada
                                                text: "Abrir"
                                                onClicked: panel.abrirCarpetaExterna(partRow.modelData.mountpoint)
                                            }
                                            BotonCompacto {
                                                visible: !!partRow.modelData.montada
                                                text: "Terminal"
                                                onClicked: panel.abrirTerminalEn(partRow.modelData.mountpoint)
                                            }
                                            BotonCompacto {
                                                visible: !!partRow.modelData.puede_montar
                                                text: "Montar"
                                                destacado: true
                                                enabled: panel.ocupacion === ""
                                                onClicked: panel.ejecutarAccion(["montar", partRow.modelData.path], "Montando " + partRow.modelData.name + "…", () => panel.cargarResumen())
                                            }
                                            BotonCompacto {
                                                visible: !!partRow.modelData.puede_desmontar
                                                text: "Desmontar"
                                                enabled: panel.ocupacion === ""
                                                onClicked: panel.ejecutarAccion(["desmontar", partRow.modelData.path], "Desmontando " + partRow.modelData.name + "…", () => panel.cargarResumen())
                                            }
                                        }
                                    }

                                    // Barra proporcional de la partición
                                    Rectangle {
                                        visible: !!partRow.modelData.montada
                                        Layout.fillWidth: true
                                        implicitHeight: 6
                                        radius: height / 2
                                        color: EstiloPanel.rellenoActivo
                                        clip: true
                                        Rectangle {
                                            height: parent.height
                                            width: parent.width * Math.min(1, Math.max(0, (partRow.modelData.porcentaje || 0) / 100))
                                            radius: height / 2
                                            color: partRow.tono
                                            Behavior on width { NumberAnimation { duration: EstiloPanel.normal; easing.type: Easing.OutCubic } }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ═══ PESTAÑA 1: EXPLORADOR DE ESPACIO ═════════════════════
            ColumnLayout {
                Layout.fillWidth: true
                visible: panel.pagina === 1
                spacing: 8

                // Accesos rápidos dinámicos
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: panel.accesos
                        BotonCompacto {
                            required property var modelData
                            text: panel.iconoAcceso(modelData.kind) + "  " + modelData.nombre
                            destacado: panel.rutaActual === modelData.ruta
                            implicitHeight: 32
                            onClicked: panel.explorar(modelData.ruta, false)
                        }
                    }
                }

                // Breadcrumbs + subir + alternador carpetas / archivos pesados
                TarjetaPanel {
                    Layout.fillWidth: true
                    relleno: EstiloPanel.e2
                    espaciado: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        BotonCompacto {
                            text: panel.g(0xF004D)
                            implicitWidth: 32; implicitHeight: 32
                            leftPadding: 0; rightPadding: 0
                            enabled: !!(panel.datosExplorador?.padre)
                            ToolTip.visible: hovered; ToolTip.delay: 400
                            ToolTip.text: "Subir carpeta (Retroceso)"
                            onClicked: if (panel.datosExplorador?.padre) panel.explorar(panel.datosExplorador.padre, false)
                        }
                        Flickable {
                            Layout.fillWidth: true
                            implicitHeight: 32
                            contentWidth: filaCrumbs.implicitWidth
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            Row {
                                id: filaCrumbs
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 4
                                Repeater {
                                    model: panel.datosExplorador?.breadcrumbs ?? []
                                    Row {
                                        required property var modelData
                                        required property int index
                                        spacing: 4
                                        Text {
                                            visible: index > 0
                                            anchors.verticalCenter: parent.verticalCenter
                                            text: "/"
                                            color: EstiloPanel.apagado
                                            font { family: Paleta.mono; pixelSize: 12 }
                                        }
                                        BotonCompacto {
                                            text: modelData.nombre
                                            implicitHeight: 28
                                            leftPadding: 8; rightPadding: 8
                                            destacado: index === ((panel.datosExplorador?.breadcrumbs?.length ?? 1) - 1)
                                            onClicked: panel.explorar(modelData.ruta, false)
                                        }
                                    }
                                }
                            }
                        }
                        BotonCompacto {
                            text: panel.vistaPesados ? "Ver carpetas" : "Archivos pesados"
                            destacado: panel.vistaPesados
                            implicitHeight: 32
                            onClicked: panel.vistaPesados = !panel.vistaPesados
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            Layout.fillWidth: true
                            text: panel.cargandoExplorar ? "Escaneando " + panel.rutaCorta(panel.rutaActual) + "…"
                                : panel.errorExplorador !== "" ? panel.errorExplorador
                                : panel.datosExplorador
                                    ? panel.fmtBytes(panel.datosExplorador.total_bytes) + " en " + panel.datosExplorador.total_elementos + " archivos"
                                      + (panel.datosExplorador.omitidos_permiso > 0 ? " · " + panel.datosExplorador.omitidos_permiso + " omitidos por permiso" : "")
                                      + " · " + panel.datosExplorador.duracion_ms + " ms"
                                    : ""
                            color: panel.errorExplorador !== "" ? Paleta.peligro : EstiloPanel.tenue
                            elide: Text.ElideRight
                            font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                        }
                        BotonCompacto {
                            visible: panel.cargandoExplorar
                            text: "Cancelar"
                            acento: Paleta.peligro
                            implicitHeight: 28
                            onClicked: { procExplorar.running = false; panel.cargandoExplorar = false; }
                        }
                        BotonCompacto {
                            visible: !panel.cargandoExplorar
                            text: "Abrir aquí"
                            implicitHeight: 28
                            onClicked: panel.abrirCarpetaExterna(panel.rutaActual)
                        }
                    }
                }

                // Lista de resultados (carpetas/hijos o vista plana de archivos más pesados)
                TarjetaPanel {
                    id: cardExp
                    Layout.fillWidth: true
                    relleno: EstiloPanel.e2
                    espaciado: 4
                    readonly property var listaExp: panel.vistaPesados
                        ? (panel.datosExplorador?.archivos_pesados ?? [])
                        : (panel.datosExplorador?.hijos ?? [])

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 12; Layout.bottomMargin: 12
                        visible: !panel.cargandoExplorar && cardExp.listaExp.length === 0
                        text: panel.vistaPesados ? "No hay archivos para mostrar en esta ruta." : "Carpeta vacía o sin elementos accesibles."
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 12 }
                    }

                    Repeater {
                        model: panel.pagina === 1 ? cardExp.listaExp.slice(0, 40) : []
                        Rectangle {
                            id: expRow
                            required property var modelData
                            readonly property bool esDir: !!modelData.es_dir && !panel.vistaPesados
                            readonly property bool conf: panel.confirmandoPapelera === modelData.ruta
                            Layout.fillWidth: true
                            implicitHeight: 48
                            radius: EstiloPanel.rControl
                            color: sobreExp.hovered || conf ? EstiloPanel.rellenoActivo : "transparent"
                            Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }

                            // Barra proporcional sutil en el fondo de la fila
                            Rectangle {
                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 2 }
                                width: Math.max(0, (parent.width - 4) * Math.min(1, (expRow.modelData.porcentaje || 0) / 100))
                                radius: EstiloPanel.rChip
                                color: Qt.alpha(expRow.esDir ? Paleta.acento : Paleta.acento2, .08)
                            }

                            HoverHandler { id: sobreExp }

                            // Clic en cualquier parte libre de la fila navega dentro (debajo de los botones)
                            MouseArea {
                                anchors.fill: parent
                                enabled: expRow.esDir
                                cursorShape: expRow.esDir ? Qt.PointingHandCursor : Qt.ArrowCursor
                                onClicked: panel.explorar(expRow.modelData.ruta, false)
                            }

                            RowLayout {
                                anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                spacing: 8

                                Text {
                                    text: panel.g(expRow.esDir ? 0xF024B : 0xF0214)
                                    color: expRow.esDir ? Paleta.acento : EstiloPanel.secundario
                                    font { family: Paleta.mono; pixelSize: 16 }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        Layout.fillWidth: true
                                        text: expRow.modelData.nombre
                                        color: Paleta.texto
                                        elide: Text.ElideMiddle
                                        font { family: EstiloPanel.fuente; pixelSize: 13; weight: expRow.esDir ? Font.DemiBold : Font.Normal }
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        elide: Text.ElideMiddle
                                        text: panel.vistaPesados
                                            ? panel.rutaCorta(expRow.modelData.ruta)
                                            : (expRow.esDir ? expRow.modelData.elementos + " elementos" : "Archivo")
                                        color: EstiloPanel.tenue
                                        font { family: Paleta.mono; pixelSize: 11 }
                                    }
                                }

                                Row {
                                    visible: sobreExp.hovered || expRow.conf
                                    spacing: 4
                                    BotonCompacto {
                                        text: "Abrir"
                                        implicitHeight: 28
                                        leftPadding: 8; rightPadding: 8
                                        onClicked: panel.abrirCarpetaExterna(expRow.esDir ? expRow.modelData.ruta : expRow.modelData.ruta.slice(0, expRow.modelData.ruta.lastIndexOf("/")))
                                    }
                                    BotonCompacto {
                                        visible: expRow.esDir
                                        text: "Term"
                                        implicitHeight: 28
                                        leftPadding: 8; rightPadding: 8
                                        onClicked: panel.abrirTerminalEn(expRow.modelData.ruta)
                                    }
                                    BotonCompacto {
                                        text: "Copiar"
                                        implicitHeight: 28
                                        leftPadding: 8; rightPadding: 8
                                        onClicked: panel.copiarRuta(expRow.modelData.ruta)
                                    }
                                    BotonCompacto {
                                        visible: !expRow.modelData.protegida
                                        text: expRow.conf ? "¿Papelera?" : "Papelera"
                                        confirmando: expRow.conf
                                        acento: Paleta.peligro
                                        implicitHeight: 28
                                        leftPadding: 8; rightPadding: 8
                                        onClicked: panel.pedirPapelera(expRow.modelData.ruta, expRow.modelData.nombre)
                                    }
                                }

                                ColumnLayout {
                                    Layout.minimumWidth: 72
                                    spacing: 0
                                    Text {
                                        Layout.alignment: Qt.AlignRight
                                        text: panel.fmtBytes(expRow.modelData.bytes)
                                        color: Paleta.texto
                                        font { family: Paleta.mono; pixelSize: 12; weight: Font.DemiBold; features: { "tnum": 1 } }
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignRight
                                        text: (expRow.modelData.porcentaje || 0).toFixed(1).replace(".", ",") + "%"
                                        color: EstiloPanel.tenue
                                        font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ═══ PESTAÑA 2: LIMPIEZA SEGURA ═══════════════════════════
            ColumnLayout {
                Layout.fillWidth: true
                visible: panel.pagina === 2
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        Layout.fillWidth: true
                        text: panel.cargandoLimpieza ? "Calculando espacio recuperable…"
                            : "Recuperable detectado: " + panel.fmtBytes(panel.datosLimpieza?.total_recuperable ?? 0)
                        color: EstiloPanel.secundario
                        font { family: Paleta.mono; pixelSize: 12; features: { "tnum": 1 } }
                    }
                    BotonCompacto { text: "Solo seguros"; implicitHeight: 28; enabled: !panel.cargandoLimpieza; onClicked: panel.seleccionarSoloSeguros() }
                    BotonCompacto { text: "Ninguno"; implicitHeight: 28; enabled: !panel.cargandoLimpieza; onClicked: panel.limpiarSeleccion() }
                    BotonCompacto { text: "Reescanear"; implicitHeight: 28; enabled: !panel.cargandoLimpieza; onClicked: panel.cargarLimpieza(true) }
                }

                TarjetaPanel {
                    Layout.fillWidth: true
                    relleno: EstiloPanel.e2
                    espaciado: 6

                    Text {
                        Layout.alignment: Qt.AlignHCenter
                        Layout.topMargin: 12; Layout.bottomMargin: 12
                        visible: panel.cargandoLimpieza && panel.itemsLimpieza.length === 0
                        text: "Escaneando papelera, cachés, paquetes y herramientas de desarrollo…"
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 12 }
                    }

                    Repeater {
                        model: panel.pagina === 2 ? panel.itemsLimpieza : []
                        Rectangle {
                            id: cleanRow
                            required property var modelData
                            readonly property bool marcado: !!panel.seleccionados[modelData.id]
                            readonly property bool vacio: (modelData.bytes || 0) === 0 && (modelData.elementos || 0) === 0
                            Layout.fillWidth: true
                            implicitHeight: cleanLay.implicitHeight + 16
                            radius: EstiloPanel.rControl
                            color: marcado ? EstiloPanel.seleccionado : sobreClean.hovered ? EstiloPanel.relleno : "transparent"
                            border { width: 1; color: marcado ? EstiloPanel.bordeSeleccion : EstiloPanel.borde }
                            Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }

                            HoverHandler { id: sobreClean }

                            RowLayout {
                                id: cleanLay
                                anchors { fill: parent; margins: 8 }
                                spacing: 12

                                // Checkbox estilizado
                                Rectangle {
                                    implicitWidth: 20; implicitHeight: 20
                                    radius: EstiloPanel.rChip
                                    color: cleanRow.marcado ? Paleta.acento : EstiloPanel.relleno
                                    border { width: 1; color: cleanRow.marcado ? Paleta.acento : EstiloPanel.bordeFuerte }
                                    opacity: cleanRow.vacio ? .4 : 1
                                    Text {
                                        anchors.centerIn: parent
                                        visible: cleanRow.marcado
                                        text: panel.g(0xF012C)
                                        color: Paleta.sobreAcento
                                        font { family: Paleta.mono; pixelSize: 12; bold: true }
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        enabled: !cleanRow.vacio
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: panel.alternarSeleccion(cleanRow.modelData.id)
                                    }
                                }

                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    RowLayout {
                                        spacing: 8
                                        Text {
                                            text: cleanRow.modelData.nombre
                                            color: cleanRow.vacio ? EstiloPanel.tenue : Paleta.texto
                                            font { family: EstiloPanel.fuente; pixelSize: 13; weight: Font.DemiBold }
                                        }
                                        Rectangle {
                                            implicitHeight: 18; radius: height / 2
                                            implicitWidth: lblNiv.implicitWidth + 12
                                            readonly property color tono: panel.colorNivel(cleanRow.modelData.nivel)
                                            color: Qt.alpha(tono, .14)
                                            border { width: 1; color: Qt.alpha(tono, .36) }
                                            Text {
                                                id: lblNiv
                                                anchors.centerIn: parent
                                                text: panel.etiquetaNivel(cleanRow.modelData.nivel)
                                                color: parent.tono
                                                font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.Medium }
                                            }
                                        }
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: cleanRow.modelData.detalle
                                        color: EstiloPanel.tenue
                                        elide: Text.ElideRight
                                        font { family: EstiloPanel.fuente; pixelSize: 11 }
                                    }
                                }

                                ColumnLayout {
                                    Layout.minimumWidth: 80
                                    spacing: 0
                                    Text {
                                        Layout.alignment: Qt.AlignRight
                                        text: cleanRow.vacio ? "0 B" : panel.fmtBytes(cleanRow.modelData.bytes)
                                        color: cleanRow.vacio ? EstiloPanel.apagado : Paleta.texto
                                        font { family: Paleta.mono; pixelSize: 12; weight: Font.DemiBold; features: { "tnum": 1 } }
                                    }
                                    Text {
                                        Layout.alignment: Qt.AlignRight
                                        visible: cleanRow.modelData.elementos > 0
                                        text: cleanRow.modelData.elementos + " elem."
                                        color: EstiloPanel.tenue
                                        font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                                    }
                                }
                            }

                            MouseArea {
                                anchors { left: parent.left; top: parent.top; bottom: parent.bottom; right: parent.right }
                                enabled: !cleanRow.vacio
                                cursorShape: Qt.PointingHandCursor
                                onClicked: panel.alternarSeleccion(cleanRow.modelData.id)
                            }
                        }
                    }
                }

                // Barra inferior de resumen y confirmación explícita
                TarjetaPanel {
                    Layout.fillWidth: true
                    relleno: EstiloPanel.e3
                    espaciado: 8
                    acento: panel.confirmandoLimpieza ? Paleta.peligro : Paleta.acento

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Text {
                                text: "Total seleccionado a liberar: " + panel.fmtBytes(panel.totalSeleccionado)
                                color: Paleta.texto
                                font { family: Paleta.mono; pixelSize: 14; weight: Font.DemiBold; features: { "tnum": 1 } }
                            }
                            Text {
                                text: panel.countSeleccionados === 0
                                    ? "Marca las categorías que quieras limpiar. Nunca se tocan navegadores, dictado ni memoria."
                                    : panel.seleccionRequiereClave
                                        ? panel.countSeleccionados + " categoría(s) · Pedirá contraseña (pkexec) una sola vez para las tareas del sistema."
                                        : panel.countSeleccionados + " categoría(s) de usuario seleccionadas."
                                color: panel.seleccionRequiereClave ? Paleta.aviso : EstiloPanel.tenue
                                elide: Text.ElideRight
                                font { family: EstiloPanel.fuente; pixelSize: 11 }
                            }
                        }

                        BotonCompacto {
                            visible: !panel.confirmandoLimpieza
                            text: "Limpiar selección"
                            destacado: panel.countSeleccionados > 0
                            enabled: panel.countSeleccionados > 0 && panel.ocupacion === ""
                            onClicked: panel.confirmandoLimpieza = true
                        }
                        Row {
                            visible: panel.confirmandoLimpieza
                            spacing: 6
                            BotonCompacto {
                                text: "Cancelar"
                                onClicked: panel.confirmandoLimpieza = false
                            }
                            BotonCompacto {
                                text: "Confirmar y liberar"
                                confirmando: true
                                acento: Paleta.peligro
                                enabled: panel.ocupacion === ""
                                onClicked: panel.ejecutarLimpiezaSeleccionada()
                            }
                        }
                    }
                }
            }

            // ═══ PESTAÑA 3: SALUD Y ANÁLISIS PROFUNDO ═════════════════
            ColumnLayout {
                Layout.fillWidth: true
                visible: panel.pagina === 3
                spacing: 8

                // SMART / desgaste y temperaturas
                TarjetaPanel {
                    Layout.fillWidth: true
                    relleno: EstiloPanel.e3
                    espaciado: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            Layout.fillWidth: true
                            text: "Salud y desgaste de discos"
                            color: Paleta.texto
                            font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold }
                        }
                        BotonCompacto {
                            visible: !!(panel.datosSalud?.smart?.requiere_privilegios) && !!(panel.datosSalud?.smart?.tiene_pkexec)
                            text: "Consultar SMART (clave)"
                            enabled: !panel.cargandoSalud
                            onClicked: panel.cargarSalud(true, true)
                        }
                    }

                    Text {
                        visible: panel.cargandoSalud && !panel.datosSalud
                        text: "Leyendo sensores e información de salud…"
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 12 }
                    }

                    Repeater {
                        model: panel.pagina === 3 ? (panel.datosSalud?.smart?.discos ?? []) : []
                        Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 44
                            radius: EstiloPanel.rControl
                            color: EstiloPanel.relleno
                            border { width: 1; color: EstiloPanel.borde }
                            RowLayout {
                                anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                                spacing: 12
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    Text {
                                        text: modelData.modelo + " · " + modelData.path
                                        color: Paleta.texto
                                        font { family: EstiloPanel.fuente; pixelSize: 13; weight: Font.Medium }
                                    }
                                    Text {
                                        text: modelData.requiere_privilegios
                                            ? "SMART requiere permisos de administrador (usa el botón superior para consultarlo con pkexec)."
                                            : (modelData.estado_smart
                                               + (modelData.desgaste_pct !== null ? " · Desgaste: " + modelData.desgaste_pct + "%" : "")
                                               + (modelData.horas_uso !== null ? " · " + modelData.horas_uso + " h encendido" : ""))
                                        color: modelData.estado_smart === "Alerta SMART" ? Paleta.peligro : EstiloPanel.tenue
                                        font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                                    }
                                }
                                Text {
                                    visible: modelData.temperatura_c !== null && modelData.temperatura_c !== undefined
                                    text: Math.round(modelData.temperatura_c ?? 0) + " °C"
                                    color: (modelData.temperatura_c ?? 0) >= 70 ? Paleta.peligro
                                        : (modelData.temperatura_c ?? 0) >= 58 ? Paleta.aviso
                                        : Paleta.exito
                                    font { family: Paleta.mono; pixelSize: 13; weight: Font.DemiBold; features: { "tnum": 1 } }
                                }
                            }
                        }
                    }
                }

                // Snapshots
                TarjetaPanel {
                    Layout.fillWidth: true
                    relleno: EstiloPanel.e3
                    espaciado: 6
                    Text {
                        text: "Instantáneas (Snapshots)"
                        color: Paleta.texto
                        font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold }
                    }
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: panel.datosSalud?.snapshots?.detalle || "Comprobando configuración de instantáneas…"
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 12 }
                    }
                    Repeater {
                        model: panel.pagina === 3 && panel.datosSalud?.snapshots?.aplica ? (panel.datosSalud.snapshots.snapshots ?? []) : []
                        RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            Text { Layout.fillWidth: true; text: modelData.nombre; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 12 } }
                            Text { text: modelData.fecha; color: EstiloPanel.tenue; font { family: Paleta.mono; pixelSize: 11 } }
                            Text { visible: modelData.bytes > 0; text: panel.fmtBytes(modelData.bytes); color: Paleta.texto; font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } } }
                        }
                    }
                }

                // Archivos gigantes (>= 100 MB)
                TarjetaPanel {
                    Layout.fillWidth: true
                    relleno: EstiloPanel.e3
                    espaciado: 6
                    RowLayout {
                        Layout.fillWidth: true
                        Text {
                            Layout.fillWidth: true
                            text: "Archivos gigantes (≥ " + (panel.datosSalud?.min_mb ?? 100) + " MB)"
                            color: Paleta.texto
                            font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold }
                        }
                        Text {
                            text: (panel.datosSalud?.gigantes?.length ?? 0) + " encontrados"
                            color: EstiloPanel.tenue
                            font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                        }
                    }
                    Text {
                        visible: EstadoEscritorio.privacidad
                        text: "Con privacidad activa no se muestran nombres de archivos."
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 12 }
                    }
                    Text {
                        visible: !EstadoEscritorio.privacidad && !panel.cargandoSalud && (panel.datosSalud?.gigantes?.length ?? 0) === 0
                        text: "No hay archivos mayores a 100 MB en tus carpetas personales."
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 12 }
                    }
                    Repeater {
                        model: panel.pagina === 3 && !EstadoEscritorio.privacidad ? (panel.datosSalud?.gigantes ?? []).slice(0, 15) : []
                        Rectangle {
                            id: gigRow
                            required property var modelData
                            readonly property bool conf: panel.confirmandoPapelera === modelData.ruta
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: EstiloPanel.rControl
                            color: sobreGig.hovered || conf ? EstiloPanel.rellenoActivo : "transparent"
                            HoverHandler { id: sobreGig }
                            RowLayout {
                                anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                spacing: 8
                                Text {
                                    Layout.minimumWidth: 64
                                    horizontalAlignment: Text.AlignRight
                                    text: panel.fmtBytes(gigRow.modelData.bytes)
                                    color: Paleta.texto
                                    font { family: Paleta.mono; pixelSize: 12; weight: Font.DemiBold; features: { "tnum": 1 } }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    Text { Layout.fillWidth: true; elide: Text.ElideMiddle; text: gigRow.modelData.nombre; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 12; weight: Font.Medium } }
                                    Text { Layout.fillWidth: true; elide: Text.ElideMiddle; text: panel.rutaCorta(gigRow.modelData.carpeta); color: EstiloPanel.tenue; font { family: Paleta.mono; pixelSize: 11 } }
                                }
                                Row {
                                    visible: sobreGig.hovered || gigRow.conf
                                    spacing: 4
                                    BotonCompacto { text: "Abrir"; implicitHeight: 28; leftPadding: 8; rightPadding: 8; onClicked: panel.abrirCarpetaExterna(gigRow.modelData.carpeta) }
                                    BotonCompacto {
                                        text: gigRow.conf ? "¿Papelera?" : "Papelera"
                                        confirmando: gigRow.conf
                                        acento: Paleta.peligro
                                        implicitHeight: 28; leftPadding: 8; rightPadding: 8
                                        onClicked: panel.pedirPapelera(gigRow.modelData.ruta, gigRow.modelData.nombre)
                                    }
                                }
                            }
                        }
                    }
                }

                // Buscador de duplicados bajo demanda (3 fases)
                TarjetaPanel {
                    Layout.fillWidth: true
                    relleno: EstiloPanel.e3
                    espaciado: 8
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1
                            Text {
                                text: "Archivos duplicados (bajo demanda)"
                                color: Paleta.texto
                                font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold }
                            }
                            Text {
                                text: panel.cargandoDuplicados ? "Analizando en 3 fases (tamaño → parcial → SHA-256)…"
                                    : panel.errorDuplicados !== "" ? panel.errorDuplicados
                                    : panel.datosDuplicados
                                        ? panel.datosDuplicados.total_grupos + " grupo(s) · Ahorro potencial: " + panel.fmtBytes(panel.datosDuplicados.ahorro_potencial)
                                          + " · " + panel.datosDuplicados.revisados + " archivos revisados"
                                        : "Nunca se ejecuta al abrir el panel. Analiza archivos ≥ 1 MB en ~."
                                color: panel.errorDuplicados !== "" ? Paleta.peligro : EstiloPanel.tenue
                                font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                            }
                        }
                        BotonCompacto {
                            text: panel.cargandoDuplicados ? "Cancelar" : "Buscar duplicados en ~"
                            destacado: !panel.cargandoDuplicados
                            acento: panel.cargandoDuplicados ? Paleta.peligro : Paleta.acento
                            onClicked: panel.buscarDuplicados()
                        }
                    }

                    Text {
                        visible: EstadoEscritorio.privacidad && !!panel.datosDuplicados
                        text: "Con privacidad activa no se muestran rutas ni nombres duplicados."
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 12 }
                    }

                    Repeater {
                        model: panel.pagina === 3 && !EstadoEscritorio.privacidad ? (panel.datosDuplicados?.grupos ?? []).slice(0, 12) : []
                        Rectangle {
                            id: dupGroup
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: dupCol.implicitHeight + 16
                            radius: EstiloPanel.rControl
                            color: EstiloPanel.relleno
                            border { width: 1; color: EstiloPanel.borde }
                            ColumnLayout {
                                id: dupCol
                                anchors { fill: parent; margins: 8 }
                                spacing: 4
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        Layout.fillWidth: true
                                        text: dupGroup.modelData.copias + " copias de " + panel.fmtBytes(dupGroup.modelData.bytes)
                                        color: Paleta.texto
                                        font { family: EstiloPanel.fuente; pixelSize: 12; weight: Font.DemiBold }
                                    }
                                    Text {
                                        text: "Ahorro: " + panel.fmtBytes(dupGroup.modelData.ahorro)
                                        color: Paleta.exito
                                        font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                                    }
                                }
                                Repeater {
                                    model: dupGroup.modelData.archivos ?? []
                                    RowLayout {
                                        id: dupItem
                                        required property var modelData
                                        readonly property bool conf: panel.confirmandoPapelera === modelData.ruta
                                        Layout.fillWidth: true
                                        spacing: 6
                                        Text {
                                            Layout.fillWidth: true
                                            elide: Text.ElideMiddle
                                            text: panel.rutaCorta(dupItem.modelData.ruta)
                                            color: EstiloPanel.secundario
                                            font { family: Paleta.mono; pixelSize: 11 }
                                        }
                                        BotonCompacto { text: "Abrir"; implicitHeight: 24; leftPadding: 8; rightPadding: 8; onClicked: panel.abrirCarpetaExterna(dupItem.modelData.carpeta) }
                                        BotonCompacto {
                                            text: dupItem.conf ? "¿Papelera?" : "Papelera"
                                            confirmando: dupItem.conf
                                            acento: Paleta.peligro
                                            implicitHeight: 24; leftPadding: 8; rightPadding: 8
                                            onClicked: panel.pedirPapelera(dupItem.modelData.ruta, dupItem.modelData.nombre)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── Pie de atajos ──────────────────────────────────────────────
        PieAtajos {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 4
            atajos: [
                ["1-4", "pestañas"],
                ["R", "refrescar"],
                ["Retroceso", "subir"],
                ["Esc", "cerrar"]
            ]
        }
    }
}
