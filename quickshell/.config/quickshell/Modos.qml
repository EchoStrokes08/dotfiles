// Orquestador de Modos de Entorno (SUPER+CTRL+M): Normal, Enfoque, Presentación y Batería Extrema.
//   Backend: ~/.config/hypr/scripts/modos_entorno.py (instantánea reversible en ~/.local/state/orion-modo-previo.json)
//   Atajos: 1 Normal · 2 Enfoque · 3 Presentación · 4 Batería · R refrescar · Esc cerrar
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

Superpuesta {
    id: panel
    espacio: "modos"
    anchoTarjeta: 680
    alturaRelativa: 0.12
    panelCuidado: true

    readonly property string script: Quickshell.env("HOME") + "/.config/hypr/scripts/modos_entorno.py"
    property var datos: ({ modo: "normal", etiqueta: "Normal", acciones: [], top_consumidores: [] })
    property bool ocupando: false
    property string aviso: ""
    property bool avisoError: false

    readonly property var catalogo: [
        { id: "normal", tecla: "1", nombre: "Normal", icono: 0xF02DC, desc: "Restaura tu instantánea previa: blur, animaciones, brillo, perfil y avisos." },
        { id: "enfoque", tecla: "2", nombre: "Enfoque", icono: 0xF04FE, desc: "No Molestar, micrófono silenciado, perfil equilibrado y ventanas inactivas atenuadas." },
        { id: "presentacion", tecla: "3", nombre: "Presentación", icono: 0xF0379, desc: "Bloquea avisos emergentes, inhibe suspensión/bloqueo y asegura audio limpio." },
        { id: "bateria", tecla: "4", nombre: "Batería extrema", icono: 0xF007E, desc: "Brillo 45%, perfil ahorro, pausa blur/animaciones y muestra los 3 procesos que más consumen." }
    ]

    function g(cp) { return String.fromCodePoint(cp); }

    function colorModo(id) {
        if (id === "enfoque") return Paleta.acento;
        if (id === "presentacion") return Paleta.acento2;
        if (id === "bateria") return Paleta.exito;
        return EstiloPanel.secundario;
    }

    function cargarEstado() {
        if (!abierto || procEstado.running) return;
        procEstado.command = [script, "estado"];
        procEstado.running = true;
    }

    function activar(modo) {
        if (ocupando) return;
        ocupando = true;
        aviso = "Aplicando modo " + modo + "…";
        avisoError = false;
        procActivar.command = [script, "activar", modo];
        procActivar.running = true;
    }

    onAbiertoChanged: {
        if (!abierto) {
            procEstado.running = false;
            procActivar.running = false;
            ocupando = false;
            aviso = "";
        }
    }

    onAbriendose: {
        aviso = "";
        cargarEstado();
        Qt.callLater(() => contenidoPrincipal.forceActiveFocus());
    }

    Process {
        id: procEstado
        stdout: StdioCollector { id: outEst }
        onExited: () => {
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outEst.text.trim());
                if (obj && obj.ok) panel.datos = obj;
            } catch (e) {}
        }
    }

    Process {
        id: procActivar
        stdout: StdioCollector { id: outAct }
        onExited: () => {
            panel.ocupando = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outAct.text.trim());
                if (obj && obj.ok) {
                    panel.datos = obj;
                    panel.aviso = obj.mensaje || "Modo actualizado.";
                    panel.avisoError = false;
                } else {
                    panel.aviso = obj?.error || "No se pudo activar el modo.";
                    panel.avisoError = true;
                }
            } catch (e) {
                panel.aviso = "No se pudo activar el modo.";
                panel.avisoError = true;
            }
        }
    }

    ColumnLayout {
        id: contenidoPrincipal
        width: parent.width
        spacing: 12
        focus: true

        Keys.onPressed: (e) => {
            if (e.key === Qt.Key_Escape) { panel.abierto = false; e.accepted = true; return; }
            if (e.isAutoRepeat) return;
            if (e.key === Qt.Key_1 || e.text === "1") { panel.activar("normal"); e.accepted = true; }
            else if (e.key === Qt.Key_2 || e.text === "2") { panel.activar("enfoque"); e.accepted = true; }
            else if (e.key === Qt.Key_3 || e.text === "3") { panel.activar("presentacion"); e.accepted = true; }
            else if (e.key === Qt.Key_4 || e.text === "4") { panel.activar("bateria"); e.accepted = true; }
            else if (e.key === Qt.Key_R) { panel.cargarEstado(); e.accepted = true; }
        }

        EncabezadoPanel {
            titulo: "Modos de entorno"
            seccion: "Activo: " + (panel.datos.etiqueta || "Normal") + (panel.datos.modo !== "normal" ? " · reversible al volver a Normal" : "")
            simbolo: panel.g(0xF0E1B)
            tinte: panel.colorModo(panel.datos.modo)
            onCerrar: panel.abierto = false
        }

        GridLayout {
            Layout.fillWidth: true
            columns: 2
            columnSpacing: 12
            rowSpacing: 12

            Repeater {
                model: panel.catalogo
                TarjetaPanel {
                    id: cardModo
                    required property var modelData
                    readonly property bool activo: panel.datos.modo === modelData.id
                    readonly property color tono: panel.colorModo(modelData.id)
                    Layout.fillWidth: true
                    Layout.preferredWidth: 1
                    relleno: EstiloPanel.e4
                    espaciado: 8
                    border { width: activo ? 1.5 : 1; color: activo ? Qt.alpha(tono, .72) : sobreModo.hovered ? EstiloPanel.bordeFuerte : EstiloPanel.borde }
                    color: activo ? Qt.tint(EstiloPanel.elevada, Qt.alpha(tono, .10)) : sobreModo.hovered ? EstiloPanel.elevada : EstiloPanel.superficie
                    Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }

                    HoverHandler { id: sobreModo }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Rectangle {
                            implicitWidth: 32; implicitHeight: 32; radius: EstiloPanel.rControl
                            color: Qt.alpha(cardModo.tono, .14)
                            border { width: 1; color: Qt.alpha(cardModo.tono, .36) }
                            Text { anchors.centerIn: parent; text: panel.g(cardModo.modelData.icono); color: cardModo.tono; font { family: Paleta.mono; pixelSize: 16 } }
                        }
                        Text { Layout.fillWidth: true; text: cardModo.modelData.nombre; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 14; weight: Font.DemiBold } }
                        Text {
                            visible: cardModo.activo
                            text: "Activo"
                            color: cardModo.tono
                            font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.DemiBold }
                        }
                        Tecla { visible: !cardModo.activo; texto: cardModo.modelData.tecla }
                    }

                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        text: cardModo.modelData.desc
                        color: EstiloPanel.tenue
                        font { family: EstiloPanel.fuente; pixelSize: 12 }
                    }

                    MouseArea {
                        Layout.fillWidth: true
                        implicitHeight: 28
                        cursorShape: Qt.PointingHandCursor
                        enabled: !panel.ocupando
                        onClicked: panel.activar(cardModo.modelData.id)
                        Text {
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            text: cardModo.activo ? "Reaplicar" : "Activar modo"
                            color: cardModo.activo ? cardModo.tono : EstiloPanel.secundario
                            font { family: EstiloPanel.fuente; pixelSize: 12; weight: Font.DemiBold }
                        }
                    }
                }
            }
        }

        // Top 3 consumidores (solo en Batería Extrema)
        TarjetaPanel {
            Layout.fillWidth: true
            visible: panel.datos.modo === "bateria" && (panel.datos.top_consumidores?.length ?? 0) > 0
            relleno: EstiloPanel.e3
            espaciado: 6
            Text { text: "Procesos con mayor consumo ahora"; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 13; weight: Font.DemiBold } }
            Repeater {
                model: panel.datos.top_consumidores ?? []
                RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: modelData.comm + " (PID " + modelData.pid + ")"; color: EstiloPanel.secundario; font { family: Paleta.mono; pixelSize: 11 } }
                    Text { text: modelData.cpu_pct.toFixed(1) + "% CPU · " + modelData.rss_mb + " MB"; color: Paleta.exito; font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } } }
                }
            }
        }

        // Resumen de acciones / aviso
        RowLayout {
            Layout.fillWidth: true
            visible: panel.aviso !== "" || (panel.datos.acciones?.length ?? 0) > 0
            spacing: 8
            Text {
                Layout.fillWidth: true
                elide: Text.ElideRight
                text: panel.aviso !== "" ? panel.aviso : (panel.datos.acciones || []).join(" · ")
                color: panel.avisoError ? Paleta.peligro : EstiloPanel.tenue
                font { family: EstiloPanel.fuente; pixelSize: 11 }
            }
            BotonCompacto {
                visible: panel.datos.modo !== "normal"
                text: "Volver a Normal"
                destacado: true
                enabled: !panel.ocupando
                onClicked: panel.activar("normal")
            }
        }

        PieAtajos {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 4
            atajos: [
                ["1-4", "modos"],
                ["R", "refrescar"],
                ["Esc", "cerrar"]
            ]
        }
    }
}
