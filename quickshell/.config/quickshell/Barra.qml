// Barra superior hecha en Quickshell.
// Izquierda: workspaces + ventana activa · centro: reloj · derecha: BarraDerecha.qml
// Una barra por pantalla: shell.qml la crea con Variants { model: Quickshell.screens }.
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import Quickshell.Widgets

PanelWindow {
    id: barra
    signal relojPulsado()               // shell.qml lo conecta con el dashboard

    // Solo se oculta en el espacio del juego; sigue su ventana al moverla.
    readonly property bool juegoEnEspacio: {
        const datos = EstadoEscritorio.datos;
        if (datos.juego_activo !== "true") return false;
        const ws = monitor?.activeWorkspace;
        if (!ws) return false;
        if (String(ws.id) === datos.juego_espacio_manual) return true;
        const direcciones = String(datos.juego_ventanas || "").split(",")
            .filter(a => a !== "").map(a => a.replace(/^0x/, ""));
        return ws.toplevels.values.some(t =>
            direcciones.includes(String(t.address).replace(/^0x/, "")));
    }
    // Nunca `visible: false`: ocultar un PanelWindow destruye su superficie mientras los textos de la
    // barra (título «Geometry Dash», reloj…) siguen actualizándose en el mismo instante, y Quickshell
    // se caía (SIGSEGV en QQuickText → QQuickLayout::invalidate, 26-nov 14:27 y 23:04). Jugando la barra
    // sigue mapeada: sin contenido, sin reservar alto y sin recibir clics (tests/test_estilo.py lo vigila).
    readonly property bool oculta: juegoEnEspacio
    contentItem.visible: !oculta
    exclusionMode: oculta ? ExclusionMode.Ignore : ExclusionMode.Auto
    mask: oculta ? sinEntrada : null
    Region { id: sinEntrada }
    // La isla del reloj enseña los avisos (volumen, brillo…) solo si esta barra se ve (Isla.qml)
    function registrarIsla() { Isla.registrar(monitor?.name ?? "", !oculta); }
    onOcultaChanged: registrarIsla()
    onMonitorChanged: registrarIsla()
    Component.onCompleted: registrarIsla()

    // Barra compacta (32px) con tres islas arquitectónicas de grafito (IslaBarra.qml)
    anchors { top: true; left: true; right: true }   // 3 bordes → reserva su alto
    margins.top: 4
    implicitHeight: 32
    color: "transparent"
    WlrLayershell.namespace: "quickshell-barra"

    readonly property var monitor: Hyprland.monitorFor(screen)
    readonly property real margen: 8      // de las islas al borde de la pantalla

    SystemClock { id: reloj; precision: SystemClock.Minutes }
    // Dónde está el puntero en la barra: lo que se abra desde aquí nace de ese punto (Origen.qml)
    HoverHandler { id: puntero }
    // Modo zen: durante una sesión de concentración se apaga todo menos la isla del reloj (el anillo);
    // vuelve al pasar el ratón por la barra
    readonly property bool zen: Concentracion.activo && !puntero.hovered
    function marcarOrigen() { Origen.marcarPunto(puntero.point.position.x, puntero.point.position.y, screen?.name ?? ""); }
    // Próxima cita en 30 min o menos (o en curso): chip junto a la hora (ORION 5.7). Nunca con privacidad.
    readonly property var citaCercana: {
        const ahora = reloj.date;
        if (EstadoEscritorio.privacidad || EstadoEscritorio.capturaPrivada) return null;
        const e = Eventos.proximos(1)[0];
        if (!e || e.todoDia) return null;
        const min = Math.round((e.inicio - ahora) / 60000);
        if (e.inicio <= ahora && e.fin > ahora) return { titulo: e.titulo, cuando: "ahora" };
        return min >= 0 && min <= 30 ? { titulo: e.titulo, cuando: min <= 1 ? "ya" : min + " min" } : null;
    }

    function refrescar(que) { derecha.refrescar(que); }

    // ── Derecha: bandeja, Buds, volumen, red… ───────────────────────────
    IslaBarra {
        id: islaDerecha
        atenuada: barra.zen
        anchors { right: parent.right; rightMargin: barra.margen; verticalCenter: parent.verticalCenter }
        implicitWidth: derecha.implicitWidth + 12
        Behavior on implicitWidth { NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }
        BarraDerecha {
            id: derecha
            ventana: barra
            onAntesDeEjecutar: barra.marcarOrigen()
            prioridad: ModoTeclado.activo || EstadoEscritorio.privacidad
            compacto: barra.width < 1400
            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
        }
    }

    // ── Izquierda: workspaces y ventana activa ──────────────────────────
    RowLayout {
        id: izquierda
        anchors { left: parent.left; leftMargin: barra.margen; verticalCenter: parent.verticalCenter }
        spacing: 6

        IslaBarra {
            id: islaEspacios
            atenuada: barra.zen
            implicitWidth: filaEspacios.implicitWidth + 8
            Behavior on implicitWidth { NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }
            RowLayout {
                id: filaEspacios
                anchors { left: parent.left; leftMargin: 4; verticalCenter: parent.verticalCenter }
                spacing: 4

                BarraEspacios { monitor: barra.monitor; ayuda: ayudaBarra; previa: previaEspacio }

                IndicadorTeclado { id: modoTeclado }

                // Indicador discreto de Modo de Entorno (solo visible cuando modo != normal; 0% CPU vía FileView)
                Rectangle {
                    id: chipModoEntorno
                    property string modoId: "normal"
                    property string modoEtq: "Normal"
                    FileView {
                        path: Quickshell.env("HOME") + "/.local/state/orion-modo.json"
                        watchChanges: true
                        printErrors: false
                        onFileChanged: reload()
                        onLoaded: {
                            try {
                                const d = JSON.parse(text());
                                chipModoEntorno.modoId = d.modo || "normal";
                                chipModoEntorno.modoEtq = d.etiqueta || "Normal";
                            } catch (e) {
                                chipModoEntorno.modoId = "normal";
                            }
                        }
                    }
                    visible: modoId !== "normal"
                    implicitWidth: filaModoEntorno.implicitWidth + 16
                    implicitHeight: 24
                    radius: 6
                    readonly property color tono: modoId === "presentacion" ? Paleta.acento2 : modoId === "bateria" ? Paleta.exito : Paleta.acento
                    color: Qt.alpha(tono, zonaModoEntorno.containsMouse ? .22 : .14)
                    border { width: 1; color: Qt.alpha(tono, .30) }
                    Row {
                        id: filaModoEntorno
                        anchors.centerIn: parent
                        spacing: 4
                        Rectangle { anchors.verticalCenter: parent.verticalCenter; width: 6; height: 6; radius: height / 2; color: chipModoEntorno.tono }
                        Text { text: chipModoEntorno.modoEtq; color: Paleta.texto; font { family: Paleta.fuente; pixelSize: 11; weight: Font.DemiBold } }
                    }
                    MouseArea {
                        id: zonaModoEntorno
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { barra.marcarOrigen(); Quickshell.execDetached(["qs", "ipc", "call", "modos", "toggle"]); }
                    }
                }

                // Perfil del escritorio (o reunión / privacidad)
                Rectangle {
                    id: perfil
                    // solo cuando el escritorio no está en su estado habitual (perfil cristal, sin reunión ni privacidad)
                    visible: Reunion.activa || EstadoEscritorio.privacidad || EstadoEscritorio.perfil !== "cristal"
                    implicitWidth: filaPerfil.implicitWidth + 16
                    implicitHeight: 24
                    radius: 6
                    readonly property color tono: Reunion.activa ? Paleta.peligro : EstadoEscritorio.privacidad ? Paleta.acento2 : Paleta.acento
                    color: Qt.alpha(perfil.tono, zonaPerfil.containsMouse ? .22 : .14)
                    border { width: 1; color: Qt.alpha(tono, .30) }
                    Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
                    Row {
                        id: filaPerfil
                        anchors.centerIn: parent
                        spacing: 4
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: 6; height: 6; radius: height / 2
                            color: perfil.tono
                        }
                        Text {
                            id: etiquetaPerfil
                            text: Reunion.activa ? "Reunión " + Reunion.cuenta : EstadoEscritorio.privacidad ? "Privacidad" : EstadoEscritorio.perfil
                            color: Paleta.texto
                            font { family: Paleta.fuente; pixelSize: 11; weight: Font.DemiBold }
                        }
                    }
                    MouseArea {
                        id: zonaPerfil
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: { barra.marcarOrigen(); Quickshell.execDetached(Reunion.activa ? ["qs", "ipc", "call", "mesa", "abrir", "reunion"] : ["qs", "ipc", "call", "centroEscritorio", "toggle"]); }
                    }
                }
            }
        }

        // Ventana activa: icono + título, en su propia isla
        IslaBarra {
            id: islaVentana
            atenuada: barra.zen
            readonly property var actual: ToplevelManager.activeToplevel
            readonly property string icono: {
                const e = actual ? DesktopEntries.heuristicLookup(actual.appId) : null;
                return e ? Quickshell.iconPath(e.icon, true) : "";
            }
            // El título cede espacio: nunca debe llegar a donde va el reloj (si no, la bandeja lo tapa).
            // Hueco = desde aquí hasta la isla derecha, menos el reloj y márgenes; tope 320 px.
            readonly property real hueco: islaDerecha.x - izquierda.x - islaEspacios.width - 8 - centro.implicitWidth - 40
            visible: !ModoTeclado.activo && !EstadoEscritorio.privacidad && !EstadoEscritorio.capturaPrivada && actual !== null && actual.title !== "" && hueco > 80
            tinte: .015
            implicitWidth: Math.max(0, Math.min(320, hueco, filaVentana.implicitWidth + (islaVentana.icono !== "" ? 20 : 24)))
            Layout.preferredWidth: implicitWidth
            Behavior on implicitWidth { NumberAnimation { duration: EstiloPanel.normal; easing.type: Easing.OutCubic } }

            // Al cambiar de ventana el título entra desde abajo; si además cambia la app, el icono da un saltito
            readonly property string app: actual?.appId ?? ""
            onActualChanged: if (EstiloPanel.movimiento) entradaTitulo.restart()
            onAppChanged: if (EstiloPanel.movimiento) saltoIcono.restart()
            ParallelAnimation {
                id: entradaTitulo
                NumberAnimation { target: deslizTitulo; property: "y"; from: 6; to: 0; duration: EstiloPanel.normal; easing.type: Easing.OutCubic }
                NumberAnimation { target: tituloVentana; property: "opacity"; from: 0; to: 1; duration: EstiloPanel.normal }
            }
            SequentialAnimation {
                id: saltoIcono
                NumberAnimation { target: cajaIcono; property: "scale"; from: .85; to: 1; duration: EstiloPanel.rapido; easing.type: Easing.OutCubic }
            }

            RowLayout {
                id: filaVentana
                anchors { left: parent.left; leftMargin: islaVentana.icono !== "" ? 8 : 12; right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                spacing: 8
                Item {
                    id: cajaIcono
                    implicitWidth: 16; implicitHeight: 16
                    visible: islaVentana.icono !== ""
                    IconImage {
                        id: iconoVentana
                        anchors.fill: parent
                        source: islaVentana.icono
                    }
                }
                Text {
                    id: tituloVentana
                    Layout.fillWidth: true
                    Layout.maximumWidth: implicitWidth
                    transform: Translate { id: deslizTitulo }
                    text: islaVentana.actual?.title ?? ""
                    textFormat: Text.PlainText
                    color: EstiloPanel.secundario
                    elide: Text.ElideRight
                    font { family: Paleta.fuente; pixelSize: 12; weight: Font.Medium }
                }
            }
        }
    }

    // La fecha y la cita se adaptan al hueco sin que el reloj cambie de tamaño al pasar el ratón.
    Ayuda { id: ayudaBarra; ventana: barra; textoPlano: true }
    PreviaEspacio { id: previaEspacio; ventana: barra; monitor: barra.monitor }
    RelojBarra {
        id: centro
        ventana: barra
        avisos: Isla.enfocado === (barra.monitor?.name ?? "")
        fecha: reloj.date
        cita: barra.citaCercana
        ayuda: ayudaBarra
        anchoDisponible: islaDerecha.x - izquierda.x - islaEspacios.width - 24
        readonly property real libreIni: izquierda.x + izquierda.width + 8
        readonly property real libreFin: islaDerecha.x - 8
        x: Math.max(libreIni, Math.min((barra.width - width) / 2, libreFin - width))
        anchors.verticalCenter: parent.verticalCenter
        onPulsado: barra.relojPulsado()
    }
    // Cambio de tema: el color nuevo se propaga por la barra como una onda desde el cursor (OndaTema.qml)
    OndaTema { anchors.fill: parent; pantalla: barra.screen }
    // Lo que está en marcha (Actividades.qml): una burbuja que se separa de la isla del reloj
    IslaActividades {
        ventana: barra
        isla: centro
        x: centro.x + centro.width + 8
        anchors.verticalCenter: parent.verticalCenter
    }
}
