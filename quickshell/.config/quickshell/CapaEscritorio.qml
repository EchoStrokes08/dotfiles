// CapaEscritorio: única ventana Wayland (Bottom) para el clima vivo y los widgets del escritorio.
// Agrupa ClimaVivo y Escritorio en un solo contexto OpenGL por pantalla (en vez de dos),
// manteniendo la ventana siempre mapeada y apagando el contenido cuando no hay nada que dibujar.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: capa
    property bool activado: true

    // Siempre mapeada (transparente y sin clics): evitar destruir/recrear PanelWindow en cambios de espacio.
    contentItem.visible: clima.necesario || escritorio.necesario
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.namespace: "quickshell-escritorio"
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {}

    ClimaVivo {
        id: clima
        anchors.fill: parent
        screen: capa.screen
    }
    Escritorio {
        id: escritorio
        anchors.fill: parent
        screen: capa.screen
        activado: capa.activado
    }
}
