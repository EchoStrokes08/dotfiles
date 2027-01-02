// VentanaViva: cualquier ventana, en vivo y flotando encima de todo (como un Picture-in-Picture universal).
// SUPER+ALT+V fija la ventana activa: se encoge y vuela desde su sitio hasta una esquina. Desde ahí:
//   · arrastrar → se mueve y, al soltar, se pega a la esquina más cercana · Shift + arrastrar → desplazar el recorte
//   · rueda → más grande o más pequeña · Ctrl + rueda → zoom al centro (recorte simétrico)
//   · barra superior → restaurar recorte · auto-ajustar bordes vacíos · recorte manual · ir a la ventana (↗) · soltar (✕)
//   · doble clic o ↗ → ir a la ventana · ✕ (o SUPER+ALT+V otra vez) → soltarla
//   · cuando estás en el espacio de la ventana original, se aparta (no hace falta verla dos veces)
//   · si la ventana se cierra, se va sola. Con la privacidad activa, solo el icono.
//   qs ipc call ventanaviva alternar | soltar | autoRecorte | restaurarRecorte | estado
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets

PanelWindow {
    id: c
    property string dir: ""                              // dirección de la ventana fijada (sin 0x)
    readonly property var ventana: dir ? Hyprland.toplevels.values.find(t => t.address === dir) ?? null : null
    readonly property var ipc: ventana?.lastIpcObject ?? null
    readonly property bool privado: EstadoEscritorio.privacidad
    readonly property bool enSuEspacio: !!ventana && ventana.workspace?.id === Hyprland.focusedMonitor?.activeWorkspace?.id
    readonly property bool mostrar: !!ventana && !enSuEspacio

    property int esquina: 1                              // 0 ↖ · 1 ↗ · 2 ↙ · 3 ↘
    property real ancho: 384

    // ── Recorte (manual, auto-ajuste de bordes y zoom al centro) ──
    property real recX: 0
    property real recY: 0
    property real recW: 1
    property real recH: 1
    readonly property bool recortada: recX > 0.005 || recY > 0.005 || recW < 0.995 || recH < 0.995
    property bool modoRecorte: false
    property bool analizando: false
    readonly property string tmpCaptura: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/ventanaviva-crop.png"
    Behavior on recX { enabled: !paneo.active; NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }
    Behavior on recY { enabled: !paneo.active; NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }
    Behavior on recW { enabled: !paneo.active; NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }
    Behavior on recH { enabled: !paneo.active; NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }

    readonly property real vistaRecX: modoRecorte ? 0 : recX
    readonly property real vistaRecY: modoRecorte ? 0 : recY
    readonly property real vistaRecW: modoRecorte ? 1 : recW
    readonly property real vistaRecH: modoRecorte ? 1 : recH

    readonly property real aspectoBase: {
        const s = ipc?.size;
        return s && s[1] > 0 ? Math.max(.4, Math.min(3, s[0] / s[1])) : 16 / 9;
    }
    readonly property real aspecto: Math.max(.4, Math.min(3, aspectoBase * (vistaRecW / vistaRecH)))
    readonly property real altoMax: Math.max(240, height * .55)
    readonly property real alto: Math.min(ancho / aspecto, altoMax)
    readonly property real anchoReal: alto * aspecto
    readonly property var reservado: Hyprland.monitorFor(screen)?.lastIpcObject?.reserved ?? [0, 0, 0, 0]
    readonly property real margen: EstiloPanel.e5
    readonly property real ex: esquina % 2 === 0 ? reservado[0] + margen : width - reservado[2] - margen - anchoReal
    readonly property real ey: esquina < 2 ? reservado[1] + margen : height - reservado[3] - margen - alto

    // el vuelo de entrada: desde la ventana real hasta la esquina
    property rect desde: Qt.rect(0, 0, 0, 0)
    property real p: 1
    property real velo: 0                                 // 0 = apartada · 1 = a la vista

    visible: dir !== "" && (velo > 0 || p < 1)
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.namespace: "quickshell-ventanaviva"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region { item: c.velo > .5 && c.p >= 1 ? tarjeta : nada }
    Item { id: nada; width: 0; height: 0 }

    onMostrarChanged: velo = mostrar ? 1 : 0
    Behavior on velo { NumberAnimation { duration: EstiloPanel.normal; easing.type: Easing.OutCubic } }
    onVentanaChanged: if (!ventana && dir !== "") soltar()
    onPrivadoChanged: if (privado) modoRecorte = false

    Process {
        id: procAuto
        stdout: StdioCollector { id: outAuto }
        onExited: () => {
            c.analizando = false;
            try {
                const obj = JSON.parse(outAuto.text.trim());
                if (obj && obj.ok) c.aplicarRecorte(obj.x, obj.y, obj.w, obj.h);
                else if (obj && obj.motivo === "ya_ajustado") Isla.mostrar(String.fromCodePoint(0xF0068), -1, "Sin bordes vacíos");
                else Isla.mostrar(String.fromCodePoint(0xF019E), -1, "No se detectó área para recortar");
            } catch (e) {
                Isla.mostrar(String.fromCodePoint(0xF019E), -1, "No se pudo analizar la ventana");
            }
        }
    }

    IpcHandler {
        target: "ventanaviva"
        function alternar(): void { c.alternar(); }
        function soltar(): void { c.soltar(); }
        function autoRecorte(): void { c.autoRecortar(); }
        function restaurarRecorte(): void { c.reiniciarRecorte(); }
        // fija una ventana por su dirección (hyprctl clients), sin enfocarla
        function fijar(direccion: string): void { c.fijarDir(direccion.replace(/^0x/, "")); }
        function estado(): string { return JSON.stringify({ fijada: c.dir, clase: c.ipc?.class ?? "", visible: c.mostrar, recortada: c.recortada }); }
    }

    function aplicarRecorte(x, y, w, h) {
        const nw = Math.max(0.15, Math.min(1, w));
        const nh = Math.max(0.15, Math.min(1, h));
        recW = nw;
        recH = nh;
        recX = Math.max(0, Math.min(1 - nw, x));
        recY = Math.max(0, Math.min(1 - nh, y));
    }
    function reiniciarRecorte() {
        recX = 0; recY = 0; recW = 1; recH = 1;
        modoRecorte = false;
    }
    function zoomCentro(factor) {
        const nw = recW * factor;
        const nh = recH * factor;
        if (nw >= 0.99 && nh >= 0.99) { reiniciarRecorte(); return; }
        const cx = recX + recW / 2;
        const cy = recY + recH / 2;
        aplicarRecorte(cx - nw / 2, cy - nh / 2, nw, nh);
    }
    function autoRecortar() {
        if (privado || !ventana || analizando || !mostrar) return;
        analizando = true;
        modoRecorte = false;
        const gw = 256;
        const gh = Math.max(64, Math.round(gw / aspectoBase));
        const ok = vista.grabToImage(res => {
            if (!res || !res.saveToFile(c.tmpCaptura)) {
                c.analizando = false;
                Isla.mostrar(String.fromCodePoint(0xF019E), -1, "No se pudo analizar la ventana");
                return;
            }
            procAuto.command = ["python3", Quickshell.env("HOME") + "/.config/hypr/scripts/auto_recorte.py", "--borrar", c.tmpCaptura];
            procAuto.running = true;
        }, Qt.size(gw, gh));
        if (!ok) {
            analizando = false;
            Isla.mostrar(String.fromCodePoint(0xF019E), -1, "No se pudo analizar la ventana");
        }
    }

    function alternar() {
        const a = Hyprland.activeToplevel;
        if (dir !== "" && (!a || a.address === dir)) { soltar(); return; }
        if (a) fijarDir(a.address);
    }
    function fijarDir(d) {
        const a = Hyprland.toplevels.values.find(t => t.address === d);
        if (!a) return;
        salida.stop();
        reiniciarRecorte();
        const s = Quickshell.screens.find(x => x.name === Hyprland.focusedMonitor?.name);
        if (s) c.screen = s;
        const o = a.lastIpcObject, m = Hyprland.focusedMonitor;
        desde = o?.at ? Qt.rect(o.at[0] - (m?.x ?? 0), o.at[1] - (m?.y ?? 0), o.size[0], o.size[1]) : Qt.rect(ex, ey, anchoReal, alto);
        dir = a.address;
        Isla.mostrar(String.fromCodePoint(0xF0403), -1, "Ventana viva: " + (o?.class ?? "ventana"));
        if (EstiloPanel.movimiento) { p = 0; vuelo.restart(); } else p = 1;
        velo = mostrar ? 1 : 0;
    }
    function soltar() { vuelo.stop(); modoRecorte = false; velo = 0; salida.restart(); }
    Timer { id: salida; interval: EstiloPanel.normal + 20; onTriggered: { c.dir = ""; c.p = 1; c.reiniciarRecorte(); } }
    function irAVentana() {
        if (dir) Hyprland.dispatch(`hl.dsp.focus({ window = "address:0x${dir}" })`);
    }
    NumberAnimation { id: vuelo; target: c; property: "p"; from: 0; to: 1; duration: 560; easing.type: Easing.OutBack; easing.overshoot: .8 }

    // ── La tarjeta ──
    property bool arrastrando: false
    property real ax: 0
    property real ay: 0
    readonly property real tx: arrastrando ? ax : ex
    readonly property real ty: arrastrando ? ay : ey
    property real sx: tx
    property real sy: ty
    Behavior on sx { enabled: !c.arrastrando && c.p >= 1; SpringAnimation { spring: 3.2; damping: .32; epsilon: .3 } }
    Behavior on sy { enabled: !c.arrastrando && c.p >= 1; SpringAnimation { spring: 3.2; damping: .32; epsilon: .3 } }
    Behavior on ancho { NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }

    Item {
        id: tarjeta
        readonly property real k: Math.min(1, c.p)
        x: c.desde.x + (c.sx - c.desde.x) * c.p
        y: c.desde.y + (c.sy - c.desde.y) * c.p
        width: c.desde.width + (c.anchoReal - c.desde.width) * k
        height: c.desde.height + (c.alto - c.desde.height) * k
        opacity: c.velo
        scale: (.92 + .08 * c.velo) * (c.arrastrando ? 1.03 : 1)
        Behavior on scale { NumberAnimation { duration: EstiloPanel.rapido; easing.type: Easing.OutCubic } }

        RectangularShadow {
            anchors.fill: parent
            visible: EstiloPanel.profundidad
            radius: marco.radius; blur: c.arrastrando ? 48 : 32; offset.y: c.arrastrando ? 18 : 10; spread: -4
            color: Qt.alpha("black", .5)
        }
        ClippingRectangle {
            id: marco
            anchors.fill: parent
            radius: EstiloPanel.rTarjeta
            color: EstiloPanel.elevada
            border { width: 1; color: encima.hovered || c.modoRecorte ? EstiloPanel.bordeSeleccion : EstiloPanel.bordeFuerte }
            Behavior on border.color { ColorAnimation { duration: EstiloPanel.rapido } }

            ScreencopyView {
                id: vista
                x: -c.vistaRecX * width
                y: -c.vistaRecY * height
                width: marco.width / c.vistaRecW
                height: marco.height / c.vistaRecH
                captureSource: !c.privado && c.ventana ? (c.ventana.wayland ?? null) : null
                live: c.visible && (c.velo > 0 || c.p < 1)
            }
            IconoApp {
                anchors.centerIn: parent
                visible: c.privado
                app: ({ clase: c.ipc?.class ?? "", nombre: c.ipc?.class ?? "" })
                lado: 56
            }
            // recorte interactivo: arrastrar un rectángulo sobre la ventana completa
            Item {
                id: capaRecorte
                anchors.fill: parent
                z: 1
                visible: c.modoRecorte && !c.privado
                property bool dibujando: false
                property real x0: 0
                property real y0: 0
                property real x1: 0
                property real y1: 0
                readonly property bool haySel: dibujando || c.recortada
                readonly property real selX: dibujando ? Math.min(x0, x1) : (c.recortada ? c.recX * width : 0)
                readonly property real selY: dibujando ? Math.min(y0, y1) : (c.recortada ? c.recY * height : 0)
                readonly property real selW: dibujando ? Math.abs(x1 - x0) : (c.recortada ? c.recW * width : 0)
                readonly property real selH: dibujando ? Math.abs(y1 - y0) : (c.recortada ? c.recH * height : 0)

                Rectangle { anchors.fill: parent; visible: !capaRecorte.haySel; color: Qt.alpha(Paleta.fondo, .30) }
                // velo en los 4 lados alrededor de la selección
                Rectangle { visible: capaRecorte.haySel; x: 0; y: 0; width: parent.width; height: capaRecorte.selY; color: Qt.alpha(Paleta.fondo, .58) }
                Rectangle { visible: capaRecorte.haySel; x: 0; y: capaRecorte.selY + capaRecorte.selH; width: parent.width; height: Math.max(0, parent.height - capaRecorte.selY - capaRecorte.selH); color: Qt.alpha(Paleta.fondo, .58) }
                Rectangle { visible: capaRecorte.haySel; x: 0; y: capaRecorte.selY; width: capaRecorte.selX; height: capaRecorte.selH; color: Qt.alpha(Paleta.fondo, .58) }
                Rectangle { visible: capaRecorte.haySel; x: capaRecorte.selX + capaRecorte.selW; y: capaRecorte.selY; width: Math.max(0, parent.width - capaRecorte.selX - capaRecorte.selW); height: capaRecorte.selH; color: Qt.alpha(Paleta.fondo, .58) }

                Rectangle {
                    visible: capaRecorte.haySel && capaRecorte.selW > 0 && capaRecorte.selH > 0
                    x: capaRecorte.selX; y: capaRecorte.selY
                    width: capaRecorte.selW; height: capaRecorte.selH
                    color: "transparent"
                    radius: EstiloPanel.rPunto
                    border { width: 1.5; color: Paleta.acento }
                }

                Rectangle {
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: EstiloPanel.e2 }
                    width: avisoRecorte.implicitWidth + EstiloPanel.e3 * 2
                    height: avisoRecorte.implicitHeight + EstiloPanel.e1 * 2
                    radius: height / 2
                    color: Qt.alpha(Paleta.fondo, .85)
                    border { width: 1; color: EstiloPanel.borde }
                    Text {
                        id: avisoRecorte
                        anchors.centerIn: parent
                        text: "Arrastra para recortar · clic der. cancela"
                        color: Paleta.texto
                        font { family: Paleta.fuente; pixelSize: EstiloPanel.t11 }
                    }
                }

                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    cursorShape: Qt.CrossCursor
                    onPressed: mouse => {
                        if (mouse.button === Qt.RightButton) {
                            capaRecorte.dibujando = false;
                            c.modoRecorte = false;
                            return;
                        }
                        capaRecorte.x0 = Math.max(0, Math.min(width, mouse.x));
                        capaRecorte.y0 = Math.max(0, Math.min(height, mouse.y));
                        capaRecorte.x1 = capaRecorte.x0;
                        capaRecorte.y1 = capaRecorte.y0;
                        capaRecorte.dibujando = true;
                    }
                    onPositionChanged: mouse => {
                        if (!capaRecorte.dibujando) return;
                        capaRecorte.x1 = Math.max(0, Math.min(width, mouse.x));
                        capaRecorte.y1 = Math.max(0, Math.min(height, mouse.y));
                    }
                    onReleased: mouse => {
                        if (mouse.button !== Qt.LeftButton || !capaRecorte.dibujando) return;
                        const lx = Math.min(capaRecorte.x0, capaRecorte.x1);
                        const ly = Math.min(capaRecorte.y0, capaRecorte.y1);
                        const lw = Math.abs(capaRecorte.x1 - capaRecorte.x0);
                        const lh = Math.abs(capaRecorte.y1 - capaRecorte.y0);
                        capaRecorte.dibujando = false;
                        if (lw >= 24 && lh >= 24) {
                            c.aplicarRecorte(lx / width, ly / height, lw / width, lh / height);
                            c.modoRecorte = false;
                        }
                    }
                    onCanceled: capaRecorte.dibujando = false
                }
            }
            // con el ratón encima (o en modo recorte): el título y las acciones arriba
            Rectangle {
                id: barraSuperior
                z: 2
                anchors { left: parent.left; right: parent.right; top: parent.top }
                height: 52
                opacity: encima.hovered || c.modoRecorte ? 1 : 0
                Behavior on opacity { NumberAnimation { duration: EstiloPanel.rapido } }
                gradient: Gradient {
                    GradientStop { position: 0; color: Qt.alpha(Paleta.fondo, .9) }
                    GradientStop { position: 1; color: "transparent" }
                }
                Text {
                    anchors { left: parent.left; right: acciones.left; top: parent.top; margins: EstiloPanel.e3 }
                    text: c.ipc?.title || c.ipc?.class || ""
                    color: Paleta.texto
                    elide: Text.ElideRight
                    font { family: Paleta.fuente; pixelSize: EstiloPanel.t12; bold: true }
                    layer.enabled: c.privado
                    layer.effect: MultiEffect { blurEnabled: true; blur: .6 }
                }
                Row {
                    id: acciones
                    anchors { right: parent.right; top: parent.top; margins: EstiloPanel.e2 }
                    spacing: EstiloPanel.e1
                    BotonViva { glifo: 0xF099B; visible: c.recortada && !c.privado; onPulsado: c.reiniciarRecorte() }
                    BotonViva { glifo: 0xF0068; visible: !c.privado; activo: c.analizando; onPulsado: c.autoRecortar() }
                    BotonViva { glifo: 0xF019E; visible: !c.privado; activo: c.modoRecorte; onPulsado: c.modoRecorte = !c.modoRecorte }
                    BotonViva { glifo: 0xF03CC; onPulsado: c.irAVentana() }
                    BotonViva { glifo: 0xF0156; onPulsado: c.soltar() }
                }
            }
        }

        HoverHandler { id: encima }
        DragHandler {
            id: mover
            target: null
            acceptedModifiers: Qt.NoModifier
            enabled: c.p >= 1 && !c.modoRecorte
            cursorShape: Qt.ClosedHandCursor
            property real x0: 0
            property real y0: 0
            onActiveChanged: {
                if (active) { x0 = c.sx; y0 = c.sy; c.ax = x0; c.ay = y0; c.arrastrando = true; }
                else {
                    // se pega a la esquina más cercana a su centro
                    const mx = c.ax + c.anchoReal / 2, my = c.ay + c.alto / 2;
                    c.esquina = (mx < c.width / 2 ? 0 : 1) + (my < c.height / 2 ? 0 : 2);
                    c.arrastrando = false;
                }
            }
            onTranslationChanged: if (active) { c.ax = x0 + translation.x; c.ay = y0 + translation.y; }
        }
        DragHandler {
            id: paneo
            target: null
            acceptedModifiers: Qt.ShiftModifier
            enabled: c.p >= 1 && !c.modoRecorte && c.recortada && !c.privado
            cursorShape: Qt.SizeAllCursor
            property real rx0: 0
            property real ry0: 0
            onActiveChanged: if (active) { rx0 = c.recX; ry0 = c.recY; }
            onTranslationChanged: if (active && marco.width > 0 && marco.height > 0) {
                c.recX = Math.max(0, Math.min(1 - c.recW, rx0 - translation.x * (c.recW / marco.width)));
                c.recY = Math.max(0, Math.min(1 - c.recH, ry0 - translation.y * (c.recH / marco.height)));
            }
        }
        TapHandler { enabled: !c.modoRecorte; onDoubleTapped: c.irAVentana() }
        WheelHandler {
            onWheel: ev => {
                if ((ev.modifiers & Qt.ControlModifier) && !c.privado && !c.modoRecorte) {
                    c.zoomCentro(ev.angleDelta.y > 0 ? 1 / 1.08 : 1.08);
                } else {
                    c.ancho = Math.max(240, Math.min(c.width * .5, c.ancho * (ev.angleDelta.y > 0 ? 1.1 : 1 / 1.1)));
                }
            }
        }
    }

    component BotonViva: Rectangle {
        id: bv
        property int glifo
        property bool activo: false
        signal pulsado()
        width: 28; height: 28; radius: height / 2
        color: bv.activo ? Qt.alpha(Paleta.acento, .28) : (m.containsMouse ? Qt.alpha(Paleta.texto, .2) : Qt.alpha(Paleta.fondo, .6))
        border { width: 1; color: bv.activo ? EstiloPanel.bordeSeleccion : EstiloPanel.borde }
        scale: m.pressed ? .9 : 1
        Behavior on color { ColorAnimation { duration: EstiloPanel.rapido } }
        Behavior on scale { NumberAnimation { duration: EstiloPanel.rapido } }
        Text {
            anchors.centerIn: parent
            text: String.fromCodePoint(bv.glifo)
            color: bv.activo ? Paleta.acento : Paleta.texto
            font { family: Paleta.fuente; pixelSize: EstiloPanel.t13 }
        }
        MouseArea { id: m; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: bv.pulsado() }
    }
}
