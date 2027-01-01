// TarjetaPanel: una sección dentro de un panel (Grafito Editorial).
//   TarjetaPanel { acento: Paleta.acento2; Text { … } Otra { Layout.fillWidth: true } }
// Superficie grafito limpia con borde 1px y filo superior monocromático discreto.
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: t
    property color acento: Paleta.texto
    property real relleno: 12
    property alias espaciado: interior.spacing
    default property alias contenido: interior.data
    implicitWidth: interior.implicitWidth + relleno * 2
    implicitHeight: interior.implicitHeight + relleno * 2
    radius: EstiloPanel.rTarjeta
    property real opacidad: EstiloPanel.conBlur ? 0.88 : 1.0
    color: Qt.alpha(EstiloPanel.superficie, t.opacidad)
    border { width: 1; color: EstiloPanel.borde }

    Rectangle {   // filo superior muy discreto
        visible: EstiloPanel.profundidad
        x: Math.max(8, t.radius * .75); y: 1
        width: Math.max(0, t.width - Math.max(16, t.radius * 1.5)); height: 1
        color: EstiloPanel.brilloSuperior
        opacity: .75
    }
    ColumnLayout {
        id: interior
        anchors { fill: parent; margins: t.relleno }
        spacing: 8
    }
}
