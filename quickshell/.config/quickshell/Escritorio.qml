// Escritorio: widgets sobre el fondo de pantalla, visibles SOLO cuando el workspace está vacío
// (en cuanto abres una ventana se desvanecen; al cerrar la última, vuelven).
//   · abajo a la izquierda: reloj grande, fecha, clima y la frase del día
//   · abajo a la derecha: lo próximo (eventos del calendario y recordatorios), si hay algo
// Es una capa "bottom": queda por encima del wallpaper y por debajo de las ventanas, y no recibe
// clics (mask vacía), así que el escritorio se comporta igual que antes.
// El texto va siempre en claro con sombra: se lee sobre cualquier wallpaper, con tema claro u oscuro.
// Alojado en CapaEscritorio.qml (un solo PanelWindow por pantalla).
//   qs ipc call escritorio toggle   → esconder/mostrar los widgets (hasta cerrar sesión)
import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Hyprland

Item {
    id: v
    required property var screen
    property bool activado: true            // lo cambia shell.qml (IPC escritorio toggle)

    readonly property var monitor: Hyprland.monitorFor(screen)
    readonly property bool vacio: (monitor?.activeWorkspace?.toplevels.values.length ?? 0) === 0
    readonly property bool mostrar: activado && vacio
    readonly property bool necesario: todo.opacity > 0 || cielo.opacity > 0
    visible: necesario

    SystemClock { id: reloj; precision: SystemClock.Minutes }

    // Una frase por día (la misma todo el día): el día del año elige cuál
    readonly property var frases: [
        // ── Filosofía antigua y estoicos ──
        ["No encontrarás los confines del alma ni recorriendo todos los caminos; tal es su profundidad.", "Heráclito"],
        ["Ningún hombre pisa dos veces el mismo río, porque no es el mismo río ni él es el mismo hombre.", "Heráclito"],
        ["El carácter es para el hombre su destino.", "Heráclito"],
        ["Una vida sin examen no merece ser vivida.", "Sócrates (en Platón)"],
        ["El asombro es el principio de la filosofía.", "Platón"],
        ["Conócete a ti mismo.", "Oráculo de Delfos"],
        ["A quien no le basta lo poco, nada le basta.", "Epicuro"],
        ["El arte de vivir bien y el arte de morir bien son uno solo.", "Epicuro"],
        ["No nos perturban las cosas, sino las opiniones que tenemos sobre ellas.", "Epicteto"],
        ["No pretendas que las cosas ocurran como quieres; desea que ocurran como ocurren, y serás feliz.", "Epicteto"],
        ["Nadie es libre si no es dueño de sí mismo.", "Epicteto"],
        ["La felicidad de tu vida depende de la calidad de tus pensamientos.", "Marco Aurelio"],
        ["Tienes poder sobre tu mente, no sobre los acontecimientos externos. Comprende esto y hallarás fuerza.", "Marco Aurelio"],
        ["Lo que impide la acción hace avanzar la acción. El obstáculo se convierte en el camino.", "Marco Aurelio"],
        ["No es que tengamos poco tiempo, sino que perdemos mucho.", "Séneca"],
        ["Mientras esperamos a vivir, la vida pasa.", "Séneca"],
        ["Sufrimos más en la imaginación que en la realidad.", "Séneca"],
        ["No hay viento favorable para quien no sabe a qué puerto se dirige.", "Séneca"],
        ["No salgas fuera, vuelve a ti mismo; en el interior del hombre habita la verdad.", "San Agustín"],
        ["Si quieres conocer a una persona, no le preguntes lo que piensa, sino lo que ama.", "San Agustín"],
        ["Toda la sabiduría del mundo se reduce a enseñarnos a no tener miedo de morir.", "Michel de Montaigne"],
        ["La gota horada la piedra no por su fuerza, sino por caer una y otra vez.", "Ovidio"],
        // ── Pensamiento moderno y existencialismo ──
        ["Toda la desdicha de los hombres viene de no saber estarse quietos en una habitación.", "Blaise Pascal"],
        ["El corazón tiene sus razones, que la razón no conoce.", "Blaise Pascal"],
        ["El hombre es una caña, la más débil de la naturaleza; pero es una caña pensante.", "Blaise Pascal"],
        ["No vivimos nunca, sino que esperamos vivir.", "Blaise Pascal"],
        ["No reír, no llorar, no detestar, sino comprender.", "Baruch Spinoza"],
        ["Una emoción deja de ser pasión en cuanto nos formamos de ella una idea clara y distinta.", "Baruch Spinoza"],
        ["El hombre puede hacer lo que quiere, pero no puede querer lo que quiere.", "Arthur Schopenhauer"],
        ["La vida solo puede entenderse mirando hacia atrás, pero ha de vivirse mirando hacia adelante.", "Søren Kierkegaard"],
        ["Quien tiene un porqué para vivir puede soportar casi cualquier cómo.", "Friedrich Nietzsche"],
        ["Hay que llevar todavía un caos dentro de sí para poder dar a luz una estrella danzarina.", "Friedrich Nietzsche"],
        ["Los límites de mi lenguaje significan los límites de mi mundo.", "Ludwig Wittgenstein"],
        ["De lo que no se puede hablar hay que callar.", "Ludwig Wittgenstein"],
        ["En lo más crudo del invierno, aprendí al fin que había en mí un verano invencible.", "Albert Camus"],
        ["Hay que imaginar a Sísifo feliz.", "Albert Camus"],
        ["Comprender que la vida es absurda no puede ser un fin, sino un comienzo.", "Albert Camus"],
        ["La atención es la forma más rara y pura de generosidad.", "Simone Weil"],
        ["Amar la verdad supone soportar la vida y, por consiguiente, aceptar la muerte.", "Simone Weil"],
        ["Cuando ya no podemos cambiar una situación, tenemos el reto de cambiarnos a nosotros mismos.", "Viktor Frankl"],
        ["Cuando una situación interior no se hace consciente, ocurre fuera, como destino.", "Carl G. Jung"],
        ["Lo peor que le puede ocurrir a cualquiera es que se le comprenda por completo.", "Carl G. Jung"],
        ["El hombre moderno cree saber lo que quiere, cuando quiere lo que se supone que debe querer.", "Erich Fromm"],
        ["La pluralidad es la ley de la Tierra.", "Hannah Arendt"],
        ["El hecho de que la vida no tenga ningún sentido es una razón para vivir: la única, en realidad.", "Emil Cioran"],
        ["No son los males violentos los que nos marcan, sino los sordos, que nos minan como el tiempo.", "Emil Cioran"],
        ["No se puede cambiar todo lo que se enfrenta, pero nada puede cambiarse hasta que se enfrenta.", "James Baldwin"],
        ["La interpretación es la venganza del intelecto sobre el arte.", "Susan Sontag"],
        ["La verdad es siempre algo que se cuenta, no algo que se sabe.", "Susan Sontag"],
        ["Entender es percibir patrones.", "Isaiah Berlin"],
        ["La inteligencia no consiste en hallar soluciones, sino en no perder de vista los problemas.", "Nicolás Gómez Dávila"],
        ["Toda civilización es un diálogo con la muerte.", "Nicolás Gómez Dávila"],
        ["Hombre culto es aquel para quien nada carece de interés y casi todo de importancia.", "Nicolás Gómez Dávila"],
        ["No se pasa de lo posible a lo real, sino de lo imposible a lo verdadero.", "María Zambrano"],
        ["Hay cosas que no pueden decirse, y es cierto. Pero esto que no puede decirse es lo que hay que escribir.", "María Zambrano"],
        ["Yo soy yo y mi circunstancia, y si no la salvo a ella no me salvo yo.", "José Ortega y Gasset"],
        ["El mapa no es el territorio.", "Alfred Korzybski"],
        // ── Oriente y contemplación ──
        ["El Tao que puede nombrarse no es el Tao eterno.", "Lao Tse"],
        ["La naturaleza no se apresura y, sin embargo, todo se cumple.", "Lao Tse"],
        ["Quien conoce a los demás es sabio; quien se conoce a sí mismo es iluminado.", "Lao Tse"],
        ["Vencer a otros es tener fuerza; vencerse a sí mismo es tener poder.", "Lao Tse"],
        ["Solo tras el gran despertar sabremos que esto fue el gran sueño.", "Zhuangzi"],
        ["La mente es la precursora de todos los estados. La mente los gobierna y los crea.", "Dhammapada"],
        ["Lo más precioso de la vida es su incertidumbre.", "Yoshida Kenkō"],
        ["Cada día es un viaje, y el viaje mismo es el hogar.", "Matsuo Bashō"],
        ["Que haya espacios en vuestra unión, y dejad que los vientos del cielo bailen entre vosotros.", "Kahlil Gibran"],
        // ── Letras hispanas ──
        ["Nuestras vidas son los ríos que van a dar en la mar, que es el morir.", "Jorge Manrique"],
        ["En el atardecer de la vida nos examinarán en el amor.", "San Juan de la Cruz"],
        ["La libertad, Sancho, es uno de los más preciosos dones que a los hombres dieron los cielos.", "Miguel de Cervantes"],
        ["¿Qué es la vida? Una ilusión, una sombra, una ficción; y el mayor bien es pequeño.", "Calderón de la Barca"],
        ["Por nuestra codicia, lo mucho es poco; por nuestra necesidad, lo poco es mucho.", "Francisco de Quevedo"],
        ["Estudio no para escribir ni para enseñar, sino solo por ver si con estudiar ignoro menos.", "Sor Juana Inés de la Cruz"],
        ["Caminante, no hay camino: se hace camino al andar.", "Antonio Machado"],
        ["Hoy es siempre todavía.", "Antonio Machado"],
        ["Todo necio confunde valor y precio.", "Antonio Machado"],
        ["Converso con el hombre que siempre va conmigo; quien habla solo, espera hablar con Dios un día.", "Antonio Machado"],
        ["Solo en la soledad nos encontramos; y al encontrarnos, hallamos a todos nuestros hermanos.", "Miguel de Unamuno"],
        ["Uno no es lo que es por lo que escribe, sino por lo que ha leído.", "Jorge Luis Borges"],
        ["Si de algo soy rico es de perplejidades, y no de certezas.", "Jorge Luis Borges"],
        ["He cometido el peor de los pecados que un hombre puede cometer: no he sido feliz.", "Jorge Luis Borges"],
        ["Solo una cosa no hay. Es el olvido.", "Jorge Luis Borges"],
        ["Hacía tantos años que no alzaba la cara, que me olvidé del cielo.", "Juan Rulfo"],
        ["Nada puede durar tanto; no existe recuerdo, por intenso que sea, que no se apague.", "Juan Rulfo"],
        ["La irrealidad de lo mirado da realidad a la mirada.", "Octavio Paz"],
        ["Andábamos sin buscarnos, pero sabiendo que andábamos para encontrarnos.", "Julio Cortázar"],
        ["La esperanza le pertenece a la vida; es la vida misma defendiéndose.", "Julio Cortázar"],
        ["La vida no es la que uno vivió, sino la que uno recuerda y cómo la recuerda para contarla.", "Gabriel García Márquez"],
        ["No nos mata morir: nos mata haber nacido.", "Roberto Juarroz"],
        ["Una mirada desde la alcantarilla puede ser una visión del mundo.", "Alejandra Pizarnik"],
        ["Porque las mejores palabras del amor están entre dos gentes que no se dicen nada.", "Jaime Sabines"],
        ["Hoy me gusta la vida mucho menos, pero siempre me gusta vivir.", "César Vallejo"],
        ["Al fin y al cabo, somos lo que hacemos para cambiar lo que somos.", "Eduardo Galeano"],
        // ── Literatura universal y poesía ──
        ["Ningún hombre es una isla entera por sí mismo; cada hombre es una pieza del continente.", "John Donne"],
        ["El secreto de la existencia humana no reside solo en vivir, sino en encontrar para qué vivir.", "Fiódor Dostoyevski"],
        ["Todos piensan en cambiar la humanidad, y nadie piensa en cambiarse a sí mismo.", "León Tolstói"],
        ["La brevedad es hermana del talento.", "Antón Chéjov"],
        ["A partir de cierto punto no hay retorno. Ese es el punto que hay que alcanzar.", "Franz Kafka"],
        ["Deja que todo te suceda: la belleza y el terror. Sigue adelante. Ningún sentimiento es final.", "Rainer Maria Rilke"],
        ["El corazón, si pudiese pensar, se detendría.", "Fernando Pessoa"],
        ["La literatura, como todo arte, es la confesión de que la vida no basta.", "Fernando Pessoa"],
        ["El verdadero viaje de descubrimiento no consiste en buscar nuevos paisajes, sino en tener nuevos ojos.", "Marcel Proust"],
        ["No hay barrera, cerradura ni cerrojo que puedas imponer a la libertad de mi mente.", "Virginia Woolf"],
        ["No vemos las cosas como son, las vemos como somos.", "Anaïs Nin"],
        ["Ignoramos nuestra verdadera estatura hasta que nos ponemos en pie.", "Emily Dickinson"],
        ["Para siempre está compuesto de ahoras.", "Emily Dickinson"],
        ["Cada pulgada cúbica del espacio es un milagro.", "Walt Whitman"],
        ["El final de todas nuestras exploraciones será llegar a donde empezamos y conocerlo por primera vez.", "T. S. Eliot"],
        ["Cuando emprendas tu viaje a Ítaca, pide que el camino sea largo, lleno de aventuras y de saber.", "C. P. Kavafis"],
        ["Cuando pronuncio la palabra Futuro, la primera sílaba pertenece ya al pasado.", "Wisława Szymborska"],
        ["Cómo pasamos los días es, por supuesto, cómo pasamos la vida.", "Annie Dillard"],
        ["Inténtalo otra vez. Fracasa otra vez. Fracasa mejor.", "Samuel Beckett"],
        ["Lo esencial es invisible a los ojos.", "Antoine de Saint-Exupéry"],
        // ── Ciencia, verdad y creación ──
        ["La verdad se halla siempre en la simplicidad, y no en la multiplicidad y confusión de las cosas.", "Isaac Newton"],
        ["Lo que sabemos es una gota; lo que ignoramos, un océano.", "Isaac Newton"],
        ["La imaginación es más importante que el conocimiento.", "Albert Einstein"],
        ["Lo opuesto de una verdad profunda bien puede ser otra verdad profunda.", "Niels Bohr"],
        ["Lo que observamos no es la naturaleza en sí, sino la naturaleza expuesta a nuestro modo de interrogarla.", "Werner Heisenberg"],
        ["El universo no es solo más extraño de lo que suponemos, sino más extraño de lo que podemos suponer.", "J. B. S. Haldane"],
        ["El primer principio es no engañarte a ti mismo, y tú eres la persona más fácil de engañar.", "Richard Feynman"],
        ["Es mucho más interesante vivir sin saber que tener respuestas que podrían estar equivocadas.", "Richard Feynman"],
        ["Para criaturas pequeñas como nosotros, la inmensidad es soportable solo a través del amor.", "Carl Sagan"],
        ["Solo podemos ver un poco del futuro, pero lo suficiente para ver que hay mucho por hacer.", "Alan Turing"],
        ["La perfección se alcanza no cuando no queda nada por añadir, sino cuando no queda nada por quitar.", "Antoine de Saint-Exupéry"],
        ["La simplicidad es requisito de la fiabilidad.", "Edsger Dijkstra"],
        ["El buen diseño es el menor diseño posible.", "Dieter Rams"]
    ]
    readonly property var frase: {
        const d = reloj.date, inicio = new Date(d.getFullYear(), 0, 0);
        return frases[Math.floor((d - inicio) / 86400000) % frases.length];
    }

    // Lo próximo: eventos y recordatorios mezclados por hora (máx. 4)
    readonly property var proximo: {
        reloj.date;   // se recalcula cada minuto
        const ev = Eventos.proximos(4).map(e => ({ t: e.inicio.getTime(), icono: 0xF00ED, cuando: Eventos.cuando(e), texto: e.titulo }));
        const re = Recordatorios.lista.slice(0, 4).map(r => ({ t: r.cuando, icono: 0xF009A, cuando: Recordatorios.cuandoTexto(r.cuando), texto: r.texto }));
        return ev.concat(re).sort((a, b) => a.t - b.t).slice(0, 4);
    }

    // ── Cielo de noche (de 20:00 a 5:00) ──
    // Fuera de la capa del texto: lo que se mueve aquí no obliga a repintar el reloj ni su sombra.
    // Las estrellas son fijas (las mismas toda la noche: salen de la fecha); con efectos y movimiento
    // (enchufado, perfil cristal) alguna titila despacio y, de vez en cuando, cruza una estrella fugaz.
    readonly property int horaDia: reloj.date.getHours()
    readonly property bool noche: horaDia >= 20 || horaDia < 5
    readonly property bool cieloVivo: noche && mostrar && EstiloPanel.efectos && EstiloPanel.movimiento
    Item {
        id: cielo
        anchors.fill: parent
        opacity: v.noche && v.mostrar ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: EstiloPanel.movimiento ? 2000 : 0; easing.type: Easing.InOutSine } }

        readonly property var estrellas: {
            const d = reloj.date, semilla0 = d.getFullYear() * 400 + d.getMonth() * 31 + d.getDate() - (d.getHours() < 5 ? 1 : 0);
            let semilla = semilla0 >>> 0;
            const azar = () => { semilla = (semilla * 1664525 + 1013904223) >>> 0; return semilla / 4294967296; };
            const r = [];
            for (let i = 0; i < 90; i++) {
                const t = azar();
                r.push({ x: azar(), y: Math.pow(azar(), 1.4) * .62, lado: t > .94 ? 3 : t > .7 ? 2 : 1.5, brillo: .35 + azar() * .6,
                         tinte: azar() > .85 ? (azar() > .5 ? Paleta.acento : Paleta.acento2) : Paleta.sobreImagen });
            }
            return r;
        }
        Repeater {
            id: estrellas
            model: cielo.visible ? cielo.estrellas : []
            Item {
                required property var modelData
                property real brillo: modelData.brillo
                x: modelData.x * cielo.width; y: modelData.y * cielo.height
                width: modelData.lado; height: modelData.lado
                opacity: brillo
                Behavior on brillo { NumberAnimation { duration: EstiloPanel.movimiento ? 1600 : 0; easing.type: Easing.InOutSine } }
                RectangularShadow {   // solo las grandes tienen halo
                    anchors.fill: parent
                    visible: parent.modelData.lado >= 3 && EstiloPanel.profundidad
                    radius: width / 2; blur: 8; spread: 1
                    color: Qt.alpha(parent.modelData.tinte, .7)
                }
                Rectangle { anchors.fill: parent; radius: width / 2; color: parent.modelData.tinte }
            }
        }
        // Titileo: cada pocos segundos una estrella baja su brillo y vuelve (solo con cielo vivo)
        Timer {
            interval: 2600; repeat: true; running: v.cieloVivo
            onTriggered: {
                const e = estrellas.itemAt(Math.floor(Math.random() * estrellas.count));
                if (!e) return;
                const base = e.modelData.brillo;
                e.brillo = base * .25;
                vuelta.objetivo = e; vuelta.base = base; vuelta.restart();
            }
        }
        Timer { id: vuelta; property var objetivo: null; property real base: 1; interval: 1700; onTriggered: if (objetivo) objetivo.brillo = base }

        // Estrella fugaz: un trazo con cabeza luminosa que cae en diagonal hacia la derecha (hacia donde apunta) y se apaga
        Item {
            id: fugaz
            visible: false
            width: 170; height: 2
            rotation: 28
            transformOrigin: Item.Right
            Rectangle {
                anchors.fill: parent; radius: height / 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "transparent" }
                    GradientStop { position: .85; color: Qt.alpha(Paleta.sobreImagen, .55) }
                    GradientStop { position: 1; color: Paleta.sobreImagen }
                }
            }
            RectangularShadow {   // cabeza
                x: parent.width - 6; y: -2; width: 6; height: 6
                radius: EstiloPanel.rPunto; blur: 12; spread: 2
                color: Qt.alpha(Qt.lighter(Paleta.acento2, 1.4), .9)
            }
        }
        ParallelAnimation {
            id: vuelo
            property real x0: 0
            property real y0: 0
            NumberAnimation { target: fugaz; property: "x"; from: vuelo.x0; to: vuelo.x0 + 380; duration: 1100; easing.type: Easing.InQuad }
            NumberAnimation { target: fugaz; property: "y"; from: vuelo.y0; to: vuelo.y0 + 200; duration: 1100; easing.type: Easing.InQuad }
            SequentialAnimation {
                NumberAnimation { target: fugaz; property: "opacity"; from: 0; to: 1; duration: EstiloPanel.rapido }
                PauseAnimation { duration: 600 }
                NumberAnimation { target: fugaz; property: "opacity"; to: 0; duration: EstiloPanel.lento }
            }
            onStarted: fugaz.visible = true
            onStopped: fugaz.visible = false
        }
        function lanzarFugaz() {
            vuelo.x0 = cielo.width * (.05 + Math.random() * .55);
            vuelo.y0 = cielo.height * (.04 + Math.random() * .25);
            vuelo.restart();
        }
        Timer {
            id: proximaFugaz
            running: v.cieloVivo
            repeat: true
            interval: 30000
            onTriggered: { cielo.lanzarFugaz(); interval = 25000 + Math.random() * 45000; }
        }
    }

    ComposicionEscritorio {
        id: todo
        anchors.fill: parent
        opacity: v.mostrar ? 1 : 0
        Behavior on opacity {
            NumberAnimation { duration: v.mostrar && EstiloPanel.movimiento ? 600 : EstiloPanel.normal; easing.type: Easing.OutCubic }
        }
        ahora: reloj.date
        frase: v.frase
        agenda: EstadoEscritorio.privacidad || EstadoEscritorio.capturaPrivada ? [] : v.proximo
        clima: Clima.listo ? ({
            icono: Clima.icono(Clima.codigo, Clima.deDia),
            grados: Math.round(Clima.temp) + "°",
            detalle: Clima.texto(Clima.codigo) + " en " + Clima.lugar
                + (Clima.lluviaHoy >= 30 ? " · lluvia " + Clima.lluviaHoy + " %" : "")
        }) : null
    }
}
