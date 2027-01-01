// Estudio de audio (SUPER+CTRL+S): salidas, micrófonos, mezclador por app, códecs Bluetooth,
// EasyEffects y rutas de PipeWire en tiempo real.
//   Backend: ~/.config/hypr/scripts/audio_estudio.py (0% CPU en segundo plano: watch/meters solo con panel abierto)
//   Atajos: 1–4 pestañas · M silenciar salida · Shift+M silenciar micro · R sincronizar rutas · Esc cerrar
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

Superpuesta {
    id: panel
    espacio: "sonido"
    anchoTarjeta: 780
    alturaRelativa: 0.08
    panelCuidado: true

    readonly property string script: Quickshell.env("HOME") + "/.config/hypr/scripts/audio_estudio.py"

    property var datos: ({})
    property bool cargado: false
    property int pagina: 0                   // 0 Salidas · 1 Entradas · 2 Aplicaciones · 3 Efectos y Rutas
    property string ocupacion: ""
    property string aviso: ""
    property bool avisoError: false
    property real nivelSalida: 0
    property real nivelEntrada: 0
    property var expandidos: ({})            // mapa sinkName -> bool para controles avanzados

    readonly property var salidas: datos.salidas ?? []
    readonly property var entradas: datos.entradas ?? []
    readonly property var appsSalida: datos.apps_salida ?? []
    readonly property var appsEntrada: datos.apps_entrada ?? []
    readonly property var ee: datos.easyeffects ?? ({ running: false, profile: "Portatil", presets: ["Portatil", "Voz"], bypass: null, routed_to: "", routed_name: "", misrouted: false })
    readonly property var rutas: datos.rutas ?? []
    readonly property int desalineadas: datos.desalineadas ?? 0

    readonly property var salidaActiva: salidas.find(s => s.is_default) ?? salidas[0] ?? null
    readonly property var entradaActiva: entradas.find(e => e.is_default) ?? entradas[0] ?? null
    readonly property string monitorSalida: salidaActiva?.monitor ?? ""
    readonly property string entradaActivaNombre: entradaActiva?.name ?? ""

    function g(cp) { return String.fromCodePoint(cp); }

    function iconoTipo(kind) {
        if (kind === "bluetooth") return g(0xF02CB);
        if (kind === "headphones") return g(0xF02CB);
        if (kind === "hdmi") return g(0xF0379);
        if (kind === "usb") return g(0xF0553);
        if (kind === "mic") return g(0xF036C);
        return g(0xF04C3);
    }

    function iconoVol(vol, mudo) {
        if (mudo) return g(0xF075F);
        if (vol < 34) return g(0xF057F);
        if (vol < 67) return g(0xF0580);
        return g(0xF057E);
    }

    function iconoBateria(pct) {
        if (pct >= 90) return g(0xF0079);
        if (pct >= 70) return g(0xF0081);
        if (pct >= 50) return g(0xF007E);
        if (pct >= 30) return g(0xF007C);
        if (pct >= 15) return g(0xF007B);
        return g(0xF007A);
    }

    function colorBateria(pct) {
        if (pct <= 15) return Paleta.peligro;
        if (pct <= 30) return Paleta.aviso;
        return Paleta.exito;
    }

    function etiquetaPerfilEE(perfil) {
        if (perfil === "Portatil") return "Música";
        if (perfil === "Voz") return "Voz";
        if (perfil === "off") return "Sin efectos";
        return perfil || "Música";
    }

    function estaExpandido(s) {
        if (!s) return false;
        if (expandidos[s.name] !== undefined) return expandidos[s.name];
        return !!s.is_default;
    }

    function alternarExpandido(s) {
        if (!s) return;
        const copia = Object.assign({}, expandidos);
        copia[s.name] = !estaExpandido(s);
        expandidos = copia;
    }

    function mostrarAviso(msg, esError) {
        if (!msg) return;
        aviso = msg;
        avisoError = !!esError;
        limpiarAviso.restart();
    }

    function abrirEn(nombrePagina) {
        const mapa = { salidas: 0, entradas: 1, apps: 2, aplicaciones: 2, rutas: 3, efectos: 3 };
        if (nombrePagina !== undefined && mapa[nombrePagina] !== undefined) pagina = mapa[nombrePagina];
        abierto = true;
    }

    onAbiertoChanged: {
        if (!abierto) {
            timerMedidor.stop();
            reiniciandoMedidor = false;
            nivelSalida = 0;
            nivelEntrada = 0;
            ocupacion = "";
            aviso = "";
            limpiarAviso.stop();
        }
    }

    onAbriendose: {
        aviso = "";
        ocupacion = "";
        Qt.callLater(() => contenidoPrincipal.forceActiveFocus());
    }

    Timer {
        id: limpiarAviso
        interval: 3500
        onTriggered: { panel.aviso = ""; panel.avisoError = false; }
    }

    // Watcher reactivo (pactl subscribe): solo activo mientras el panel está abierto
    Process {
        id: watcher
        running: panel.abierto
        command: [panel.script, "watch"]
        stdout: SplitParser {
            onRead: (linea) => {
                if (!linea || !linea.trim()) return;
                try {
                    const obj = JSON.parse(linea);
                    if (obj && obj.ok !== undefined) {
                        panel.datos = obj;
                        panel.cargado = true;
                    }
                } catch (e) {}
            }
        }
    }

    // Medidores VU en tiempo real: se matan inmediatamente al cerrar el panel (0% CPU en segundo plano)
    // Usamos reiniciandoMedidor para no romper nunca el binding declarativo de medidor.running
    property bool reiniciandoMedidor: false
    readonly property var cmdMedidor: panel.pagina === 1 && panel.entradaActivaNombre !== ""
        ? [panel.script, "meters", panel.monitorSalida, panel.entradaActivaNombre]
        : [panel.script, "meters", panel.monitorSalida]

    onCmdMedidorChanged: {
        if (panel.abierto && panel.monitorSalida !== "") {
            panel.reiniciandoMedidor = true;
            timerMedidor.restart();
        }
    }

    Timer {
        id: timerMedidor
        interval: 60
        onTriggered: panel.reiniciandoMedidor = false
    }

    Process {
        id: medidor
        running: panel.abierto && panel.monitorSalida !== "" && !panel.reiniciandoMedidor
        command: panel.cmdMedidor
        stdout: SplitParser {
            onRead: (linea) => {
                if (!linea || !linea.trim()) return;
                try {
                    const obj = JSON.parse(linea);
                    panel.nivelSalida = obj.out ?? 0;
                    panel.nivelEntrada = obj.in ?? 0;
                } catch (e) {}
            }
        }
    }

    // Acciones discretas asíncronas (perfiles BT, cambio de salida, sync, EasyEffects)
    Process {
        id: accion
        stdout: StdioCollector { id: outAccion }
        stderr: StdioCollector { id: errAccion }
        onExited: (codigo) => {
            panel.ocupacion = "";
            let texto = outAccion.text.trim();
            if (texto) {
                try {
                    const res = JSON.parse(texto.split("\n").pop());
                    if (res.mensaje) panel.mostrarAviso(res.mensaje, !res.ok);
                    else if (!res.ok) panel.mostrarAviso("No se pudo completar la acción", true);
                    return;
                } catch (e) {}
            }
            if (codigo !== 0) {
                const err = errAccion.text.trim().split("\n").pop();
                panel.mostrarAviso(err || "No se pudo completar la acción", true);
            }
        }
    }

    function ejecutar(args, etiquetaOcupacion) {
        if (accion.running) {
            mostrarAviso("Espera a que termine la operación actual…", false);
            return;
        }
        ocupacion = etiquetaOcupacion || "";
        accion.command = [script].concat(args);
        accion.running = true;
    }

    // Comandos rápidos sin bloqueo (volumen/balance/mudo) con debounce ligero
    property var pendientesVol: ({})
    Timer {
        id: aplicarVol
        interval: 40
        onTriggered: {
            const cola = panel.pendientesVol;
            panel.pendientesVol = ({});
            for (const k in cola) {
                Quickshell.execDetached(["python3", panel.script].concat(cola[k]));
            }
        }
    }
    function encolarControl(clave, args) {
        const copia = Object.assign({}, pendientesVol);
        copia[clave] = args;
        pendientesVol = copia;
        aplicarVol.restart();
    }
    function rapido(args) {
        Quickshell.execDetached(["python3", script].concat(args));
    }

    // Tono de prueba I / D (no interfiere con otras acciones)
    Process {
        id: tono
        stdout: StdioCollector { id: outTono }
        onExited: (codigo) => {
            if (codigo !== 0) {
                try {
                    const r = JSON.parse(outTono.text.trim().split("\n").pop());
                    panel.mostrarAviso(r.mensaje || "No se pudo reproducir la prueba", true);
                } catch (e) {
                    panel.mostrarAviso("No se pudo reproducir la prueba", true);
                }
            }
        }
    }
    function probarTono(sinkName, canal) {
        if (!sinkName) return;
        if (tono.running) tono.running = false;
        tono.command = [script, "test-tone", sinkName, canal];
        tono.running = true;
        mostrarAviso("Probando " + (canal === "left" ? "canal izquierdo" : canal === "right" ? "canal derecho" : "estéreo") + "…", false);
    }

    // Componente visual de píldora metadato inline (sin Button)
    function subtituloCabecera() {
        const s = salidaActiva ? salidaActiva.short_name : "Sin salida";
        const m = entradaActiva ? entradaActiva.short_name : "Sin micrófono";
        return s + " · " + m;
    }

    ColumnLayout {
        id: contenidoPrincipal
        width: parent.width
        spacing: 12
        focus: true

        Keys.onPressed: (e) => {
            if (e.key === Qt.Key_Escape) {
                panel.abierto = false;
                e.accepted = true;
                return;
            }
            if (e.isAutoRepeat) return;
            if (e.key === Qt.Key_1 || e.text === "1") { panel.pagina = 0; e.accepted = true; }
            else if (e.key === Qt.Key_2 || e.text === "2") { panel.pagina = 1; e.accepted = true; }
            else if (e.key === Qt.Key_3 || e.text === "3") { panel.pagina = 2; e.accepted = true; }
            else if (e.key === Qt.Key_4 || e.text === "4") { panel.pagina = 3; e.accepted = true; }
            else if (e.key === Qt.Key_M && (e.modifiers & Qt.ShiftModifier)) {
                if (panel.entradaActiva) panel.rapido(["toggle-source-mute", panel.entradaActiva.name]);
                e.accepted = true;
            } else if (e.key === Qt.Key_M) {
                if (panel.salidaActiva) panel.rapido(["toggle-sink-mute", panel.salidaActiva.name]);
                e.accepted = true;
            } else if (e.key === Qt.Key_R) {
                panel.ejecutar(["sync-routes"], "Sincronizando rutas de PipeWire…");
                e.accepted = true;
            }
        }

        // ── Cabecera del estudio ───────────────────────────────────────
        EncabezadoPanel {
            titulo: "Estudio de audio"
            seccion: panel.cargado ? panel.subtituloCabecera() : "Conectando con PipeWire…"
            simbolo: panel.g(0xF057E)
            onCerrar: panel.abierto = false
        }

        // ── Punto focal: tarjeta de la salida activa en vivo ───────────
        TarjetaPanel {
            Layout.fillWidth: true
            relleno: EstiloPanel.e4
            espaciado: 12
            acento: panel.salidaActiva?.mute ? Paleta.peligro : Paleta.acento

            RowLayout {
                Layout.fillWidth: true
                spacing: 12

                Rectangle {
                    implicitWidth: 40; implicitHeight: 40
                    radius: EstiloPanel.rControl
                    color: panel.salidaActiva?.mute ? Qt.alpha(Paleta.peligro, .14) : EstiloPanel.seleccionado
                    border { width: 1; color: panel.salidaActiva?.mute ? Qt.alpha(Paleta.peligro, .42) : EstiloPanel.bordeSeleccion }
                    Text {
                        anchors.centerIn: parent
                        text: panel.salidaActiva ? panel.iconoTipo(panel.salidaActiva.kind) : panel.g(0xF075F)
                        color: panel.salidaActiva?.mute ? Paleta.peligro : Paleta.acento
                        font { family: Paleta.fuente; pixelSize: 20 }
                    }
                }

                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 4
                    Text {
                        Layout.fillWidth: true
                        text: panel.salidaActiva ? panel.salidaActiva.short_name : (panel.cargado ? "Sin salida física activa" : "Cargando salidas…")
                        color: Paleta.texto
                        elide: Text.ElideRight
                        font { family: EstiloPanel.fuente; pixelSize: 16; weight: Font.DemiBold }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 6
                        visible: !!panel.salidaActiva

                        // Píldora EasyEffects
                        Rectangle {
                            visible: !!panel.salidaActiva?.via_easyeffects
                            height: 20; radius: height / 2
                            width: lblEE.implicitWidth + 16
                            color: panel.ee.bypass ? EstiloPanel.rellenoActivo : Qt.alpha(Paleta.acento2, .16)
                            border { width: 1; color: panel.ee.bypass ? EstiloPanel.borde : Qt.alpha(Paleta.acento2, .40) }
                            Text {
                                id: lblEE
                                anchors.centerIn: parent
                                text: panel.ee.bypass ? "EasyEffects (bypass)"
                                    : (panel.ee.profile === "off" || !panel.ee.profile) ? "EasyEffects"
                                    : "EasyEffects · " + panel.etiquetaPerfilEE(panel.ee.profile)
                                color: panel.ee.bypass ? EstiloPanel.tenue : Paleta.acento2
                                font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.Medium }
                            }
                        }

                        // Píldora Bluetooth: batería + códec
                        Rectangle {
                            visible: !!panel.salidaActiva?.bluetooth
                            height: 20; radius: height / 2
                            width: filaBtHero.implicitWidth + 16
                            color: EstiloPanel.rellenoActivo
                            border { width: 1; color: EstiloPanel.borde }
                            Row {
                                id: filaBtHero
                                anchors.centerIn: parent
                                spacing: 4
                                Text {
                                    visible: (panel.salidaActiva?.bluetooth?.battery ?? -1) >= 0
                                    text: panel.iconoBateria(panel.salidaActiva?.bluetooth?.battery ?? 0)
                                    color: panel.colorBateria(panel.salidaActiva?.bluetooth?.battery ?? 0)
                                    font { family: Paleta.fuente; pixelSize: 11 }
                                }
                                Text {
                                    text: {
                                        const bt = panel.salidaActiva?.bluetooth;
                                        if (!bt) return "";
                                        const bat = bt.battery >= 0 ? bt.battery + "% · " : "";
                                        return bat + (bt.codec || bt.active_profile);
                                    }
                                    color: EstiloPanel.secundario
                                    font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                                }
                            }
                        }

                        // Frecuencia / formato
                        Text {
                            visible: !!(panel.salidaActiva?.sample_spec)
                            height: 20
                            verticalAlignment: Text.AlignVCenter
                            text: panel.salidaActiva?.sample_spec ?? ""
                            color: EstiloPanel.tenue
                            font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                        }

                        // Aviso si rutas están desalineadas
                        Rectangle {
                            visible: panel.desalineadas > 0
                            height: 20; radius: height / 2
                            width: lblDes.implicitWidth + 16
                            color: Qt.alpha(Paleta.aviso, .16)
                            border { width: 1; color: Qt.alpha(Paleta.aviso, .45) }
                            Text {
                                id: lblDes
                                anchors.centerIn: parent
                                text: panel.desalineadas + (panel.desalineadas === 1 ? " ruta desalineada" : " rutas desalineadas")
                                color: Paleta.aviso
                                font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.DemiBold }
                            }
                        }
                    }
                }

                // Pruebas de sonido directas I / D
                Row {
                    spacing: 4
                    visible: !!panel.salidaActiva
                    BotonCompacto {
                        text: "I"
                        implicitWidth: 34; implicitHeight: 32
                        leftPadding: 0; rightPadding: 0
                        ToolTip.visible: hovered; ToolTip.delay: 400
                        ToolTip.text: "Probar canal izquierdo"
                        onClicked: panel.probarTono(panel.salidaActiva.name, "left")
                    }
                    BotonCompacto {
                        text: "D"
                        implicitWidth: 34; implicitHeight: 32
                        leftPadding: 0; rightPadding: 0
                        ToolTip.visible: hovered; ToolTip.delay: 400
                        ToolTip.text: "Probar canal derecho"
                        onClicked: panel.probarTono(panel.salidaActiva.name, "right")
                    }
                }
            }

            DeslizadorAudio {
                Layout.fillWidth: true
                visible: !!panel.salidaActiva
                nombre: "Volumen principal"
                valor: panel.salidaActiva?.volume ?? 0
                maxValor: 150
                apagado: panel.salidaActiva?.mute ?? false
                icono: panel.iconoVol(panel.salidaActiva?.volume ?? 0, panel.salidaActiva?.mute ?? false)
                onMovido: (v) => panel.encolarControl("hero", ["set-sink-vol", panel.salidaActiva.name, String(v)])
                onIconoPulsado: panel.rapido(["toggle-sink-mute", panel.salidaActiva.name])
            }

            MedidorNivel {
                Layout.fillWidth: true
                visible: !!panel.salidaActiva
                etiqueta: "VU"
                nivel: panel.nivelSalida
                silenciado: panel.salidaActiva?.mute ?? false
            }
        }

        // ── Banner de operación asíncrona o aviso ──────────────────────
        Rectangle {
            Layout.fillWidth: true
            visible: panel.ocupacion !== "" || panel.aviso !== ""
            implicitHeight: 34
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
                    font { family: Paleta.fuente; pixelSize: 13 }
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
                { texto: "Salidas", icono: panel.g(0xF057E) },
                { texto: "Entradas", icono: panel.g(0xF036C) },
                { texto: "Aplicaciones", icono: panel.g(0xF075A) },
                { texto: "Efectos y Rutas", icono: panel.g(0xF062E) }
            ]
            onElegir: (i) => panel.pagina = i
        }

        // ── Contenido de cada pestaña ──────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 8

            // ═══ PESTAÑA 0: SALIDAS ═══════════════════════════════════
            ColumnLayout {
                Layout.fillWidth: true
                visible: panel.pagina === 0
                spacing: 8

                // Estado vacío / cargando
                TarjetaPanel {
                    Layout.fillWidth: true
                    visible: panel.salidas.length === 0
                    relleno: EstiloPanel.e5
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: panel.g(0xF075F)
                            color: EstiloPanel.tenue
                            font { family: Paleta.fuente; pixelSize: 26 }
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: panel.cargado ? "No se detectaron salidas de audio físicas" : "Buscando dispositivos de salida…"
                            color: EstiloPanel.secundario
                            font { family: EstiloPanel.fuente; pixelSize: 13; weight: Font.Medium }
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            visible: panel.cargado
                            text: "Conecta unos audífonos, bocinas USB o verifica el servicio de PipeWire."
                            color: EstiloPanel.tenue
                            font { family: EstiloPanel.fuente; pixelSize: 12 }
                        }
                    }
                }

                Repeater {
                    model: panel.pagina === 0 ? panel.salidas : []
                    TarjetaPanel {
                        id: salidaCard
                        required property var modelData
                        readonly property bool expandido: panel.estaExpandido(modelData)
                        Layout.fillWidth: true
                        relleno: EstiloPanel.e3
                        espaciado: 8
                        border {
                            width: 1
                            color: modelData.is_default ? EstiloPanel.bordeSeleccion : EstiloPanel.borde
                        }

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8

                            Rectangle {
                                implicitWidth: 32; implicitHeight: 32
                                radius: EstiloPanel.rControl
                                color: modelData.is_default ? Qt.alpha(Paleta.acento, .16) : EstiloPanel.rellenoActivo
                                Text {
                                    anchors.centerIn: parent
                                    text: panel.iconoTipo(modelData.kind)
                                    color: modelData.is_default ? Paleta.acento : EstiloPanel.secundario
                                    font { family: Paleta.fuente; pixelSize: 16 }
                                }
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Text {
                                        Layout.maximumWidth: 300
                                        text: modelData.short_name
                                        color: Paleta.texto
                                        elide: Text.ElideRight
                                        font { family: EstiloPanel.fuente; pixelSize: 14; weight: modelData.is_default ? Font.DemiBold : Font.Medium }
                                    }
                                    Rectangle {
                                        visible: !!modelData.is_default
                                        Layout.alignment: Qt.AlignVCenter
                                        implicitHeight: 18; radius: height / 2
                                        implicitWidth: lblAct.implicitWidth + 12
                                        color: Qt.alpha(Paleta.acento, .18)
                                        border { width: 1; color: Qt.alpha(Paleta.acento, .45) }
                                        Text {
                                            id: lblAct
                                            anchors.centerIn: parent
                                            text: "Activa"
                                            color: Paleta.acento
                                            font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.DemiBold }
                                        }
                                    }
                                    Rectangle {
                                        visible: !!modelData.via_easyeffects
                                        Layout.alignment: Qt.AlignVCenter
                                        implicitHeight: 18; radius: height / 2
                                        implicitWidth: lblEEDev.implicitWidth + 12
                                        color: Qt.alpha(Paleta.acento2, .14)
                                        Text {
                                            id: lblEEDev
                                            anchors.centerIn: parent
                                            text: "EasyEffects"
                                            color: Paleta.acento2
                                            font { family: EstiloPanel.fuente; pixelSize: 11 }
                                        }
                                    }
                                    Rectangle {
                                        visible: !!modelData.bluetooth
                                        Layout.alignment: Qt.AlignVCenter
                                        implicitHeight: 18; radius: height / 2
                                        implicitWidth: rowBtMeta.implicitWidth + 12
                                        color: EstiloPanel.rellenoActivo
                                        Row {
                                            id: rowBtMeta
                                            anchors.centerIn: parent
                                            spacing: 4
                                            Text {
                                                visible: (modelData.bluetooth?.battery ?? -1) >= 0
                                                text: (modelData.bluetooth?.battery ?? 0) + "%"
                                                color: panel.colorBateria(modelData.bluetooth?.battery ?? 0)
                                                font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } }
                                            }
                                            Text {
                                                visible: !!(modelData.bluetooth?.codec)
                                                text: (modelData.bluetooth?.battery ?? -1) >= 0 ? "· " + modelData.bluetooth.codec : modelData.bluetooth.codec
                                                color: EstiloPanel.tenue
                                                font { family: Paleta.mono; pixelSize: 11 }
                                            }
                                        }
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.description + (modelData.state === "RUNNING" ? " · En uso" : "")
                                    color: EstiloPanel.tenue
                                    elide: Text.ElideRight
                                    font { family: EstiloPanel.fuente; pixelSize: 11 }
                                }
                            }

                            BotonCompacto {
                                visible: !modelData.is_default
                                text: "Usar"
                                destacado: true
                                enabled: panel.ocupacion === ""
                                onClicked: panel.ejecutar(["set-default-sink", modelData.name], "Cambiando salida y realineando rutas…")
                            }

                            BotonCompacto {
                                text: expandido ? panel.g(0xF0143) : panel.g(0xF0140)
                                implicitWidth: 32; implicitHeight: 32
                                leftPadding: 0; rightPadding: 0
                                ToolTip.visible: hovered; ToolTip.delay: 400
                                ToolTip.text: expandido ? "Ocultar ajustes avanzados" : "Balance, puertos y códecs"
                                onClicked: panel.alternarExpandido(modelData)
                            }
                        }

                        DeslizadorAudio {
                            Layout.fillWidth: true
                            nombre: modelData.short_name
                            valor: modelData.volume
                            maxValor: 150
                            apagado: modelData.mute
                            icono: panel.iconoVol(modelData.volume, modelData.mute)
                            onMovido: (v) => panel.encolarControl("sink:" + modelData.name, ["set-sink-vol", modelData.name, String(v)])
                            onIconoPulsado: panel.rapido(["toggle-sink-mute", modelData.name])
                        }

                        // Ajustes avanzados: balance I/D, puertos físicos, perfiles/códecs BT, prueba I/D
                        ColumnLayout {
                            Layout.fillWidth: true
                            visible: expandido
                            spacing: 8

                            Rectangle {
                                Layout.fillWidth: true
                                height: 1
                                color: EstiloPanel.borde
                            }

                            // Balance I / D
                            RowLayout {
                                Layout.fillWidth: true
                                visible: !!modelData.can_balance
                                spacing: 8
                                DeslizadorAudio {
                                    Layout.fillWidth: true
                                    etiqueta: "Balance I / D"
                                    nombre: "Balance de " + modelData.short_name
                                    formatoValor: "bal"
                                    minValor: -100
                                    maxValor: 100
                                    pasoRueda: 5
                                    valor: Math.round((modelData.balance ?? 0) * 100)
                                    onMovido: (v) => panel.encolarControl("bal:" + modelData.name, ["set-sink-balance", modelData.name, String((v / 100).toFixed(2))])
                                }
                                BotonCompacto {
                                    text: "Centrar"
                                    visible: Math.abs(modelData.balance ?? 0) > 0.01
                                    implicitHeight: 28
                                    onClicked: panel.rapido(["set-sink-balance", modelData.name, "0"])
                                }
                            }

                            // Puertos físicos
                            ColumnLayout {
                                Layout.fillWidth: true
                                visible: (modelData.ports?.length ?? 0) > 1
                                spacing: 4
                                Text {
                                    text: "PUERTO FÍSICO"
                                    color: EstiloPanel.tenue
                                    font { family: EstiloPanel.fuente; pixelSize: 11; bold: true; letterSpacing: 1.2 }
                                }
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Repeater {
                                        model: salidaCard.modelData.ports ?? []
                                        BotonCompacto {
                                            required property var modelData
                                            text: modelData.description + (modelData.available ? "" : " (no conectado)")
                                            destacado: !!modelData.active
                                            enabled: !!modelData.available && panel.ocupacion === ""
                                            onClicked: panel.ejecutar(["set-sink-port", salidaCard.modelData.name, modelData.name], "Cambiando puerto físico…")
                                        }
                                    }
                                }
                            }

                            // Perfiles / códecs Bluetooth
                            ColumnLayout {
                                Layout.fillWidth: true
                                visible: !!modelData.bluetooth && (modelData.bluetooth.profiles?.length ?? 0) > 0
                                spacing: 4
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 8
                                    Text {
                                        text: "PERFIL / CÓDEC BLUETOOTH"
                                        color: EstiloPanel.tenue
                                        font { family: EstiloPanel.fuente; pixelSize: 11; bold: true; letterSpacing: 1.2 }
                                    }
                                    Text {
                                        visible: panel.ocupacion !== ""
                                        text: "Aplicando…"
                                        color: Paleta.acento
                                        font { family: EstiloPanel.fuente; pixelSize: 11 }
                                    }
                                }
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 6
                                    Repeater {
                                        model: salidaCard.modelData.bluetooth?.profiles ?? []
                                        BotonCompacto {
                                            required property var modelData
                                            text: modelData.label
                                            destacado: !!modelData.active
                                            acento: modelData.is_hfp ? Paleta.aviso : Paleta.acento
                                            enabled: !!modelData.available && !modelData.active && panel.ocupacion === ""
                                            ToolTip.visible: hovered; ToolTip.delay: 400
                                            ToolTip.text: modelData.description
                                            onClicked: panel.ejecutar(["set-card-profile", salidaCard.modelData.card_name, modelData.name], "Cambiando perfil Bluetooth a " + modelData.label + "…")
                                        }
                                    }
                                }
                            }

                            // Pruebas L / R / Estéreo por dispositivo
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 6
                                Text {
                                    text: "PRUEBA"
                                    color: EstiloPanel.tenue
                                    font { family: EstiloPanel.fuente; pixelSize: 11; bold: true; letterSpacing: 1.2 }
                                }
                                BotonCompacto {
                                    text: "Izquierdo"
                                    implicitHeight: 28
                                    onClicked: panel.probarTono(modelData.name, "left")
                                }
                                BotonCompacto {
                                    text: "Derecho"
                                    implicitHeight: 28
                                    onClicked: panel.probarTono(modelData.name, "right")
                                }
                                BotonCompacto {
                                    text: "Ambos"
                                    implicitHeight: 28
                                    onClicked: panel.probarTono(modelData.name, "both")
                                }
                                Item { Layout.fillWidth: true }
                            }
                        }
                    }
                }
            }

            // ═══ PESTAÑA 1: ENTRADAS (MICRÓFONOS) ═════════════════════
            ColumnLayout {
                Layout.fillWidth: true
                visible: panel.pagina === 1
                spacing: 8

                // Monitor de voz en vivo (solo corre parec del micro en esta pestaña)
                TarjetaPanel {
                    Layout.fillWidth: true
                    visible: !!panel.entradaActiva
                    relleno: EstiloPanel.e3
                    espaciado: 8
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Text {
                            text: panel.g(panel.entradaActiva?.mute ? 0xF036D : 0xF036C)
                            color: panel.entradaActiva?.mute ? Paleta.peligro : Paleta.exito
                            font { family: Paleta.fuente; pixelSize: 16 }
                        }
                        Text {
                            Layout.fillWidth: true
                            text: "Monitor de voz · " + (panel.entradaActiva?.short_name ?? "")
                            color: Paleta.texto
                            elide: Text.ElideRight
                            font { family: EstiloPanel.fuente; pixelSize: 13; weight: Font.DemiBold }
                        }
                        BotonCompacto {
                            text: panel.entradaActiva?.mute ? "Activar" : "Silenciar"
                            acento: panel.entradaActiva?.mute ? Paleta.exito : Paleta.peligro
                            implicitHeight: 28
                            onClicked: panel.rapido(["toggle-source-mute", panel.entradaActiva.name])
                        }
                    }
                    MedidorNivel {
                        Layout.fillWidth: true
                        etiqueta: "MIC"
                        nivel: panel.nivelEntrada
                        silenciado: panel.entradaActiva?.mute ?? false
                    }
                }

                // Estado vacío de entradas
                TarjetaPanel {
                    Layout.fillWidth: true
                    visible: panel.entradas.length === 0
                    relleno: EstiloPanel.e5
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: panel.g(0xF036D)
                            color: EstiloPanel.tenue
                            font { family: Paleta.fuente; pixelSize: 26 }
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "No se detectaron micrófonos disponibles"
                            color: EstiloPanel.secundario
                            font { family: EstiloPanel.fuente; pixelSize: 13; weight: Font.Medium }
                        }
                    }
                }

                Repeater {
                    model: panel.pagina === 1 ? panel.entradas : []
                    TarjetaPanel {
                        id: entradaCard
                        required property var modelData
                        Layout.fillWidth: true
                        relleno: EstiloPanel.e3
                        espaciado: 8
                        border {
                            width: 1
                            color: modelData.is_default ? EstiloPanel.bordeSeleccion : EstiloPanel.borde
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Rectangle {
                                implicitWidth: 32; implicitHeight: 32
                                radius: EstiloPanel.rControl
                                color: modelData.is_default ? Qt.alpha(Paleta.acento, .16) : EstiloPanel.rellenoActivo
                                Text {
                                    anchors.centerIn: parent
                                    text: panel.iconoTipo(modelData.kind)
                                    color: modelData.is_default ? Paleta.acento : EstiloPanel.secundario
                                    font { family: Paleta.fuente; pixelSize: 16 }
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                RowLayout {
                                    spacing: 6
                                    Text {
                                        text: modelData.short_name
                                        color: Paleta.texto
                                        font { family: EstiloPanel.fuente; pixelSize: 14; weight: modelData.is_default ? Font.DemiBold : Font.Medium }
                                    }
                                    Rectangle {
                                        visible: !!modelData.is_default
                                        Layout.alignment: Qt.AlignVCenter
                                        implicitHeight: 18; radius: height / 2
                                        implicitWidth: lblMicAct.implicitWidth + 12
                                        color: Qt.alpha(Paleta.acento, .18)
                                        Text {
                                            id: lblMicAct
                                            anchors.centerIn: parent
                                            text: "Predeterminado"
                                            color: Paleta.acento
                                            font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.DemiBold }
                                        }
                                    }
                                }
                                Text {
                                    text: modelData.description
                                    color: EstiloPanel.tenue
                                    elide: Text.ElideRight
                                    font { family: EstiloPanel.fuente; pixelSize: 11 }
                                }
                            }
                            BotonCompacto {
                                visible: !modelData.is_default
                                text: "Usar"
                                destacado: true
                                enabled: panel.ocupacion === ""
                                onClicked: panel.ejecutar(["set-default-source", modelData.name], "Cambiando micrófono predeterminado…")
                            }
                        }
                        DeslizadorAudio {
                            Layout.fillWidth: true
                            nombre: "Ganancia de " + modelData.short_name
                            valor: modelData.volume
                            maxValor: 150
                            apagado: modelData.mute
                            icono: panel.g(modelData.mute ? 0xF036D : 0xF036C)
                            onMovido: (v) => panel.encolarControl("src:" + modelData.name, ["set-source-vol", modelData.name, String(v)])
                            onIconoPulsado: panel.rapido(["toggle-source-mute", modelData.name])
                        }
                        Flow {
                            Layout.fillWidth: true
                            visible: (modelData.ports?.length ?? 0) > 1
                            spacing: 6
                            Repeater {
                                model: entradaCard.modelData.ports ?? []
                                BotonCompacto {
                                    required property var modelData
                                    text: modelData.description + (modelData.available ? "" : " (no conectado)")
                                    destacado: !!modelData.active
                                    enabled: !!modelData.available && panel.ocupacion === ""
                                    onClicked: panel.ejecutar(["set-source-port", entradaCard.modelData.name, modelData.name], "Cambiando puerto de entrada…")
                                }
                            }
                        }
                    }
                }

                // Apps usando el micrófono
                TarjetaPanel {
                    Layout.fillWidth: true
                    relleno: EstiloPanel.e3
                    espaciado: 8
                    Text {
                        text: "APLICACIONES USANDO EL MICRÓFONO"
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 11; bold: true; letterSpacing: 1.2 }
                    }
                    Text {
                        visible: panel.appsEntrada.length === 0
                        text: "Ninguna aplicación está capturando audio ahora."
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 12; italic: true }
                    }
                    Repeater {
                        model: panel.pagina === 1 ? panel.appsEntrada : []
                        DeslizadorAudio {
                            required property var modelData
                            Layout.fillWidth: true
                            etiqueta: modelData.name
                            nombre: modelData.name
                            valor: modelData.volume
                            maxValor: 150
                            apagado: modelData.mute
                            icono: panel.g(modelData.mute ? 0xF036D : 0xF036C)
                            onMovido: (v) => panel.encolarControl("appin:" + modelData.index, ["set-app-vol", "in", String(modelData.index), String(v)])
                            onIconoPulsado: panel.rapido(["toggle-app-mute", "in", String(modelData.index)])
                        }
                    }
                }
            }

            // ═══ PESTAÑA 2: APLICACIONES (MEZCLADOR Y RUTEO) ══════════
            ColumnLayout {
                Layout.fillWidth: true
                visible: panel.pagina === 2
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Text {
                        Layout.fillWidth: true
                        text: panel.appsSalida.length === 0 ? "SIN REPRODUCCIÓN ACTIVA"
                            : panel.appsSalida.length + (panel.appsSalida.length === 1 ? " APLICACIÓN ACTIVA" : " APLICACIONES ACTIVAS")
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 11; bold: true; letterSpacing: 1.2 }
                    }
                    BotonCompacto {
                        text: "Mover todas a la salida activa"
                        enabled: panel.appsSalida.length > 0 && !!panel.salidaActiva && panel.ocupacion === ""
                        onClicked: panel.ejecutar(["move-all-apps", panel.salidaActiva.name], "Moviendo aplicaciones…")
                    }
                }

                // Estado vacío
                TarjetaPanel {
                    Layout.fillWidth: true
                    visible: panel.appsSalida.length === 0
                    relleno: EstiloPanel.e5
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 6
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: panel.g(0xF075A)
                            color: EstiloPanel.tenue
                            font { family: Paleta.fuente; pixelSize: 26 }
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "No hay aplicaciones reproduciendo audio"
                            color: EstiloPanel.secundario
                            font { family: EstiloPanel.fuente; pixelSize: 13; weight: Font.Medium }
                        }
                        Text {
                            Layout.alignment: Qt.AlignHCenter
                            text: "Cuando una app emita sonido aparecerá aquí para ajustar su volumen o enviarla a otro dispositivo."
                            color: EstiloPanel.tenue
                            font { family: EstiloPanel.fuente; pixelSize: 12 }
                        }
                    }
                }

                Repeater {
                    model: panel.pagina === 2 ? panel.appsSalida : []
                    TarjetaPanel {
                        id: appCard
                        required property var modelData
                        Layout.fillWidth: true
                        relleno: EstiloPanel.e3
                        espaciado: 8

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                text: panel.g(0xF075A)
                                color: appCard.modelData.mute ? Paleta.gris : Paleta.acento
                                font { family: Paleta.fuente; pixelSize: 16 }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 1
                                Text {
                                    Layout.fillWidth: true
                                    text: appCard.modelData.name
                                    color: Paleta.texto
                                    elide: Text.ElideRight
                                    font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    visible: appCard.modelData.media_name !== "" && appCard.modelData.media_name !== appCard.modelData.name
                                    text: appCard.modelData.media_name
                                    color: EstiloPanel.tenue
                                    elide: Text.ElideRight
                                    font { family: EstiloPanel.fuente; pixelSize: 11 }
                                }
                            }
                            Rectangle {
                                visible: !!appCard.modelData.fijada
                                Layout.alignment: Qt.AlignVCenter
                                implicitHeight: 18; radius: height / 2
                                implicitWidth: lblAppFija.implicitWidth + 12
                                color: Qt.alpha(Paleta.acento, .16)
                                border { width: 1; color: Qt.alpha(Paleta.acento, .38) }
                                Text {
                                    id: lblAppFija
                                    anchors.centerIn: parent
                                    text: "Ruta fija"
                                    color: Paleta.acento
                                    font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.Medium }
                                }
                            }
                            Rectangle {
                                visible: !!appCard.modelData.via_easyeffects
                                Layout.alignment: Qt.AlignVCenter
                                implicitHeight: 18; radius: height / 2
                                implicitWidth: lblAppEE.implicitWidth + 12
                                color: Qt.alpha(Paleta.acento2, .14)
                                Text {
                                    id: lblAppEE
                                    anchors.centerIn: parent
                                    text: "vía EasyEffects"
                                    color: Paleta.acento2
                                    font { family: EstiloPanel.fuente; pixelSize: 11 }
                                }
                            }
                        }

                        DeslizadorAudio {
                            Layout.fillWidth: true
                            nombre: "Volumen de " + appCard.modelData.name
                            valor: appCard.modelData.volume
                            maxValor: 150
                            apagado: appCard.modelData.mute
                            icono: panel.iconoVol(appCard.modelData.volume, appCard.modelData.mute)
                            onMovido: (v) => panel.encolarControl("appout:" + appCard.modelData.index, ["set-app-vol", "out", String(appCard.modelData.index), String(v)])
                            onIconoPulsado: panel.rapido(["toggle-app-mute", "out", String(appCard.modelData.index)])
                        }

                        // Selector de destino físico por aplicación
                        Flow {
                            Layout.fillWidth: true
                            visible: panel.salidas.length > 0
                            spacing: 6
                            Text {
                                height: 34
                                verticalAlignment: Text.AlignVCenter
                                text: "Salida:"
                                color: EstiloPanel.tenue
                                font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.Medium }
                            }
                            Repeater {
                                model: panel.salidas
                                BotonCompacto {
                                    required property var modelData
                                    readonly property bool esDestino: appCard.modelData.effective_sink === modelData.name
                                    text: modelData.short_name
                                    destacado: esDestino
                                    implicitHeight: 28
                                    enabled: !esDestino && panel.ocupacion === ""
                                    onClicked: panel.ejecutar(["move-app", "out", String(appCard.modelData.index), modelData.name], "Redirigiendo " + appCard.modelData.name + "…")
                                }
                            }
                        }
                    }
                }
            }

            // ═══ PESTAÑA 3: EFECTOS Y RUTAS ═══════════════════════════
            ColumnLayout {
                Layout.fillWidth: true
                visible: panel.pagina === 3
                spacing: 12

                // EasyEffects
                TarjetaPanel {
                    Layout.fillWidth: true
                    relleno: EstiloPanel.e4
                    espaciado: 12
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RowLayout {
                                spacing: 8
                                Text {
                                    text: "EasyEffects"
                                    color: Paleta.texto
                                    font { family: EstiloPanel.fuente; pixelSize: 16; weight: Font.DemiBold }
                                }
                                Rectangle {
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitHeight: 20; radius: height / 2
                                    implicitWidth: lblEstadoEE.implicitWidth + 14
                                    color: !panel.ee.running ? EstiloPanel.rellenoActivo
                                        : panel.ee.bypass ? Qt.alpha(Paleta.aviso, .16)
                                        : Qt.alpha(Paleta.exito, .16)
                                    Text {
                                        id: lblEstadoEE
                                        anchors.centerIn: parent
                                        text: !panel.ee.running ? "Detenido"
                                            : panel.ee.bypass ? "Bypass activo"
                                            : (panel.ee.profile === "off" || !panel.ee.profile) ? "Activo"
                                            : "Activo · " + panel.etiquetaPerfilEE(panel.ee.profile)
                                        color: !panel.ee.running ? EstiloPanel.tenue
                                            : panel.ee.bypass ? Paleta.aviso
                                            : Paleta.exito
                                        font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.DemiBold }
                                    }
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                text: panel.ee.running
                                    ? (panel.ee.routed_name ? "Procesando hacia: " + panel.ee.routed_name : "En espera de enlace hacia la salida física")
                                    : "EasyEffects está detenido (ahorro de RAM en audífonos o sin efectos). Elige Música o Voz para activarlo en las bocinas."
                                color: panel.ee.misrouted ? Paleta.aviso : EstiloPanel.tenue
                                wrapMode: Text.WordWrap
                                font { family: EstiloPanel.fuente; pixelSize: 12 }
                            }
                        }
                        BotonCompacto {
                            visible: !!panel.ee.running
                            text: panel.ee.bypass ? "Activar efectos" : "Bypass"
                            acento: panel.ee.bypass ? Paleta.exito : Paleta.aviso
                            enabled: panel.ocupacion === ""
                            onClicked: panel.ejecutar(["easyeffects", "bypass-toggle"], "Cambiando bypass de EasyEffects…")
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        BotonPanel {
                            text: "Música"
                            simbolo: panel.g(0xF075A)
                            destacado: panel.ee.profile === "Portatil"
                            enabled: panel.ocupacion === ""
                            onClicked: panel.ejecutar(["easyeffects", "Portatil"], "Aplicando perfil Música…")
                        }
                        BotonPanel {
                            text: "Voz"
                            simbolo: panel.g(0xF036C)
                            destacado: panel.ee.profile === "Voz"
                            enabled: panel.ocupacion === ""
                            onClicked: panel.ejecutar(["easyeffects", "Voz"], "Aplicando perfil Voz…")
                        }
                        BotonPanel {
                            text: "Sin efectos"
                            simbolo: panel.g(0xF0581)
                            destacado: panel.ee.profile === "off" || !panel.ee.running
                            enabled: panel.ocupacion === ""
                            onClicked: panel.ejecutar(["easyeffects", "off"], "Deteniendo EasyEffects…")
                        }
                    }
                }

                // Rutas de PipeWire
                TarjetaPanel {
                    Layout.fillWidth: true
                    relleno: EstiloPanel.e4
                    espaciado: 12
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            RowLayout {
                                spacing: 8
                                Text {
                                    text: "Rutas de PipeWire"
                                    color: Paleta.texto
                                    font { family: EstiloPanel.fuente; pixelSize: 16; weight: Font.DemiBold }
                                }
                                Rectangle {
                                    Layout.alignment: Qt.AlignVCenter
                                    implicitHeight: 20; radius: height / 2
                                    implicitWidth: lblSyncEstado.implicitWidth + 14
                                    color: panel.desalineadas > 0 ? Qt.alpha(Paleta.aviso, .18) : Qt.alpha(Paleta.exito, .16)
                                    Text {
                                        id: lblSyncEstado
                                        anchors.centerIn: parent
                                        text: panel.desalineadas > 0
                                            ? panel.desalineadas + " desalineada(s)"
                                            : "Todo sincronizado"
                                        color: panel.desalineadas > 0 ? Paleta.aviso : Paleta.exito
                                        font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.DemiBold }
                                    }
                                }
                            }
                            Text {
                                text: panel.datos.server || "PipeWire"
                                color: EstiloPanel.tenue
                                font { family: Paleta.mono; pixelSize: 11 }
                            }
                        }
                        BotonCompacto {
                            text: "Reparar / Sincronizar rutas"
                            destacado: true
                            acento: panel.desalineadas > 0 ? Paleta.aviso : Paleta.acento
                            enabled: panel.ocupacion === ""
                            onClicked: panel.ejecutar(["sync-routes"], "Sincronizando salida, EasyEffects y apps…")
                        }
                    }

                    Text {
                        visible: panel.rutas.length === 0
                        text: "Sin flujos de audio activos en este momento."
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 12; italic: true }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: panel.rutas.length > 0
                        spacing: 6
                        Repeater {
                            model: panel.pagina === 3 ? panel.rutas : []
                            Rectangle {
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 36
                                radius: EstiloPanel.rControl
                                color: modelData.tipo === "desalineado" ? Qt.alpha(Paleta.aviso, .12) : EstiloPanel.relleno
                                border {
                                    width: 1
                                    color: modelData.tipo === "desalineado" ? Qt.alpha(Paleta.aviso, .42) : EstiloPanel.borde
                                }
                                RowLayout {
                                    anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
                                    spacing: 8
                                    Text {
                                        text: modelData.origen
                                        color: Paleta.texto
                                        font { family: EstiloPanel.fuente; pixelSize: 12; weight: Font.DemiBold }
                                    }
                                    Text {
                                        text: panel.g(0xF0054)
                                        color: modelData.tipo === "desalineado" ? Paleta.aviso
                                            : modelData.tipo === "efectos" ? Paleta.acento2
                                            : modelData.tipo === "entrada" ? Paleta.exito
                                            : EstiloPanel.tenue
                                        font { family: Paleta.fuente; pixelSize: 14 }
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData.destino
                                        color: modelData.tipo === "desalineado" ? Paleta.aviso : Paleta.texto
                                        elide: Text.ElideRight
                                        font { family: EstiloPanel.fuente; pixelSize: 12; weight: Font.Medium }
                                    }
                                    Text {
                                        visible: !!(modelData.detalle)
                                        text: modelData.detalle
                                        color: modelData.tipo === "desalineado" ? Paleta.aviso : EstiloPanel.tenue
                                        font { family: EstiloPanel.fuente; pixelSize: 11 }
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
                ["M", "silenciar"],
                ["Shift+M", "micro"],
                ["R", "sincronizar"],
                ["Esc", "cerrar"]
            ]
        }
    }
}
