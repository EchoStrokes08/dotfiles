// Estudio de red, Bluetooth y puertos locales (SUPER+CTRL+R).
//   Backend: ~/.config/hypr/scripts/red_estudio.py (0% CPU y 0% I/O cuando el panel está cerrado)
//   Atajos: 1–4 pestañas · R refrescar · Esc cancelar confirmación o cerrar
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

Superpuesta {
    id: panel
    espacio: "red"
    anchoTarjeta: 840
    alturaRelativa: 0.06
    panelCuidado: true

    readonly property string script: Quickshell.env("HOME") + "/.config/hypr/scripts/red_estudio.py"

    property int pagina: 0                          // 0 Wi-Fi · 1 Bluetooth · 2 Puertos · 3 VPN/DNS/Diag
    property var resumen: ({})
    property bool cargado: false
    property real rxBps: 0
    property real txBps: 0
    property string ocupacion: ""
    property string aviso: ""
    property bool avisoError: false

    // Wi-Fi
    property var redes: []
    property bool escaneandoWifi: false
    property string ssidPidiendoClave: ""

    // Bluetooth
    property var dispositivosBt: []
    property bool cargandoBt: false
    property bool escaneandoBt: false

    // Puertos locales
    property var puertos: []
    property bool cargandoPuertos: false
    property string filtroPuerto: ""
    property string confirmandoMatar: ""            // "pid:term" | "pid:kill"

    // Diagnóstico / VPN / DNS
    property var diag: null
    property bool cargandoDiag: false

    readonly property var vpn: resumen.vpn ?? ({ activa: false, activos: [], perfiles: [], tailscale: null })
    readonly property var puertosFiltrados: {
        const q = filtroPuerto.trim().toLowerCase();
        if (!q) return puertos;
        return puertos.filter(p =>
            String(p.puerto).includes(q) ||
            (p.proceso || "").toLowerCase().includes(q) ||
            (p.cmdline || "").toLowerCase().includes(q) ||
            (p.proto || "").toLowerCase().includes(q)
        );
    }

    function g(cp) { return String.fromCodePoint(cp); }

    function fmtVel(bps) {
        const v = Number(bps || 0);
        if (v >= 1e6) return (v / 1e6).toFixed(1).replace(".", ",") + " MB/s";
        if (v >= 1e3) return Math.round(v / 1e3) + " KB/s";
        return Math.round(v) + " B/s";
    }

    function iconoSenal(pct) {
        if (pct >= 80) return g(0xF0928);
        if (pct >= 60) return g(0xF0925);
        if (pct >= 40) return g(0xF0922);
        if (pct >= 20) return g(0xF091F);
        return g(0xF092F);
    }

    function mostrarAviso(msg, esError) {
        if (!msg) return;
        aviso = msg;
        avisoError = !!esError;
        limpiarAviso.restart();
    }

    function copiar(texto, etq) {
        if (!texto) return;
        Quickshell.execDetached(["wl-copy", "--", texto]);
        mostrarAviso(etq || "Copiado al portapapeles.", false);
    }

    function abrirEn(nombrePagina) {
        const mapa = { wifi: 0, redes: 0, bluetooth: 1, bt: 1, puertos: 2, dev: 2, vpn: 3, dns: 3, diag: 3, diagnostico: 3 };
        if (nombrePagina !== undefined && mapa[nombrePagina] !== undefined) pagina = mapa[nombrePagina];
        abierto = true;
    }

    function detenerTodo() {
        limpiarAviso.stop();
        procResumen.running = false;
        procSpeed.running = false;
        procWifi.running = false;
        procBt.running = false;
        procPuertos.running = false;
        procDiag.running = false;
        procAccion.running = false;
        escaneandoWifi = false;
        cargandoBt = false;
        escaneandoBt = false;
        cargandoPuertos = false;
        cargandoDiag = false;
        rxBps = 0;
        txBps = 0;
        ocupacion = "";
        confirmandoMatar = "";
        ssidPidiendoClave = "";
    }

    function cargarResumen() {
        if (!abierto || procResumen.running) return;
        procResumen.command = [script, "resumen"];
        procResumen.running = true;
    }

    function escanearWifi() {
        if (!abierto || procWifi.running) return;
        escaneandoWifi = true;
        procWifi.command = [script, "wifi-scan"];
        procWifi.running = true;
    }

    function cargarBluetooth(escanear) {
        if (!abierto) return;
        if (procBt.running) {
            if (escanear) { procBt.running = false; escaneandoBt = false; cargandoBt = false; }
            return;
        }
        cargandoBt = true;
        escaneandoBt = !!escanear;
        procBt.command = escanear ? [script, "bluetooth-scan", "5"] : [script, "bluetooth-estado"];
        procBt.running = true;
    }

    function cargarPuertos() {
        if (!abierto || procPuertos.running) return;
        cargandoPuertos = true;
        confirmandoMatar = "";
        procPuertos.command = [script, "puertos"];
        procPuertos.running = true;
    }

    function cargarDiag() {
        if (!abierto || procDiag.running) return;
        cargandoDiag = true;
        procDiag.command = [script, "diagnostico"];
        procDiag.running = true;
    }

    function refrescar() {
        cargarResumen();
        if (pagina === 0) escanearWifi();
        else if (pagina === 1) cargarBluetooth(false);
        else if (pagina === 2) cargarPuertos();
        else if (pagina === 3) cargarDiag();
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

    function pedirMatar(pid, procNombre, force) {
        const key = pid + (force ? ":kill" : ":term");
        if (confirmandoMatar !== key) {
            confirmandoMatar = key;
            return;
        }
        confirmandoMatar = "";
        const args = ["matar-puerto", String(pid)];
        if (force) args.push("--force");
        ejecutar(args, (force ? "Forzando cierre de " : "Deteniendo ") + procNombre + "…", () => cargarPuertos());
    }

    onPaginaChanged: {
        confirmandoMatar = "";
        ssidPidiendoClave = "";
        if (!abierto) return;
        if (pagina === 0 && redes.length === 0) escanearWifi();
        else if (pagina === 1 && dispositivosBt.length === 0) cargarBluetooth(false);
        else if (pagina === 2) cargarPuertos();
        else if (pagina === 3 && !diag) cargarDiag();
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
        cargarResumen();
        if (pagina === 0 && redes.length === 0) escanearWifi();
        else if (pagina === 1) cargarBluetooth(false);
        else if (pagina === 2) cargarPuertos();
        else if (pagina === 3) cargarDiag();
        Qt.callLater(() => contenidoPrincipal.forceActiveFocus());
    }

    Timer {
        id: limpiarAviso
        interval: 4000
        onTriggered: { panel.aviso = ""; panel.avisoError = false; }
    }

    // Stream de velocidad en vivo: solo activo con el panel abierto y conectado
    Process {
        id: procSpeed
        running: panel.abierto && !!(panel.resumen.interfaz)
        command: [panel.script, "watch-speed", panel.resumen.interfaz ?? ""]
        stdout: SplitParser {
            onRead: (linea) => {
                if (!linea || !linea.trim()) return;
                try {
                    const obj = JSON.parse(linea);
                    if (obj && obj.ok) {
                        panel.rxBps = obj.rx_bps ?? 0;
                        panel.txBps = obj.tx_bps ?? 0;
                    }
                } catch (e) {}
            }
        }
    }

    Process {
        id: procResumen
        stdout: StdioCollector { id: outRes }
        onExited: () => {
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outRes.text.trim());
                if (obj && obj.ok) {
                    panel.resumen = obj;
                    panel.cargado = true;
                }
            } catch (e) {}
        }
    }

    Process {
        id: procWifi
        stdout: StdioCollector { id: outWifi }
        onExited: () => {
            panel.escaneandoWifi = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outWifi.text.trim());
                if (obj && obj.ok) panel.redes = obj.redes ?? [];
                else if (obj && obj.error) panel.mostrarAviso(obj.error, true);
            } catch (e) {}
        }
    }

    Process {
        id: procBt
        stdout: StdioCollector { id: outBt }
        onExited: () => {
            panel.cargandoBt = false;
            panel.escaneandoBt = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outBt.text.trim());
                if (obj && obj.ok) panel.dispositivosBt = obj.dispositivos ?? [];
                else if (obj && obj.error) panel.mostrarAviso(obj.error, true);
            } catch (e) {}
        }
    }

    Process {
        id: procPuertos
        stdout: StdioCollector { id: outPuertos }
        onExited: () => {
            panel.cargandoPuertos = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outPuertos.text.trim());
                if (obj && obj.ok) panel.puertos = obj.puertos ?? [];
                else if (obj && obj.error) panel.mostrarAviso(obj.error, true);
            } catch (e) {}
        }
    }

    Process {
        id: procDiag
        stdout: StdioCollector { id: outDiag }
        onExited: () => {
            panel.cargandoDiag = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outDiag.text.trim());
                if (obj && obj.ok) panel.diag = obj;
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
                panel.mostrarAviso(parsed.mensaje || parsed.error || "Completado.", !parsed.ok);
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
                if (panel.confirmandoMatar !== "") { panel.confirmandoMatar = ""; e.accepted = true; return; }
                if (panel.ssidPidiendoClave !== "") { panel.ssidPidiendoClave = ""; e.accepted = true; return; }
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
            titulo: "Estudio de red"
            seccion: panel.cargado
                ? (panel.resumen.conectado
                    ? (panel.resumen.ssid || panel.resumen.conexion || panel.resumen.interfaz) + " · " + panel.resumen.ip_local
                    : panel.resumen.modo_avion ? "Modo avión activo" : "Sin conexión activa")
                : "Consultando interfaces…"
            simbolo: panel.g(panel.resumen.tipo === "ethernet" ? 0xF0200 : panel.resumen.conectado ? 0xF0928 : 0xF092D)
            tinte: panel.resumen.conectado ? Paleta.exito : Paleta.peligro
            onCerrar: panel.abierto = false
        }

        // ── Punto focal: estado vivo + velocidad + radios rápidos ──────
        TarjetaPanel {
            Layout.fillWidth: true
            relleno: EstiloPanel.e4
            espaciado: 12

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    implicitWidth: 40; implicitHeight: 40
                    radius: EstiloPanel.rControl
                    color: panel.resumen.conectado ? Qt.alpha(Paleta.exito, .14) : Qt.alpha(Paleta.peligro, .14)
                    border { width: 1; color: panel.resumen.conectado ? Qt.alpha(Paleta.exito, .40) : Qt.alpha(Paleta.peligro, .40) }
                    Text {
                        anchors.centerIn: parent
                        text: panel.g(panel.resumen.modo_avion ? 0xF001D : panel.resumen.tipo === "ethernet" ? 0xF0200 : panel.resumen.conectado ? 0xF0928 : 0xF092D)
                        color: panel.resumen.conectado ? Paleta.exito : Paleta.peligro
                        font { family: Paleta.mono; pixelSize: 20 }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    RowLayout {
                        spacing: 8
                        Text {
                            text: panel.resumen.conectado ? (panel.resumen.ssid || panel.resumen.interfaz) : "Desconectado"
                            color: Paleta.texto
                            elide: Text.ElideRight
                            font { family: EstiloPanel.fuente; pixelSize: 16; weight: Font.DemiBold }
                        }
                        Rectangle {
                            visible: !!panel.vpn.activa
                            implicitHeight: 20; radius: height / 2
                            implicitWidth: lblVpn.implicitWidth + 12
                            color: Qt.alpha(Paleta.acento2, .16)
                            border { width: 1; color: Qt.alpha(Paleta.acento2, .42) }
                            Text {
                                id: lblVpn
                                anchors.centerIn: parent
                                text: "VPN · " + (panel.vpn.activos[0] || "Activa")
                                color: Paleta.acento2
                                font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.DemiBold }
                            }
                        }
                    }
                    RowLayout {
                        spacing: 12
                        Text {
                            text: (panel.resumen.interfaz || "—") + (panel.resumen.ip_local ? " · " + panel.resumen.ip_local : "")
                                + (panel.resumen.gateway ? " · GW " + panel.resumen.gateway : "")
                            color: EstiloPanel.tenue
                            font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                        }
                        Text {
                            visible: !!panel.resumen.conectado
                            text: "↓ " + panel.fmtVel(panel.rxBps)
                            color: Paleta.acento2
                            font { family: Paleta.mono; pixelSize: 11; weight: Font.Medium; features: { "tnum": 1 } }
                        }
                        Text {
                            visible: !!panel.resumen.conectado
                            text: "↑ " + panel.fmtVel(panel.txBps)
                            color: Paleta.aviso
                            font { family: Paleta.mono; pixelSize: 11; weight: Font.Medium; features: { "tnum": 1 } }
                        }
                    }
                }

                Row {
                    spacing: 6
                    BotonCompacto {
                        text: panel.resumen.wifi_activo ? "Wi-Fi ON" : "Wi-Fi OFF"
                        destacado: !!panel.resumen.wifi_activo
                        enabled: panel.ocupacion === ""
                        onClicked: panel.ejecutar(["wifi-toggle", panel.resumen.wifi_activo ? "off" : "on"], "Cambiando Wi-Fi…", () => { panel.cargarResumen(); panel.escanearWifi(); })
                    }
                    BotonCompacto {
                        text: panel.resumen.modo_avion ? "Avión ON" : "Avión"
                        acento: Paleta.aviso
                        destacado: !!panel.resumen.modo_avion
                        enabled: panel.ocupacion === ""
                        onClicked: panel.ejecutar(["avion-toggle", panel.resumen.modo_avion ? "off" : "on"], "Cambiando modo avión…", () => panel.cargarResumen())
                    }
                }
            }
        }

        // ── Banner aviso/operación ─────────────────────────────────────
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
                { texto: "Wi-Fi", icono: panel.g(0xF0928) },
                { texto: "Bluetooth", icono: panel.g(0xF00AF) },
                { texto: "Puertos", icono: panel.g(0xF062E) },
                { texto: "VPN y Diag", icono: panel.g(0xF05E0) }
            ]
            onElegir: (i) => panel.pagina = i
        }

        // ── PESTAÑA 0: REDES Y WI-FI ───────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            visible: panel.pagina === 0
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    text: panel.escaneandoWifi ? "Escaneando redes disponibles…" : panel.redes.length + " red(es) detectada(s)"
                    color: EstiloPanel.tenue
                    font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                }
                BotonCompacto {
                    visible: panel.resumen.tipo === "wifi" && !!panel.resumen.conectado
                    text: "Desconectar"
                    acento: Paleta.aviso
                    enabled: panel.ocupacion === ""
                    onClicked: panel.ejecutar(["wifi-desconectar", panel.resumen.interfaz], "Desconectando…", () => { panel.cargarResumen(); panel.escanearWifi(); })
                }
                BotonCompacto {
                    text: panel.escaneandoWifi ? "Escaneando…" : "Escanear redes"
                    destacado: true
                    enabled: !panel.escaneandoWifi && panel.ocupacion === ""
                    onClicked: panel.escanearWifi()
                }
            }

            TarjetaPanel {
                Layout.fillWidth: true
                relleno: EstiloPanel.e2
                espaciado: 6

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 12; Layout.bottomMargin: 12
                    visible: !panel.escaneandoWifi && panel.redes.length === 0
                    text: panel.resumen.wifi_activo ? "Sin redes visibles. Pulsa «Escanear redes»." : "Wi-Fi desactivado."
                    color: EstiloPanel.tenue
                    font { family: EstiloPanel.fuente; pixelSize: 12 }
                }

                Repeater {
                    model: panel.pagina === 0 ? panel.redes.slice(0, 20) : []
                    Rectangle {
                        id: wifiRow
                        required property var modelData
                        readonly property bool pidiendo: panel.ssidPidiendoClave === modelData.ssid
                        Layout.fillWidth: true
                        implicitHeight: wifiCol.implicitHeight + 16
                        radius: EstiloPanel.rControl
                        color: modelData.en_uso ? EstiloPanel.seleccionado : EstiloPanel.relleno
                        border { width: 1; color: modelData.en_uso ? EstiloPanel.bordeSeleccion : EstiloPanel.borde }

                        ColumnLayout {
                            id: wifiCol
                            anchors { fill: parent; margins: 8 }
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Text {
                                    text: panel.iconoSenal(wifiRow.modelData.senal)
                                    color: wifiRow.modelData.en_uso ? Paleta.exito : EstiloPanel.secundario
                                    font { family: Paleta.mono; pixelSize: 16 }
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 1
                                    RowLayout {
                                        spacing: 6
                                        Text {
                                            text: wifiRow.modelData.ssid
                                            color: Paleta.texto
                                            font { family: EstiloPanel.fuente; pixelSize: 13; weight: wifiRow.modelData.en_uso ? Font.DemiBold : Font.Medium }
                                        }
                                        Text {
                                            visible: !!wifiRow.modelData.en_uso
                                            text: "Conectada"
                                            color: Paleta.exito
                                            font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.DemiBold }
                                        }
                                        Text {
                                            visible: !wifiRow.modelData.en_uso && !!wifiRow.modelData.conocida
                                            text: "Guardada"
                                            color: EstiloPanel.tenue
                                            font { family: EstiloPanel.fuente; pixelSize: 11 }
                                        }
                                    }
                                    Text {
                                        text: wifiRow.modelData.senal + "% · " + (wifiRow.modelData.banda || wifiRow.modelData.frecuencia) + " · " + wifiRow.modelData.seguridad
                                        color: EstiloPanel.tenue
                                        font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                                    }
                                }
                                BotonCompacto {
                                    visible: !wifiRow.modelData.en_uso
                                    text: wifiRow.modelData.conocida || wifiRow.modelData.abierta ? "Conectar" : (wifiRow.pidiendo ? "Cancelar" : "Conectar…")
                                    destacado: !!wifiRow.modelData.conocida
                                    enabled: panel.ocupacion === ""
                                    onClicked: {
                                        if (wifiRow.modelData.conocida || wifiRow.modelData.abierta) {
                                            panel.ejecutar(["wifi-conectar", wifiRow.modelData.ssid], "Conectando a " + wifiRow.modelData.ssid + "…", () => { panel.cargarResumen(); panel.escanearWifi(); });
                                        } else if (wifiRow.pidiendo) {
                                            panel.ssidPidiendoClave = "";
                                        } else {
                                            panel.ssidPidiendoClave = wifiRow.modelData.ssid;
                                        }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                visible: wifiRow.pidiendo
                                spacing: 8
                                CampoPanel {
                                    id: campoClave
                                    placeholderText: "Contraseña de " + wifiRow.modelData.ssid
                                    echoMode: TextInput.Password
                                    onAccepted: {
                                        const pw = text;
                                        text = "";
                                        panel.ssidPidiendoClave = "";
                                        panel.ejecutar(["wifi-conectar", wifiRow.modelData.ssid, pw], "Conectando a " + wifiRow.modelData.ssid + "…", () => { panel.cargarResumen(); panel.escanearWifi(); });
                                    }
                                }
                                BotonCompacto {
                                    text: "Entrar"
                                    destacado: true
                                    enabled: campoClave.text.length > 0 && panel.ocupacion === ""
                                    onClicked: {
                                        const pw = campoClave.text;
                                        campoClave.text = "";
                                        panel.ssidPidiendoClave = "";
                                        panel.ejecutar(["wifi-conectar", wifiRow.modelData.ssid, pw], "Conectando a " + wifiRow.modelData.ssid + "…", () => { panel.cargarResumen(); panel.escanearWifi(); });
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── PESTAÑA 1: BLUETOOTH ───────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            visible: panel.pagina === 1
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    text: panel.escaneandoBt ? "Buscando dispositivos cercanos (~5 s)…"
                        : panel.cargandoBt ? "Cargando dispositivos emparejados…"
                        : panel.dispositivosBt.length + " dispositivo(s)"
                    color: EstiloPanel.tenue
                    font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                }
                BotonCompacto {
                    text: panel.escaneandoBt ? "Cancelar" : "Buscar cercanos"
                    destacado: !panel.escaneandoBt
                    acento: panel.escaneandoBt ? Paleta.peligro : Paleta.acento2
                    onClicked: panel.cargarBluetooth(true)
                }
            }

            TarjetaPanel {
                Layout.fillWidth: true
                relleno: EstiloPanel.e2
                espaciado: 6

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 12; Layout.bottomMargin: 12
                    visible: !panel.cargandoBt && panel.dispositivosBt.length === 0
                    text: "No hay dispositivos Bluetooth emparejados. Pulsa «Buscar cercanos»."
                    color: EstiloPanel.tenue
                    font { family: EstiloPanel.fuente; pixelSize: 12 }
                }

                Repeater {
                    model: panel.pagina === 1 ? panel.dispositivosBt : []
                    Rectangle {
                        id: btRow
                        required property var modelData
                        Layout.fillWidth: true
                        implicitHeight: 52
                        radius: EstiloPanel.rControl
                        color: modelData.conectado ? EstiloPanel.seleccionado : EstiloPanel.relleno
                        border { width: 1; color: modelData.conectado ? EstiloPanel.bordeSeleccion : EstiloPanel.borde }

                        RowLayout {
                            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                            spacing: 8
                            Text {
                                text: panel.g(btRow.modelData.es_audio ? 0xF02CB : 0xF00AF)
                                color: btRow.modelData.conectado ? Paleta.acento2 : EstiloPanel.secundario
                                font { family: Paleta.mono; pixelSize: 16 }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                RowLayout {
                                    spacing: 6
                                    Text {
                                        text: btRow.modelData.nombre
                                        color: Paleta.texto
                                        font { family: EstiloPanel.fuente; pixelSize: 13; weight: btRow.modelData.conectado ? Font.DemiBold : Font.Medium }
                                    }
                                    Text {
                                        visible: (btRow.modelData.bateria ?? -1) >= 0
                                        text: btRow.modelData.bateria + "%"
                                        color: (btRow.modelData.bateria ?? 0) <= 20 ? Paleta.peligro : Paleta.exito
                                        font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                                    }
                                }
                                Text {
                                    text: btRow.modelData.mac
                                        + (btRow.modelData.conectado ? " · Conectado" : btRow.modelData.emparejado ? " · Emparejado" : " · Cercano")
                                        + (btRow.modelData.confiable ? " · Confiable" : "")
                                    color: EstiloPanel.tenue
                                    font { family: Paleta.mono; pixelSize: 11 }
                                }
                            }
                            BotonCompacto {
                                visible: !!btRow.modelData.es_audio && !!btRow.modelData.conectado
                                text: "Audio"
                                implicitHeight: 28
                                onClicked: { panel.abierto = false; Quickshell.execDetached(["qs", "ipc", "call", "sonido", "toggle"]); }
                            }
                            BotonCompacto {
                                visible: !btRow.modelData.confiable
                                text: "Confiar"
                                implicitHeight: 28
                                enabled: panel.ocupacion === ""
                                onClicked: panel.ejecutar(["bt-confiar", btRow.modelData.mac, "on"], "Marcando confiable…", () => panel.cargarBluetooth(false))
                            }
                            BotonCompacto {
                                text: btRow.modelData.conectado ? "Desconectar" : "Conectar"
                                destacado: !btRow.modelData.conectado
                                implicitHeight: 28
                                enabled: panel.ocupacion === ""
                                onClicked: panel.ejecutar([btRow.modelData.conectado ? "bt-desconectar" : "bt-conectar", btRow.modelData.mac],
                                    (btRow.modelData.conectado ? "Desconectando " : "Conectando ") + btRow.modelData.nombre + "…",
                                    () => panel.cargarBluetooth(false))
                            }
                        }
                    }
                }
            }
        }

        // ── PESTAÑA 2: PUERTOS LOCALES (MODO DESARROLLADOR) ────────────
        ColumnLayout {
            Layout.fillWidth: true
            visible: panel.pagina === 2
            spacing: 8

            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                CampoPanel {
                    placeholderText: "Filtrar por puerto, proceso o comando…"
                    onTextChanged: panel.filtroPuerto = text
                }
                BotonCompacto {
                    text: "Refrescar"
                    enabled: !panel.cargandoPuertos
                    onClicked: panel.cargarPuertos()
                }
            }

            TarjetaPanel {
                Layout.fillWidth: true
                relleno: EstiloPanel.e2
                espaciado: 6

                // Cabecera discreta de columnas
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: 12
                    Layout.rightMargin: 12
                    visible: panel.puertosFiltrados.length > 0
                    spacing: 12
                    Text {
                        Layout.minimumWidth: 96
                        Layout.preferredWidth: 104
                        text: "PUERTO"
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.DemiBold; letterSpacing: 1 }
                    }
                    Text {
                        Layout.fillWidth: true
                        Layout.minimumWidth: 180
                        text: "PROCESO / COMANDO"
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.DemiBold; letterSpacing: 1 }
                    }
                    Text {
                        horizontalAlignment: Text.AlignRight
                        text: "ACCIONES"
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.DemiBold; letterSpacing: 1 }
                    }
                }

                Text {
                    Layout.alignment: Qt.AlignHCenter
                    Layout.topMargin: 12; Layout.bottomMargin: 12
                    visible: !panel.cargandoPuertos && panel.puertosFiltrados.length === 0
                    text: "Sin puertos en escucha que coincidan con el filtro."
                    color: EstiloPanel.tenue
                    font { family: EstiloPanel.fuente; pixelSize: 12 }
                }

                Repeater {
                    model: panel.pagina === 2 ? panel.puertosFiltrados.slice(0, 35) : []
                    Rectangle {
                        id: portRow
                        required property var modelData
                        readonly property string keyTerm: modelData.pid + ":term"
                        readonly property string keyKill: modelData.pid + ":kill"
                        readonly property bool confTerm: panel.confirmandoMatar === keyTerm
                        readonly property bool confKill: panel.confirmandoMatar === keyKill
                        Layout.fillWidth: true
                        implicitHeight: 54
                        radius: EstiloPanel.rControl
                        color: confTerm || confKill ? Qt.alpha(Paleta.peligro, .10) : EstiloPanel.relleno
                        border { width: 1; color: confTerm || confKill ? Qt.alpha(Paleta.peligro, .40) : EstiloPanel.borde }

                        RowLayout {
                            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                            spacing: 12
                            Rectangle {
                                Layout.minimumWidth: 96
                                Layout.preferredWidth: 104
                                implicitHeight: 28
                                radius: EstiloPanel.rChip
                                color: portRow.modelData.puede_terminar ? Qt.alpha(Paleta.acento, .12) : EstiloPanel.rellenoActivo
                                border { width: 1; color: portRow.modelData.puede_terminar ? Qt.alpha(Paleta.acento, .32) : EstiloPanel.borde }
                                Text {
                                    anchors.centerIn: parent
                                    text: portRow.modelData.proto.toUpperCase() + " " + portRow.modelData.puerto
                                    color: portRow.modelData.puede_terminar ? Paleta.acento : EstiloPanel.secundario
                                    font { family: Paleta.mono; pixelSize: 12; weight: Font.DemiBold; features: { "tnum": 1 } }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 180
                                spacing: 2
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideRight
                                    text: portRow.modelData.proceso + (portRow.modelData.pid > 0 ? " (PID " + portRow.modelData.pid + ")" : "")
                                    color: Paleta.texto
                                    font { family: EstiloPanel.fuente; pixelSize: 13; weight: Font.Medium }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    elide: Text.ElideMiddle
                                    text: portRow.modelData.cmdline || portRow.modelData.host
                                    color: EstiloPanel.tenue
                                    font { family: Paleta.mono; pixelSize: 11 }
                                }
                            }
                            Row {
                                spacing: 6
                                BotonCompacto {
                                    visible: !!portRow.modelData.es_http
                                    text: "Abrir"
                                    implicitHeight: 28; leftPadding: 8; rightPadding: 8
                                    onClicked: Quickshell.execDetached(["xdg-open", portRow.modelData.url])
                                }
                                BotonCompacto {
                                    text: "Copiar"
                                    implicitHeight: 28; leftPadding: 8; rightPadding: 8
                                    onClicked: panel.copiar(portRow.modelData.url || (portRow.modelData.host + ":" + portRow.modelData.puerto), "Copiado.")
                                }
                                BotonCompacto {
                                    visible: !!portRow.modelData.puede_terminar
                                    text: portRow.confTerm ? "¿SIGTERM?" : "Detener"
                                    confirmando: portRow.confTerm
                                    acento: Paleta.aviso
                                    implicitHeight: 28; leftPadding: 8; rightPadding: 8
                                    onClicked: panel.pedirMatar(portRow.modelData.pid, portRow.modelData.proceso, false)
                                }
                                BotonCompacto {
                                    visible: !!portRow.modelData.puede_terminar
                                    text: portRow.confKill ? "¿SIGKILL?" : "Forzar"
                                    confirmando: portRow.confKill
                                    acento: Paleta.peligro
                                    implicitHeight: 28; leftPadding: 8; rightPadding: 8
                                    onClicked: panel.pedirMatar(portRow.modelData.pid, portRow.modelData.proceso, true)
                                }
                            }
                        }
                    }
                }
            }
        }

        // ── PESTAÑA 3: VPN, DNS Y DIAGNÓSTICO ──────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            visible: panel.pagina === 3
            spacing: 8

            TarjetaPanel {
                Layout.fillWidth: true
                relleno: EstiloPanel.e3
                espaciado: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text { Layout.fillWidth: true; text: "VPN y Tailscale"; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold } }
                    Text {
                        text: panel.vpn.activa ? "Activa" : "Inactiva"
                        color: panel.vpn.activa ? Paleta.exito : EstiloPanel.tenue
                        font { family: Paleta.mono; pixelSize: 11; weight: Font.DemiBold }
                    }
                }
                Text {
                    visible: !!panel.vpn.tailscale
                    text: "Tailscale: " + (panel.vpn.tailscale?.estado ?? "—")
                        + ((panel.vpn.tailscale?.ips?.length ?? 0) > 0 ? " · " + panel.vpn.tailscale.ips.join(", ") : "")
                    color: EstiloPanel.secundario
                    font { family: Paleta.mono; pixelSize: 11 }
                }
                Text {
                    visible: (panel.vpn.perfiles?.length ?? 0) === 0 && !panel.vpn.tailscale
                    text: "No se detectaron perfiles VPN ni Tailscale."
                    color: EstiloPanel.tenue
                    font { family: EstiloPanel.fuente; pixelSize: 12 }
                }
                Repeater {
                    model: panel.pagina === 3 ? (panel.vpn.perfiles ?? []) : []
                    RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        Text { Layout.fillWidth: true; text: modelData.nombre + " (" + modelData.tipo + ")"; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 12 } }
                        Text { text: modelData.activo ? "Activa" : "Inactiva"; color: modelData.activo ? Paleta.exito : EstiloPanel.tenue; font { family: Paleta.mono; pixelSize: 11 } }
                    }
                }
            }

            TarjetaPanel {
                Layout.fillWidth: true
                relleno: EstiloPanel.e3
                espaciado: 6
                Text { text: "Servidores DNS activos"; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold } }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: panel.diag?.dns ?? []
                        Rectangle {
                            required property string modelData
                            implicitHeight: 24; radius: height / 2
                            implicitWidth: lblDns.implicitWidth + 16
                            color: EstiloPanel.rellenoActivo
                            border { width: 1; color: EstiloPanel.borde }
                            Text { id: lblDns; anchors.centerIn: parent; text: modelData; color: EstiloPanel.secundario; font { family: Paleta.mono; pixelSize: 11 } }
                        }
                    }
                }
            }

            TarjetaPanel {
                Layout.fillWidth: true
                relleno: EstiloPanel.e3
                espaciado: 8
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text { Layout.fillWidth: true; text: "Pruebas de conectividad"; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold } }
                    BotonCompacto {
                        text: "Copiar resumen"
                        enabled: !!(panel.diag?.resumen_texto)
                        onClicked: panel.copiar(panel.diag.resumen_texto, "Resumen de red copiado.")
                    }
                    BotonCompacto {
                        text: panel.cargandoDiag ? "Probando…" : "Probar conectividad"
                        destacado: true
                        enabled: !panel.cargandoDiag
                        onClicked: panel.cargarDiag()
                    }
                }
                Repeater {
                    model: panel.diag?.pruebas ?? []
                    RowLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 8
                        Rectangle {
                            width: 8; height: 8; radius: height / 2
                            color: modelData.ok ? Paleta.exito : Paleta.peligro
                        }
                        Text { Layout.fillWidth: true; text: modelData.nombre + " (" + modelData.host + ")"; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 12 } }
                        Text {
                            text: modelData.ok ? (modelData.ms !== null ? modelData.ms + " ms" : "OK") : "Fallo"
                            color: modelData.ok ? Paleta.exito : Paleta.peligro
                            font { family: Paleta.mono; pixelSize: 12; weight: Font.DemiBold; features: { "tnum": 1 } }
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
