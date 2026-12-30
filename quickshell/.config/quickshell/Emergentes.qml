// Puente entre Notificaciones.qml y la cápsula del reloj (Isla.qml).
// Ya no se crean ventanas flotantes: cada aviso pasa en cola por la isla superior con icono,
// título y descripción durante unos segundos, y al terminar se retira de Notificaciones.emergentes.
import QtQuick
import Quickshell
import Quickshell.Services.Notifications

Scope {
    id: raiz

    property var actual: null
    property var cola: []
    property bool sincronizando: false

    function limpiar(x) {
        return String(x ?? "")
            .replace(/<[^>]*>/g, "")
            .replace(/&nbsp;/gi, " ")
            .replace(/&amp;/gi, "&")
            .replace(/&lt;/gi, "<")
            .replace(/&gt;/gi, ">")
            .replace(/&quot;/gi, "\"")
            .replace(/&#39;|&apos;/gi, "'")
            .replace(/\s+/g, " ")
            .trim();
    }

    function duracionCapsula(n, hayMas) {
        if (n.urgency === NotificationUrgency.Critical) return 8000;
        let ms = Notificaciones.duracion(n);
        if (ms <= 0) ms = 5000;
        if (ms === 6000 && !(n.expireTimeout > 0)) ms = 5000;
        ms = Math.max(3000, Math.min(8000, ms));
        return hayMas ? Math.min(ms, 3800) : ms;
    }

    function mostrar(n) {
        actual = n;
        const privado = EstadoEscritorio.privacidad || EstadoEscritorio.capturaPrivada;
        const app = limpiar(Notificaciones.nombreApp(n)) || "Aviso";
        let img = "", titulo = app, desc = "";
        if (!privado) {
            img = n.image || Notificaciones.icono(n);
            const resumen = limpiar(n.summary);
            const cuerpo = limpiar(n.body);
            titulo = resumen || app;
            desc = (cuerpo && cuerpo !== titulo) ? cuerpo : "";
        }
        Isla.notificar(img, titulo, desc, duracionCapsula(n, cola.length > 0),
            n.urgency === NotificationUrgency.Critical, n, cola.length);
    }

    function mostrarSiguiente() {
        if (actual || Isla.aviso || cola.length === 0) return;
        const n = cola[0];
        cola = cola.slice(1);
        mostrar(n);
    }

    Timer {
        id: siguiente
        interval: 160
        onTriggered: raiz.mostrarSiguiente()
    }

    Connections {
        target: Notificaciones
        function onEmergentesChanged() {
            if (raiz.sincronizando) return;
            const lista = Notificaciones.emergentes;
            let nuevaCola = raiz.cola.filter(x => lista.includes(x));
            for (const n of lista.slice().reverse()) {
                if (n && n !== raiz.actual && !nuevaCola.includes(n))
                    nuevaCola.push(n);
            }
            let sobrantes = [];
            if (nuevaCola.length > 3) {
                sobrantes = nuevaCola.slice(0, nuevaCola.length - 3);
                nuevaCola = nuevaCola.slice(-3);
            }
            raiz.cola = nuevaCola;

            if (sobrantes.length > 0) {
                raiz.sincronizando = true;
                for (const s of sobrantes) Notificaciones.quitarEmergente(s);
                raiz.sincronizando = false;
            }

            if (raiz.actual && !lista.includes(raiz.actual)) {
                const vieja = raiz.actual;
                raiz.actual = null;
                if (Isla.notificacion === vieja) Isla.cerrarAviso();
            }

            if (raiz.actual) {
                Isla.pendientes = raiz.cola.length;
            } else if (!Isla.aviso && raiz.cola.length > 0) {
                raiz.mostrarSiguiente();
            }
        }
    }

    Connections {
        target: Isla
        function onNotificacionTerminada(n) {
            if (raiz.actual === n) {
                raiz.actual = null;
                raiz.sincronizando = true;
                Notificaciones.quitarEmergente(n);
                raiz.sincronizando = false;
            }
            if (!Isla.aviso && raiz.cola.length > 0) siguiente.restart();
        }
        function onAvisoChanged() {
            if (!Isla.aviso && !raiz.actual && raiz.cola.length > 0) siguiente.restart();
        }
    }

    Connections {
        target: EstadoEscritorio
        ignoreUnknownSignals: true
        function onPrivacidadChanged() {
            if ((EstadoEscritorio.privacidad || EstadoEscritorio.capturaPrivada) && raiz.actual)
                Isla.cerrarAviso();
        }
        function onCapturaPrivadaChanged() {
            if ((EstadoEscritorio.privacidad || EstadoEscritorio.capturaPrivada) && raiz.actual)
                Isla.cerrarAviso();
        }
    }
}
