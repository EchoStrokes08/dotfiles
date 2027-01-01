// Estudio de sistema, procesos, servicios y arranque (SUPER+CTRL+E).
//   Backend: ~/.config/hypr/scripts/sistema_estudio.py (0% CPU y 0% I/O cuando el panel está cerrado)
//   Nota: NO modifica el singleton Sistema.qml usado por la barra superior.
//   Atajos: 1–4 pestañas · R refrescar · Esc cancelar confirmación o cerrar
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

Superpuesta {
    id: panel
    espacio: "sistema"
    anchoTarjeta: 860
    alturaRelativa: 0.06
    panelCuidado: true

    readonly property string script: Quickshell.env("HOME") + "/.config/hypr/scripts/sistema_estudio.py"

    property int pagina: 0                          // 0 Rendimiento · 1 Procesos · 2 Servicios · 3 Arranque
    property var snap: ({})
    property bool cargado: false
    property string ocupacion: ""
    property string aviso: ""
    property bool avisoError: false

    // Procesos
    property var procesos: []
    property bool cargandoProcesos: false
    property string ordenProc: "cpu"                // cpu | ram
    property bool soloUsuario: true
    property string filtroProc: ""
    property string confirmandoProc: ""             // "pid:terminar" | "pid:matar"

    // Servicios
    property var servicios: ({ user: [], system: [], failed_user: 0, failed_system: 0 })
    property bool cargandoServicios: false
    property string ambitoSvc: "user"               // user | system
    property string svcLogAbierto: ""
    property var svcLogLineas: []
    property bool cargandoLog: false

    // Arranque
    property var arranque: null
    property bool cargandoArranque: false

    readonly property var listaServicios: ambitoSvc === "user" ? (servicios.user ?? []) : (servicios.system ?? [])
    readonly property var nucleos: snap.cpu?.nucleos ?? []
    readonly property var temps: snap.temperaturas ?? []
    readonly property var gpu: snap.gpu ?? null
    readonly property var bat: snap.bateria ?? null

    function g(cp) { return String.fromCodePoint(cp); }

    function fmtBytes(b) {
        const v = Number(b || 0);
        if (v >= 1e9) return (v / 1e9).toFixed(v >= 1e10 ? 1 : 2).replace(".", ",") + " GB";
        if (v >= 1e6) return Math.round(v / 1e6) + " MB";
        return Math.round(v / 1e3) + " KB";
    }

    function fmtUptime(s) {
        const seg = Number(s || 0);
        const d = Math.floor(seg / 86400);
        const h = Math.floor((seg % 86400) / 3600);
        const m = Math.floor((seg % 3600) / 60);
        if (d > 0) return d + "d " + h + "h " + m + "m";
        if (h > 0) return h + "h " + m + "m";
        return m + " min";
    }

    function colorPct(pct) {
        if (pct >= 90) return Paleta.peligro;
        if (pct >= 75) return Paleta.aviso;
        return Paleta.acento;
    }

    function mostrarAviso(msg, esError) {
        if (!msg) return;
        aviso = msg;
        avisoError = !!esError;
        limpiarAviso.restart();
    }

    function abrirEn(nombrePagina) {
        const mapa = { rendimiento: 0, cpu: 0, procesos: 1, proc: 1, servicios: 2, systemd: 2, arranque: 3, boot: 3 };
        if (nombrePagina !== undefined && mapa[nombrePagina] !== undefined) pagina = mapa[nombrePagina];
        abierto = true;
    }

    function detenerTodo() {
        limpiarAviso.stop();
        timerFiltro.stop();
        procWatch.running = false;
        procProcesos.running = false;
        procServicios.running = false;
        procLog.running = false;
        procArranque.running = false;
        procAccion.running = false;
        cargandoProcesos = false;
        cargandoServicios = false;
        cargandoLog = false;
        cargandoArranque = false;
        ocupacion = "";
        confirmandoProc = "";
    }

    function cargarProcesos() {
        if (!abierto) return;
        if (procProcesos.running) procProcesos.running = false;
        cargandoProcesos = true;
        const cmd = [script, "procesos", "--orden", ordenProc];
        if (soloUsuario) cmd.push("--solo-usuario");
        if (filtroProc.trim() !== "") cmd.push("--filtro", filtroProc.trim());
        procProcesos.command = cmd;
        procProcesos.running = true;
    }

    function cargarServicios() {
        if (!abierto || procServicios.running) return;
        cargandoServicios = true;
        procServicios.command = [script, "servicios"];
        procServicios.running = true;
    }

    function verLog(ambito, unit) {
        if (svcLogAbierto === ambito + ":" + unit) {
            svcLogAbierto = "";
            svcLogLineas = [];
            return;
        }
        svcLogAbierto = ambito + ":" + unit;
        svcLogLineas = [];
        cargandoLog = true;
        if (procLog.running) procLog.running = false;
        procLog.command = [script, "servicio-log", ambito, unit];
        procLog.running = true;
    }

    function cargarArranque() {
        if (!abierto || procArranque.running) return;
        cargandoArranque = true;
        procArranque.command = [script, "arranque"];
        procArranque.running = true;
    }

    function refrescar() {
        if (pagina === 1) cargarProcesos();
        else if (pagina === 2) cargarServicios();
        else if (pagina === 3) cargarArranque();
    }

    function ejecutar(args, etq, cb) {
        if (procAccion.running) {
            mostrarAviso("Espera a que termine la operación actual…", false);
            return;
        }
        ocupacion = etq || "Aplicando…";
        procAccion.postCb = cb || null;
        procAccion.command = [script].concat(args);
        procAccion.running = true;
    }

    function pedirAccionProc(pid, comm, accion) {
        if (accion === "terminar" || accion === "matar") {
            const key = pid + ":" + accion;
            if (confirmandoProc !== key) {
                confirmandoProc = key;
                return;
            }
            confirmandoProc = "";
        }
        ejecutar(["accion-proceso", String(pid), accion], (accion === "matar" ? "Forzando cierre de " : "Aplicando a ") + comm + "…", () => cargarProcesos());
    }

    function enfocarVentana(address) {
        if (!address) return;
        panel.cerrarY(() => Hyprland.dispatch(`hl.dsp.focus({ window = "address:${address}" })`));
    }

    onPaginaChanged: {
        confirmandoProc = "";
        if (!abierto) return;
        if (pagina === 1) {
            cargarProcesos();
            Qt.callLater(() => campoFiltroProc.forceActiveFocus());
        } else {
            Qt.callLater(() => contenidoPrincipal.forceActiveFocus());
            if (pagina === 2 && (servicios.user?.length ?? 0) === 0 && (servicios.system?.length ?? 0) === 0) cargarServicios();
            else if (pagina === 3 && !arranque) cargarArranque();
        }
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
        if (pagina === 1) {
            cargarProcesos();
            Qt.callLater(() => campoFiltroProc.forceActiveFocus());
        } else {
            if (pagina === 2) cargarServicios();
            else if (pagina === 3) cargarArranque();
            Qt.callLater(() => contenidoPrincipal.forceActiveFocus());
        }
    }

    Timer { id: limpiarAviso; interval: 4000; onTriggered: { panel.aviso = ""; panel.avisoError = false; } }
    Timer { id: timerFiltro; interval: 180; onTriggered: panel.cargarProcesos() }

    // Stream de métricas en vivo: solo activo mientras el panel está abierto
    Process {
        id: procWatch
        running: panel.abierto
        command: [panel.script, "watch"]
        stdout: SplitParser {
            onRead: (linea) => {
                if (!linea || !linea.trim()) return;
                try {
                    const obj = JSON.parse(linea);
                    if (obj && obj.ok) {
                        panel.snap = obj;
                        panel.cargado = true;
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: procProcesos
        stdout: StdioCollector { id: outProc }
        onExited: () => {
            panel.cargandoProcesos = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outProc.text.trim());
                if (obj && obj.ok) panel.procesos = obj.procesos ?? [];
            } catch (e) {}
        }
    }

    Process {
        id: procServicios
        stdout: StdioCollector { id: outSvc }
        onExited: () => {
            panel.cargandoServicios = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outSvc.text.trim());
                if (obj && obj.ok) panel.servicios = obj;
            } catch (e) {}
        }
    }

    Process {
        id: procLog
        stdout: StdioCollector { id: outLog }
        onExited: () => {
            panel.cargandoLog = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outLog.text.trim());
                if (obj && obj.ok) panel.svcLogLineas = obj.lineas ?? [];
                else panel.svcLogLineas = [obj?.error || "Sin líneas de registro."];
            } catch (e) {}
        }
    }

    Process {
        id: procArranque
        stdout: StdioCollector { id: outArr }
        onExited: () => {
            panel.cargandoArranque = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outArr.text.trim());
                if (obj && obj.ok) panel.arranque = obj;
            } catch (e) {}
        }
    }

    Process {
        id: procAccion
        property var postCb: null
        stdout: StdioCollector { id: outAcc }
        stderr: StdioCollector { id: errAcc }
        onExited: (codigo) => {
            const cb = procAccion.postCb;
            procAccion.postCb = null;
            panel.ocupacion = "";
            if (!panel.abierto) return;
            let parsed = null;
            const raw = outAcc.text.trim();
            if (raw) {
                try { parsed = JSON.parse(raw.split("\n").pop()); } catch (e) {}
            }
            if (parsed) {
                panel.mostrarAviso(parsed.mensaje || parsed.error || "Completado.", !parsed.ok && !parsed.cancelado);
                if (cb) cb(parsed);
            } else if (codigo !== 0) {
                panel.mostrarAviso(errAcc.text.trim() || "No se pudo completar la acción.", true);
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
                if (panel.confirmandoProc !== "") { panel.confirmandoProc = ""; e.accepted = true; return; }
                panel.abierto = false;
                e.accepted = true;
                return;
            }
            const fItem = contenidoPrincipal.Window.window?.activeFocusItem;
            if (fItem && (fItem instanceof TextInput)) return;
            if (e.isAutoRepeat) return;
            if (e.key === Qt.Key_1 || e.text === "1") { panel.pagina = 0; e.accepted = true; }
            else if (e.key === Qt.Key_2 || e.text === "2") { panel.pagina = 1; e.accepted = true; }
            else if (e.key === Qt.Key_3 || e.text === "3") { panel.pagina = 2; e.accepted = true; }
            else if (e.key === Qt.Key_4 || e.text === "4") { panel.pagina = 3; e.accepted = true; }
            else if (e.key === Qt.Key_R) { panel.refrescar(); e.accepted = true; }
        }

        // ── Cabecera ───────────────────────────────────────────────────
        EncabezadoPanel {
            titulo: "Estudio de sistema"
            seccion: panel.cargado
                ? "Uptime " + panel.fmtUptime(panel.snap.uptime_seg) + " · Carga " + (panel.snap.cpu?.load ?? [0, 0, 0]).join(" ")
                : "Leyendo telemetría del kernel…"
            simbolo: panel.g(0xF0EE0)
            onCerrar: panel.abierto = false
        }

        // ── Punto focal: CPU / RAM / Temps / Batería / Perfil ──────────
        TarjetaPanel {
            Layout.fillWidth: true
            relleno: EstiloPanel.e4
            espaciado: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 16

                ColumnLayout {
                    spacing: 0
                    Text {
                        text: panel.cargado ? Math.round(panel.snap.cpu?.pct ?? 0) + "%" : "—"
                        color: panel.colorPct(panel.snap.cpu?.pct ?? 0)
                        font { family: Paleta.mono; pixelSize: 26; weight: Font.DemiBold; features: { "tnum": 1 } }
                    }
                    Text { text: "CPU"; color: EstiloPanel.tenue; font { family: EstiloPanel.fuente; pixelSize: 11 } }
                }

                ColumnLayout {
                    spacing: 0
                    Text {
                        text: panel.cargado ? Math.round(panel.snap.memoria?.pct ?? 0) + "%" : "—"
                        color: Paleta.acento2
                        font { family: Paleta.mono; pixelSize: 26; weight: Font.DemiBold; features: { "tnum": 1 } }
                    }
                    Text {
                        text: panel.cargado ? "RAM " + panel.fmtBytes(panel.snap.memoria?.usado) : "RAM"
                        color: EstiloPanel.tenue
                        font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: panel.temps
                            Rectangle {
                                required property var modelData
                                implicitHeight: 20; radius: height / 2
                                implicitWidth: lblT.implicitWidth + 12
                                color: EstiloPanel.rellenoActivo
                                border { width: 1; color: EstiloPanel.borde }
                                Text {
                                    id: lblT
                                    anchors.centerIn: parent
                                    text: modelData.label + " " + Math.round(modelData.temp_c) + "°C"
                                    color: modelData.temp_c >= 85 ? Paleta.peligro : modelData.temp_c >= 72 ? Paleta.aviso : EstiloPanel.secundario
                                    font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                                }
                            }
                        }
                        Rectangle {
                            visible: !!panel.bat
                            implicitHeight: 20; radius: height / 2
                            implicitWidth: lblBat.implicitWidth + 12
                            color: EstiloPanel.rellenoActivo
                            border { width: 1; color: EstiloPanel.borde }
                            Text {
                                id: lblBat
                                anchors.centerIn: parent
                                text: (panel.bat?.pct ?? 0) + "%" + ((panel.bat?.watts ?? null) !== null && panel.bat.watts > 0 ? " · " + panel.bat.watts + "W" : "")
                                color: (panel.bat?.pct ?? 100) <= 15 ? Paleta.peligro : EstiloPanel.secundario
                                font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                            }
                        }
                    }
                }

                // Selector rápido de perfil energético
                Row {
                    visible: (panel.snap.perfil ?? "") !== ""
                    spacing: 4
                    Repeater {
                        model: [
                            { id: "power-saver", label: "Ahorro" },
                            { id: "balanced", label: "Eq." },
                            { id: "performance", label: "Alto" }
                        ]
                        BotonCompacto {
                            required property var modelData
                            text: modelData.label
                            destacado: panel.snap.perfil === modelData.id
                            implicitHeight: 28; leftPadding: 8; rightPadding: 8
                            enabled: panel.ocupacion === ""
                            onClicked: panel.ejecutar(["set-perfil", modelData.id], "Cambiando perfil…")
                        }
                    }
                }
            }
        }

        // ── Banner de aviso ────────────────────────────────────────────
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
                Text { Layout.fillWidth: true; elide: Text.ElideRight; text: panel.ocupacion !== "" ? panel.ocupacion : panel.aviso; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 12 } }
            }
        }

        // ── Navegación por 4 pestañas ──────────────────────────────────
        NavegacionPanel {
            actual: panel.pagina
            opciones: [
                { texto: "Rendimiento", icono: panel.g(0xF0EE0) },
                { texto: "Procesos", icono: panel.g(0xF035B) },
                { texto: "Servicios", icono: panel.g(0xF0493) },
                { texto: "Arranque", icono: panel.g(0xF051B) }
            ]
            onElegir: (i) => panel.pagina = i
        }

        // ── PESTAÑA 0: RENDIMIENTO EN VIVO ─────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            visible: panel.pagina === 0
            spacing: 8

            // Memoria y Swap/Zram
            TarjetaPanel {
                Layout.fillWidth: true
                relleno: EstiloPanel.e3
                espaciado: 8
                Text { text: "Memoria y Swap"; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold } }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12
                    Text { Layout.minimumWidth: 64; text: "RAM"; color: EstiloPanel.secundario; font { family: EstiloPanel.fuente; pixelSize: 12 } }
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 8; radius: height / 2
                        color: EstiloPanel.rellenoActivo; clip: true
                        Rectangle {
                            height: parent.height
                            width: parent.width * Math.min(1, (panel.snap.memoria?.pct ?? 0) / 100)
                            radius: height / 2; color: Paleta.acento2
                            Behavior on width { NumberAnimation { duration: EstiloPanel.normal; easing.type: Easing.OutCubic } }
                        }
                    }
                    Text {
                        Layout.minimumWidth: 180; horizontalAlignment: Text.AlignRight
                        text: panel.fmtBytes(panel.snap.memoria?.usado) + " / " + panel.fmtBytes(panel.snap.memoria?.total) + " (caché " + panel.fmtBytes(panel.snap.memoria?.cache) + ")"
                        color: EstiloPanel.tenue; font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: (panel.snap.memoria?.swap_total ?? 0) > 0
                    spacing: 12
                    Text { Layout.minimumWidth: 64; text: "Swap/Zram"; color: EstiloPanel.secundario; font { family: EstiloPanel.fuente; pixelSize: 12 } }
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: 8; radius: height / 2
                        color: EstiloPanel.rellenoActivo; clip: true
                        Rectangle {
                            height: parent.height
                            width: parent.width * Math.min(1, (panel.snap.memoria?.swap_pct ?? 0) / 100)
                            radius: height / 2; color: Paleta.aviso
                            Behavior on width { NumberAnimation { duration: EstiloPanel.normal; easing.type: Easing.OutCubic } }
                        }
                    }
                    Text {
                        Layout.minimumWidth: 180; horizontalAlignment: Text.AlignRight
                        text: panel.fmtBytes(panel.snap.memoria?.swap_usado) + " / " + panel.fmtBytes(panel.snap.memoria?.swap_total)
                        color: EstiloPanel.tenue; font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                    }
                }
            }

            // GPU si está disponible sin privilegios
            TarjetaPanel {
                Layout.fillWidth: true
                visible: !!panel.gpu
                relleno: EstiloPanel.e3
                espaciado: 6
                RowLayout {
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: "GPU (" + (panel.gpu?.card ?? "") + ")"; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold } }
                    Text {
                        text: ((panel.gpu?.busy_pct ?? null) !== null ? panel.gpu.busy_pct + "% carga" : "")
                            + ((panel.gpu?.vram_total ?? 0) > 0 ? " · VRAM " + panel.fmtBytes(panel.gpu.vram_usada) + " / " + panel.fmtBytes(panel.gpu.vram_total) : "")
                        color: EstiloPanel.secundario
                        font { family: Paleta.mono; pixelSize: 12; features: { "tnum": 1 } }
                    }
                }
            }

            // Núcleos CPU
            TarjetaPanel {
                Layout.fillWidth: true
                relleno: EstiloPanel.e3
                espaciado: 8
                Text { text: "Uso por núcleo lógico"; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold } }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 4
                    columnSpacing: 12; rowSpacing: 6
                    Repeater {
                        model: panel.nucleos
                        RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 6
                            Text {
                                Layout.minimumWidth: 36
                                text: modelData.id.replace("cpu", "C")
                                color: EstiloPanel.tenue
                                font { family: Paleta.mono; pixelSize: 11 }
                            }
                            Rectangle {
                                Layout.fillWidth: true; implicitHeight: 6; radius: height / 2
                                color: EstiloPanel.rellenoActivo; clip: true
                                Rectangle {
                                    height: parent.height
                                    width: parent.width * Math.min(1, modelData.pct / 100)
                                    radius: height / 2
                                    color: panel.colorPct(modelData.pct)
                                    Behavior on width { NumberAnimation { duration: EstiloPanel.normal; easing.type: Easing.OutCubic } }
                                }
                            }
                            Text {
                                Layout.minimumWidth: 32; horizontalAlignment: Text.AlignRight
                                text: Math.round(modelData.pct) + "%"
                                color: EstiloPanel.secundario
                                font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                            }
                        }
                    }
                }
            }
        }

        // ── PESTAÑA 1: PROCESOS ACTIVOS ────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            visible: panel.pagina === 1
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                CampoPanel {
                    id: campoFiltroProc
                    placeholderText: "Buscar proceso, PID o comando…"
                    onTextChanged: { panel.filtroProc = text; timerFiltro.restart(); }
                    Keys.onEscapePressed: (e) => {
                        if (text.length > 0) {
                            text = "";
                            e.accepted = true;
                        } else if (panel.confirmandoProc !== "") {
                            panel.confirmandoProc = "";
                            e.accepted = true;
                        } else {
                            panel.abierto = false;
                            e.accepted = true;
                        }
                    }
                }
                BotonCompacto { text: "CPU"; destacado: panel.ordenProc === "cpu"; onClicked: { panel.ordenProc = "cpu"; panel.cargarProcesos(); } }
                BotonCompacto { text: "RAM"; destacado: panel.ordenProc === "ram"; onClicked: { panel.ordenProc = "ram"; panel.cargarProcesos(); } }
                BotonCompacto { text: panel.soloUsuario ? "Usuario" : "Todos"; destacado: panel.soloUsuario; onClicked: { panel.soloUsuario = !panel.soloUsuario; panel.cargarProcesos(); } }
            }

            TarjetaPanel {
                Layout.fillWidth: true
                relleno: EstiloPanel.e2
                espaciado: 4
                Repeater {
                    model: panel.pagina === 1 ? panel.procesos.slice(0, 28) : []
                    Rectangle {
                        id: procRow
                        required property var modelData
                        readonly property bool confTerm: panel.confirmandoProc === (modelData.pid + ":terminar")
                        readonly property bool confKill: panel.confirmandoProc === (modelData.pid + ":matar")
                        Layout.fillWidth: true
                        implicitHeight: 44
                        radius: EstiloPanel.rControl
                        color: confTerm || confKill ? Qt.alpha(Paleta.peligro, .10) : sobreProc.hovered ? EstiloPanel.rellenoActivo : "transparent"
                        HoverHandler { id: sobreProc }

                        RowLayout {
                            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                            spacing: 8
                            Text {
                                Layout.minimumWidth: 44; horizontalAlignment: Text.AlignRight
                                text: procRow.modelData.cpu_pct.toFixed(1) + "%"
                                color: panel.colorPct(procRow.modelData.cpu_pct)
                                font { family: Paleta.mono; pixelSize: 11; weight: Font.DemiBold; features: { "tnum": 1 } }
                            }
                            Text {
                                Layout.minimumWidth: 56; horizontalAlignment: Text.AlignRight
                                text: panel.fmtBytes(procRow.modelData.rss_bytes)
                                color: Paleta.acento2
                                font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 0
                                Text {
                                    Layout.fillWidth: true; elide: Text.ElideRight
                                    text: procRow.modelData.comm + " · " + procRow.modelData.pid + (procRow.modelData.pausado ? " (pausado)" : "")
                                    color: Paleta.texto
                                    font { family: EstiloPanel.fuente; pixelSize: 12; weight: Font.DemiBold }
                                }
                                Text {
                                    Layout.fillWidth: true; elide: Text.ElideMiddle
                                    text: procRow.modelData.args
                                    color: EstiloPanel.tenue
                                    font { family: Paleta.mono; pixelSize: 11 }
                                }
                            }
                            Row {
                                visible: sobreProc.hovered || procRow.confTerm || procRow.confKill || !!procRow.modelData.ventana
                                spacing: 4
                                BotonCompacto {
                                    visible: !!procRow.modelData.ventana
                                    text: "Ir"
                                    implicitHeight: 24; leftPadding: 8; rightPadding: 8
                                    onClicked: panel.enfocarVentana(procRow.modelData.ventana.address)
                                }
                                BotonCompacto {
                                    visible: !procRow.modelData.protegido
                                    text: procRow.modelData.pausado ? "Reanudar" : "Pausar"
                                    implicitHeight: 24; leftPadding: 8; rightPadding: 8
                                    onClicked: panel.pedirAccionProc(procRow.modelData.pid, procRow.modelData.comm, procRow.modelData.pausado ? "reanudar" : "pausar")
                                }
                                BotonCompacto {
                                    visible: !procRow.modelData.protegido
                                    text: procRow.confTerm ? "¿TERM?" : "Cerrar"
                                    confirmando: procRow.confTerm
                                    acento: Paleta.aviso
                                    implicitHeight: 24; leftPadding: 8; rightPadding: 8
                                    onClicked: panel.pedirAccionProc(procRow.modelData.pid, procRow.modelData.comm, "terminar")
                                }
                                BotonCompacto {
                                    visible: !procRow.modelData.protegido
                                    text: procRow.confKill ? "¿KILL?" : "Forzar"
                                    confirmando: procRow.confKill
                                    acento: Paleta.peligro
                                    implicitHeight: 24; leftPadding: 8; rightPadding: 8
                                    onClicked: panel.pedirAccionProc(procRow.modelData.pid, procRow.modelData.comm, "matar")
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── PESTAÑA 2: SERVICIOS (SYSTEMD) ─────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            visible: panel.pagina === 2
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                BotonCompacto {
                    text: "Usuario" + ((panel.servicios.failed_user ?? 0) > 0 ? " (" + panel.servicios.failed_user + " fail)" : "")
                    destacado: panel.ambitoSvc === "user"
                    acento: (panel.servicios.failed_user ?? 0) > 0 ? Paleta.peligro : Paleta.acento
                    onClicked: panel.ambitoSvc = "user"
                }
                BotonCompacto {
                    text: "Sistema" + ((panel.servicios.failed_system ?? 0) > 0 ? " (" + panel.servicios.failed_system + " fail)" : "")
                    destacado: panel.ambitoSvc === "system"
                    acento: (panel.servicios.failed_system ?? 0) > 0 ? Paleta.peligro : Paleta.acento
                    onClicked: panel.ambitoSvc = "system"
                }
                Item { Layout.fillWidth: true }
                BotonCompacto { text: "Refrescar"; enabled: !panel.cargandoServicios; onClicked: panel.cargarServicios() }
            }

            TarjetaPanel {
                Layout.fillWidth: true
                relleno: EstiloPanel.e2
                espaciado: 6
                Repeater {
                    model: panel.pagina === 2 ? panel.listaServicios.slice(0, 26) : []
                    ColumnLayout {
                        id: svcItem
                        required property var modelData
                        readonly property bool logAbierto: panel.svcLogAbierto === (modelData.ambito + ":" + modelData.unit)
                        Layout.fillWidth: true
                        spacing: 4
                        Rectangle {
                            Layout.fillWidth: true
                            implicitHeight: 40
                            radius: EstiloPanel.rControl
                            color: svcItem.modelData.failed ? Qt.alpha(Paleta.peligro, .12) : EstiloPanel.relleno
                            border { width: 1; color: svcItem.modelData.failed ? Qt.alpha(Paleta.peligro, .42) : EstiloPanel.borde }
                            RowLayout {
                                anchors { fill: parent; leftMargin: 12; rightMargin: 8 }
                                spacing: 8
                                Rectangle {
                                    width: 8; height: 8; radius: height / 2
                                    color: svcItem.modelData.failed ? Paleta.peligro : svcItem.modelData.active === "active" ? Paleta.exito : EstiloPanel.apagado
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 0
                                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: svcItem.modelData.unit; color: Paleta.texto; font { family: Paleta.mono; pixelSize: 12; weight: Font.Medium } }
                                    Text { Layout.fillWidth: true; elide: Text.ElideRight; text: svcItem.modelData.active + "/" + svcItem.modelData.sub + (svcItem.modelData.descripcion ? " · " + svcItem.modelData.descripcion : ""); color: EstiloPanel.tenue; font { family: EstiloPanel.fuente; pixelSize: 11 } }
                                }
                                BotonCompacto { text: svcItem.logAbierto ? "Ocultar" : "Logs"; implicitHeight: 24; leftPadding: 8; rightPadding: 8; onClicked: panel.verLog(svcItem.modelData.ambito, svcItem.modelData.unit) }
                                BotonCompacto {
                                    text: svcItem.modelData.active === "active" ? "Reiniciar" : "Iniciar"
                                    implicitHeight: 24; leftPadding: 8; rightPadding: 8
                                    enabled: panel.ocupacion === ""
                                    onClicked: panel.ejecutar(["servicio-accion", svcItem.modelData.ambito, svcItem.modelData.unit, svcItem.modelData.active === "active" ? "restart" : "start"], "Actualizando servicio…", () => panel.cargarServicios())
                                }
                                BotonCompacto {
                                    visible: svcItem.modelData.active === "active"
                                    text: "Detener"
                                    acento: Paleta.aviso
                                    implicitHeight: 24; leftPadding: 8; rightPadding: 8
                                    enabled: panel.ocupacion === ""
                                    onClicked: panel.ejecutar(["servicio-accion", svcItem.modelData.ambito, svcItem.modelData.unit, "stop"], "Deteniendo servicio…", () => panel.cargarServicios())
                                }
                            }
                        }
                        Rectangle {
                            visible: svcItem.logAbierto
                            Layout.fillWidth: true
                            implicitHeight: logTxt.implicitHeight + 16
                            radius: EstiloPanel.rChip
                            color: EstiloPanel.elevada
                            border { width: 1; color: EstiloPanel.borde }
                            Text {
                                id: logTxt
                                anchors { fill: parent; margins: 8 }
                                wrapMode: Text.WrapAnywhere
                                text: panel.cargandoLog ? "Cargando registros de journalctl…" : (panel.svcLogLineas.join("\n") || "Sin registros recientes.")
                                color: EstiloPanel.secundario
                                font { family: Paleta.mono; pixelSize: 11 }
                            }
                        }
                    }
                }
            }
        }

        // ── PESTAÑA 3: ARRANQUE E INICIO ───────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            visible: panel.pagina === 3
            spacing: 8

            TarjetaPanel {
                Layout.fillWidth: true
                relleno: EstiloPanel.e3
                espaciado: 8
                Text { text: "Tiempo del último arranque"; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold } }
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    text: panel.arranque?.resumen || (panel.cargandoArranque ? "Analizando…" : "Sin datos de arranque.")
                    color: EstiloPanel.secundario
                    font { family: Paleta.mono; pixelSize: 12 }
                }
            }

            TarjetaPanel {
                Layout.fillWidth: true
                relleno: EstiloPanel.e3
                espaciado: 6
                Text { text: "Unidades más lentas (systemd-analyze blame)"; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold } }
                Repeater {
                    model: panel.pagina === 3 ? (panel.arranque?.blame ?? []).slice(0, 14) : []
                    RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 8
                        Text { Layout.minimumWidth: 64; text: modelData.texto; color: Paleta.acento; font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } } }
                        Text { Layout.fillWidth: true; elide: Text.ElideMiddle; text: modelData.unit; color: Paleta.texto; font { family: Paleta.mono; pixelSize: 11 } }
                        Rectangle {
                            Layout.preferredWidth: 160; implicitHeight: 6; radius: height / 2
                            color: EstiloPanel.rellenoActivo; clip: true
                            Rectangle {
                                height: parent.height
                                width: parent.width * Math.min(1, (modelData.pct || 0) / 100)
                                radius: height / 2; color: Paleta.acento
                            }
                        }
                    }
                }
            }
        }

        PieAtajos {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 4
            atajos: [
                ["1-4", "pestañas"],
                ["R", "refrescar"],
                ["Esc", "cerrar"]
            ]
        }
    }
}
