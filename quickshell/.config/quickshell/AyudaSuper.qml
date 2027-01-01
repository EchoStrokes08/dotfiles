// AyudaSuper: mantener SUPER sola unos 0,6 s (pulsación larga de Hyprland + 300 ms) enseña un HUD
// Obsidian Atelier con los esenciales agrupados en tres tarjetas y las teclas de la ventana o del
// modo actual; desaparece con una transición suave al soltar. No toma el teclado ni el ratón.
// Hyprland avisa al pulsar y al soltar (atajos.lua): qs ipc call ayudaSuper mantener | soltar
// Si mientras tanto pasa algo en el compositor (otro atajo, cambio de ventana) o se mueve el ratón
// (SUPER + arrastrar), no aparece: solo responde a SUPER mantenida a solas.
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland

Scope {
    id: ayuda
    property var esenciales: []          // filas {tecla, texto, grupo} de la chuleta (docs/atajos.md, ★)
    property bool visible: false
    property bool interrumpida: false
    property bool pulsada: false
    property string motivo: ""
    property real p: 0                   // 0 → 1 al aparecer, de vuelta al soltar

    // Eventos que delatan un atajo o un cambio hecho por la persona (los títulos cambian solos: no cuentan)
    readonly property var interrupciones: ["workspace", "workspacev2", "activewindow", "activewindowv2",
        "openwindow", "closewindow", "movewindow", "movewindowv2", "changefloatingmode", "fullscreen", "submap", "activespecial",
        "focusedmon", "togglegroup", "pin", "minimized"]
    property string cursorAntes: ""

    readonly property color acentoActivo: ModoTeclado.activo ? Paleta.acento2 : Paleta.acento
    readonly property string iconoCabecera: !ModoTeclado.activo ? String.fromCodePoint(0xF0633)
        : ModoTeclado.actual === "lanzar" ? String.fromCodePoint(0xF0A4A)
        : ModoTeclado.actual === "redimensionar" ? String.fromCodePoint(0xF0455)
        : String.fromCodePoint(0xF030C)

    function mantener() {
        interrumpida = false; visible = false; pulsada = true;
        leerCursor.destino = "antes"; leerCursor.running = true;
        espera.restart();
    }
    function soltar() { pulsada = false; espera.stop(); visible = false; }

    Timer { id: espera; interval: 300; onTriggered: { if (ayuda.interrumpida) return; leerCursor.destino = "despues"; leerCursor.running = true; } }
    Process {
        id: leerCursor
        property string destino: ""
        command: ["hyprctl", "cursorpos"]
        stdout: StdioCollector {
            onStreamFinished: {
                const pos = this.text.trim();
                if (leerCursor.destino === "antes") ayuda.cursorAntes = pos;
                else if (ayuda.pulsada && !ayuda.interrumpida && pos === ayuda.cursorAntes) ayuda.visible = true;
            }
        }
    }
    Connections {
        target: Hyprland
        function onRawEvent(evento) {
            // Abrir un panel (SUPER+R, SUPER+D…) también cuenta; avisos y OSD que aparecen solos, no
            const panel = evento.name === "openlayer" && !/osd|emergente|notif|ayuda|tooltip/i.test(evento.data);
            if (ayuda.pulsada && (panel || ayuda.interrupciones.includes(evento.name))) { ayuda.interrumpida = true; ayuda.visible = false; ayuda.motivo = evento.name; }
        }
    }

    Binding { target: ayuda; property: "p"; value: ayuda.visible ? 1 : 0 }
    Behavior on p {
        NumberAnimation {
            duration: EstiloPanel.movimiento ? (ayuda.visible ? EstiloPanel.lento : EstiloPanel.rapido) : 0
            easing.type: ayuda.visible ? Easing.OutBack : Easing.InCubic
            easing.overshoot: 0.7
        }
    }

    // ── Limpieza de atajos y textos ─────────────────────────────────────
    function claveNormal(tecla) {
        return String(tecla || "").replace(/\s+/g, "").toUpperCase();
    }

    function etiquetaCorta(tecla, texto) {
        const k = claveNormal(tecla);
        const mapa = {
            "SUPER+Q": "Terminal",
            "SUPER+R": "Lanzador",
            "SUPER+ESPACIO": "Vista general",
            "SUPER+D": "Brújula",
            "SUPER+O": "Agente",
            "SUPER+C": "Cerrar ventana",
            "SUPER+V": "Flotante / mosaico",
            "SUPER+F": "Pantalla completa",
            "SUPER+1…SUPER+0": "Ir a espacio 1–10",
            "SUPER+SHIFT+1…SUPER+SHIFT+0": "Mover a espacio",
            "SUPER+S": "Scratchpad",
            "SUPER+L": "Bloquear",
            "SUPER+N": "Centro de control",
            "SUPER+SHIFT+V": "Portapapeles",
            "PRINT": "Captura de región",
            "SUPER+A": "Modo lanzar: apps"
        };
        if (mapa[k]) return mapa[k];
        return String(texto || "").split(/[:(·,]/)[0].trim();
    }

    function partesTecla(tecla) {
        const s = String(tecla || "").trim();
        if (!s) return [];
        // Rangos como "SUPER+1 … SUPER+0" o "SUPER+SHIFT+1 … SUPER+SHIFT+0"
        if (s.includes("…")) {
            const tieneShift = /SHIFT/i.test(s);
            const piezas = [];
            if (tieneShift) piezas.push({ texto: "⇧", mod: true, aviso: false });
            piezas.push({ texto: "1–0", mod: false, aviso: false });
            return piezas;
        }
        // Tecla suelta sin SUPER (p. ej. PRINT)
        if (!/^SUPER\+/i.test(s)) {
            const etiqueta = s.toUpperCase() === "PRINT" ? "Print" : s;
            return [{ texto: etiqueta, mod: false, aviso: s.toUpperCase() === "PRINT" }];
        }
        const sinSuper = s.replace(/^SUPER\+/i, "");
        return sinSuper.split("+").filter(Boolean).map(parte => {
            const up = parte.trim().toUpperCase();
            if (up === "SHIFT") return { texto: "⇧", mod: true, aviso: false };
            if (up === "CTRL" || up === "CONTROL") return { texto: "Ctrl", mod: true, aviso: false };
            if (up === "ALT") return { texto: "Alt", mod: true, aviso: false };
            if (up === "ESPACIO" || up === "SPACE") return { texto: "Espacio", mod: false, aviso: false };
            if (up === "PRINT") return { texto: "Print", mod: false, aviso: true };
            return { texto: parte.trim(), mod: false, aviso: false };
        });
    }

    function categoriaDe(item) {
        const g = String(item.grupo || "").toLowerCase();
        if (g.includes("apps") || g.includes("productividad")) return 0;
        if (g.includes("ventanas") || g.includes("workspaces")) return 1;
        if (g.includes("sistema") || g.includes("capturas")) return 2;
        const k = claveNormal(item.tecla);
        if (["SUPER+Q", "SUPER+R", "SUPER+ESPACIO", "SUPER+D", "SUPER+O"].includes(k)) return 0;
        if (["SUPER+C", "SUPER+V", "SUPER+F", "SUPER+S"].includes(k) || k.includes("1…SUPER+0")) return 1;
        return 2;
    }

    readonly property var columnasBento: {
        const apps = [];
        const ventanas = [];
        const sistema = [];
        for (const f of (ayuda.esenciales ?? [])) {
            const c = categoriaDe(f);
            if (c === 0) apps.push(f);
            else if (c === 1) ventanas.push(f);
            else sistema.push(f);
        }
        sistema.push({ tecla: "SUPER+A", texto: "Modo lanzar: Opera, apps", grupo: "Sistema" });
        return [
            { titulo: "APLICACIONES",        icono: String.fromCodePoint(0xF003B), acento: Paleta.acento,  filas: apps },
            { titulo: "VENTANAS Y ESPACIOS", icono: String.fromCodePoint(0xF05B2), acento: Paleta.acento2, filas: ventanas },
            { titulo: "SISTEMA Y ACCIONES",  icono: String.fromCodePoint(0xF0493), acento: Paleta.exito,   filas: sistema }
        ];
    }

    // ── Modos de teclado (submaps) ──────────────────────────────────────
    readonly property var appsLanzar: [
        { tecla: "O", nombre: "Opera GX",  icono: String.fromCodePoint(0xF03CE) },
        { tecla: "T", nombre: "Terminal",  icono: String.fromCodePoint(0xF018D) },
        { tecla: "E", nombre: "Archivos",  icono: String.fromCodePoint(0xF024B) },
        { tecla: "W", nombre: "WhatsApp",  icono: String.fromCodePoint(0xF05A3) },
        { tecla: "D", nombre: "Discord",   icono: String.fromCodePoint(0xF066F) },
        { tecla: "G", nombre: "Roblox",    icono: String.fromCodePoint(0xF0297) },
        { tecla: "S", nombre: "Spotify",   icono: String.fromCodePoint(0xF04C7) },
        { tecla: "N", nombre: "Nebula",    icono: String.fromCodePoint(0xF0AE2) },
        { tecla: "I", nombre: "Impresora", icono: String.fromCodePoint(0xF042A) }
    ]

    readonly property var ventana: Hyprland.activeToplevel
    readonly property var espacioActivo: Hyprland.focusedWorkspace
    readonly property var filasVentana: [
        { teclas: [{ texto: "C", mod: false }], texto: "Cerrar" },
        { teclas: [{ texto: "F", mod: false }], texto: "Completa" },
        { teclas: [{ texto: "V", mod: false }], texto: "Flotante" },
        { teclas: [{ texto: "⇧", mod: true }, { texto: "←→↑↓", mod: false }], texto: "Mover" },
        { teclas: [{ texto: "T", mod: false }], texto: "Grupo" }
    ]

    PanelWindow {
        id: ventanaCapa
        screen: Quickshell.screens.find(s => s.name === Isla.enfocado) ?? Quickshell.screens[0]
        visible: ayuda.visible || ayuda.p > 0.001
        color: "transparent"
        anchors.bottom: true
        margins.bottom: 48
        exclusionMode: ExclusionMode.Ignore
        implicitWidth: tarjeta.width + 96
        implicitHeight: tarjeta.height + 104
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "quickshell-ayuda-super"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        mask: Region {}

        Item {
            id: tarjeta
            anchors.centerIn: parent
            width: Math.min(960, Math.max(760, (ventanaCapa.screen?.width ?? 1920) - 128))
            height: columna.implicitHeight + 48
            opacity: Math.max(0, Math.min(1, ayuda.p * 1.45))
            scale: 0.96 + 0.04 * ayuda.p
            transformOrigin: Item.Bottom
            transform: Translate { y: (1 - ayuda.p) * 16 }

            FondoPanel {
                anchors.fill: parent
                radio: EstiloPanel.rPanel
                acento: ayuda.acentoActivo
                acento2: ModoTeclado.activo ? Paleta.acento : Paleta.acento2
            }

            // Destello especular sutil al abrir (mismo lenguaje que Superpuesta.qml)
            Item {
                id: destello
                property real avance: 0
                visible: EstiloPanel.profundidad && barrido.running
                x: EstiloPanel.rPanel * .8
                y: 1
                width: Math.max(0, tarjeta.width - 2 * x)
                height: 3
                clip: true

                Rectangle {
                    width: Math.min(180, destello.width * .36)
                    height: 2
                    x: (destello.width + width) * destello.avance - width
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: .5; color: Qt.alpha(Qt.lighter(ayuda.acentoActivo, 1.3), .48) }
                        GradientStop { position: 1; color: "transparent" }
                    }
                }
                SequentialAnimation {
                    id: barrido
                    PropertyAction { target: destello; property: "avance"; value: 0 }
                    PauseAnimation { duration: 60 }
                    NumberAnimation { target: destello; property: "avance"; to: 1; duration: 760; easing.type: Easing.OutCubic }
                }
            }
            Connections {
                target: ayuda
                function onVisibleChanged() {
                    if (ayuda.visible && EstiloPanel.movimiento && EstiloPanel.profundidad) barrido.restart();
                }
            }

            ColumnLayout {
                id: columna
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 24 }
                spacing: 16

                // ── Cabecera editorial ──────────────────────────────────
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 12

                    // Medallón de cristal teñido
                    Item {
                        implicitWidth: 36; implicitHeight: 36
                        RectangularShadow {
                            anchors.fill: parent
                            visible: EstiloPanel.profundidad
                            radius: EstiloPanel.rControl
                            blur: 16; spread: -4
                            color: Qt.alpha(ayuda.acentoActivo, EstiloPanel.fondoClaro ? .16 : .28)
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: EstiloPanel.rControl
                            color: Qt.alpha(ayuda.acentoActivo, EstiloPanel.fondoClaro ? .11 : .14)
                            border { width: 1; color: Qt.alpha(ayuda.acentoActivo, .28) }
                            Text {
                                anchors.centerIn: parent
                                text: ayuda.iconoCabecera
                                color: ayuda.acentoActivo
                                font { family: Paleta.fuente; pixelSize: 20 }
                            }
                        }
                    }

                    ColumnLayout {
                        spacing: 2
                        Text {
                            text: ModoTeclado.activo ? "Modo " + ModoTeclado.nombre : "Atajos de SUPER"
                            color: Paleta.texto
                            font { family: EstiloPanel.fuente; pixelSize: 16; weight: Font.DemiBold }
                        }
                        Text {
                            text: ModoTeclado.activo
                                ? "Pulsa una tecla para actuar · Esc cancela"
                                : "Mantén SUPER y pulsa una tecla · suelta para ocultar"
                            color: EstiloPanel.tenue
                            font { family: Paleta.fuente; pixelSize: 11 }
                        }
                    }

                    Item { Layout.fillWidth: true }

                    // Píldora de espacio activo
                    Rectangle {
                        visible: ayuda.espacioActivo !== null
                        implicitWidth: filaEspacio.implicitWidth + 24
                        implicitHeight: 32
                        radius: height / 2
                        color: EstiloPanel.relleno
                        border { width: 1; color: EstiloPanel.borde }
                        RowLayout {
                            id: filaEspacio
                            anchors.centerIn: parent
                            spacing: 8
                            Rectangle {
                                implicitWidth: 8; implicitHeight: 8
                                radius: height / 2
                                color: ayuda.acentoActivo
                                RectangularShadow {
                                    anchors.fill: parent
                                    visible: EstiloPanel.profundidad
                                    radius: parent.radius; blur: 8
                                    color: Qt.alpha(ayuda.acentoActivo, .55)
                                }
                            }
                            Text {
                                text: "Espacio " + (ayuda.espacioActivo?.id ?? 1)
                                color: EstiloPanel.secundario
                                font { family: Paleta.fuente; pixelSize: 11; weight: Font.DemiBold; features: { "tnum": 1 } }
                            }
                        }
                    }

                    // Píldora de acción (SUPER+H / Esc)
                    Rectangle {
                        implicitWidth: filaPista.implicitWidth + 16
                        implicitHeight: 32
                        radius: EstiloPanel.rControl
                        color: EstiloPanel.relleno
                        border { width: 1; color: EstiloPanel.borde }
                        RowLayout {
                            id: filaPista
                            anchors.centerIn: parent
                            spacing: 8
                            Tecla {
                                texto: ModoTeclado.activo ? "Esc" : "H"
                                tinte: ModoTeclado.activo ? Paleta.peligro : Paleta.acento
                            }
                            Text {
                                text: ModoTeclado.activo ? "Salir" : "Todos"
                                color: EstiloPanel.tenue
                                font { family: Paleta.fuente; pixelSize: 11; weight: Font.DemiBold }
                            }
                        }
                    }
                }

                // ── Modo normal: 3 columnas Bento ───────────────────────
                RowLayout {
                    visible: !ModoTeclado.activo
                    Layout.fillWidth: true
                    spacing: 12

                    Repeater {
                        model: ayuda.columnasBento
                        TarjetaPanel {
                            id: columnaBento
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.preferredWidth: 1
                            acento: modelData.acento
                            relleno: 16
                            espaciado: 8

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                Rectangle {
                                    implicitWidth: 24; implicitHeight: 24
                                    radius: EstiloPanel.rChip
                                    color: Qt.alpha(columnaBento.modelData.acento, EstiloPanel.fondoClaro ? .12 : .15)
                                    border { width: 1; color: Qt.alpha(columnaBento.modelData.acento, .24) }
                                    Text {
                                        anchors.centerIn: parent
                                        text: columnaBento.modelData.icono
                                        color: columnaBento.modelData.acento
                                        font { family: Paleta.fuente; pixelSize: 13 }
                                    }
                                }
                                Etiqueta {
                                    text: columnaBento.modelData.titulo
                                    color: Paleta.texto
                                }
                            }

                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 1
                                color: EstiloPanel.borde
                            }

                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                spacing: 8
                                Repeater {
                                    model: columnaBento.modelData.filas
                                    RowLayout {
                                        id: filaAtajo
                                        required property var modelData
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Text {
                                            Layout.fillWidth: true
                                            text: ayuda.etiquetaCorta(filaAtajo.modelData.tecla, filaAtajo.modelData.texto)
                                            elide: Text.ElideRight
                                            color: EstiloPanel.secundario
                                            font { family: Paleta.fuente; pixelSize: 13 }
                                        }
                                        Row {
                                            spacing: 4
                                            Repeater {
                                                model: ayuda.partesTecla(filaAtajo.modelData.tecla)
                                                Tecla {
                                                    required property var modelData
                                                    texto: modelData.texto
                                                    tinte: modelData.aviso ? Paleta.aviso
                                                        : modelData.mod ? Paleta.gris
                                                        : Paleta.texto
                                                }
                                            }
                                        }
                                    }
                                }
                                Item { Layout.fillHeight: true }
                            }
                        }
                    }
                }

                // ── Modo lanzar: mosaico táctil de 3×3 ──────────────────
                GridLayout {
                    visible: ModoTeclado.activo && ModoTeclado.actual === "lanzar"
                    Layout.fillWidth: true
                    columns: 3
                    columnSpacing: 12
                    rowSpacing: 8

                    Repeater {
                        model: ayuda.appsLanzar
                        Rectangle {
                            id: fichaLanzar
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            implicitHeight: 56
                            radius: EstiloPanel.rTarjeta
                            color: EstiloPanel.superficie
                            border { width: 1; color: EstiloPanel.borde }

                            RowLayout {
                                anchors { fill: parent; margins: 12 }
                                spacing: 8
                                Tecla {
                                    texto: fichaLanzar.modelData.tecla
                                    tinte: Paleta.acento
                                    tam: 12
                                }
                                Text {
                                    text: fichaLanzar.modelData.icono
                                    color: Paleta.acento2
                                    font { family: Paleta.fuente; pixelSize: 16 }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: fichaLanzar.modelData.nombre
                                    elide: Text.ElideRight
                                    color: Paleta.texto
                                    font { family: Paleta.fuente; pixelSize: 13; weight: Font.DemiBold }
                                }
                            }
                        }
                    }
                }

                // ── Modo redimensionar: 2 tarjetas lado a lado ──────────
                RowLayout {
                    visible: ModoTeclado.activo && ModoTeclado.actual === "redimensionar"
                    Layout.fillWidth: true
                    spacing: 12

                    TarjetaPanel {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        acento: Paleta.acento2
                        relleno: 16
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            Row {
                                spacing: 4
                                Tecla { texto: "←"; tinte: Paleta.acento2; tam: 12 }
                                Tecla { texto: "→"; tinte: Paleta.acento2; tam: 12 }
                                Tecla { texto: "↑"; tinte: Paleta.acento2; tam: 12 }
                                Tecla { texto: "↓"; tinte: Paleta.acento2; tam: 12 }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text { text: "Cambiar tamaño ±30 px"; color: Paleta.texto; font { family: Paleta.fuente; pixelSize: 13; weight: Font.DemiBold } }
                                Text { text: "Mantén pulsado para repetir"; color: EstiloPanel.tenue; font { family: Paleta.fuente; pixelSize: 11 } }
                            }
                        }
                    }

                    TarjetaPanel {
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        acento: Paleta.acento
                        relleno: 16
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            Row {
                                spacing: 4
                                Tecla { texto: "Enter"; tinte: Paleta.exito; tam: 12 }
                                Tecla { texto: "Esc"; tinte: Paleta.peligro; tam: 12 }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                Text { text: "Salir del modo"; color: Paleta.texto; font { family: Paleta.fuente; pixelSize: 13; weight: Font.DemiBold } }
                                Text { text: "Conserva el tamaño actual"; color: EstiloPanel.tenue; font { family: Paleta.fuente; pixelSize: 11 } }
                            }
                        }
                    }
                }

                // ── Respaldo para cualquier otro submap ─────────────────
                TarjetaPanel {
                    visible: ModoTeclado.activo && ModoTeclado.actual !== "lanzar" && ModoTeclado.actual !== "redimensionar"
                    Layout.fillWidth: true
                    acento: Paleta.acento2
                    relleno: 16
                    Text {
                        Layout.fillWidth: true
                        text: ModoTeclado.ayuda
                        wrapMode: Text.WordWrap
                        color: Paleta.texto
                        font { family: Paleta.fuente; pixelSize: 13 }
                    }
                }

                // ── Barra contextual de ventana activa ──────────────────
                Rectangle {
                    visible: !ModoTeclado.activo && ayuda.ventana !== null
                    Layout.fillWidth: true
                    implicitHeight: filaVentana.implicitHeight + 16
                    radius: EstiloPanel.rTarjeta
                    color: EstiloPanel.superficie
                    border { width: 1; color: EstiloPanel.borde }

                    RowLayout {
                        id: filaVentana
                        anchors { fill: parent; leftMargin: 16; rightMargin: 16; topMargin: 8; bottomMargin: 8 }
                        spacing: 12

                        IconoApp {
                            visible: !EstadoEscritorio.privacidad
                            lado: 24
                            app: ({ clase: ayuda.ventana?.lastIpcObject?.class ?? "", nombre: ayuda.ventana?.title ?? "" })
                        }
                        Rectangle {
                            visible: EstadoEscritorio.privacidad
                            implicitWidth: 24; implicitHeight: 24
                            radius: EstiloPanel.rChip
                            color: Qt.alpha(Paleta.acento2, .14)
                            Text {
                                anchors.centerIn: parent
                                text: String.fromCodePoint(0xF033E)
                                color: Paleta.acento2
                                font { family: Paleta.fuente; pixelSize: 13 }
                            }
                        }

                        ColumnLayout {
                            spacing: 0
                            Etiqueta { text: "VENTANA" }
                            Text {
                                Layout.maximumWidth: 220
                                text: EstadoEscritorio.privacidad ? "Ventana actual" : (ayuda.ventana?.title ?? "")
                                elide: Text.ElideRight
                                color: Paleta.texto
                                font { family: Paleta.fuente; pixelSize: 12; weight: Font.DemiBold }
                            }
                        }

                        Rectangle {
                            implicitWidth: 1
                            implicitHeight: 24
                            color: EstiloPanel.borde
                        }

                        Item { Layout.fillWidth: true }

                        Repeater {
                            model: ayuda.filasVentana
                            RowLayout {
                                id: accionVentana
                                required property var modelData
                                spacing: 4
                                Row {
                                    spacing: 4
                                    Repeater {
                                        model: accionVentana.modelData.teclas
                                        Tecla {
                                            required property var modelData
                                            texto: modelData.texto
                                            tinte: modelData.mod ? Paleta.gris : Paleta.texto
                                        }
                                    }
                                }
                                Text {
                                    text: accionVentana.modelData.texto
                                    color: EstiloPanel.secundario
                                    font { family: Paleta.fuente; pixelSize: 12 }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
