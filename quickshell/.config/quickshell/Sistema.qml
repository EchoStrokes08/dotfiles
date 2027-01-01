// Sistema: CPU, RAM, temperatura, VRAM de la GPU y tiempo encendido.
// Cero subprocesos por lectura: usa FileView nativos sobre /proc y /sys; solo un Process único al iniciar
// descubre las rutas de k10temp y AMDGPU (VRAM/GTT).
pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    property bool activo: true
    property real cpu: 0              // 0..1
    property real ram: 0              // 0..1
    property real ramUsadaGiB: 0
    property real ramTotalGiB: 0
    property real temp: 0             // °C
    property real gpuVram: 0          // 0..1
    property int gpuVramUsadaMiB: 0
    property int gpuVramTotalMiB: 0
    property int gpuGttUsadaMiB: 0
    property string encendido: ""

    property var anterior: null       // lectura anterior de /proc/stat (la CPU se calcula por diferencia)
    property string rutaTemp: ""
    property string rutaVramUsed: ""
    property string rutaVramTotal: ""
    property string rutaGttUsed: ""

    function refrescar() {
        fStat.reload();
        fMem.reload();
        fUptime.reload();
        if (rutaTemp) fTemp.reload();
        if (rutaVramUsed) fVramUsed.reload();
        if (rutaGttUsed) fGttUsed.reload();
    }

    Timer {
        interval: EstadoEscritorio.datos.juego_activo === "true" ? 10000 : (Cargador.conBateria ? 5000 : 2000)
        running: root.activo
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refrescar()
    }

    // Descubrimiento único al arrancar: rutas estables de k10temp y AMDGPU
    Process {
        id: descubrir
        running: true
        command: ["sh", "-c",
            "for h in /sys/class/hwmon/hwmon*; do [ \"$(cat \"$h/name\" 2>/dev/null)\" = k10temp ] && echo \"temp=$h/temp1_input\" && break; done;" +
            "for c in /sys/class/drm/card[0-9]*; do " +
            "  if [ -r \"$c/device/mem_info_vram_total\" ]; then " +
            "    echo \"vram_total=$c/device/mem_info_vram_total\";" +
            "    echo \"vram_used=$c/device/mem_info_vram_used\";" +
            "    [ -r \"$c/device/mem_info_gtt_used\" ] && echo \"gtt_used=$c/device/mem_info_gtt_used\";" +
            "    break;" +
            "  fi;" +
            "done"]
        stdout: StdioCollector {
            onStreamFinished: {
                for (const linea of this.text.trim().split("\n")) {
                    const i = linea.indexOf("=");
                    if (i < 0) continue;
                    const k = linea.slice(0, i), v = linea.slice(i + 1).trim();
                    if (k === "temp") root.rutaTemp = v;
                    else if (k === "vram_total") root.rutaVramTotal = v;
                    else if (k === "vram_used") root.rutaVramUsed = v;
                    else if (k === "gtt_used") root.rutaGttUsed = v;
                }
                if (root.rutaVramTotal) fVramTotal.reload();
                root.refrescar();
            }
        }
    }

    FileView {
        id: fStat
        path: "/proc/stat"
        printErrors: false
        onLoaded: {
            const primera = this.text().split("\n")[0] ?? "";
            if (!primera.startsWith("cpu ")) return;
            const v = primera.trim().split(/\s+/).slice(1).map(Number);
            if (v.length < 5) return;
            const inactivo = v[3] + v[4];
            const total = v.reduce((a, b) => a + b, 0);
            if (root.anterior) {
                const dt = total - root.anterior.total;
                if (dt > 0) root.cpu = Math.max(0, Math.min(1, 1 - (inactivo - root.anterior.inactivo) / dt));
            }
            root.anterior = { inactivo: inactivo, total: total };
        }
    }

    FileView {
        id: fMem
        path: "/proc/meminfo"
        printErrors: false
        onLoaded: {
            let total = 0, disp = 0;
            for (const l of this.text().split("\n")) {
                if (l.startsWith("MemTotal:")) total = parseInt(l.split(/\s+/)[1], 10) || 0;
                else if (l.startsWith("MemAvailable:")) { disp = parseInt(l.split(/\s+/)[1], 10) || 0; break; }
            }
            if (total > 0) {
                root.ram = Math.max(0, Math.min(1, 1 - disp / total));
                root.ramTotalGiB = total / 1048576;
                root.ramUsadaGiB = (total - disp) / 1048576;
            }
        }
    }

    FileView {
        id: fUptime
        path: "/proc/uptime"
        printErrors: false
        onLoaded: {
            const seg = parseFloat(this.text().trim().split(/\s+/)[0]) || 0;
            const h = Math.floor(seg / 3600), m = Math.floor(seg % 3600 / 60);
            root.encendido = h > 0 ? `${h} h ${m} min` : `${m} min`;
        }
    }

    FileView {
        id: fTemp
        path: root.rutaTemp
        printErrors: false
        onLoaded: {
            const raw = parseFloat(this.text().trim());
            if (!isNaN(raw) && raw > 0) root.temp = raw / 1000;
        }
    }

    FileView {
        id: fVramTotal
        path: root.rutaVramTotal
        printErrors: false
        onLoaded: {
            const b = parseFloat(this.text().trim()) || 0;
            root.gpuVramTotalMiB = Math.round(b / 1048576);
            if (root.gpuVramTotalMiB > 0)
                root.gpuVram = Math.max(0, Math.min(1, root.gpuVramUsadaMiB / root.gpuVramTotalMiB));
        }
    }

    FileView {
        id: fVramUsed
        path: root.rutaVramUsed
        printErrors: false
        onLoaded: {
            const b = parseFloat(this.text().trim()) || 0;
            root.gpuVramUsadaMiB = Math.round(b / 1048576);
            if (root.gpuVramTotalMiB > 0)
                root.gpuVram = Math.max(0, Math.min(1, root.gpuVramUsadaMiB / root.gpuVramTotalMiB));
        }
    }

    FileView {
        id: fGttUsed
        path: root.rutaGttUsed
        printErrors: false
        onLoaded: {
            const b = parseFloat(this.text().trim()) || 0;
            root.gpuGttUsadaMiB = Math.round(b / 1048576);
        }
    }
}
