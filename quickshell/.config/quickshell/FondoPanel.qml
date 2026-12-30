// FondoPanel: el "cristal óptico" de todas las ventanas flotantes (Obsidian Atelier).
//   · doble sombra calibrada (contacto + flotación) según luminosidad del tema
//   · degradado atmosférico suave de arriba hacia abajo (porcelana en claro, obsidiana en oscuro)
//   · refracción ambiental sutil en esquinas opuestas (acento y acento2)
//   · contorno cristalino único y filo especular superior
// En los perfiles mínimo/rendimiento o jugando (EstiloPanel.profundidad) quita sombras y luces.
import QtQuick
import QtQuick.Effects
import QtQuick.Shapes

Item {
    id: f
    property color acento: Paleta.acento
    property real radio: EstiloPanel.rPanel
    property real opacidad: EstiloPanel.opacidadPanel
    property bool luces: EstiloPanel.profundidad
    property bool cachear: false
    property color acento2: Paleta.acento2

    // Cachea en GPU durante animaciones de escala para evitar recalcular sombras y curvas cada frame
    layer.enabled: f.cachear
    layer.smooth: true

    // Sombra de flotación (elevación amplia)
    RectangularShadow {
        anchors.fill: parent
        visible: f.luces
        radius: f.radio
        offset.y: 18
        blur: 52
        spread: -8
        color: EstiloPanel.sombra
    }
    // Sombra de contacto (anclaje preciso)
    RectangularShadow {
        anchors.fill: parent
        visible: f.luces
        radius: f.radio
        offset.y: 4
        blur: 16
        spread: -4
        color: EstiloPanel.sombraSuave
    }

    Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        // Cuerpo: degradado atmosférico de arriba hacia abajo (nunca cóncavo)
        ShapePath {
            strokeWidth: 1
            strokeColor: EstiloPanel.fondoClaro ? Qt.alpha("black", .10) : Qt.alpha(Paleta.texto, .11)
            fillGradient: LinearGradient {
                x1: 0; y1: 0; x2: 0; y2: f.height
                GradientStop {
                    position: 0
                    color: Qt.alpha(EstiloPanel.fondoClaro
                        ? Qt.tint(Paleta.fondo, Qt.alpha("white", .92))
                        : Qt.tint(Paleta.fondo, Qt.alpha(Paleta.texto, .055)), f.opacidad)
                }
                GradientStop {
                    position: .42
                    color: Qt.alpha(EstiloPanel.fondoClaro
                        ? Qt.tint(Paleta.fondo, Qt.alpha("white", .72))
                        : Paleta.fondo, f.opacidad)
                }
                GradientStop {
                    position: 1
                    color: Qt.alpha(EstiloPanel.fondoClaro
                        ? Paleta.fondo
                        : Qt.tint(Paleta.fondo, Qt.alpha("black", .14)), Math.min(1, f.opacidad + .04))
                }
            }
            PathRectangle { x: .5; y: .5; width: f.width - 1; height: f.height - 1; radius: f.radio }
        }
        // Refracción ambiental del acento (arriba a la izquierda)
        ShapePath {
            strokeWidth: 0
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: f.width * .14; centerY: -f.height * .08
                centerRadius: Math.max(260, Math.min(f.width, 960) * .68)
                focalX: centerX; focalY: centerY
                GradientStop { position: 0;   color: Qt.alpha(f.acento, f.luces ? (EstiloPanel.fondoClaro ? .035 : .055) : 0) }
                GradientStop { position: .48; color: Qt.alpha(f.acento, f.luces ? (EstiloPanel.fondoClaro ? .012 : .018) : 0) }
                GradientStop { position: 1;   color: "transparent" }
            }
            PathRectangle { x: 1; y: 1; width: f.width - 2; height: f.height - 2; radius: Math.max(0, f.radio - 1) }
        }
        // Contraluz sutil del segundo color (abajo a la derecha)
        ShapePath {
            strokeWidth: 0
            strokeColor: "transparent"
            fillGradient: RadialGradient {
                centerX: f.width * .92; centerY: f.height * 1.04
                centerRadius: Math.max(220, Math.min(f.width, 860) * .58)
                focalX: centerX; focalY: centerY
                GradientStop { position: 0;   color: Qt.alpha(f.acento2, f.luces ? (EstiloPanel.fondoClaro ? .025 : .035) : 0) }
                GradientStop { position: .52; color: Qt.alpha(f.acento2, f.luces ? (EstiloPanel.fondoClaro ? .008 : .010) : 0) }
                GradientStop { position: 1;   color: "transparent" }
            }
            PathRectangle { x: 1; y: 1; width: f.width - 2; height: f.height - 2; radius: Math.max(0, f.radio - 1) }
        }
    }

    // Filo especular superior
    Rectangle {
        visible: f.luces
        x: f.radio * .75; y: 1
        width: Math.max(0, f.width - f.radio * 1.5); height: 1
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0;   color: "transparent" }
            GradientStop { position: .28; color: Qt.tint(EstiloPanel.brilloSuperior, Qt.alpha(f.acento, .18)) }
            GradientStop { position: .72; color: EstiloPanel.brilloSuperior }
            GradientStop { position: 1;   color: "transparent" }
        }
    }
}
