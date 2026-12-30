// CapaFondo: única ventana Wayland (Background) para los efectos del fondo de pantalla.
// Agrupa FondoVivo, Panorama y CieloSolar en un solo contexto OpenGL por pantalla (en vez de tres),
// manteniendo la ventana siempre mapeada y apagando el contenido cuando nada está activo.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: capa
    // Siempre mapeada (transparente y sin clics): evitar destruir/recrear PanelWindow en cambios de estado.
    contentItem.visible: fondoVivo.necesario || panorama.necesario || cielo.necesario
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "quickshell-fondo"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {}

    FondoVivo {
        id: fondoVivo
        anchors.fill: parent
        screen: capa.screen
    }
    Panorama {
        id: panorama
        anchors.fill: parent
        screen: capa.screen
    }
    CieloSolar {
        id: cielo
        anchors.fill: parent
        screen: capa.screen
    }
}
