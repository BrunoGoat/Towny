import 'dart:math' as math;

import '../engine/mason.dart';
import '../l10n/en_landmarks.dart';
import '../l10n/lang.dart';

/// One landmark: a thing the town builds that marks an era rather than a week.
///
/// A landmark is a recipe, not a model. Everything here is written in the
/// mason's vocabulary, which is why there can be a hundred of them instead of
/// four — and why a new one is a dozen lines rather than a new renderer.
class Landmark {
  Landmark(
    this.id,
    this.nameEs,
    this.cost,
    this.tier,
    this.blurbEs,
    this.build, {
    this.rigid = false,
    this.scale = 1.0,
  });

  /// Stable identity. Never reuse one: it is what a saved town remembers.
  final String id;

  /// El nombre en castellano. Se lee por [name], que elige el idioma.
  final String nameEs;

  /// One line, said once, the day it is finished. A landmark arrives every two
  /// or three weeks: it is worth having something to say about it. En
  /// castellano; se lee por [blurb].
  final String blurbEs;

  String get name => inEnglish ? landmarksEn[id]?.$1 ?? nameEs : nameEs;
  String get blurb => inEnglish ? landmarksEn[id]?.$2 ?? blurbEs : blurbEs;

  /// How many achievements it takes to finish.
  final int cost;

  /// How grand it is: 0 is a well or a pigsty, 2 is a cathedral. The town
  /// builds small things early and grand things once it has grown into them.
  final int tier;

  final void Function(Mason m) build;

  /// Si esta obra se construye en sus propias proporciones y no en las de la
  /// comarca.
  ///
  /// Casi todo lo que levanta un pueblo **tiene** que ser de ese pueblo: una
  /// casa de la Sierra es alta y estrecha con el tejado en punta, y la de la
  /// Costa es baja y ancha con el tejado casi plano. Eso es lo que hace que
  /// dos hábitos no sean el mismo valle dos veces, y por eso el estirado vive
  /// en el [Mason], en la única puerta por la que pasan todas las piezas.
  ///
  /// Pero hay obras que no son de nadie. Una cruz de término es una cruz: el
  /// palo y los brazos guardan una proporción entre sí, y estirarla un quinto
  /// a lo ancho y encogerla un décimo a lo alto no la hace «de la Costa», la
  /// hace una cruz mal hecha. Lo mismo un arco, un patíbulo o las aspas de un
  /// molino, que son una máquina y no una manera de vivir. Ésas se marcan
  /// aquí y se levantan igual en los seis valles.
  ///
  /// La regla, para cuando haya que decidir una nueva: **¿es una manera de
  /// construir, o es un objeto?** Si dentro vive o trabaja gente, es de la
  /// comarca. Si es un monumento o una máquina, es suyo.
  final bool rigid;

  /// Cuánto se aprieta la receta al construirla de verdad.
  ///
  /// Las obras grandes están escritas a tamaño de plano —una catedral de once
  /// de nave, un castillo de nueve de muralla— porque así se piensan y así se
  /// leen escritas. Pero el solar que el pueblo le deja a un hito de su nivel
  /// no da para tanto: los solares se reparten dejando libre el setenta y dos
  /// por ciento de la suma de los dos sitios, así que una obra que ocupe todo
  /// su sitio se mete en la casa de al lado.
  ///
  /// Y meterse en la casa de al lado no es sólo feo. Este rasterizador corta
  /// la geometría donde dos cuerpos se cruzan, y dos edificios que se tocan
  /// dejan de ser dos nudos para ser uno: medido, un pueblo de sesenta y
  /// cinco edificios pasó de sesenta y cinco grupos a quince, y el coste de
  /// cortar subió de siete mil novecientas caras a catorce mil. Cada pieza
  /// nueva vuelve a cortarlos a todos.
  ///
  /// Así que se aprieta aquí, en una sola línea por obra, en vez de repasar
  /// doscientos números a mano: uniforme —ancho y alto a la vez— para que
  /// nada cambie de proporción. Lo empinado del tejado no entra, que ése es
  /// de la comarca.
  final double scale;

  /// How much room the town keeps clear around this landmark.
  ///
  /// Fixed per tier, deliberately, rather than measured from the recipe. The
  /// spacing decides where every later building goes, so if it moved when a
  /// recipe was edited then widening a mill's sails would shuffle the whole
  /// town — and a town that rearranges itself when the app updates is not a
  /// record of anything. Tiers never change; recipes may.
  double get room => const [2.6, 4.0, 6.4][tier];

  /// How far the recipe actually reaches from its own middle, measured by
  /// building it once. Used for framing the camera and for the test that keeps
  /// a recipe inside the room its tier is given — never for the layout.
  double get reach => _reach ??= _measure();
  double? _reach;

  double _measure() {
    final m = Mason(
      0,
      0,
      0x5EED,
      true,
      spread: scale,
      storey: scale,
      size: scale,
    );
    build(m);
    var r = 0.0;
    for (final s in m.finish(cost)) {
      final far = math.max(s.cx.abs() + s.w / 2, s.cz.abs() + s.d / 2);
      if (far > r) r = far;
    }
    return r;
  }
}

/// Everything the town knows how to build.
///
/// The order here is not the order they are built in — [LandmarkPlan] shuffles
/// within each tier — so entries can be appended freely without moving anything
/// that is already standing in somebody's town.
const _ceca = String.fromEnvironment('CECA', defaultValue: 'I1');
const _cecaCosto = _ceca == 'B2' || _ceca == 'B3'
    ? 9
    : _ceca == 'I2'
    ? 11
    : 10;

final List<Landmark> landmarks = [
  // ------------------------------------------------------------------ tier 0
  // The small works: a day's walk apart in a real village, a week apart here.
  Landmark(
    'pozo',
    'Pozo comunal',
    6,
    0,
    'Agua limpia y cerca para todos. Alrededor del pozo nacen la plaza '
        'y la vida del pueblo.',
    (m) {
      // Lo que dice «pozo» y no «caja con techo»:
      // - el brocal redondo de piedra, con el agua oscura adentro;
      // - el torno de madera con la soga y el balde grande colgando sobre la
      //   boca;
      // - el tejadito a dos aguas, alto, sobre los postes de madera, cada
      //   uno asentado en su piedra redonda;
      // - delante, el pilón con agua para los animales.
      // Sobre el césped, sin plataforma. Es un objeto: mide lo mismo en
      // todos los pueblos, como en la Ribera.
      m.anchor(0, 0);
      const boca = 0.62, alto = 1.8;
      m.box(PieceKind.well, 1.15, 1.15, boca, at: 0, ridge: true, fixed: true);
      m.box(
        PieceKind.woodpost,
        0.13,
        0.13,
        alto,
        dx: -0.62,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.woodpost,
        0.13,
        0.13,
        alto,
        dx: 0.62,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.windlass,
        1.11,
        0.16,
        alto - 0.08 - boca,
        at: boca,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.roof,
        1.55,
        1.05,
        0.55,
        at: alto,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.well,
        1.1,
        0.45,
        0.36,
        dz: 1.15,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.unanchor();
    },
  ),

  Landmark(
    'cruz',
    'Cruz de término',
    5,
    0,
    'Marca el lugar donde empieza el hogar. Recibe a quien llega y '
        'acompaña a quien parte.',
    (m) {
      m.plinth(1.6, 1.6, 0.24);
      m.plinth(1.15, 1.15, 0.24);
      m.plinth(0.8, 0.8, 0.24);
      // El palo de una pieza, de la base hasta por encima de los brazos.
      m.post(0.26, 2.2, at: m.y - 0.02);
      m.beam(1.05, 0.26, 0.26, at: m.y + 1.5);
    },
    rigid: true,
  ),

  Landmark(
    'palomar',
    'Palomar',
    5,
    0,
    'Alas que unen este pueblo con el mundo. Cada paloma que vuelve '
        'trae noticias de lejos.',
    (m) {
      // Es un objeto: mide lo mismo en todos los pueblos.
      m.anchor(0, 0);
      void pieza(
        PieceKind k,
        double w,
        double d,
        double ht, {
        double dx = 0,
        double dz = 0,
        double at = 0,
      }) =>
          m.box(k, w, d, ht, dx: dx, dz: dz, at: at, ridge: true, fixed: true);
      // De poste: un poste grueso asentado en su piedra, la casita arriba
      // con sus bocas y su tablita, y un tejado en punta a cuatro aguas.
      // Las palomas, en dos piezas: primero las cuatro posadas en la
      // tablita, y después las cinco que andan por el suelo, alrededor.
      pieza(PieceKind.woodpost, 0.24, 0.24, 1.5);
      pieza(PieceKind.dovecote, 1.2, 0.85, 0.8, at: 1.5);
      pieza(PieceKind.hiproof, 1.5, 1.15, 0.85, at: 2.3);
      pieza(PieceKind.doves, 1.2, 0.85, 0.2, at: 1.7);
      pieza(PieceKind.doves, 2.8, 2.8, 0.2);
      m.unanchor();
    },
  ),

  Landmark(
    'colmenar',
    'Colmenar',
    7,
    0,
    'Miel para la mesa y cera para la luz. Un pequeño reino de trabajo '
        'y armonía.',
    (m) {
      // Lo que dice «colmenar» y no «tres bultos en una losa»: las tres
      // colmenas de paja en fila, con su piquera, a la sombra de un
      // tejadito a dos aguas sobre dos postes de madera, como el del pozo.
      // Sin el árbol ni la empalizada, que estaban de relleno.
      // Es un objeto: mide lo mismo en todos los pueblos, y las colmenas no
      // se amontonan donde las casas son angostas.
      m.anchor(0, 0);
      for (final x in [-0.82, 0.0, 0.82]) {
        m.box(
          PieceKind.hive,
          0.6,
          0.6,
          0.72,
          dx: x,
          at: 0,
          ridge: true,
          fixed: true,
        );
      }
      m.box(
        PieceKind.woodpost,
        0.13,
        0.13,
        1.25,
        dx: -1.25,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.woodpost,
        0.13,
        0.13,
        1.25,
        dx: 1.25,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.roof,
        2.85,
        1.35,
        0.6,
        at: 1.25,
        ridge: true,
        fixed: true,
      );
      // Delante, los girasoles en su cajón, de donde sacan el néctar; las abejas vuelan
      // solas sobre cada colmena.
      m.box(
        PieceKind.flowers,
        2.6,
        0.38,
        0.85,
        dz: 1.0,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.unanchor();
    },
  ),

  Landmark(
    'huerto',
    'Huerto',
    5,
    0,
    'Tierra cuidada que da más de lo que pide. Lo que crece aquí se '
        'comparte con todos.',
    (m) {
      // Lo que dice «huerto» y no «un césped con rayas»:
      // - los bancales de madera con la tierra a la vista y las hortalizas
      //   grandes y contadas, repollos y zapallos;
      // - el espantapájaros en el medio, con su sombrero;
      // - sin las empalizadas ni los árboles, que estaban de relleno.
      // Es un objeto: mide lo mismo en todos los pueblos.
      m.anchor(0, 0);
      for (final (x, z) in [
        (-0.8, -0.55),
        (0.8, -0.55),
        (-0.8, 0.55),
        (0.8, 0.55),
      ]) {
        m.box(
          PieceKind.bed,
          1.35,
          0.8,
          0.42,
          dx: x,
          dz: z,
          at: 0,
          ridge: true,
          fixed: true,
        );
      }
      m.box(
        PieceKind.scarecrow,
        0.8,
        0.2,
        1.5,
        dz: -1.25,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.unanchor();
    },
  ),

  Landmark(
    'pajar',
    'Pajar',
    5,
    0,
    'La cosecha del verano, guardada para el invierno. Previsión hecha '
        'de paja dorada.',
    (m) {
      // Lo que dice «pajar»: la paja por todos lados y en grande.
      // - el pajar de piedra, bajo y con sus ventanas, con su tejado gordo
      //   de paja, del color de la paja y no del de las tejas del pueblo;
      // - delante, los dos almiares: la paja amontonada alrededor de su palo,
      //   redondos y en punta, sin escalones;
      // - al costado, separados de la casa, unos fardos apilados.
      // Sin el zócalo, el campo ni la empalizada. Todo corrido un poco a la
      // izquierda, para que los fardos no se salgan del solar.
      const x = -0.25;
      m.box(PieceKind.stonewall, 2.2, 1.6, 1.0, dx: x);
      m.box(PieceKind.strawroof, 2.65, 2.1, 1.25, dx: x, ridge: true);
      m.haystack(1.0, 1.5, dx: x - 0.65, dz: 1.7);
      m.haystack(0.8, 1.2, dx: x + 0.55, dz: 1.95);
      // Medidos desde la pared de la casa, no desde el medio de la obra:
      // así quedan a un paso de ella en todos los pueblos, sea la casa
      // ancha o angosta.
      const pared = x + 1.1;
      m.anchor(pared, 0.3);
      m.box(
        PieceKind.bales,
        1.3,
        0.75,
        0.75,
        dx: pared + 0.28 + 0.65,
        dz: 0.3,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.unanchor();
    },
  ),

  Landmark(
    'corral',
    'Corral',
    9,
    0,
    'Cada animal a salvo bajo el cielo de la noche. El cuidado de cada '
        'día hecho refugio.',
    (m) {
      // Lo que dice «corral»:
      // - el corral cerrado por los cuatro lados con la cerca baja de palos,
      //   que deja ver lo de adentro: las ovejas y el corderito, y el pilón
      //   con agua;
      // - al lado, el cobertizo donde se guardan las cosas del corral: una
      //   caja de tablas, cuadrada como todo el pueblo, con sus postes de
      //   esquina y un ventanuco, bajo un tejado de una sola caída; y
      //   apoyadas en el frente, la horca y la pala.
      // Es un objeto: mide lo mismo en todos los pueblos.
      m.anchor(0, 0);
      const x0 = -1.7, x1 = 0.75, z0 = -0.95, z1 = 1.3;
      m.box(
        PieceKind.railfence,
        x1 - x0,
        0.12,
        0.6,
        dx: (x0 + x1) / 2,
        dz: z1,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.railfence,
        x1 - x0,
        0.12,
        0.6,
        dx: (x0 + x1) / 2,
        dz: z0,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.railfence,
        0.12,
        z1 - z0,
        0.6,
        dx: x0,
        dz: (z0 + z1) / 2,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.railfence,
        0.12,
        z1 - z0,
        0.6,
        dx: x1,
        dz: (z0 + z1) / 2,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.well,
        0.8,
        0.34,
        0.3,
        dx: 0.1,
        dz: -0.6,
        at: 0,
        ridge: true,
        fixed: true,
      );
      // El cobertizo, al lado del corral.
      const hx = 1.7, hz = -0.3, hw = 1.05, hd = 1.0, alto = 0.95;
      m.box(
        PieceKind.shed,
        hw,
        hd,
        alto,
        dx: hx,
        dz: hz,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.leanto,
        hw + 0.3,
        hd + 0.35,
        0.45,
        dx: hx,
        dz: hz + 0.05,
        at: alto - 0.05,
        ridge: true,
        fixed: true,
      );
      // Las herramientas, a un costado del frente, sin tapar el ventanuco.
      m.box(
        PieceKind.tools,
        0.55,
        0.32,
        0.84,
        dx: hx - 0.3,
        dz: hz + hd / 2 + 0.16,
        at: 0,
        ridge: true,
        fixed: true,
      );
      // Las ovejas, lo último: el corral se llena cuando ya está hecho.
      m.box(
        PieceKind.sheep,
        1.9,
        1.5,
        0.02,
        dx: -0.55,
        dz: 0.15,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.unanchor();
    },
  ),

  Landmark(
    'gallinero',
    'Gallinero',
    8,
    0,
    'Huevos frescos cada mañana. Un comienzo sencillo y generoso para '
        'cada día.',
    (m) {
      // Lo que dice «gallinero», con las mismas maneras que el corral:
      // - el gallinero cerrado por los cuatro lados con la cerca baja de
      //   palos, que deja ver lo de adentro; es lo primero que se pone;
      // - adentro, en un rincón, la caseta baja de tablas —las del cobertizo
      //   del corral— sobre sus patitas, con la boca por donde entran las
      //   gallinas y la escalerita que baja al suelo, bajo su tejadito a dos
      //   aguas;
      // - el comedero con el grano, y al final las gallinas, que andan y
      //   picotean.
      // Sobre el césped. Es un objeto: mide lo mismo en todos los pueblos.
      m.anchor(0, 0);
      void pieza(
        PieceKind k,
        double w,
        double d,
        double ht, {
        double dx = 0,
        double dz = 0,
        double at = 0,
      }) =>
          m.box(k, w, d, ht, dx: dx, dz: dz, at: at, ridge: true, fixed: true);
      const x0 = -1.6, x1 = 1.3, z0 = -1.05, z1 = 1.45;
      for (final z in const [z0, z1]) {
        pieza(
          PieceKind.railfence,
          x1 - x0,
          0.12,
          0.6,
          dx: (x0 + x1) / 2,
          dz: z,
        );
      }
      for (final x in const [x0, x1]) {
        pieza(
          PieceKind.railfence,
          0.12,
          z1 - z0,
          0.6,
          dx: x,
          dz: (z0 + z1) / 2,
        );
      }
      pieza(PieceKind.coop, 1.5, 1.0, 0.67, dx: -0.65, dz: -0.35);
      pieza(PieceKind.roof, 1.72, 1.18, 0.55, dx: -0.65, dz: -0.35, at: 0.67);
      pieza(PieceKind.trough, 0.8, 0.26, 0.2, dx: 0.8, dz: -0.6);
      pieza(PieceKind.hens, 2.55, 0.9, 0.46, dx: -0.125, dz: 0.85);
      m.unanchor();
    },
  ),

  Landmark(
    'alfar',
    'Alfarería',
    6,
    0,
    'Del barro nacen cántaros, platos y tejas. Las manos del alfarero '
        'dan forma al pueblo.',
    (m) {
      // Lo que dice «alfarería»: el barro y el fuego.
      // - el taller de adobe, encalado en ocre, el color del barro, más ancho
      //   que hondo y con un tejado de una sola caída que baja hacia la
      //   calle: otra cara que la de una casa;
      // - al costado, el horno de cocer: un bloque cuadrado de ladrillo con la
      //   boca abierta y el fuego adentro, y su tiro;
      // - delante, los cacharros a la venta sobre su tarima: dos cántaros con
      //   asas, hechos de cajas como todo el pueblo; y el
      //   cartel del cántaro. Pocas cosas: con más, quedaba recargada.
      // Sin la balsa ni el horno escalonado, que parecía una torta.
      m.box(PieceKind.adobe, 2.0, 1.25, 1.1, dx: -0.35);
      m.box(
        PieceKind.leanto,
        2.3,
        1.6,
        0.55,
        dx: -0.35,
        dz: 0.05,
        at: 1.05,
        ridge: true,
      );
      // El cartel en la esquina de la izquierda, donde no hay nada delante.
      m.sign(Motif.clay, dx: -1.2, front: 0.625, at: 0.6);
      // El horno y lo de afuera, medidos desde la pared de la casa: a un paso
      // de ella en todos los pueblos.
      const pared = -0.35 + 1.0;
      m.anchor(pared, 0);
      m.box(
        PieceKind.kiln,
        1.05,
        1.05,
        0.95,
        dx: pared + 0.3 + 0.525,
        dz: -0.1,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.chimney,
        0.24,
        0.24,
        0.55,
        dx: pared + 0.3 + 0.525,
        dz: -0.3,
        at: 0.95,
        ridge: true,
        fixed: true,
      );
      m.unanchor();
      const frente = 0.625;
      m.anchor(0, frente);
      m.box(
        PieceKind.pottery,
        1.225,
        0.595,
        0.63,
        dx: -0.15,
        dz: frente + 0.4,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.unanchor();
    },
  ),

  Landmark(
    'atalaya',
    'Atalaya',
    8,
    0,
    'Una mirada alta y despierta sobre el valle. Gracias a ella, el '
        'pueblo duerme en paz.',
    (m) {
      // Una torre de vigía de madera, alta y de tres pisos: los cuatro
      // postes; cada piso con sus vigas, las cruces sólo a los costados y el
      // tablado con el hueco de la escalera; la escalera de mano, derecha,
      // por el centro; arriba la baranda, el tejado y la bandera.
      m.anchor(0, 0);
      void pieza(PieceKind k, double w, double d, double ht, {double at = 0}) =>
          m.box(k, w, d, ht, at: at, ridge: true, fixed: true);
      const tramo = 2.5, alto = 9.0, lado = 1.42;
      pieza(PieceKind.towerposts, lado, lado, alto);
      for (var n = 0; n < 3; n++) {
        final suelo = n == 0 ? 0.0 : n * tramo + 0.12;
        final piso = (n + 1) * tramo;
        final vuelo = n == 2 ? 1.9 : 1.6;
        pieza(
          PieceKind.towerfloor,
          vuelo,
          vuelo,
          piso + 0.12 - suelo,
          at: suelo,
        );
      }
      pieza(PieceKind.ladder, 0.46, 0.1, 3 * tramo + 0.5);
      const arriba = 3 * tramo + 0.12;
      pieza(PieceKind.railring, 1.84, 1.84, 0.5, at: arriba);
      pieza(PieceKind.hiproof, 2.3, 2.3, 0.9, at: alto);
      pieza(PieceKind.banner, 0.5, 0.5, 1.5, at: alto + 0.8);
      m.unanchor();
    },
  ),

  Landmark(
    'hornoPan',
    'Panadería',
    11,
    0,
    'Cada casa trae su masa y se lleva su pan. El calor de un solo horno '
        'alimenta a todo el pueblo.',
    (m) {
      // Lo que dice «panadería» y no «casa»: el toldo a rayas sobre la
      // fachada, el mostrador con los panes de cara a la calle y el cartel
      // con su pan colgado del brazo de hierro. Y pegado al costado el horno
      // de ladrillo, subido a su poyo y cerrándose en hiladas hasta el tiro,
      // de cara a la calle.
      // Sobre el césped, sin zócalo de piedra.
      const base = 0.0;
      const tx = -0.6, fondo = 1.3;
      const frente = fondo / 2;
      m.box(PieceKind.floor, 1.5, fondo, 0.85, dx: tx, at: base, ridge: true);
      m.box(
        PieceKind.floor,
        1.4,
        fondo - 0.1,
        0.7,
        dx: tx,
        at: base + 0.85,
        ridge: true,
      );
      m.roof(1.65, 1.5, 0.55, dx: tx, at: base + 1.55);
      // El toldo, de la fachada hacia la calle; el mostrador debajo.
      m.box(
        PieceKind.awning,
        1.45,
        0.7,
        0.24,
        dx: tx,
        dz: frente + 0.2,
        // Colgado justo debajo del techo de la planta baja, sea alta o baja:
        // a media fachada no parecía un toldo.
        at: base + 0.82 - 0.24 * m.objectHeight / m.storey,
        ridge: true,
      );
      m.box(
        PieceKind.counter,
        1.15,
        0.32,
        0.46,
        dx: tx,
        dz: frente + 0.14,
        at: base,
        ridge: true,
      );
      // El cartel, en la esquina, entre las dos plantas.
      m.box(
        PieceKind.sign,
        0.1,
        0.7,
        0.42,
        dx: tx - 0.62,
        dz: frente + 0.2,
        at: base + 0.98,
        ridge: true,
      );
      // El horno de barro: el poyo de piedra, el cuerpo, la bóveda que se
      // cierra en una sola hilada, el tiro y la boca. Con más escalones se
      // leía como una pirámide.
      const ox = 1.0;
      // Medido desde el costado de la tienda, para que entre los dos quede
      // siempre el mismo paso de césped, sea la tienda ancha o angosta.
      m.anchor(tx + 0.75, -0.15);
      m.box(
        PieceKind.parapet,
        1.3,
        1.3,
        0.36,
        dx: ox,
        dz: -0.15,
        at: base,
        ridge: true,
        fixed: true,
      );
      final poyo = base + 0.36;
      m.box(
        PieceKind.chimney,
        1.12,
        1.12,
        0.44,
        dx: ox,
        dz: -0.15,
        at: poyo,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.chimney,
        0.8,
        0.8,
        0.2,
        dx: ox,
        dz: -0.15,
        at: poyo + 0.44,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.chimney,
        0.2,
        0.2,
        0.42,
        dx: ox,
        dz: -0.2,
        at: poyo + 0.64,
        ridge: true,
        fixed: true,
      );
      m.arcade(
        0.44,
        0.32,
        0.1,
        dx: ox,
        dz: 0.41,
        at: poyo,
        along: true,
        fixed: true,
      );
      m.unanchor();
    },
  ),

  Landmark(
    'lavadero',
    'Lavadero',
    4,
    0,
    'Agua corriente, jabón y conversación. Aquí se enteran todos de '
        'todo.',
    (m) {
      // Lo que dice «lavadero» y no «una pileta con techo»:
      // - la pila larga de piedra con el agua;
      // - delante, a lo largo, el escalón de piedra bajo donde se arrodilla
      //   la que lava;
      // - atrás, el tendedero con la ropa colgada, y al costado el canasto
      //   con la ropa blanca.
      // Sin el tejado sobre postes, que ya tienen el pozo y el colmenar. Es
      // un objeto: mide lo mismo en todos los pueblos.
      m.anchor(0, 0);
      m.box(
        PieceKind.well,
        2.0,
        0.8,
        0.42,
        dz: -0.2,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.parapet,
        2.0,
        0.34,
        0.16,
        dz: -0.2 + 0.4 + 0.17,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.box(
        PieceKind.cloth,
        2.1,
        0.2,
        1.05,
        dz: -1.05,
        at: 0,
        ridge: true,
        fixed: true,
        along: true,
      );
      m.box(
        PieceKind.basket,
        0.42,
        0.42,
        0.36,
        dx: 1.35,
        dz: 0.75,
        at: 0,
        ridge: true,
        fixed: true,
      );
      m.unanchor();
    },
  ),

  Landmark(
    'potro',
    'Potro de herrar',
    10,
    0,
    'Donde se calza a los que tiran del arado. Un buen herraje es un '
        'campo más arado.',
    (m) {
      // Lo que dice «potro de herrar»:
      // - el armazón de maderos donde se sujeta al animal: cuatro postes
      //   gruesos asentados en sus piedras, como los del pozo, y una viga
      //   arriba a cada lado;
      // - en la punta de la cabeza, el yugo con el hueco del cuello;
      // - colgando de viga a viga, las dos cinchas de cuero de la panza;
      // - adentro, el caballo que se está herrando, con la cabeza sobre el
      //   yugo;
      // - clavada en el poste de adelante, la tabla con la herradura;
      // - y a la derecha, atrás, pasando la cola del caballo, el yunque sobre
      //   su tocón, con el martillo.
      // Con el tejadito del pueblo encima, alto como el del pozo, y sobre el
      // césped, sin losa.
      // Es un objeto: mide lo mismo en todos los
      // pueblos, con el tamaño del pozo y del colmenar.
      m.anchor(0, 0);
      const px = 1.0, pz = 0.6, g = 0.2, alto = 2.3, viga = 0.95;
      void pieza(
        PieceKind k,
        double w,
        double d,
        double ht, {
        double dx = 0,
        double dz = 0,
        double at = 0,
      }) =>
          m.box(k, w, d, ht, dx: dx, dz: dz, at: at, ridge: true, fixed: true);
      for (final (x, z) in const [(-px, -pz), (px, -pz), (-px, pz), (px, pz)]) {
        pieza(PieceKind.woodpost, g, g, alto, dx: x, dz: z);
      }
      // El armazón, de una pieza: las vigas de los lados a la altura del
      // lomo, el yugo en la punta de la cabeza y la tranca en la de la cola,
      // todo encajado un poco dentro de los postes, que siguen para arriba.
      pieza(
        PieceKind.shoeingframe,
        px * 2 + 0.13,
        pz * 2 + 0.12,
        viga + 0.14 - 0.55,
        at: 0.55,
      );
      // Las cinchas, colgando de viga a viga.
      pieza(PieceKind.straps, 0.8, pz * 2 - 0.12, viga + 0.07 - 0.57, at: 0.57);
      // El tejadito, alto, para que debajo se vea el caballo entero.
      pieza(PieceKind.roof, px * 2 + 0.6, pz * 2 + 0.36, 0.55, at: alto);
      // La tabla de la herradura, clavada en el poste: entra un poco en él.
      pieza(
        PieceKind.shoeboard,
        0.56,
        0.09,
        0.56,
        dx: px,
        dz: pz + g / 2 - 0.005,
        at: 0.72,
      );
      pieza(PieceKind.anvil, 0.56, 0.36, 0.6, dx: px + 0.65, dz: -pz - 0.5);
      // Y por último el caballo, adentro, con la cabeza por encima del yugo.
      pieza(PieceKind.horse, 1.95, 0.44, 1.75, dx: -0.275);
      m.unanchor();
    },
  ),

  // ------------------------------------------------------------------ tier 1
  // The works of a town that has stopped being a hamlet.
  Landmark(
    'molinoViento',
    'Molino de viento',
    10,
    1,
    'El viento convertido en harina. Mientras giran las aspas, hay pan '
        'para todos.',
    (m) {
      m.field(3.4, 1.5, dz: -2.5);
      m.field(3.4, 1.5, dz: 2.5);
      m.plinth(2.4, 2.4, 0.42);
      // El fuste, de cuatro cuerpos que se angostan: con una fila de ventanas
      // el primero y el tercero, lisos los otros dos. Con ventanas en todos
      // parecía un edificio de pisos.
      for (var k = 0; k < 4; k++) {
        final lado = 1.9 - 0.11 * k;
        if (k.isEven) {
          m.floor(lado, lado, 0.8);
        } else {
          m.blindfloor(lado, lado, 0.8);
        }
      }
      final coronilla = m.y;
      m.parapet(2.0, 2.0, 0.32);
      m.spire(1.8, 1.8, 1.1);
      // Las aspas, **contra la cara de la torre** y a la altura de la cara: el
      // eje va donde acaba el fuste, no a una altura escrita a mano que deja
      // de ser la buena en cuanto el fuste cambia de pisos.
      //
      // Y lo cerca que van no se elige a ojo: lo manda el orden. Las aspas se
      // dibujan aparte de la fábrica —giran— y para saber si van delante o
      // detrás de la torre hace falta un plano que las separe de ella. El
      // bulto del molino llega hasta 1,2 de fondo, que es lo que mide el
      // zócalo, así que el disco tiene que quedar por fuera de eso o no hay
      // plano: se le mete dentro y las aspas acaban pintadas encima de la
      // torre, que es lo que vigila `sail_test.dart`.
      //
      // El disco cae a 0,16 del centro de la pieza, así que a 1,15 queda en
      // 1,31 y sobran cinco centímetros. Lo que cierra el hueco hasta la
      // pared es el eje, que sale de la torre a buscarlo. Estaba a 1,35 y sin
      // eje: el rotor entero volando medio metro por delante del molino, que
      // de frente no se nota y de costado es lo único que se ve.
      //
      // Y van **adelante** (+z), del lado desde el que se mira el pueblo de
      // entrada: atrás, el molino se veía de espaldas.
      m.sails(4.0, dz: 1.15, at: coronilla - 0.5, front: true);
    },
    rigid: true,
  ),

  Landmark(
    'almazara',
    'Almazara y olivar',
    11,
    1,
    'Oro líquido de olivos centenarios. Un regalo de generaciones que '
        'se sigue cosechando.',
    (m) {
      // Lo que dice «almazara», y nada más (con más quedaba recargada):
      // - la nave, baja y sencilla, encalada;
      // - al costado, al aire, la muela: la pila redonda de piedra con la
      //   rueda de canto, que es lo que más la cuenta;
      // - las dos tinajas del aceite y el cartel;
      // - detrás, el olivar: tres olivos en hilera, bajos, que no tapan.
      // La almazara al aire, sin nave: el olivar, la era empedrada y en el
      // medio la muela de piedra; al costado las tinajas del aceite y,
      // delante, los cestos con la aceituna recién cogida.
      m.olive(1.25, 1.5, dx: -1.4, dz: -1.75);
      m.olive(1.25, 1.5, dx: 0.45, dz: -2.05);
      m.olive(1.25, 1.5, dx: 2.3, dz: -1.55);
      m.olive(1.25, 1.5, dx: 2.75, dz: 0.3);
      m.box(
        PieceKind.plinth,
        2.8,
        2.5,
        0.1,
        dx: 0.2,
        dz: 0.45,
        at: 0,
        ridge: true,
      );
      m.box(
        PieceKind.millstone,
        1.9,
        1.35,
        1.6,
        dx: 0.2,
        dz: 0.45,
        at: 0.1,
        ridge: true,
      );
      for (final z in const [-0.3, 0.45, 1.2]) {
        m.barrel(0.55, 0.8, dx: -1.75, dz: z, motif: Motif.oil);
      }
      m.anchor(1.3, 1.95);
      for (final (x, z) in const [(0.95, 1.95), (1.55, 2.05)]) {
        m.box(
          PieceKind.olivebasket,
          0.42,
          0.42,
          0.34,
          dx: x,
          dz: z,
          at: 0,
          ridge: true,
          fixed: true,
        );
      }
      m.unanchor();
    },
  ),

  Landmark(
    'cerveceria',
    'Cervecería',
    11,
    1,
    'Grano, agua y paciencia hechos celebración. Aquí el día termina en '
        'buena compañía.',
    (m) {
      // Lo que hace que se lea como cervecería y no como una casa grande:
      // - el hastial a la calle: la casa angosta y honda, con el triángulo
      //   del tejado mirando de frente y los pisos de entramado sobresaliendo,
      //   como las tabernas de siempre; de costado era una lámina de tejado;
      // - pocas ventanas, dos por piso: con cuatro iguales era una oficina;
      // - el tonel grande acostado sobre el ala de la cocción, que es la
      //   enseña y se ve de lejos, y el cartel de la jarra, grande;
      // - la mesa con sus bancos y las jarras en la calle: aquí se bebe.
      m.box(PieceKind.stonewall, 1.6, 2.1, 0.95);
      final baja = m.y;
      m.timber(1.75, 2.25, 0.85);
      m.timber(1.9, 2.4, 0.8);
      m.roof(2.15, 2.65, 1.6, along: false);
      m.chimney(0.36, 2.15, dx: 0, dz: -0.7);
      // El cartel, colgado de la esquina bajo el voladizo: de frente no
      // tapa ninguna ventana y de costado se lee entero.
      m.box(
        PieceKind.sign,
        0.12,
        1.0,
        0.6,
        dx: -0.74,
        dz: 1.4,
        at: baja - 0.4,
        ridge: true,
        motif: Motif.jug,
      );
      // El ala de la cocción, pegada a la casa y ciega: es donde se
      // cuece y se guarda, no tiene ventanas. El tejado es un faldón que
      // baja de la pared de la casa hacia el costado (la otra mitad queda
      // dentro de la casa), así es parte del mismo edificio y su faldón
      // mira para el mismo lado que el de la casa: el mismo color.
      m.box(
        PieceKind.cellar,
        1.4,
        1.9,
        1.0,
        dx: 1.5,
        dz: 0.0,
        at: 0,
        ridge: true,
      );
      // El faldón llega siempre hasta arriba del primer piso de madera y no
      // más: en un pueblo de tejados empinados no trepa por la casa. Lo que
      // se empina el sitio se descuenta, así se ve igual que en la Ribera.
      m.roof(
        3.0,
        2.15,
        (baja + 0.85 - 1.0) / m.pitch,
        dx: 0.8,
        dz: 0.0,
        at: 1.0,
        along: false,
      );
      // La enseña: el tonel grande acostado contra el frente del ala.
      m.barrel(1.0, 0.66, dx: 1.55, dz: 0.95 + 0.33, at: 0, lying: true);
      // En la calle, la mesa con las jarras y dos toneles.
      m.box(
        PieceKind.table,
        1.25,
        0.95,
        0.52,
        dx: -0.05,
        dz: 1.85,
        at: 0,
        ridge: true,
      );
      m.barrel(0.5, 0.64, dx: -1.3, dz: 0.55, deep: 1.1);
    },
  ),

  Landmark(
    'mercado',
    'Mercado cubierto',
    9,
    1,
    'Bajo un mismo techo se encuentran el campo, los oficios y la '
        'gente. Un corazón que late cada semana.',
    (m) {
      // Un galpón sin paredes: pilares de piedra, el tejado encima y, debajo,
      // los puestos con la fruta y la verdura. Se ve de lejos que es un
      // mercado porque se ve lo que se vende.
      m.plinth(4.0, 3.0, 0.15);
      final suelo = m.y;
      m.pillars(4.0, 3.0, 2.1);
      final cabeza = m.y;
      void puesto(double dx, double dz, double at) => m.box(
        PieceKind.stall,
        1.2,
        0.55,
        0.66,
        dx: dx,
        dz: dz,
        at: at,
        along: true,
        ridge: true,
        fixed: true,
      );
      puesto(-0.85, -0.25, suelo);
      puesto(0.85, -0.25, suelo);
      // Un solo toldo a lo largo de todo el frente, y debajo los dos puestos,
      // cada uno por su lado.
      m.box(
        PieceKind.awning,
        3.0,
        0.9,
        0.3,
        dz: 1.85,
        at: cabeza - 0.55,
        ridge: true,
        fixed: true,
      );
      puesto(-0.85, 1.95, 0);
      puesto(0.85, 1.95, 0);
      // Al costado, los toneles, en una sola pieza: dos cerrados —el vino o
      // el aceite que también se vende— y uno abierto, lleno de manzanas.
      m.barrel(0.9, 0.64, dx: 2.35, dz: 1.525, deep: 1.75, motif: Motif.fruit);
      // Y el tejado, lo último: así se ve armar todo lo de abajo.
      m.roof(4.5, 3.5, 1.1);
    },
  ),

  Landmark(
    'ceca',
    'Casa de la moneda',
    _cecaCosto,
    1,
    'Monedas con el sello del pueblo, que viajan lejos y llevan su '
        'nombre con orgullo.',
    (m) {
      // Una ceca es un sitio cerrado: tapia alrededor, la casa donde se
      // funde y se acuña —con su chimenea— y la torre del arca en una
      // esquina. Lo que dice «monedas» es el oro: la moneda grande en lo alto
      // de la torre y un cofre abierto en el patio.
      const v = String.fromEnvironment('CECA', defaultValue: 'I1');
      void fijo(
        PieceKind k,
        double w,
        double d,
        double h, {
        double dx = 0,
        double dz = 0,
        double at = 0,
      }) => m.box(k, w, d, h, dx: dx, dz: dz, at: at, ridge: true, fixed: true);
      if (v == 'I1' || v == 'I2' || v == 'I3') {
        const torre = 4.4;
        m.box(
          PieceKind.blindfloor,
          1.2,
          1.2,
          v == 'I2' ? 3.4 : torre,
          dz: -1.2,
          at: 0,
        );
        if (v == 'I1') {
          // Como el reloj de una torre: en la cara de delante, arriba.
          fijo(PieceKind.bigcoin, 0.9, 0.1, 0.9, dz: -0.56, at: torre - 1.05);
          m.box(
            PieceKind.hiproof,
            1.5,
            1.5,
            0.75,
            dz: -1.2,
            ridge: true,
            at: torre,
          );
        } else if (v == 'I2') {
          // En un campanario abierto, donde iría la campana.
          m.box(
            PieceKind.pillars,
            1.2,
            1.2,
            1.3,
            dz: -1.2,
            ridge: true,
            at: 3.4,
          );
          fijo(PieceKind.bigcoin, 0.85, 0.14, 0.85, dz: -1.2, at: 3.5);
          m.box(
            PieceKind.hiproof,
            1.5,
            1.5,
            0.75,
            dz: -1.2,
            ridge: true,
            at: 4.7,
          );
        } else {
          m.box(
            PieceKind.hiproof,
            1.5,
            1.5,
            0.75,
            dz: -1.2,
            ridge: true,
            at: torre,
          );
        }
        m.plinth(2.9, 1.9, 0.3, dz: 0.5);
        m.floor(2.6, 1.6, 1.35, dz: 0.5);
        m.floor(2.55, 1.55, 1.15, dz: 0.5);
        m.roof(2.9, 1.9, 0.75, dz: 0.5);
        m.chimney(0.4, 1.1, dx: -0.95, dz: 0.5);
        if (v == 'I3') {
          // Un medallón en la fachada, entre los dos pisos.
          fijo(PieceKind.bigcoin, 0.8, 0.1, 0.8, dz: 1.33, at: 1.2);
        }
        fijo(PieceKind.coinchest, 0.7, 0.5, 0.5, dx: -0.6, dz: 1.85);
        fijo(PieceKind.coinchest, 0.7, 0.5, 0.5, dx: 0.6, dz: 1.85);
      } else if (v == 'B1') {
        // La torre del arca en el medio, detrás, más alta que el tejado.
        m.box(PieceKind.blindfloor, 1.2, 1.2, 4.1, dz: -1.2, at: 0);
        m.box(
          PieceKind.parapet,
          1.4,
          1.4,
          0.32,
          dz: -1.2,
          ridge: true,
          at: 4.1,
        );
        fijo(PieceKind.bigcoin, 0.95, 0.16, 1.15, dz: -1.2, at: 4.42);
        m.plinth(2.9, 1.9, 0.3, dz: 0.5);
        m.floor(2.6, 1.6, 1.35, dz: 0.5);
        m.floor(2.55, 1.55, 1.15, dz: 0.5);
        m.roof(2.9, 1.9, 0.75, dz: 0.5);
        m.chimney(0.4, 1.1, dx: -0.95, dz: 0.5);
        fijo(PieceKind.coinchest, 0.7, 0.5, 0.5, dx: -0.6, dz: 1.85);
        fijo(PieceKind.coinchest, 0.7, 0.5, 0.5, dx: 0.6, dz: 1.85);
      } else if (v == 'B2') {
        // Sin torre: la moneda grande, sobre su pedestal, delante de la casa.
        m.plinth(2.7, 2.1, 0.3);
        m.floor(2.4, 1.8, 1.35);
        m.floor(2.35, 1.75, 1.15);
        m.roof(2.7, 2.1, 0.75);
        m.chimney(0.4, 1.1, dx: -0.8);
        m.box(PieceKind.plinth, 0.7, 0.5, 0.45, dz: 1.75, at: 0, ridge: true);
        fijo(PieceKind.bigcoin, 1.1, 0.18, 1.35, dz: 1.75, at: 0.45);
        fijo(PieceKind.coinchest, 0.7, 0.5, 0.5, dx: -1.0, dz: 1.75);
        fijo(PieceKind.coinchest, 0.7, 0.5, 0.5, dx: 1.0, dz: 1.75);
      } else {
        // Casa fuerte: abajo ciega, arriba con ventanas, a cuatro aguas; y la
        // torre corta pegada en la esquina.
        m.plinth(2.7, 2.1, 0.3);
        m.blindfloor(2.4, 1.8, 1.35);
        m.floor(2.4, 1.8, 1.15);
        m.box(PieceKind.hiproof, 2.8, 2.2, 0.8, ridge: true);
        m.box(PieceKind.blindfloor, 1.15, 1.15, 3.4, dx: 1.35, dz: -1.0, at: 0);
        m.box(
          PieceKind.parapet,
          1.35,
          1.35,
          0.32,
          dx: 1.35,
          dz: -1.0,
          ridge: true,
          at: 3.4,
        );
        fijo(PieceKind.bigcoin, 0.95, 0.16, 1.15, dx: 1.35, dz: -1.0, at: 3.72);
        fijo(PieceKind.coinchest, 0.7, 0.5, 0.5, dx: -0.6, dz: 1.5);
        fijo(PieceKind.coinchest, 0.7, 0.5, 0.5, dx: 0.6, dz: 1.5);
      }
    },
  ),

  Landmark(
    'tejedores',
    'Gremio de tejedores',
    11,
    1,
    'Hilos que se cruzan para hacer algo más fuerte. Un oficio que se '
        'sostiene entre todos.',
    (m) {
      // El gremio: la casa grande con el soportal donde se vende, y delante
      // los tendederos con las telas teñidas de colores, que es lo que se ve
      // desde lejos. El cartel con las telas, en la esquina.
      m.plinth(2.9, 2.3, 0.34);
      m.floor(2.6, 2.0, 1.25);
      m.floor(2.55, 1.95, 1.1);
      m.arcade(2.5, 1.0, 1.9, rise: true);
      m.roof(2.95, 2.4, 0.9);
      m.dormer(0.7, 0.6, dz: 0.95);
      m.chimney(0.32, 0.95, dx: -0.95);
      m.sign(Motif.cloth, dx: 1.0, front: 1.0, at: 1.4);
      m.cloths(2.2, 1.5, dx: -1.2, dz: 2.1);
      m.cloths(2.2, 1.35, dx: 1.25, dz: 2.25);
      m.field(2.8, 1.0, dz: -2.3);
    },
  ),

  Landmark(
    'hospederia',
    'Hospital de peregrinos',
    16,
    1,
    'Un techo y un plato caliente para el viajero. La hospitalidad '
        'hecha piedra.',
    (m) {
      // El hospital de peregrinos: la casa larga con el soportal donde se
      // espera, el pozo para el que llega con sed y el cartel de la cama.
      m.plinth(3.7, 2.5, 0.34);
      m.floor(3.4, 2.2, 1.3);
      m.floor(3.35, 2.15, 1.1);
      m.roof(3.75, 2.6, 1.0);
      m.arcade(3.3, 1.2, 0.75, dz: 1.6, at: 0);
      m.roof(3.5, 1.05, 0.45, dz: 1.62, at: 1.2);
      m.dormer(0.7, 0.6, dx: -1.15, dz: 0.8);
      m.dormer(0.7, 0.6, dx: 1.15, dz: 0.8);
      m.chimney(0.34, 1.05, dx: -1.3);
      m.sign(Motif.bed, dx: 1.5, front: 1.1, at: 1.55);
      m.box(PieceKind.plinth, 1.0, 1.0, 0.26, dx: -2.8, dz: 1.3, at: 0);
      m.box(
        PieceKind.parapet,
        0.75,
        0.75,
        0.45,
        dx: -2.8,
        dz: 1.3,
        ridge: true,
        at: 0.26,
      );
      m.water(1.2, 1.2, dx: -2.8, dz: -0.2);
      m.tree(1.25, 2.3, dx: 2.8, dz: -1.4);
      m.palisade(3.4, 0.6, dz: -2.2);
      m.stair(1.5, 0.34, 0.7, dz: 2.15);
    },
  ),

  Landmark(
    'botica',
    'Botica',
    12,
    1,
    'Hierbas, saber y cuidado al alcance de todos. Aquí empieza la '
        'curación.',
    (m) {
      // La botica: la casa del boticario con su cartel del almirez, las
      // tinajas de los ungüentos en la puerta y el huerto de hierbas al lado.
      m.plinth(2.3, 1.9, 0.3);
      m.floor(2.0, 1.65, 1.15);
      m.floor(1.95, 1.6, 1.05);
      m.roof(2.35, 2.0, 0.8);
      m.dormer(0.6, 0.55, dz: 0.72);
      m.chimney(0.3, 0.9, dx: -0.6);
      m.sign(Motif.mortar, dx: 0.55, front: 0.825, at: 1.0);
      m.barrel(0.32, 0.42, dx: 0.2, dz: 1.2, motif: Motif.clay);
      m.barrel(0.32, 0.42, dx: 0.6, dz: 1.2, motif: Motif.clay);
      m.field(1.1, 1.0, dx: -1.75, dz: 1.0);
      m.field(1.1, 1.0, dx: -1.75, dz: -0.25);
      m.tree(0.95, 1.7, dx: 1.8, dz: -1.35);
    },
  ),

  Landmark(
    'escuela',
    'Escuela de gramática',
    11,
    1,
    'Donde los niños aprenden a leer el mundo. Cada lección es una '
        'puerta que se abre.',
    (m) {
      m.plinth(3.4, 2.8, 0.34, dz: 0.1);
      m.floor(2.9, 2.0, 1.3);
      m.floor(2.85, 1.95, 1.1);
      m.roof(3.25, 2.4, 0.95);
      m.arcade(2.8, 1.3, 0.7, dz: 1.0, at: 0);
      m.beam(3.0, 0.8, 0.18, dz: 1.0, at: 1.25);
      m.dormer(0.65, 0.6, dx: -0.9, dz: 0.75);
      m.dormer(0.65, 0.6, dx: 0.9, dz: 0.75);
      // El cartel del libro, colgado del soportal: lo que dice que aquí se
      // enseña y no se vive.
      m.sign(Motif.book, dx: 1.25, front: 1.35, at: 1.43);
      m.tree(1.25, 2.3, dx: -2.4, dz: 1.5);
      m.stair(2.8, 0.34, 0.7, dz: 1.45);
    },
  ),

  Landmark(
    'escribania',
    'Escribanía',
    11,
    1,
    'La palabra escrita que guarda los acuerdos y la memoria. Aquí la '
        'confianza tiene su casa.',
    (m) {
      // La escribanía: tres plantas estrechas, la escalera exterior hasta la
      // puerta de arriba, donde se firma, y el cartel de la pluma.
      m.plinth(2.4, 2.0, 0.32);
      m.floor(2.1, 1.7, 1.2);
      m.floor(2.05, 1.65, 1.1);
      m.floor(2.0, 1.6, 1.0);
      m.roof(2.45, 2.05, 0.85);
      m.dormer(0.6, 0.55, dz: 0.78);
      m.chimney(0.3, 0.9, dx: -0.7);
      m.stair(0.9, 1.52, 1.35, dz: 1.55);
      m.box(PieceKind.porch, 0.95, 0.55, 0.5, dz: 1.15, at: 1.52);
      m.sign(Motif.quill, dx: 0.8, front: 0.85, at: 1.25);
      m.tree(1.0, 1.9, dx: -1.95, dz: -1.25);
    },
  ),

  Landmark(
    'capilla',
    'Capilla',
    11,
    1,
    'Un rincón de recogimiento y de paz. Pequeña por fuera, inmensa por '
        'dentro.',
    (m) {
      m.plinth(2.5, 3.4, 0.34);
      m.floor(2.2, 3.1, 1.45);
      m.roof(2.55, 3.45, 1.15, along: false);
      m.box(PieceKind.floor, 1.15, 1.15, 2.9, dz: -2.1, at: 0);
      m.box(
        PieceKind.parapet,
        1.35,
        1.35,
        0.32,
        dz: -2.1,
        ridge: true,
        at: 2.9,
      );
      m.spire(1.2, 1.2, 1.15, dz: -2.1, at: 3.22);
      m.roof(1.8, 1.0, 0.3, dz: 1.6, at: 1.4);
      m.stair(1.5, 0.34, 0.7, dz: 1.85);
      m.tree(1.25, 2.5, dx: 1.95, dz: 1.55);
      m.tree(1.15, 2.2, dx: -1.95, dz: 1.55);
      m.palisade(3.2, 0.55, dx: -1.85, dz: -0.3, along: false);
    },
  ),

  Landmark(
    'campanario',
    'Campanario exento',
    13,
    1,
    'Su voz marca las horas, las fiestas y los encuentros. Todo el '
        'valle la reconoce.',
    (m) {
      m.plinth(2.4, 2.4, 0.42);
      m.shaft(1.8, 4, 0.9);
      // El cuerpo de campanas: dos pisos abiertos, que es lo que hace que una
      // torre sea un campanario y no un torreón.
      m.arcade(1.7, 1.1, 1.7, rise: true);
      m.arcade(1.7, 1.0, 1.7, rise: true);
      m.parapet(2.15, 2.15, 0.34);
      m.spire(1.9, 1.9, 1.6);
      m.stair(1.15, 0.42, 0.85, dz: 1.55);
      m.box(PieceKind.parapet, 2.8, 0.3, 0.5, dz: -2.0, at: 0);
      m.box(PieceKind.parapet, 1.3, 0.42, 0.35, dz: 1.6, at: 0);
      m.tree(1.25, 2.3, dx: 2.1, dz: 1.4);
    },
  ),

  Landmark(
    'claustro',
    'Claustro',
    18,
    1,
    'Cuatro galerías en torno a un jardín sereno. Un lugar hecho para '
        'pensar y estudiar.',
    (m) {
      // Un claustro es un **hueco**: cuatro galerías de arcos mirando a un
      // patio. Antes era una casa con arcos en un lado, que es otra cosa.
      m.arcade(5.0, 1.35, 0.95, dz: -2.2, at: 0);
      m.arcade(5.0, 1.35, 0.95, dz: 2.2, at: 0);
      m.arcade(5.0, 1.35, 0.95, dx: -2.2, along: false, at: 0);
      m.arcade(5.0, 1.35, 0.95, dx: 2.2, along: false, at: 0);
      m.roof(5.3, 1.15, 0.5, dz: 2.2, at: 1.35);
      m.roof(1.15, 5.3, 0.5, dx: -2.2, along: false, at: 1.35);
      m.roof(1.15, 5.3, 0.5, dx: 2.2, along: false, at: 1.35);
      // El dormitorio, sobre la galería del norte. Va encima de **los arcos**
      // y no encima del tejadillo: un tejado sube lo que sube en cada
      // comarca, y lo que se apoye en su punta se queda en el aire en la
      // comarca que construye plano.
      m.box(PieceKind.floor, 5.0, 1.0, 1.15, dz: -2.2, ridge: true, at: 1.35);
      m.roof(5.3, 1.25, 0.55, dz: -2.2, at: 2.5);
      m.field(1.5, 1.5, dx: -0.85, dz: -0.85);
      m.field(1.5, 1.5, dx: 0.85, dz: -0.85);
      m.field(1.5, 1.5, dx: -0.85, dz: 0.85);
      m.field(1.5, 1.5, dx: 0.85, dz: 0.85);
      m.water(1.1, 1.1);
      m.box(PieceKind.plinth, 0.85, 0.85, 0.3, at: 0);
      m.box(PieceKind.parapet, 0.65, 0.65, 0.45, ridge: true, at: 0.3);
      m.tree(1.15, 2.0, dx: -1.5, dz: 1.5);
      m.tree(1.0, 1.7, dx: 1.5, dz: -1.5);
    },
  ),

  Landmark(
    'refectorio',
    'Refectorio',
    13,
    1,
    'La mesa compartida que une a la comunidad. Cada comida es un acto '
        'de hermandad.',
    (m) {
      m.plinth(4.6, 2.4, 0.34);
      m.floor(4.3, 2.1, 1.75);
      m.roof(4.7, 2.5, 1.2);
      // Contrafuertes: la nave es larga y baja, y son ellos los que la hacen
      // leerse como refectorio y no como pajar grande.
      m.box(PieceKind.parapet, 0.34, 0.55, 1.45, dx: -1.55, dz: 1.2, at: 0);
      m.box(PieceKind.parapet, 0.34, 0.55, 1.45, dz: 1.2, at: 0);
      m.box(PieceKind.parapet, 0.34, 0.55, 1.45, dx: 1.55, dz: 1.2, at: 0);
      m.box(PieceKind.parapet, 0.34, 0.55, 1.45, dx: -1.55, dz: -1.2, at: 0);
      m.box(PieceKind.parapet, 0.34, 0.55, 1.45, dz: -1.2, at: 0);
      m.box(PieceKind.parapet, 0.34, 0.55, 1.45, dx: 1.55, dz: -1.2, at: 0);
      m.dormer(0.7, 0.6, dz: 0.8);
      m.chimney(0.34, 1.05, dx: -1.85);
      m.stair(1.5, 0.34, 0.7, dz: 1.6);
      m.tree(1.25, 2.3, dx: 2.9, dz: -1.3);
    },
  ),

  Landmark(
    'bodega',
    'Bodega',
    13,
    1,
    'En la penumbra fresca, el vino madura sin prisa. La paciencia '
        'también se cosecha.',
    (m) {
      // La bodega: media está enterrada —los lomos de tierra con su
      // respiradero— y se entra por las bocas de piedra. Lo que la dice son
      // los toneles en la puerta, el cartel de las uvas y la viña detrás.
      m.dome(1.9, 2.7, 0.95, dx: -1.7, at: 0);
      m.dome(1.9, 2.7, 0.95, dx: 0.4, at: 0);
      m.box(
        PieceKind.chimney,
        0.32,
        0.32,
        0.55,
        dx: -1.7,
        dz: -0.6,
        ridge: true,
        at: 0.7,
      );
      m.box(PieceKind.parapet, 1.25, 1.0, 0.95, dx: -1.7, dz: 1.55, at: 0);
      m.box(PieceKind.parapet, 1.25, 1.0, 0.95, dx: 0.4, dz: 1.55, at: 0);
      m.sign(Motif.grapes, dx: 0.4, front: 2.05, at: 0.45);
      m.outbuilding(1.7, 1.35, 1.0, 0.58, dx: 2.5, dz: -0.4);
      m.barrel(0.5, 0.62, dx: 1.5, dz: 1.75);
      m.barrel(0.5, 0.62, dx: 2.1, dz: 1.75);
      m.barrel(0.5, 0.62, dx: 1.8, dz: 1.75, at: 0.62);
      m.field(3.8, 1.0, dz: -2.5);
      m.palisade(3.8, 0.55, dz: -3.0);
    },
  ),

  Landmark(
    'silos',
    'Silos de grano',
    13,
    1,
    'Grano a salvo para los años que vienen. La tranquilidad de un '
        'pueblo que mira adelante.',
    (m) {
      m.box(PieceKind.plinth, 5.6, 1.9, 0.32, at: 0);
      for (var i = 0; i < 3; i++) {
        final dx = -1.75 + i * 1.75;
        // Ciegos y altos: un silo no tiene ventanas, y con planta de vivienda
        // los tres salían siendo una hilera de casas con el tejado en punta.
        m.box(PieceKind.parapet, 1.3, 1.3, 3.3, dx: dx, at: 0.32);
        m.spire(1.45, 1.45, 1.1, dx: dx, at: 3.62);
      }
      m.stair(1.25, 0.32, 0.72, dz: 1.3);
      m.field(4.2, 1.2, dz: -2.3);
      m.palisade(4.6, 0.6, dz: -2.8);
      m.outbuilding(1.45, 1.2, 0.9, 0.5, dx: 3.1, dz: 1.3);
      m.tree(1.05, 1.9, dx: -3.1, dz: 1.4);
    },
  ),

  Landmark(
    'faro',
    'Faro',
    17,
    1,
    'Una luz encendida cada noche para guiar a los que vuelven. Nadie '
        'navega solo.',
    (m) {
      m.water(5.2, 2.4, dz: 2.4);
      m.water(5.2, 1.4, dz: -2.7);
      m.plinth(3.3, 3.3, 0.5);
      m.plinth(2.7, 2.7, 0.45);
      m.shaft(2.05, 5, 0.95, taper: 0.13);
      final galeria = m.y;
      m.parapet(2.35, 2.35, 0.36);
      m.box(PieceKind.floor, 1.5, 1.5, 0.95, at: m.y);
      m.dome(1.65, 1.65, 0.75, at: m.y + 0.95);
      m.banner(1.15, dx: 0.8, dz: 0.8, at: galeria + 0.36);
      m.box(PieceKind.parapet, 5.2, 0.42, 0.55, dz: 1.9, at: 0);
      m.arcade(2.5, 1.05, 0.65, dz: -2.1, at: 0);
      m.roof(2.7, 0.85, 0.42, dz: -2.1, at: 1.05);
      m.stair(1.3, 0.5, 0.95, dz: 1.4);
    },
  ),

  Landmark(
    'herreriaMayor',
    'Herrería mayor',
    14,
    1,
    'Fuego, hierro y fuerza. De su yunque salen las herramientas que '
        'levantan el pueblo.',
    (m) {
      // La herrería: la nave de las fraguas con sus dos chimeneas gordas y el
      // cobertizo abierto delante, donde se trabaja; el pilón de templar,
      // los toneles del agua y el carbón, y el cartel de la herradura.
      m.plinth(3.2, 2.4, 0.34);
      m.floor(2.9, 2.1, 1.55);
      m.roof(3.3, 2.5, 0.95);
      m.chimney(0.44, 1.5, dx: -0.9);
      m.chimney(0.4, 1.25, dx: 0.9);
      m.arcade(2.8, 1.25, 0.85, dz: 1.55, at: 0);
      m.roof(3.0, 1.05, 0.45, dz: 1.6, at: 1.25);
      m.sign(Motif.horseshoe, dx: 1.2, front: 1.05, at: 0.75);
      m.water(1.35, 1.15, dx: -2.5, dz: 0.6);
      m.barrel(0.5, 0.62, dx: 2.4, dz: -0.6);
      m.barrel(0.5, 0.62, dx: 2.4, dz: 0.1);
      m.box(PieceKind.parapet, 0.7, 0.7, 0.52, dx: 2.4, dz: 1.5, at: 0);
      m.palisade(3.6, 0.6, dz: -2.1);
      m.tree(1.05, 1.9, dx: -2.7, dz: -1.6);
    },
  ),

  Landmark(
    'horca',
    'Campo de la horca',
    11,
    1,
    'El lugar donde se imparte justicia. Las leyes que todos respetan '
        'protegen a todos.',
    (m) {
      m.plinth(2.7, 2.7, 0.36);
      m.plinth(2.1, 2.1, 0.3);
      final alto = m.y;
      m.post(0.3, 2.4, dx: -0.65, at: alto);
      m.post(0.3, 2.4, dx: 0.65, at: alto);
      m.beam(1.7, 0.3, 0.28, at: alto + 2.4);
      m.box(PieceKind.parapet, 0.55, 0.55, 0.32, dz: 0.75, at: alto);
      m.stair(1.05, 0.66, 1.0, dz: 1.55);
      m.palisade(3.0, 0.6, dz: -1.8);
      m.palisade(3.0, 0.6, dx: -1.8, along: false);
      m.field(2.6, 0.9, dz: -2.4);
      m.tree(1.15, 2.1, dx: 2.3, dz: -1.5);
    },
    rigid: true,
  ),

  Landmark(
    'palenque',
    'Palenque de torneos',
    16,
    1,
    'Destreza, valor y fiesta bajo el sol. Las hazañas de hoy serán las '
        'historias de mañana.',
    (m) {
      m.field(5.2, 3.6);
      m.palisade(5.6, 0.85, dz: -1.95);
      m.palisade(5.6, 0.85, dz: 1.95);
      m.palisade(3.9, 0.85, dx: -2.8, along: false);
      m.palisade(3.9, 0.85, dx: 2.8, along: false);
      m.box(PieceKind.plinth, 2.3, 1.05, 0.7, dz: -2.7, at: 0);
      m.arcade(2.3, 0.95, 1.05, dz: -2.7, at: 0.7);
      m.roof(2.6, 1.35, 0.5, dz: -2.7, at: 1.65);
      m.box(PieceKind.plinth, 2.3, 1.05, 0.7, dz: 2.7, at: 0);
      m.arcade(2.3, 0.95, 1.05, dz: 2.7, at: 0.7);
      m.roof(2.6, 1.35, 0.5, dz: 2.7, at: 1.65);
      m.post(0.2, 1.9, dx: -2.8, dz: -1.95, at: 0);
      m.banner(0.95, dx: -2.8, dz: -1.95, at: 1.9);
      m.post(0.2, 1.9, dx: 2.8, dz: 1.95, at: 0);
      m.banner(0.95, dx: 2.8, dz: 1.95, at: 1.9);
      m.tree(1.25, 2.3, dx: 3.3, dz: -2.3);
    },
  ),

  Landmark(
    'huertoMonjes',
    'Huerto de los monjes',
    16,
    1,
    'Cultivado con paciencia y devoción. Cada surco es una oración '
        'hecha trabajo.',
    (m) {
      m.box(PieceKind.parapet, 5.8, 0.3, 0.95, dz: -2.75, at: 0);
      m.box(PieceKind.parapet, 5.8, 0.3, 0.95, dz: 2.75, at: 0);
      m.box(PieceKind.parapet, 0.3, 5.8, 0.95, dx: -2.75, at: 0);
      m.box(PieceKind.parapet, 0.3, 5.8, 0.95, dx: 2.75, at: 0);
      m.field(2.2, 2.2, dx: -1.3, dz: -1.3);
      m.field(2.2, 2.2, dx: 1.3, dz: -1.3);
      m.field(2.2, 2.2, dx: -1.3, dz: 1.3);
      m.field(2.2, 2.2, dx: 1.3, dz: 1.3);
      m.water(5.0, 0.45);
      m.water(0.45, 5.0);
      m.box(PieceKind.plinth, 1.0, 1.0, 0.3, at: 0);
      m.box(PieceKind.parapet, 0.78, 0.78, 0.45, ridge: true, at: 0.3);
      m.tree(1.2, 2.1, dx: -2.0, dz: -2.0);
      m.tree(1.2, 1.9, dx: 2.0, dz: -2.0);
      m.tree(1.2, 2.2, dx: -2.0, dz: 2.0);
      m.tree(1.2, 2.0, dx: 2.0, dz: 2.0);
    },
  ),

  Landmark(
    'vinedo',
    'Viñedo del cabildo',
    15,
    1,
    'Cepas que hunden sus raíces en la historia del pueblo. De ellas '
        'brota la alegría de las fiestas.',
    (m) {
      m.field(5.2, 0.9, dz: -2.2);
      m.field(5.2, 0.9, dz: -1.1);
      m.field(5.2, 0.9);
      m.field(5.2, 0.9, dz: 1.1);
      m.palisade(5.4, 0.7, dz: -2.75);
      m.palisade(5.4, 0.7, dz: 1.7);
      m.plinth(2.4, 1.9, 0.3, dz: 2.6);
      m.floor(2.1, 1.6, 1.25, dz: 2.6);
      m.roof(2.45, 1.95, 0.75, dz: 2.6);
      m.chimney(0.3, 0.9, dx: 0.6, dz: 2.6);
      // Los toneles del vino y el cartel de las uvas.
      m.barrel(0.5, 0.62, dx: -1.6, dz: 2.6);
      m.barrel(0.5, 0.62, dx: -2.25, dz: 2.6);
      m.sign(Motif.grapes, dx: 0.6, front: 3.4, at: 0.7);
      m.water(1.05, 1.05, dx: 2.1, dz: 1.9);
      m.tree(1.05, 1.8, dx: -2.7, dz: -2.6);
    },
  ),

  Landmark(
    'colmenarMayor',
    'Colmenar mayor',
    12,
    1,
    'Una miel tan buena que lleva el nombre del pueblo más allá del '
        'valle.',
    (m) {
      // Dos filas de colmenas de paja.
      for (var i = 0; i < 4; i++) {
        m.hive(0.66, 0.8, dx: -1.9 + i * 1.25, dz: -1.25);
      }
      for (var i = 0; i < 4; i++) {
        m.hive(0.66, 0.8, dx: -1.9 + i * 1.25);
      }
      m.outbuilding(1.7, 1.35, 1.0, 0.58, dz: 2.2);
      m.palisade(4.8, 0.7, dz: -1.95);
      m.tree(1.35, 2.3, dx: -2.7, dz: 0.9);
    },
  ),

  // ------------------------------------------------------------------ tier 2
  // The works a town only attempts once it is sure of itself.
  Landmark(
    'castillo',
    'Castillo',
    51,
    2,
    'Muros firmes que protegen a todo el valle. La seguridad que '
        'permite soñar en grande.',
    (m) {
      // Un castillo de verdad: foso alrededor, muralla con cuatro torres en
      // las esquinas, puerta con su puente, y la torre grande en el patio.
      m.water(11.8, 1.8, dz: -5.0);
      m.water(11.8, 1.8, dz: 5.0);
      m.water(1.8, 8.2, dx: -5.0);
      m.water(1.8, 8.2, dx: 5.0);
      m.box(PieceKind.parapet, 9.0, 0.6, 2.3, dz: -4.2, at: 0);
      m.box(PieceKind.parapet, 9.0, 0.6, 2.3, dz: 4.2, at: 0);
      m.box(PieceKind.parapet, 0.6, 9.0, 2.3, dx: -4.2, at: 0);
      m.box(PieceKind.parapet, 0.6, 9.0, 2.3, dx: 4.2, at: 0);
      m.box(PieceKind.parapet, 8.4, 0.34, 0.42, dz: -4.2, at: 2.3);
      m.box(PieceKind.parapet, 8.4, 0.34, 0.42, dz: 4.2, at: 2.3);
      m.box(PieceKind.parapet, 0.34, 8.4, 0.42, dx: -4.2, at: 2.3);
      m.box(PieceKind.parapet, 0.34, 8.4, 0.42, dx: 4.2, at: 2.3);
      for (final c in const [
        (-4.2, -4.2),
        (4.2, -4.2),
        (-4.2, 4.2),
        (4.2, 4.2),
      ]) {
        m.box(PieceKind.parapet, 1.9, 1.9, 2.4, dx: c.$1, dz: c.$2, at: 0);
        m.box(PieceKind.floor, 1.85, 1.85, 0.9, dx: c.$1, dz: c.$2, at: 2.4);
        m.box(
          PieceKind.parapet,
          2.2,
          2.2,
          0.42,
          dx: c.$1,
          dz: c.$2,
          ridge: true,
          at: 3.2,
        );
        m.spire(2.0, 2.0, 1.3, dx: c.$1, dz: c.$2, at: 3.62);
      }
      m.box(PieceKind.parapet, 3.2, 1.7, 2.9, dz: 4.2, at: 0);
      m.box(PieceKind.parapet, 3.5, 2.0, 0.46, dz: 4.2, ridge: true, at: 2.9);
      m.banner(1.35, dx: -1.05, dz: 4.2, at: 3.36);
      m.banner(1.35, dx: 1.05, dz: 4.2, at: 3.36);
      m.box(PieceKind.plinth, 2.0, 2.6, 0.42, dz: 5.0, at: 0);
      m.stair(1.7, 0.42, 0.95, dz: 5.9);
      m.plinth(4.2, 4.2, 0.55);
      m.floor(3.6, 3.6, 1.6);
      m.floor(3.5, 3.5, 1.5);
      m.floor(3.4, 3.4, 1.4);
      final almenas = m.y;
      m.parapet(4.0, 4.0, 0.55);
      m.box(PieceKind.floor, 1.5, 1.5, 1.3, at: m.y);
      m.spire(1.7, 1.7, 1.5, at: m.y + 1.3);
      m.banner(1.5, dx: 1.35, dz: 1.35, at: almenas + 0.55);
      m.outbuilding(2.3, 1.7, 1.25, 0.62, dx: -2.9, dz: 1.4);
      m.outbuilding(2.0, 1.5, 1.15, 0.58, dx: 2.9, dz: 1.6);
      m.box(PieceKind.plinth, 1.0, 1.0, 0.3, dx: -2.6, dz: -1.2, at: 0);
      m.box(
        PieceKind.parapet,
        0.78,
        0.78,
        0.45,
        dx: -2.6,
        dz: -1.2,
        ridge: true,
        at: 0.3,
      );
      m.field(2.6, 1.8, dx: 2.4, dz: -2.4);
      m.tree(1.25, 2.3, dx: -2.8, dz: -2.8);
      m.tree(1.15, 2.1, dx: 2.8, dz: 2.8);
    },
    scale: 0.65,
  ),

  Landmark(
    'homenaje',
    'Torre del homenaje',
    22,
    2,
    'La torre más alta, donde se juran lealtades. Desde arriba se '
        'contempla todo lo construido.',
    (m) {
      // Un dado de piedra enorme con el talud abajo, y nada más. Lo que la
      // hace impresionante es que no tenga adornos.
      m.box(PieceKind.parapet, 6.4, 0.5, 1.5, dz: -3.0, at: 0);
      m.box(PieceKind.parapet, 6.4, 0.5, 1.5, dz: 3.0, at: 0);
      m.box(PieceKind.parapet, 0.5, 6.4, 1.5, dx: -3.0, at: 0);
      m.box(PieceKind.parapet, 0.5, 6.4, 1.5, dx: 3.0, at: 0);
      m.plinth(5.0, 5.0, 0.9);
      m.plinth(4.4, 4.4, 0.6);
      // La torre, de piedra y ciega abajo; las ventanas, sólo en lo alto.
      // Toda lisa se leía como un cajón con almenas, y con ventanas en todos
      // los pisos, como una casa de vecinos.
      final pie = m.y;
      m.box(PieceKind.parapet, 4.0, 4.0, 1.7, at: pie);
      m.box(PieceKind.parapet, 3.95, 3.95, 1.6, at: pie + 1.7);
      m.box(PieceKind.parapet, 3.9, 3.9, 1.6, at: pie + 3.3);
      // Se apilaban sin subir la hilada, y la planta de las ventanas caía
      // abajo, dentro de las otras: la torre salía achatada.
      m.y = pie + 4.9;
      m.floor(3.85, 3.85, 1.5);
      final remate = m.y;
      m.parapet(4.5, 4.5, 0.62);
      for (final c in const [
        (-1.75, -1.75),
        (1.75, -1.75),
        (-1.75, 1.75),
        (1.75, 1.75),
      ]) {
        m.box(
          PieceKind.parapet,
          0.75,
          0.75,
          0.55,
          dx: c.$1,
          dz: c.$2,
          ridge: true,
          at: remate + 0.62,
        );
      }
      m.banner(1.5, at: remate + 0.62);
      m.box(PieceKind.parapet, 1.5, 1.5, 2.2, dx: 2.4, dz: 2.4, at: 0);
      m.stair(1.5, 1.5, 2.4, dz: 3.4);
      m.water(1.3, 1.3, dx: -2.6, dz: 3.4);
      m.tree(1.3, 2.4, dx: 3.4, dz: -3.2);
      m.tree(1.2, 2.2, dx: -3.4, dz: -3.4);
      m.field(3.0, 1.4, dz: -3.9);
    },
    scale: 0.65,
  ),

  Landmark(
    'puertaVilla',
    'Puerta de la villa',
    21,
    2,
    'Un umbral digno para un pueblo que ya es villa. Cada llegada se '
        'convierte en bienvenida.',
    (m) {
      // Dos torreones **separados**, con el hueco de la puerta entre ellos y
      // el arco cruzándolo: ver el arco de la villa, que es el mismo
      // problema. Un trozo de muralla a cada lado para que se entienda que
      // es una puerta y no dos torres.
      for (final dx in const [-2.6, 2.6]) {
        m.box(PieceKind.plinth, 2.7, 2.7, 0.5, dx: dx, at: 0);
        m.box(PieceKind.parapet, 2.3, 2.3, 3.4, dx: dx, at: 0.5);
        m.box(PieceKind.floor, 2.25, 2.25, 1.3, dx: dx, at: 3.9);
        m.box(PieceKind.parapet, 2.6, 2.6, 0.5, dx: dx, ridge: true, at: 5.2);
        m.spire(2.4, 2.4, 1.6, dx: dx, at: 5.7);
      }
      m.arcade(3.3, 1.5, 2.3, at: 2.4);
      m.box(PieceKind.parapet, 6.2, 2.4, 0.6, ridge: true, at: 3.9);
      m.box(PieceKind.parapet, 2.6, 0.32, 0.45, dz: 1.0, at: 4.5);
      m.banner(1.4, dx: -0.85, dz: 0.95, at: 4.5);
      m.banner(1.4, dx: 0.85, dz: 0.95, at: 4.5);
      m.box(PieceKind.parapet, 2.4, 0.6, 2.2, dx: -5.0, at: 0);
      m.box(PieceKind.parapet, 2.4, 0.6, 2.2, dx: 5.0, at: 0);
      m.box(PieceKind.parapet, 2.2, 0.34, 0.42, dx: -5.0, at: 2.2);
      m.box(PieceKind.parapet, 2.2, 0.34, 0.42, dx: 5.0, at: 2.2);
      m.box(PieceKind.plinth, 3.2, 2.8, 0.22, dz: 2.6, at: 0);
      m.tree(1.3, 2.4, dx: -5.2, dz: 2.4);
    },
    scale: 0.65,
  ),

  Landmark(
    'muralla',
    'Lienzo de muralla',
    22,
    2,
    'Piedra sobre piedra, un abrazo que rodea al pueblo. Juntos y a '
        'salvo.',
    (m) {
      // Un lienzo largo con tres torres, el adarve por arriba y el foso
      // delante. Se lee de un vistazo por lo largo que es.
      m.box(PieceKind.parapet, 11.0, 0.9, 2.6, at: 0);
      m.box(PieceKind.parapet, 10.6, 0.34, 0.5, dz: -0.28, at: 2.6);
      m.box(PieceKind.parapet, 10.6, 0.34, 0.5, dz: 0.28, at: 2.6);
      for (final dx in const [-4.2, 0.0, 4.2]) {
        m.box(PieceKind.parapet, 1.9, 1.9, 3.4, dx: dx, at: 0);
        m.box(PieceKind.parapet, 2.2, 2.2, 0.45, dx: dx, ridge: true, at: 3.4);
        m.spire(2.0, 2.0, 1.2, dx: dx, at: 3.85);
      }
      m.water(11.4, 1.8, dz: -2.2);
      m.box(PieceKind.plinth, 2.2, 2.0, 0.3, dz: -2.2, at: 0);
      m.stair(1.6, 2.6, 2.4, dz: 2.4);
      m.banner(1.4, dx: -4.2, dz: 0.6, at: 3.85);
      m.banner(1.4, dx: 4.2, dz: 0.6, at: 3.85);
      m.box(PieceKind.parapet, 2.6, 0.5, 1.1, dx: -5.0, dz: 1.2, at: 0);
      m.box(PieceKind.parapet, 2.6, 0.5, 1.1, dx: 5.0, dz: 1.2, at: 0);
      m.tree(1.3, 2.4, dx: -5.6, dz: 2.6);
      m.tree(1.2, 2.2, dx: 5.6, dz: 2.6);
      m.field(4.0, 1.4, dz: 3.0);
    },
    scale: 0.65,
  ),

  Landmark(
    'alcazar',
    'Alcázar',
    32,
    2,
    'Fortaleza y palacio a la vez. La grandeza del pueblo, visible '
        'desde lejos.',
    (m) {
      m.box(PieceKind.parapet, 10.4, 0.55, 2.0, dz: -4.6, at: 0);
      m.box(PieceKind.parapet, 0.55, 9.8, 2.0, dx: -4.6, at: 0);
      m.box(PieceKind.parapet, 0.55, 9.8, 2.0, dx: 4.6, at: 0);
      m.box(PieceKind.parapet, 10.0, 0.32, 0.4, dz: -4.6, at: 2.0);
      for (final c in const [(-4.6, -4.6), (4.6, -4.6)]) {
        m.box(PieceKind.floor, 2.0, 2.0, 3.4, dx: c.$1, dz: c.$2, at: 0);
        m.box(
          PieceKind.parapet,
          2.3,
          2.3,
          0.45,
          dx: c.$1,
          dz: c.$2,
          ridge: true,
          at: 3.4,
        );
        m.spire(2.1, 2.1, 1.4, dx: c.$1, dz: c.$2, at: 3.85);
      }
      m.plinth(8.4, 4.4, 0.5, dz: 2.2);
      m.floor(7.8, 4.0, 1.8, dz: 2.2);
      m.floor(7.7, 3.9, 1.6, dz: 2.2);
      m.parapet(8.2, 4.3, 0.5, dz: 2.2);
      m.roof(8.0, 4.2, 1.1, dz: 2.2);
      m.arcade(7.4, 1.7, 0.9, dz: 0.55, at: 0.5);
      m.arcade(7.4, 1.5, 0.9, dz: 0.55, at: 2.3);
      m.box(PieceKind.floor, 2.4, 2.4, 5.2, dx: -3.2, dz: 2.2, at: 0);
      m.box(
        PieceKind.parapet,
        2.7,
        2.7,
        0.5,
        dx: -3.2,
        dz: 2.2,
        ridge: true,
        at: 5.2,
      );
      m.spire(2.5, 2.5, 1.8, dx: -3.2, dz: 2.2, at: 5.7);
      m.banner(1.5, dx: -3.2, dz: 2.2, at: 5.7);
      m.water(3.4, 3.4, dz: -2.0);
      m.field(2.0, 2.0, dx: -2.8, dz: -2.0);
      m.field(2.0, 2.0, dx: 2.8, dz: -2.0);
      m.box(PieceKind.plinth, 1.0, 1.0, 0.3, dz: -2.0, at: 0);
      m.box(PieceKind.parapet, 0.8, 0.8, 0.45, dz: -2.0, ridge: true, at: 0.3);
      m.stair(2.4, 0.5, 1.0, dz: -0.4);
      m.tree(1.3, 2.4, dx: -3.4, dz: -3.4);
      m.tree(1.3, 2.2, dx: 3.4, dz: -3.4);
      m.tree(1.2, 2.0, dx: 3.6, dz: 0.2);
      m.outbuilding(2.2, 1.6, 1.2, 0.6, dx: 3.2, dz: -3.6);
    },
    scale: 0.65,
  ),

  Landmark(
    'palacio',
    'Palacio del señor',
    23,
    2,
    'Salones que reciben a embajadores y viajeros. El pueblo muestra al '
        'mundo lo mejor de sí.',
    (m) {
      // En U: cuerpo al fondo y dos alas abriéndose, con el patio de honor
      // en medio. La silueta no se parece a ninguna otra del catálogo.
      m.box(PieceKind.plinth, 9.0, 2.6, 0.45, dz: -2.8, at: 0);
      m.box(PieceKind.floor, 8.4, 2.2, 1.9, dz: -2.8, at: 0.45);
      m.box(PieceKind.floor, 8.3, 2.1, 1.7, dz: -2.8, at: 2.35);
      m.roof(8.8, 2.7, 1.2, dz: -2.8, at: 4.05);
      m.box(PieceKind.plinth, 2.6, 4.4, 0.45, dx: -3.2, dz: 0.6, at: 0);
      m.box(PieceKind.floor, 2.2, 4.0, 1.9, dx: -3.2, dz: 0.6, at: 0.45);
      m.roof(2.7, 4.5, 1.0, dx: -3.2, dz: 0.6, along: false, at: 2.35);
      m.box(PieceKind.plinth, 2.6, 4.4, 0.45, dx: 3.2, dz: 0.6, at: 0);
      m.box(PieceKind.floor, 2.2, 4.0, 1.9, dx: 3.2, dz: 0.6, at: 0.45);
      m.roof(2.7, 4.5, 1.0, dx: 3.2, dz: 0.6, along: false, at: 2.35);
      m.arcade(4.0, 1.9, 0.8, dz: -1.5, at: 0.45);
      m.box(PieceKind.floor, 2.8, 2.8, 4.6, dz: -2.8, at: 0);
      m.box(PieceKind.parapet, 3.1, 3.1, 0.5, ridge: true, dz: -2.8, at: 4.6);
      m.spire(2.9, 2.9, 2.0, dz: -2.8, at: 5.1);
      m.banner(1.4, dx: -1.0, dz: -2.8, at: 5.1);
      m.banner(1.4, dx: 1.0, dz: -2.8, at: 5.1);
      m.water(2.2, 2.2, dz: 0.8);
      m.field(1.8, 1.8, dx: -1.6, dz: 2.4);
      m.field(1.8, 1.8, dx: 1.6, dz: 2.4);
      m.box(PieceKind.parapet, 6.6, 0.4, 0.75, dz: 3.6, at: 0);
      m.stair(2.6, 0.45, 1.0, dz: -0.6);
      m.tree(1.3, 2.4, dx: -3.4, dz: 3.2);
      m.tree(1.3, 2.3, dx: 3.4, dz: 3.2);
    },
    scale: 0.65,
  ),

  Landmark(
    'concejo',
    'Casa comunal',
    20,
    2,
    'Donde se escuchan las voces del pueblo y se decide en común. El '
        'gobierno de todos hecho casa.',
    (m) {
      // Lo que hace a un ayuntamiento: soportal abierto abajo, balcón corrido
      // arriba y el campanario del reloj encima.
      m.box(PieceKind.plinth, 6.6, 4.2, 0.4, at: 0);
      m.arcade(6.2, 1.9, 3.8, rise: true, at: 0.4);
      m.box(PieceKind.floor, 6.2, 3.8, 1.8, at: 2.3);
      m.box(PieceKind.parapet, 6.6, 0.34, 0.45, dz: 1.82, at: 2.4);
      m.box(PieceKind.parapet, 6.7, 4.3, 0.42, ridge: true, at: 4.1);
      m.roof(6.8, 4.4, 1.3, at: 4.52);
      m.dormer(0.9, 0.7, dz: 1.2);
      m.dormer(0.9, 0.7, dz: -1.2);
      // La torre del reloj, **desde el suelo y a un costado**. Encajada
      // encima del tejado del salón era una torre apoyada en unas tejas: el
      // tejado sube lo que sube en cada comarca y la torre se quedaba
      // flotando por encima del caballete en media docena de ellas.
      m.box(PieceKind.floor, 2.1, 2.1, 6.2, dx: 4.0, at: 0);
      m.arcade(1.8, 1.4, 1.8, dx: 4.0, at: 6.2);
      m.box(PieceKind.parapet, 2.4, 2.4, 0.42, dx: 4.0, ridge: true, at: 7.6);
      m.spire(2.2, 2.2, 1.7, dx: 4.0, at: 8.02);
      m.banner(1.4, dx: -2.6, dz: 1.9, at: 2.85);
      m.banner(1.4, dx: 2.6, dz: 1.9, at: 2.85);
      m.stair(2.4, 0.4, 0.9, dz: 2.5);
      m.box(PieceKind.parapet, 1.3, 0.45, 0.35, dx: -3.6, dz: 1.4, at: 0);
      m.box(PieceKind.parapet, 1.3, 0.45, 0.35, dx: -3.6, dz: -1.4, at: 0);
      m.tree(1.3, 2.4, dx: -4.6, dz: -1.4);
      m.tree(1.2, 2.2, dx: 4.4, dz: 2.6);
      m.box(PieceKind.plinth, 5.0, 1.6, 0.22, dz: 3.2, at: 0);
    },
    scale: 0.65,
  ),

  Landmark(
    'lonja',
    'Lonja de mercaderes',
    20,
    2,
    'Comercio honrado bajo arcos elegantes. Aquí la palabra dada vale '
        'más que el oro.',
    (m) {
      // Una sola sala enorme, alta y sin pisos, sobre una lonja de arcos. Lo
      // que impresiona de una lonja es el vacío de dentro.
      m.box(PieceKind.plinth, 8.2, 5.2, 0.5, at: 0);
      m.box(PieceKind.floor, 7.6, 4.6, 3.6, at: 0.5);
      m.box(PieceKind.parapet, 7.9, 4.9, 0.55, ridge: true, at: 4.1);
      m.roof(8.0, 5.0, 1.2, at: 4.65);
      m.arcade(7.2, 2.4, 1.0, dz: 2.3, at: 0.5);
      m.arcade(7.2, 2.4, 1.0, dz: -2.3, at: 0.5);
      m.arcade(4.2, 2.4, 1.0, dx: -3.3, along: false, at: 0.5);
      m.arcade(4.2, 2.4, 1.0, dx: 3.3, along: false, at: 0.5);
      for (final c in const [
        (-3.8, -2.6),
        (3.8, -2.6),
        (-3.8, 2.6),
        (3.8, 2.6),
      ]) {
        m.box(
          PieceKind.parapet,
          0.75,
          0.75,
          0.7,
          dx: c.$1,
          dz: c.$2,
          ridge: true,
          at: 4.65,
        );
      }
      m.banner(1.4, dx: -3.8, dz: 2.6, at: 5.35);
      m.banner(1.4, dx: 3.8, dz: 2.6, at: 5.35);
      m.stair(3.0, 0.5, 1.0, dz: 3.3);
      m.box(PieceKind.parapet, 1.4, 0.5, 0.36, dx: -4.6, dz: 1.6, at: 0);
      m.box(PieceKind.parapet, 1.4, 0.5, 0.36, dx: 4.6, dz: 1.6, at: 0);
      m.tree(1.3, 2.4, dx: -4.8, dz: -1.8);
      m.tree(1.2, 2.2, dx: 4.8, dz: -1.8);
      m.box(PieceKind.plinth, 5.4, 1.5, 0.22, dz: 4.0, at: 0);
    },
    scale: 0.65,
  ),

  Landmark(
    'iglesia',
    'Iglesia',
    20,
    2,
    'El lugar donde el pueblo se reúne en los momentos más importantes '
        'de la vida.',
    (m) {
      // Nave larga, crucero cruzado y torre a los pies: la planta de cruz es
      // lo que la distingue de la capilla, que es una caja con campanario.
      m.box(PieceKind.plinth, 4.0, 9.0, 0.45, at: 0);
      m.box(PieceKind.floor, 3.5, 8.4, 2.6, at: 0.45);
      m.roof(3.9, 8.8, 1.5, along: false, at: 3.05);
      m.box(PieceKind.plinth, 7.4, 3.2, 0.45, dz: -1.6, at: 0);
      m.box(PieceKind.floor, 6.9, 2.8, 2.6, dz: -1.6, at: 0.45);
      m.roof(7.3, 3.2, 1.3, dz: -1.6, at: 3.05);
      m.box(PieceKind.floor, 2.6, 2.6, 5.6, dz: 4.0, at: 0);
      m.arcade(2.2, 1.4, 2.2, dz: 4.0, at: 5.6);
      m.box(PieceKind.parapet, 2.9, 2.9, 0.5, dz: 4.0, ridge: true, at: 7.0);
      m.spire(2.7, 2.7, 2.4, dz: 4.0, at: 7.5);
      // El cimborrio arranca de **los muros** del crucero y no de su tejado:
      // un tejado sube lo que sube en cada comarca, y lo que se apoye en su
      // punta se queda en el aire donde se construye plano.
      m.box(PieceKind.floor, 2.5, 2.5, 1.3, dz: -1.6, at: 3.05);
      m.dome(2.7, 2.7, 1.5, dz: -1.6, at: 4.35);
      m.box(PieceKind.parapet, 0.42, 0.5, 1.3, dx: -1.95, dz: 1.2, at: 0.45);
      m.box(PieceKind.parapet, 0.42, 0.5, 1.3, dx: 1.95, dz: 1.2, at: 0.45);
      m.stair(2.2, 0.45, 0.9, dz: 5.8);
      m.box(PieceKind.parapet, 4.6, 0.4, 0.8, dx: -3.4, dz: 2.6, at: 0);
      m.tree(1.3, 2.6, dx: 3.4, dz: 3.4);
      m.tree(1.3, 2.4, dx: -3.6, dz: 4.4);
      m.tree(1.2, 2.2, dx: 3.6, dz: -3.6);
      m.field(3.0, 1.4, dx: -3.2, dz: -3.4);
    },
    scale: 0.65,
  ),

  Landmark(
    'catedral',
    'Catedral',
    32,
    2,
    'La fe y el esfuerzo de generaciones, hechos piedra y luz hacia el '
        'cielo.',
    (m) {
      // Lo mismo que la iglesia, llevado al límite: nave más alta, dos torres
      // a los pies, cimborrio sobre el crucero y contrafuertes a los lados.
      m.box(PieceKind.plinth, 5.0, 10.4, 0.5, at: 0);
      m.box(PieceKind.floor, 4.4, 9.8, 4.2, at: 0.5);
      m.box(PieceKind.parapet, 4.7, 10.1, 0.5, ridge: true, at: 4.7);
      m.roof(4.6, 10.0, 1.8, along: false, at: 5.2);
      m.box(PieceKind.plinth, 9.6, 4.0, 0.5, dz: -1.8, at: 0);
      m.box(PieceKind.floor, 9.0, 3.5, 4.2, dz: -1.8, at: 0.5);
      m.roof(9.4, 3.9, 1.5, dz: -1.8, at: 4.7);
      m.box(PieceKind.floor, 3.2, 3.2, 5.4, dz: -1.8, at: 4.7);
      m.dome(3.4, 3.4, 2.2, dz: -1.8, at: 10.1);
      for (final dx in const [-1.7, 1.7]) {
        m.box(PieceKind.floor, 2.4, 2.4, 6.6, dx: dx, dz: 4.6, at: 0);
        m.arcade(2.0, 1.5, 2.0, dx: dx, dz: 4.6, at: 6.6);
        m.box(
          PieceKind.parapet,
          2.7,
          2.7,
          0.5,
          dx: dx,
          dz: 4.6,
          ridge: true,
          at: 8.1,
        );
        m.spire(2.5, 2.5, 2.6, dx: dx, dz: 4.6, at: 8.6);
      }
      for (final dz in const [-4.6, -3.0, 1.0, 2.6]) {
        m.box(PieceKind.parapet, 0.45, 0.6, 3.4, dx: -2.4, dz: dz, at: 0.5);
        m.box(PieceKind.parapet, 0.45, 0.6, 3.4, dx: 2.4, dz: dz, at: 0.5);
      }
      m.box(PieceKind.parapet, 3.0, 0.8, 0.6, dz: 5.6, ridge: true, at: 2.4);
      m.stair(3.0, 0.5, 0.9, dz: 5.95);
      m.box(PieceKind.parapet, 0.6, 0.6, 1.4, dz: -5.0, at: 4.7);
      m.banner(1.4, dx: -1.7, dz: 5.5, at: 8.6);
      m.banner(1.4, dx: 1.7, dz: 5.5, at: 8.6);
      m.tree(1.3, 2.6, dx: -4.4, dz: 4.4);
      m.tree(1.3, 2.4, dx: 4.4, dz: 4.4);
    },
    scale: 0.65,
  ),

  Landmark(
    'monasterio',
    'Monasterio',
    26,
    2,
    'Una vida dedicada al silencio, al estudio y al trabajo. Un faro de '
        'saber y serenidad.',
    (m) {
      // Un recinto: tapia, iglesia a un lado, claustro al otro y la huerta al
      // fondo. Es el único hito que es **varios edificios**.
      m.box(PieceKind.parapet, 12.0, 0.4, 1.1, dz: -5.4, at: 0);
      m.box(PieceKind.parapet, 12.0, 0.4, 1.1, dz: 5.4, at: 0);
      m.box(PieceKind.parapet, 0.4, 11.2, 1.1, dx: -5.8, at: 0);
      m.box(PieceKind.parapet, 0.4, 11.2, 1.1, dx: 5.8, at: 0);
      m.box(PieceKind.plinth, 3.4, 7.6, 0.4, dx: -3.6, dz: -1.0, at: 0);
      m.box(PieceKind.floor, 3.0, 7.0, 2.8, dx: -3.6, dz: -1.0, at: 0.4);
      m.roof(3.4, 7.4, 1.4, dx: -3.6, dz: -1.0, along: false, at: 3.2);
      m.box(PieceKind.floor, 2.2, 2.2, 5.4, dx: -3.6, dz: 2.4, at: 0);
      m.box(
        PieceKind.parapet,
        2.5,
        2.5,
        0.45,
        dx: -3.6,
        dz: 2.4,
        ridge: true,
        at: 5.4,
      );
      m.spire(2.3, 2.3, 2.0, dx: -3.6, dz: 2.4, at: 5.85);
      m.arcade(4.6, 1.5, 0.9, dx: 1.8, dz: -2.6, at: 0);
      m.arcade(4.6, 1.5, 0.9, dx: 1.8, dz: 1.8, at: 0);
      m.arcade(4.4, 1.5, 0.9, dx: -0.4, dz: -0.4, along: false, at: 0);
      m.arcade(4.4, 1.5, 0.9, dx: 4.0, dz: -0.4, along: false, at: 0);
      m.roof(4.9, 1.1, 0.5, dx: 1.8, dz: -2.6, at: 1.5);
      m.roof(4.9, 1.1, 0.5, dx: 1.8, dz: 1.8, at: 1.5);
      m.roof(1.1, 4.7, 0.5, dx: -0.4, dz: -0.4, along: false, at: 1.5);
      m.roof(1.1, 4.7, 0.5, dx: 4.0, dz: -0.4, along: false, at: 1.5);
      m.water(1.0, 1.0, dx: 1.8, dz: -0.4);
      m.box(PieceKind.plinth, 0.9, 0.9, 0.3, dx: 1.8, dz: -0.4, at: 0);
      m.field(3.0, 1.6, dx: 1.4, dz: 3.8);
      m.field(3.0, 1.6, dx: 4.4, dz: 3.8);
      m.field(3.0, 1.6, dx: 1.4, dz: -4.4);
      m.tree(1.3, 2.4, dx: 4.6, dz: -4.4);
      m.tree(1.2, 2.2, dx: -5.0, dz: 4.4);
      m.stair(1.8, 0.4, 0.8, dz: -6.0);
    },
    scale: 0.65,
  ),

  Landmark(
    'abadia',
    'Abadía',
    23,
    2,
    'Oración, trabajo y generosidad. En los tiempos difíciles, sus '
        'puertas siempre están abiertas.',
    (m) {
      m.box(PieceKind.plinth, 4.6, 9.4, 0.45, dx: -2.4, at: 0);
      m.box(PieceKind.floor, 4.0, 8.8, 3.4, dx: -2.4, at: 0.45);
      m.box(PieceKind.parapet, 4.3, 9.1, 0.45, dx: -2.4, ridge: true, at: 3.85);
      m.roof(4.2, 9.0, 1.6, dx: -2.4, along: false, at: 4.3);
      m.box(PieceKind.floor, 2.6, 2.6, 6.2, dx: -2.4, dz: 3.6, at: 0);
      m.box(
        PieceKind.parapet,
        2.9,
        2.9,
        0.45,
        dx: -2.4,
        dz: 3.6,
        ridge: true,
        at: 6.2,
      );
      m.spire(2.7, 2.7, 2.4, dx: -2.4, dz: 3.6, at: 6.65);
      for (final dz in const [-3.4, -1.2, 1.0]) {
        m.box(PieceKind.parapet, 0.45, 0.7, 2.8, dx: -4.5, dz: dz, at: 0.45);
        m.box(PieceKind.parapet, 0.45, 0.7, 2.8, dx: -0.3, dz: dz, at: 0.45);
      }
      m.box(PieceKind.plinth, 5.0, 6.4, 0.4, dx: 3.2, dz: -1.0, at: 0);
      m.box(PieceKind.floor, 4.5, 5.8, 2.6, dx: 3.2, dz: -1.0, at: 0.4);
      m.roof(4.9, 6.2, 1.8, dx: 3.2, dz: -1.0, along: false, at: 3.0);
      m.dome(1.8, 2.4, 0.9, dx: 3.4, dz: 3.6, at: 0);
      m.box(
        PieceKind.chimney,
        0.32,
        0.32,
        0.5,
        dx: 3.4,
        dz: 3.2,
        ridge: true,
        at: 0.7,
      );
      m.field(4.0, 1.6, dz: -5.4);
      m.palisade(5.4, 0.7, dz: -6.2);
      m.tree(1.3, 2.5, dx: 5.4, dz: 4.2);
      m.tree(1.2, 2.2, dx: -5.4, dz: 5.2);
      m.stair(2.0, 0.45, 0.85, dz: 5.4);
    },
    scale: 0.65,
  ),

  Landmark(
    'colegiata',
    'Colegiata',
    21,
    2,
    'Una iglesia majestuosa que refleja la ambición y el orgullo de su '
        'gente.',
    (m) {
      // Iglesia con claustrillo pegado: dos cosas distintas cosidas, que es
      // exactamente lo que es una colegiata.
      m.box(PieceKind.plinth, 4.2, 7.6, 0.45, dx: -1.6, at: 0);
      m.box(PieceKind.floor, 3.7, 7.0, 3.0, dx: -1.6, at: 0.45);
      m.roof(4.1, 7.4, 1.5, dx: -1.6, along: false, at: 3.45);
      m.box(PieceKind.floor, 2.4, 2.4, 6.0, dx: -1.6, dz: 3.2, at: 0);
      m.arcade(2.0, 1.3, 2.0, dx: -1.6, dz: 3.2, at: 6.0);
      m.box(
        PieceKind.parapet,
        2.7,
        2.7,
        0.45,
        dx: -1.6,
        dz: 3.2,
        ridge: true,
        at: 7.3,
      );
      m.spire(2.5, 2.5, 2.2, dx: -1.6, dz: 3.2, at: 7.75);
      m.arcade(4.0, 1.5, 0.9, dx: 2.6, dz: -2.4, at: 0);
      m.arcade(4.0, 1.5, 0.9, dx: 2.6, dz: 1.6, at: 0);
      m.arcade(4.0, 1.5, 0.9, dx: 0.9, along: false, dz: -0.4, at: 0);
      m.arcade(4.0, 1.5, 0.9, dx: 4.3, along: false, dz: -0.4, at: 0);
      m.roof(4.3, 1.1, 0.5, dx: 2.6, dz: -2.4, at: 1.5);
      m.roof(4.3, 1.1, 0.5, dx: 2.6, dz: 1.6, at: 1.5);
      m.roof(1.1, 4.3, 0.5, dx: 0.9, dz: -0.4, along: false, at: 1.5);
      m.roof(1.1, 4.3, 0.5, dx: 4.3, dz: -0.4, along: false, at: 1.5);
      m.field(1.6, 1.6, dx: 2.6, dz: -0.4);
      m.water(0.9, 0.9, dx: 2.6, dz: -0.4);
      m.box(PieceKind.parapet, 0.55, 0.55, 1.3, dx: -1.6, dz: -3.4, at: 3.45);
      m.stair(2.0, 0.45, 0.85, dz: 4.9);
      m.tree(1.3, 2.5, dx: -3.8, dz: -3.0);
      m.tree(1.2, 2.2, dx: 4.6, dz: 3.0);
    },
    scale: 0.65,
  ),

  Landmark(
    'sinagoga',
    'Sinagoga',
    21,
    2,
    'Una casa de oración y de estudio con raíces antiguas. Parte '
        'esencial del alma del pueblo.',
    (m) {
      m.box(PieceKind.plinth, 6.4, 5.4, 0.5, dz: -1.4, at: 0);
      m.box(PieceKind.floor, 5.8, 4.8, 3.6, dz: -1.4, at: 0.5);
      m.box(PieceKind.parapet, 6.1, 5.1, 0.5, dz: -1.4, ridge: true, at: 4.1);
      m.dome(4.6, 4.0, 1.9, dz: -1.4, at: 4.6);
      for (final dx in const [-2.9, 2.9]) {
        m.box(PieceKind.parapet, 0.7, 0.7, 0.9, dx: dx, dz: -3.6, at: 4.6);
        m.box(PieceKind.parapet, 0.7, 0.7, 0.9, dx: dx, dz: 0.8, at: 4.6);
      }
      m.arcade(4.4, 2.2, 0.8, dz: 1.4, at: 0.5);
      m.box(PieceKind.parapet, 4.8, 1.0, 0.5, dz: 1.4, ridge: true, at: 2.7);
      m.box(PieceKind.parapet, 6.2, 0.4, 1.0, dz: 4.6, at: 0);
      m.box(PieceKind.parapet, 0.4, 3.4, 1.0, dx: -3.0, dz: 3.0, at: 0);
      m.box(PieceKind.parapet, 0.4, 3.4, 1.0, dx: 3.0, dz: 3.0, at: 0);
      m.water(1.4, 1.4, dz: 3.0);
      m.box(PieceKind.plinth, 1.1, 1.1, 0.3, dz: 3.0, at: 0);
      m.box(PieceKind.parapet, 0.85, 0.85, 0.5, dz: 3.0, ridge: true, at: 0.3);
      m.field(1.6, 1.6, dx: -2.0, dz: 3.2);
      m.field(1.6, 1.6, dx: 2.0, dz: 3.2);
      m.stair(2.2, 0.5, 0.9, dz: 2.1);
      m.tree(1.3, 2.4, dx: -3.6, dz: 4.6);
      m.tree(1.2, 2.2, dx: 3.6, dz: 4.6);
    },
    scale: 0.65,
  ),

  Landmark(
    'mezquita',
    'Mezquita',
    20,
    2,
    'Patios serenos y arcos sin fin. La llamada a la oración marca el '
        'ritmo del barrio.',
    (m) {
      // Una mezquita es un **bosque de columnas**: la sala es toda arcada,
      // sin pisos, y el alminar sale del patio.
      m.box(PieceKind.plinth, 8.0, 6.0, 0.45, dz: -1.6, at: 0);
      for (final dz in const [-3.6, -2.2, -0.8, 0.6]) {
        m.arcade(7.4, 2.8, 1.1, dz: dz, at: 0.45);
      }
      m.box(PieceKind.parapet, 8.0, 6.0, 0.5, dz: -1.6, ridge: true, at: 3.25);
      m.roof(8.2, 6.2, 1.1, dz: -1.6, at: 3.75);
      m.dome(2.6, 2.6, 1.5, dz: -3.2, at: 3.75);
      m.box(PieceKind.floor, 2.0, 2.0, 6.4, dx: -3.2, dz: 3.4, at: 0);
      m.arcade(1.7, 1.2, 1.7, dx: -3.2, dz: 3.4, at: 6.4);
      m.box(
        PieceKind.parapet,
        2.3,
        2.3,
        0.4,
        dx: -3.2,
        dz: 3.4,
        ridge: true,
        at: 7.6,
      );
      m.spire(2.1, 2.1, 1.6, dx: -3.2, dz: 3.4, at: 8.0);
      m.box(PieceKind.parapet, 8.0, 0.4, 1.2, dz: 5.4, at: 0);
      m.box(PieceKind.parapet, 0.4, 4.2, 1.2, dx: 3.8, dz: 3.4, at: 0);
      m.water(2.0, 1.2, dz: 3.4);
      m.tree(1.2, 2.0, dx: 1.6, dz: 2.6);
      m.tree(1.2, 2.1, dx: 1.6, dz: 4.2);
      m.tree(1.2, 2.0, dx: -0.2, dz: 2.6);
      m.tree(1.2, 2.1, dx: -0.2, dz: 4.2);
      m.stair(2.0, 0.45, 0.85, dz: 5.9);
    },
    scale: 0.65,
  ),

  Landmark(
    'baptisterio',
    'Baptisterio',
    17,
    2,
    'Aquí cada nueva vida recibe su nombre y su lugar en la comunidad.',
    (m) {
      // Un octógono exento: tres cuerpos que se van estrechando y la linterna
      // encima. Pequeño de planta y alto, que es lo contrario que la lonja.
      m.box(PieceKind.plinth, 5.6, 5.6, 0.5, at: 0);
      m.box(PieceKind.plinth, 4.8, 4.8, 0.45, at: 0.5);
      m.box(PieceKind.floor, 4.0, 4.0, 2.4, at: 0.95);
      m.arcade(3.6, 1.4, 3.6, at: 3.35);
      m.box(PieceKind.parapet, 4.3, 4.3, 0.5, ridge: true, at: 4.75);
      m.dome(3.9, 3.9, 2.0, at: 5.25);
      m.box(PieceKind.floor, 1.2, 1.2, 0.9, at: 6.55);
      m.spire(1.4, 1.4, 1.0, at: 7.45);
      m.box(PieceKind.parapet, 2.8, 1.0, 0.5, dz: 2.4, ridge: true, at: 3.15);
      m.stair(2.6, 0.95, 1.2, dz: 3.5);
      m.water(1.6, 1.6, dx: -3.4, dz: -1.6);
      m.box(PieceKind.parapet, 4.4, 0.4, 0.7, dz: -3.4, at: 0);
      m.box(PieceKind.parapet, 0.4, 2.6, 0.7, dx: -2.2, dz: -2.2, at: 0);
      m.box(PieceKind.parapet, 0.4, 2.6, 0.7, dx: 2.2, dz: -2.2, at: 0);
      m.tree(1.3, 2.5, dx: -3.4, dz: 2.4);
      m.tree(1.2, 2.2, dx: 3.4, dz: 2.4);
      m.tree(1.2, 2.0, dx: 3.4, dz: -2.6);
    },
    scale: 0.65,
  ),

  Landmark(
    'hospitalMayor',
    'Hospital mayor',
    19,
    2,
    'Cuidado para todo el que lo necesite. La compasión del pueblo '
        'convertida en institución.',
    (m) {
      // La planta en cruz no es un adorno: es la idea del sitio, cuatro salas
      // que miran todas al mismo centro.
      m.box(PieceKind.plinth, 3.8, 10.0, 0.45, at: 0);
      m.box(PieceKind.floor, 3.3, 9.4, 2.8, at: 0.45);
      m.roof(3.7, 9.8, 1.4, along: false, at: 3.25);
      m.box(PieceKind.plinth, 10.0, 3.8, 0.45, at: 0);
      m.box(PieceKind.floor, 9.4, 3.3, 2.8, at: 0.45);
      m.roof(9.8, 3.7, 1.4, at: 3.25);
      m.box(PieceKind.floor, 3.2, 3.2, 1.6, at: 3.25);
      m.box(PieceKind.parapet, 3.5, 3.5, 0.45, ridge: true, at: 4.85);
      m.dome(3.3, 3.3, 1.9, at: 5.3);
      m.box(PieceKind.floor, 1.0, 1.0, 0.8, at: 7.2);
      m.spire(1.2, 1.2, 0.9, at: 8.0);
      m.stair(2.4, 0.45, 0.9, dz: 5.9);
      m.water(1.4, 1.4, dx: -3.4, dz: -3.4);
      m.box(PieceKind.plinth, 1.1, 1.1, 0.3, dx: -3.4, dz: -3.4, at: 0);
      m.field(2.6, 2.6, dx: 3.4, dz: -3.4);
      m.field(2.6, 2.6, dx: -3.4, dz: 3.4);
      m.tree(1.3, 2.5, dx: 3.4, dz: 3.4);
      m.tree(1.2, 2.2, dx: 3.6, dz: -1.0);
      m.box(PieceKind.parapet, 5.0, 0.4, 0.8, dz: -5.6, at: 0);
    },
    scale: 0.65,
  ),

  Landmark(
    'universidad',
    'Universidad',
    29,
    2,
    'La casa del saber, que atrae mentes de todas partes. Aquí se '
        'forman quienes darán forma al futuro.',
    (m) {
      // Un patio cuadrado de dos pisos de arcos, con la torre del reloj en
      // una esquina. Es el claustro llevado a lo civil, y más alto.
      m.box(PieceKind.plinth, 11.0, 10.4, 0.4, at: 0);
      for (final dz in const [-4.4, 4.4]) {
        m.arcade(10.2, 2.1, 1.4, dz: dz, at: 0.4);
        m.arcade(10.2, 1.9, 1.4, dz: dz, at: 2.5);
        m.roof(10.6, 1.7, 0.7, dz: dz, at: 4.4);
      }
      for (final dx in const [-4.6, 4.6]) {
        m.arcade(7.2, 2.1, 1.4, dx: dx, along: false, at: 0.4);
        m.arcade(7.2, 1.9, 1.4, dx: dx, along: false, at: 2.5);
        m.roof(1.7, 7.6, 0.7, dx: dx, along: false, at: 4.4);
      }
      m.box(PieceKind.floor, 2.6, 2.6, 5.6, dx: -4.6, dz: -4.4, at: 0.4);
      m.arcade(2.2, 1.4, 2.2, dx: -4.6, dz: -4.4, at: 6.0);
      m.box(
        PieceKind.parapet,
        2.9,
        2.9,
        0.45,
        dx: -4.6,
        dz: -4.4,
        ridge: true,
        at: 7.4,
      );
      m.spire(2.7, 2.7, 2.2, dx: -4.6, dz: -4.4, at: 7.85);
      m.field(3.0, 2.6, dx: -1.8, dz: -1.6);
      m.field(3.0, 2.6, dx: 1.8, dz: -1.6);
      m.field(3.0, 2.6, dx: -1.8, dz: 1.6);
      m.field(3.0, 2.6, dx: 1.8, dz: 1.6);
      m.water(1.3, 1.3);
      m.box(PieceKind.plinth, 1.0, 1.0, 0.3, at: 0);
      m.box(PieceKind.parapet, 0.8, 0.8, 0.45, ridge: true, at: 0.3);
      m.box(PieceKind.parapet, 3.2, 1.7, 0.6, dz: 4.4, ridge: true, at: 3.0);
      m.banner(1.4, dx: -1.4, dz: 4.4, at: 3.6);
      m.banner(1.4, dx: 1.4, dz: 4.4, at: 3.6);
      m.stair(2.8, 0.4, 0.9, dz: 5.6);
      m.tree(1.3, 2.5, dx: 5.3, dz: -5.6);
    },
    scale: 0.65,
  ),

  Landmark(
    'biblioteca',
    'Biblioteca',
    19,
    2,
    'El conocimiento de la humanidad reunido bajo un mismo techo. Cada '
        'libro es una voz que atraviesa los siglos.',
    (m) {
      // Una sola sala altísima, de ventanal en ventanal, sobre un podio.
      // Nada de pisos: lo que se ve es la altura de dentro.
      m.box(PieceKind.plinth, 6.0, 10.0, 0.6, at: 0);
      m.box(PieceKind.plinth, 5.4, 9.4, 0.4, at: 0.6);
      m.box(PieceKind.floor, 4.8, 8.8, 4.4, at: 1.0);
      m.box(PieceKind.parapet, 5.1, 9.1, 0.55, ridge: true, at: 5.4);
      m.roof(5.0, 9.0, 1.4, along: false, at: 5.95);
      for (final dz in const [-3.2, -1.1, 1.0, 3.1]) {
        m.box(PieceKind.parapet, 0.5, 0.7, 3.8, dx: -2.5, dz: dz, at: 1.0);
        m.box(PieceKind.parapet, 0.5, 0.7, 3.8, dx: 2.5, dz: dz, at: 1.0);
      }
      m.stair(3.2, 1.0, 1.0, dz: 5.9);
      m.box(PieceKind.parapet, 1.4, 0.5, 0.4, dx: -3.4, dz: 4.4, at: 0);
      m.box(PieceKind.parapet, 1.4, 0.5, 0.4, dx: 3.4, dz: 4.4, at: 0);
      m.tree(1.3, 2.6, dx: -4.2, dz: 2.4);
      m.tree(1.3, 2.4, dx: 4.2, dz: 2.4);
      m.field(3.4, 1.6, dz: -5.6);
    },
    scale: 0.65,
  ),

  Landmark(
    'teatro',
    'Corral de misterios',
    24,
    2,
    'Historias, música y emoción compartidas. El pueblo se mira en el '
        'escenario y se reconoce.',
    (m) {
      // Un corral de comedias: patio descubierto, galerías de madera en tres
      // lados y el tablado al fondo, bajo cubierta.
      m.box(PieceKind.plinth, 8.0, 7.0, 0.3, at: 0);
      m.arcade(7.6, 1.6, 1.0, dz: -2.9, at: 0.3);
      m.arcade(7.6, 1.5, 1.0, dz: -2.9, at: 1.9);
      m.arcade(5.6, 1.6, 1.0, dx: -3.4, along: false, at: 0.3);
      m.arcade(5.6, 1.5, 1.0, dx: -3.4, along: false, at: 1.9);
      m.arcade(5.6, 1.6, 1.0, dx: 3.4, along: false, at: 0.3);
      m.arcade(5.6, 1.5, 1.0, dx: 3.4, along: false, at: 1.9);
      m.roof(7.9, 1.3, 0.6, dz: -2.9, at: 3.4);
      m.roof(1.3, 5.9, 0.6, dx: -3.4, along: false, at: 3.4);
      m.roof(1.3, 5.9, 0.6, dx: 3.4, along: false, at: 3.4);
      m.box(PieceKind.plinth, 4.6, 2.0, 0.85, dz: 2.6, at: 0.3);
      m.box(PieceKind.floor, 4.2, 0.5, 2.6, dz: 3.4, at: 1.15);
      m.box(PieceKind.parapet, 0.42, 1.9, 2.6, dx: -2.0, dz: 2.6, at: 1.15);
      m.box(PieceKind.parapet, 0.42, 1.9, 2.6, dx: 2.0, dz: 2.6, at: 1.15);
      m.roof(4.9, 2.4, 0.9, dz: 2.8, at: 3.75);
      m.banner(1.3, dx: -2.0, dz: 2.6, at: 3.75);
      m.banner(1.3, dx: 2.0, dz: 2.6, at: 3.75);
      m.field(6.4, 4.4, dz: -0.4);
      m.box(PieceKind.parapet, 3.0, 0.45, 0.4, dz: -3.9, at: 0);
      m.stair(2.0, 0.3, 0.8, dz: -4.2);
      m.tree(1.3, 2.4, dx: -4.4, dz: 3.4);
      m.tree(1.2, 2.2, dx: 4.4, dz: 3.4);
      m.post(0.22, 2.0, dx: -3.9, dz: -3.6, at: 0);
      m.banner(1.1, dx: -3.9, dz: -3.6, at: 2.0);
    },
    scale: 0.65,
  ),

  Landmark(
    'coso',
    'Coso y graderío',
    27,
    2,
    'Un gran escenario al aire libre donde todo el pueblo vibra a la '
        'vez.',
    (m) {
      // **La obra más grande que sabe hacer el pueblo**: un anillo cerrado de
      // arcos, dos pisos, con la arena dentro. Cuatro lienzos de arcada por
      // planta, que en esta geometría es lo que se lee como un anfiteatro.
      m.field(7.6, 7.6);
      for (final lado in const [-1, 1]) {
        m.arcade(10.0, 2.4, 1.3, dz: lado * 4.4, at: 0);
        m.arcade(10.0, 2.2, 1.3, dz: lado * 4.4, at: 2.4);
        m.arcade(8.0, 2.4, 1.3, dx: lado * 4.4, along: false, at: 0);
        m.arcade(8.0, 2.2, 1.3, dx: lado * 4.4, along: false, at: 2.4);
      }
      m.box(PieceKind.parapet, 10.4, 1.5, 0.5, dz: -4.4, ridge: true, at: 4.6);
      m.box(PieceKind.parapet, 10.4, 1.5, 0.5, dz: 4.4, ridge: true, at: 4.6);
      m.box(PieceKind.parapet, 1.5, 8.4, 0.5, dx: -4.4, ridge: true, at: 4.6);
      m.box(PieceKind.parapet, 1.5, 8.4, 0.5, dx: 4.4, ridge: true, at: 4.6);
      for (final c in const [
        (-4.4, -4.4),
        (4.4, -4.4),
        (-4.4, 4.4),
        (4.4, 4.4),
      ]) {
        m.box(PieceKind.floor, 1.7, 1.7, 5.1, dx: c.$1, dz: c.$2, at: 0);
        m.banner(1.5, dx: c.$1, dz: c.$2, at: 5.1);
      }
      m.box(PieceKind.plinth, 2.6, 1.6, 0.35, dz: 5.4, at: 0);
      m.stair(2.2, 0.35, 0.9, dz: 5.9);
      m.box(PieceKind.parapet, 3.0, 1.6, 0.5, dz: 4.4, ridge: true, at: 2.6);
      m.box(PieceKind.parapet, 3.4, 0.5, 0.6, dz: -5.4, at: 0);
      m.tree(1.3, 2.4, dx: -5.5, dz: -5.0);
      m.tree(1.2, 2.2, dx: 5.5, dz: -5.0);
    },
    scale: 0.65,
  ),

  Landmark(
    'jardin',
    'Jardín del palacio',
    25,
    2,
    'Flores, fuentes y sombra para el descanso. La belleza cultivada '
        'por puro amor a ella.',
    (m) {
      // Todo el hito es suelo: parterres, agua y setos, con un templete
      // pequeño al fondo. Es la única obra del catálogo que casi no sube.
      m.box(PieceKind.parapet, 12.0, 0.36, 0.85, dz: -5.6, at: 0);
      m.box(PieceKind.parapet, 12.0, 0.36, 0.85, dz: 5.6, at: 0);
      m.box(PieceKind.parapet, 0.36, 11.2, 0.85, dx: -5.8, at: 0);
      m.box(PieceKind.parapet, 0.36, 11.2, 0.85, dx: 5.8, at: 0);
      for (final c in const [
        (-2.9, -2.9),
        (2.9, -2.9),
        (-2.9, 2.9),
        (2.9, 2.9),
      ]) {
        m.field(4.0, 4.0, dx: c.$1, dz: c.$2);
        m.palisade(3.9, 0.5, dx: c.$1, dz: c.$2 - 2.0);
      }
      m.water(2.6, 2.6);
      m.box(PieceKind.plinth, 3.2, 3.2, 0.24, at: 0);
      m.box(PieceKind.plinth, 1.0, 1.0, 0.3, at: 0);
      m.box(PieceKind.parapet, 0.8, 0.8, 0.5, ridge: true, at: 0.3);
      m.box(PieceKind.plinth, 3.6, 3.6, 0.45, dz: -4.0, at: 0);
      m.arcade(3.0, 2.2, 3.0, dz: -4.0, at: 0.45);
      m.box(PieceKind.parapet, 3.4, 3.4, 0.4, dz: -4.0, ridge: true, at: 2.65);
      m.dome(3.2, 3.2, 1.5, dz: -4.0, at: 3.05);
      m.stair(2.4, 0.45, 0.9, dz: -2.0);
      m.tree(1.4, 2.8, dx: -5.0, dz: -5.0);
      m.tree(1.4, 2.6, dx: 5.0, dz: -5.0);
      m.tree(1.4, 2.8, dx: -5.0, dz: 5.0);
      m.tree(1.4, 2.6, dx: 5.0, dz: 5.0);
    },
    scale: 0.65,
  ),

  Landmark(
    'arcoVilla',
    'Arco de la villa',
    19,
    2,
    'Un monumento a todo lo que el pueblo ha logrado. La celebración de '
        'un largo camino.',
    (m) {
      // **Lo que hace que un arco se lea como un arco es el agujero.** Dos
      // pilares separados de verdad, con aire entre ellos, y el arco cruzando
      // ese aire: si se rellena el hueco con obra, por mucha arcada que se le
      // dibuje encima lo que se ve es un bloque.
      m.box(PieceKind.plinth, 7.6, 3.6, 0.45, at: 0);
      m.box(PieceKind.plinth, 2.4, 3.0, 0.4, dx: -2.5, at: 0.45);
      m.box(PieceKind.plinth, 2.4, 3.0, 0.4, dx: 2.5, at: 0.45);
      m.box(PieceKind.parapet, 2.0, 2.7, 3.9, dx: -2.5, at: 0.85);
      m.box(PieceKind.parapet, 2.0, 2.7, 3.9, dx: 2.5, at: 0.85);
      m.arcade(3.4, 1.3, 2.7, at: 3.45);
      m.box(PieceKind.parapet, 7.2, 3.1, 0.55, ridge: true, at: 4.75);
      m.box(PieceKind.parapet, 6.6, 2.8, 0.85, ridge: true, at: 5.3);
      m.box(PieceKind.parapet, 3.6, 2.4, 0.95, ridge: true, at: 6.15);
      m.post(0.46, 3.0, dx: -3.3, dz: 1.5, at: 0.85);
      m.post(0.46, 3.0, dx: -1.7, dz: 1.5, at: 0.85);
      m.post(0.46, 3.0, dx: 1.7, dz: 1.5, at: 0.85);
      m.post(0.46, 3.0, dx: 3.3, dz: 1.5, at: 0.85);
      m.banner(1.5, dx: -2.5, dz: 0.9, at: 6.15);
      m.banner(1.5, dx: 2.5, dz: 0.9, at: 6.15);
      m.stair(3.2, 0.45, 0.95, dz: 2.25);
      m.box(PieceKind.plinth, 3.0, 2.0, 0.2, dz: -2.4, at: 0);
      m.tree(1.3, 2.4, dx: -4.8, dz: 2.0);
      m.tree(1.2, 2.2, dx: 4.8, dz: 2.0);
    },
    scale: 0.65,
    rigid: true,
  ),

  Landmark(
    'panteon',
    'Panteón de los fundadores',
    18,
    2,
    'Honor eterno a quienes fundaron el pueblo. Su sueño sigue vivo en '
        'cada piedra.',
    (m) {
      // Una rotonda: podio, escalinata, pórtico de columnas y cúpula. Es la
      // única obra del catálogo que es redonda por fuera y por dentro.
      m.box(PieceKind.plinth, 6.2, 6.2, 0.45, at: 0);
      m.box(PieceKind.plinth, 5.4, 5.4, 0.4, at: 0.45);
      m.box(PieceKind.floor, 4.4, 4.4, 2.6, at: 0.85);
      m.box(PieceKind.parapet, 4.9, 4.9, 0.5, ridge: true, at: 3.45);
      m.dome(4.4, 4.4, 2.2, at: 3.95);
      m.arcade(3.4, 2.6, 1.1, dz: 2.6, at: 0.85);
      m.box(PieceKind.parapet, 3.7, 1.35, 0.55, ridge: true, at: 3.45);
      m.spire(3.4, 1.4, 1.0, dz: 2.6, at: 4.0);
      m.post(0.42, 2.6, dx: -1.35, dz: 3.05, at: 0.85);
      m.post(0.42, 2.6, dx: -0.45, dz: 3.05, at: 0.85);
      m.post(0.42, 2.6, dx: 0.45, dz: 3.05, at: 0.85);
      m.post(0.42, 2.6, dx: 1.35, dz: 3.05, at: 0.85);
      m.stair(3.6, 0.85, 1.2, dz: 4.2);
      m.tree(1.3, 2.6, dx: -3.6, dz: 3.2);
      m.tree(1.3, 2.4, dx: 3.6, dz: 3.2);
      m.box(PieceKind.parapet, 1.4, 0.45, 0.35, dx: -3.4, dz: 1.4, at: 0);
      m.box(PieceKind.parapet, 1.4, 0.45, 0.35, dx: 3.4, dz: 1.4, at: 0);
      m.palisade(5.6, 0.7, dz: -3.4);
    },
    scale: 0.65,
    rigid: true,
  ),
];
