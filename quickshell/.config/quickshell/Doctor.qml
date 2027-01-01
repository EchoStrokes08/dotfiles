// Orion Doctor: panel ligero de diagnóstico integral y auto-auditoría del escritorio.
//   Backend: ~/.config/hypr/scripts/orion_doctor.py --json (< 3 s, solo lectura)
//   Atajos: R volver a auditar · Esc cerrar
import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io

Superpuesta {
    id: panel
    espacio: "doctor"
    anchoTarjeta: 740
    alturaRelativa: 0.10
    panelCuidado: true
    acentoPanel: panel.colorEstado(panel.datos.estado || "OK")

    readonly property string script: Quickshell.env("HOME") + "/.config/hypr/scripts/orion_doctor.py"
    property var datos: ({ estado: "OK", duracion_ms: 0, checks: [], conteo: { ok: 0, aviso: 0, critico: 0 } })
    property bool cargando: false
    property string aviso: ""

    function g(cp) { return String.fromCodePoint(cp); }

    function colorEstado(estado) {
        if (estado === "Crítico") return Paleta.peligro;
        if (estado === "Aviso") return Paleta.aviso;
        return Paleta.exito;
    }

    function auditar() {
        if (!abierto || procDoctor.running) return;
        cargando = true;
        aviso = "";
        procDoctor.command = [script, "--json"];
        procDoctor.running = true;
    }

    function copiarInforme() {
        const lineas = ["Orion Doctor — " + (datos.estado || "OK") + " (" + (datos.duracion_ms || 0) + " ms)"];
        for (const c of (datos.checks || [])) {
            lineas.push("[" + c.estado + "] " + c.nombre + ": " + c.resumen);
            if (c.accion_sugerida) lineas.push("  → " + c.accion_sugerida);
        }
        Quickshell.execDetached(["wl-copy", "--", lineas.join("\n")]);
        aviso = "Informe copiado al portapapeles.";
    }

    onAbiertoChanged: {
        if (!abierto) {
            procDoctor.running = false;
            cargando = false;
            aviso = "";
        }
    }

    onAbriendose: {
        auditar();
        Qt.callLater(() => contenidoPrincipal.forceActiveFocus());
    }

    Process {
        id: procDoctor
        stdout: StdioCollector { id: outDoc }
        onExited: () => {
            panel.cargando = false;
            if (!panel.abierto) return;
            try {
                const obj = JSON.parse(outDoc.text.trim());
                if (obj && obj.ok) panel.datos = obj;
            } catch (e) {
                panel.aviso = "No se pudo completar la auditoría.";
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
            if (e.key === Qt.Key_R) { panel.auditar(); e.accepted = true; }
        }

        EncabezadoPanel {
            titulo: "Orion Doctor"
            seccion: panel.cargando ? "Ejecutando diagnóstico integral…"
                : "Veredicto: " + (panel.datos.estado || "OK") + " · " + (panel.datos.duracion_ms || 0) + " ms · Solo lectura"
            simbolo: panel.g(0xF05E0)
            tinte: panel.colorEstado(panel.datos.estado || "OK")
            onCerrar: panel.abierto = false
        }

        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Text {
                Layout.fillWidth: true
                text: panel.aviso !== "" ? panel.aviso
                    : (panel.datos.conteo?.ok ?? 0) + " OK · " + (panel.datos.conteo?.aviso ?? 0) + " avisos · " + (panel.datos.conteo?.critico ?? 0) + " críticos"
                color: EstiloPanel.tenue
                font { family: Paleta.mono; pixelSize: 12; features: { "tnum": 1 } }
            }
            BotonCompacto { text: "Copiar informe"; enabled: !panel.cargando && (panel.datos.checks?.length ?? 0) > 0; onClicked: panel.copiarInforme() }
            BotonCompacto { text: panel.cargando ? "Auditando…" : "Volver a auditar"; destacado: true; enabled: !panel.cargando; onClicked: panel.auditar() }
        }

        TarjetaPanel {
            Layout.fillWidth: true
            relleno: EstiloPanel.e2
            espaciado: 6

            Repeater {
                model: panel.datos.checks ?? []
                Rectangle {
                    id: chkRow
                    required property var modelData
                    readonly property color tono: panel.colorEstado(modelData.estado)
                    Layout.fillWidth: true
                    implicitHeight: chkCol.implicitHeight + 16
                    radius: EstiloPanel.rControl
                    color: EstiloPanel.relleno
                    border { width: 1; color: modelData.estado === "OK" ? EstiloPanel.borde : Qt.alpha(tono, .40) }

                    ColumnLayout {
                        id: chkCol
                        anchors { fill: parent; margins: 8 }
                        spacing: 2
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Rectangle {
                                implicitHeight: 20; radius: height / 2
                                implicitWidth: lblEst.implicitWidth + 12
                                color: Qt.alpha(chkRow.tono, .16)
                                border { width: 1; color: Qt.alpha(chkRow.tono, .42) }
                                Text { id: lblEst; anchors.centerIn: parent; text: chkRow.modelData.estado; color: chkRow.tono; font { family: EstiloPanel.fuente; pixelSize: 11; weight: Font.DemiBold } }
                            }
                            Text { text: chkRow.modelData.nombre; color: Paleta.texto; font { family: EstiloPanel.fuente; pixelSize: 13; weight: Font.DemiBold } }
                            Text { Layout.fillWidth: true; elide: Text.ElideRight; horizontalAlignment: Text.AlignRight; text: chkRow.modelData.resumen; color: EstiloPanel.secundario; font { family: Paleta.mono; pixelSize: 11; features: { "tnum": 1 } } }
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: !!(chkRow.modelData.detalle)
                            wrapMode: Text.WrapAnywhere
                            text: chkRow.modelData.detalle
                            color: EstiloPanel.tenue
                            font { family: Paleta.mono; pixelSize: 11 }
                        }
                        Text {
                            Layout.fillWidth: true
                            visible: !!(chkRow.modelData.accion_sugerida)
                            wrapMode: Text.WordWrap
                            text: "Sugerencia: " + chkRow.modelData.accion_sugerida
                            color: chkRow.tono
                            font { family: EstiloPanel.fuente; pixelSize: 11 }
                        }
                    }
                }
            }
        }

        PieAtajos {
            Layout.alignment: Qt.AlignHCenter
            Layout.topMargin: 4
            atajos: [
                ["R", "auditar"],
                ["Esc", "cerrar"]
            ]
        }
    }
}
