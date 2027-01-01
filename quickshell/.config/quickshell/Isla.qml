// Isla: el estado compartido de la «isla viva» (la isla del reloj, RelojBarra.qml).
//   · avisos breves: volumen, micro, brillo, Bloq Mayús, canción, carga… (los manda OSD.qml).
//     Si la barra del monitor enfocado se ve, el aviso sale en la isla; si no (juego, pantalla
//     completa, sin barra), OSD.qml sigue mostrando su pastilla de siempre abajo al centro.
//   · música: el reproductor que suena y las ondas de cava (un solo proceso para todas las barras).
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Services.Mpris

Singleton {
    id: isla

    // ── Aviso breve ─────────────────────────────────────────────────────
    property string icono: ""
    property string texto: ""
    property string detalle: ""      // descripción secundaria (notificaciones)
    property real valor: -1          // 0..1 (o más, volumen > 100 %) = barra; -1 = sin barra
    property bool apagado: false
    property bool urgente: false     // aviso crítico: acento de peligro
    property var notificacion: null  // objeto activo mientras se muestra en la cápsula
    property int pendientes: 0       // avisos en cola
    property bool pausado: false     // en pausa mientras el ratón está encima
    property bool aviso: false       // ¿se está mostrando?
    property int numero: 0           // sube con cada aviso: la isla late aunque el texto no cambie
    signal notificacionTerminada(var noti)
    readonly property color tono: apagado ? Paleta.gris : urgente ? Paleta.peligro : valor > 1.001 ? Paleta.aviso : Paleta.acento

    property string imagen: ""       // icono de app (ruta o URL): en las notificaciones, en vez del glifo

    function mostrar(ic, val, txt, off, ms) {   // ms: cuánto se queda (1,6 s si no se dice)
        const anterior = notificacion;
        notificacion = null; pausado = false; detalle = ""; urgente = false; pendientes = 0;
        icono = ic; imagen = ""; valor = val; texto = txt ?? ""; apagado = off ?? false;
        aviso = true; numero++;
        fin.interval = ms ?? 1600; fin.restart();
        if (anterior) notificacionTerminada(anterior);
    }
    // Una notificación nueva: la isla enseña el icono de la app, el título y la descripción
    function notificar(img, txt, desc, ms, critica, noti, mas) {
        pausado = false;
        icono = img ? "" : String.fromCodePoint(0xF009A); imagen = img ?? ""; valor = -1;
        texto = txt ?? ""; detalle = desc ?? ""; apagado = false;
        urgente = critica === true; notificacion = noti ?? null; pendientes = mas ?? 0;
        aviso = true; numero++;
        fin.interval = ms ?? 5000; fin.restart();
    }
    function pausar(activo) {
        if (activo && !(aviso && notificacion !== null)) return;
        pausado = activo;
        if (pausado) fin.stop();
        else if (aviso) { fin.interval = Math.min(fin.interval, 1500); fin.restart(); }
    }
    function cerrarAviso() {
        fin.stop(); pausado = false;
        const anterior = notificacion;
        notificacion = null; aviso = false;
        if (anterior) notificacionTerminada(anterior);
    }
    Timer { id: fin; interval: 1600; onTriggered: isla.cerrarAviso() }

    // ── Bienvenida: una vez por sesión (Bienvenida.qml e IslaBarra.qml la animan) ──
    // La marca vive en $XDG_RUNTIME_DIR, que se vacía al cerrar sesión: reiniciar Quickshell no la repite.
    FileView {
        id: marca
        path: (Quickshell.env("XDG_RUNTIME_DIR") || "/tmp") + "/orion-bienvenida"
        blockLoading: true
        printErrors: false
    }
    property bool bienvenida: false
    Component.onCompleted: {
        bienvenida = !marca.loaded && EstiloPanel.movimiento;
        if (!marca.loaded) marca.setText(String(Date.now()));
    }
    function saludar() {
        const h = new Date().getHours();
        const saludo = h >= 5 && h < 12 ? "Buenos días" : h >= 12 && h < 20 ? "Buenas tardes" : h < 5 ? "Ya es tarde" : "Buenas noches";
        const u = Quickshell.env("USER") || "";
        mostrar(String.fromCodePoint(h >= 6 && h < 19 ? 0xF0599 : 0xF0594), -1, saludo + (u ? ", " + u.charAt(0).toUpperCase() + u.slice(1) : ""));
        fin.interval = 3200; fin.restart();
    }
    Timer { running: isla.bienvenida; interval: 1300; onTriggered: isla.saludar() }
    Timer { running: isla.bienvenida; interval: 4000; onTriggered: isla.bienvenida = false }   // lo que se cree después, ya sin bienvenida

    // ── ¿Hay una isla a la vista? ───────────────────────────────────────
    // Cada barra avisa si se ve (Barra.qml → registrar). El aviso va a la isla del monitor enfocado,
    // salvo con una ventana a pantalla completa (tapa la barra).
    property var barras: ({})
    function registrar(monitor, visible) {
        if (!monitor || barras[monitor] === visible) return;
        const b = Object.assign({}, barras); b[monitor] = visible; barras = b;
    }
    readonly property string enfocado: Hyprland.focusedMonitor?.name ?? ""
    readonly property bool pantallaCompleta: ToplevelManager.activeToplevel?.fullscreen ?? false
    readonly property bool enBarra: barras[enfocado] === true && !pantallaCompleta

    // ── Música ──────────────────────────────────────────────────────────
    readonly property var jugador: {
        const lista = Mpris.players.values;
        return lista.find(p => p.isPlaying) ?? null;
    }
    readonly property bool suena: jugador !== null
    readonly property string titulo: jugador?.trackTitle || jugador?.identity || ""
    readonly property string artista: jugador?.trackArtist ?? ""
    readonly property string caratula: jugador?.trackArtUrl ?? ""

    // Ondas: cava solo corre mientras suena algo y alguna barra se ve (y nunca con privacidad, batería ni pantalla completa)
    readonly property bool quiereOndas: !EstadoEscritorio.privacidad && !Cargador.conBateria && !pantallaCompleta && Object.values(barras).some(v => v)
    property var ondas: [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    Process {
        running: isla.suena && isla.quiereOndas
        command: ["cava", "-p", Quickshell.env("HOME") + "/.config/quickshell/cava.conf"]
        stdout: SplitParser {
            onRead: (linea) => {
                const v = linea.split(";").filter(x => x !== "").map(Number);
                if (v.length === 10) isla.ondas = v;
            }
        }
        onRunningChanged: if (!running) isla.ondas = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    }
}
