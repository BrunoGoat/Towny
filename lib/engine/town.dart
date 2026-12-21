import 'dart:math' as math;

import '../core/rng.dart';
import '../data/character.dart';
import '../data/landmarks.dart';
import '../l10n/lang.dart';
import 'mason.dart';

export 'mason.dart' show PieceKind, Motif;

/// One achievement, as a piece of a building.
///
/// The whole point of the city over the wall: a brick in a wall only ever means
/// "the wall is one brick longer", but a piece of a house means "the house is
/// nearly finished", and three days later the house *is* finished. There is a
/// completion to look forward to that is closer than the next landmark.
class TownPiece {
  TownPiece({
    required this.index,
    required this.building,
    required this.kind,
    required this.cx,
    required this.cz,
    required this.w,
    required this.d,
    required this.y0,
    required this.y1,
    required this.seed,
    this.alongX = true,
    this.motif = Motif.none,
  });

  /// Lo que lleva pintado, o de qué es: ver [Spec.motif].
  final Motif motif;

  /// Which achievement laid this piece.
  final int index;
  final int building;
  final PieceKind kind;

  /// Centre and footprint on the ground.
  final double cx, cz, w, d;

  /// Bottom and top. For a roof, [y1] is the ridge.
  final double y0, y1;

  final int seed;

  /// Ridge direction of a roof.
  final bool alongX;

  double get x0 => cx - w / 2;
  double get x1 => cx + w / 2;
  double get z0 => cz - d / 2;
  double get z1 => cz + d / 2;
}

/// The ordinary houses: the week-by-week fabric of the town. Everything
/// grander is a [Landmark], and lives in its own catalogue.
enum BuildingKind { shed, cottage, workshop, house, granary, townhouse, inn }

/// How many achievements each kind of building costs.
/// Cuántos logros cuesta cada casa corriente.
///
/// Cuatro de las siete bajaron uno el día que se fue la puerta: el taller, el
/// granero, la casa de dos aguas y la posada la tenían, y una pieza es un
/// logro — si la pieza deja de existir, el logro no se cobra. Por eso el
/// taller cuesta ahora lo mismo que la casa y el granero lo mismo que la
/// casona: la escalera de precios no era la regla, la regla es que se paga por
/// lo que se levanta.
const Map<BuildingKind, int> buildingCost = {
  BuildingKind.shed: 2,
  BuildingKind.cottage: 3,
  BuildingKind.workshop: 3,
  BuildingKind.house: 5,
  BuildingKind.granary: 5,
  BuildingKind.townhouse: 6,
  BuildingKind.inn: 7,
};

Map<BuildingKind, String> get buildingName => {
  BuildingKind.shed: tr('Casita', 'Little house'),
  BuildingKind.cottage: tr('Casa', 'Cottage'),
  BuildingKind.workshop: tr('Morada', 'Dwelling'),
  BuildingKind.house: tr('Caserón', 'Big house'),
  BuildingKind.granary: tr('Casa de piedra', 'Stone house'),
  BuildingKind.townhouse: tr('Casa de vecinos', 'Tenement'),
  BuildingKind.inn: tr('Posada', 'Inn'),
};

/// What a building roofs with. Chosen once, when the town is laid out, from
/// the character's own mix — and then it is both the shape the mason lays and
/// the colour the renderer paints, instead of two hashes in two files that
/// have to agree with each other and one day will not.
enum RoofStuff { tile, slate, thatch }

class TownBuilding {
  TownBuilding({
    required this.index,
    required this.kind,
    required this.landmark,
    required this.firstPiece,
    required this.cx,
    required this.cz,
    required this.seed,
    this.spread = 1.0,
    this.roof = RoofStuff.tile,
    this.names,
  });

  final int index;

  /// The house this is, when it is an ordinary house.
  final BuildingKind? kind;

  /// The landmark this is, when it is one. Exactly one of the two is set.
  final Landmark? landmark;

  /// The achievement that started it.
  final int firstPiece;
  final double cx, cz;
  final int seed;

  /// How wide this town builds on the ground, so the room a building keeps
  /// clear stretches with it.
  final double spread;

  /// Tile, slate or straw.
  final RoofStuff roof;

  /// Cómo llama esta región a las casas corrientes, si las llama de otra
  /// manera. Es el rótulo del edificio, no el edificio: un `shed` sigue
  /// costando dos piezas aunque acá se llame Zócalo.
  final Map<BuildingKind, String>? names;

  /// The plot's own yard: where it is, how big, and what is on it.
  ///
  /// None of it is a piece and none of it is earned. A kitchen garden is not
  /// an achievement — it is what a plot looks like in a place where people
  /// grow things — and charging somebody an achievement for the scenery would
  /// be charging them for the weather. It is filed like the notice board:
  /// furniture the town owns, which a house in front of it still hides.
  double yardX = 0, yardZ = 0, yardSize = 0;
  double treeX = 0, treeZ = 0, treeSize = 0;

  int get cost => landmark?.cost ?? buildingCost[kind]!;
  String get name => landmark?.name ?? names?[kind] ?? buildingName[kind]!;
  bool get isLandmark => landmark != null;

  /// How much room it keeps clear around its own middle. A house wants its
  /// plot; a landmark wants the room its tier is given.
  double get reach => (landmark?.room ?? 1.3) * spread;

  /// Filled in as the pieces are generated.
  double peakY = 0;
  int placedPieces = 0;
  bool get finished => placedPieces >= cost;
}

/// The order the town is built in.
///
/// Y, sobre todo, **cómo se le añaden cosas al catálogo sin mover nada de lo
/// que ya está en pie**.
///
/// Antes esto era una función pura del catálogo: la baraja de hitos se
/// ordenaba por la posición de cada uno en la lista, así que meter uno nuevo
/// —o incluso ponerlo en otro sitio— le cambiaba el índice a todos los de su
/// nivel y con él la baraja entera. Un pueblo de treinta piezas se despertaba
/// con otras casas. Y no es un caso raro: añadir estructuras es lo que va a
/// pasar todo el tiempo.
///
/// Dos cambios, y hacen falta los dos:
///
///  1. **Se puntúa por identificador y no por índice.** La puntuación de un
///     hito sale de su propio `id` y del carácter del pueblo, de nada más. Un
///     hito nuevo entra en la baraja con su puntuación y no le mueve la suya a
///     ninguno de los demás. Eso arregla el orden *relativo*.
///  2. **Lo decidido se escribe.** Aun con lo anterior, un hito nuevo con
///     buena puntuación se colaría delante de cosas ya construidas. Así que en
///     cuanto un edificio se empieza —en cuanto se puede leer su nombre en la
///     pantalla— queda anotado en la crónica del hábito, y de ahí no se mueve
///     nunca más. Lo que se decide es sólo lo que todavía no empezó.
///
/// El resultado es el que se pedía: un pueblo con treinta piezas sigue igual
/// después de la actualización, y la siguiente estructura que levante puede
/// perfectamente ser la que se acaba de añadir.
class TownPlan {
  TownPlan._(this.character, this.seed);

  /// One plan per kind of place and seed, built once and kept.
  static final Map<String, TownPlan> _plans = {};
  factory TownPlan.of(TownCharacter c, {int seed = 0}) =>
      _plans.putIfAbsent('${c.order}:$seed', () => TownPlan._(c, seed));

  final TownCharacter character;

  /// De qué pueblo es este plan.
  ///
  /// Sale del identificador del hábito (`Habit.townSeed`), que se escribe el
  /// día que se funda y no se vuelve a tocar. Dos hábitos de la misma región
  /// no comparten semilla, y por eso no comparten ni el arranque ni los
  /// solares.
  ///
  /// Cero es «un pueblo cualquiera» y lo usan el expositor y los tests, que no
  /// tienen un hábito detrás.
  final int seed;

  /// Cómo se anota un edificio corriente en la crónica, para no confundir
  /// `casa` la casa con `casa` el hito que algún día se llame así.
  static const String kindMark = '#';

  /// Cada cuántos edificios llega un hito.
  ///
  /// Cuatro al principio —tres casas y el hito—, y la distancia crece un
  /// edificio cada cuatro hitos, hasta siete. Crecía uno por hito y sin tope:
  /// entre el décimo y el undécimo había catorce casas, y un pueblo de un año
  /// era casi todo relleno con un monumento cada mucho.
  static int _gap(int step) => step ~/ 4 + 4 > 7 ? 7 : step ~/ 4 + 4;

  static bool isLandmarkSlot(int b) {
    var at = _firstLandmark, step = 0;
    while (at < b) {
      at += _gap(step);
      step++;
    }
    return at == b;
  }

  static const int _firstLandmark = 4;

  /// Which landmark this is, counting from the first one the town builds.
  static int landmarkNumber(int b) {
    var n = 0, at = _firstLandmark, step = 0;
    while (at < b) {
      at += _gap(step);
      step++;
      n++;
    }
    return n;
  }

  /// Las obras que no abren un pueblo: se dejan para un poco más tarde dentro
  /// de su nivel. Una horca es lo que tiene un pueblo que ya lleva años,
  /// no lo primero que se levanta.
  static const Set<String> _somber = {'horca'};

  /// Lo que cuesta una obra barata y una cara de cada nivel, para saber dónde
  /// cae una obra dentro del suyo.
  ///
  /// Fijo, y no medido del catálogo: si saliera del catálogo, meter una obra
  /// más barata o más cara que las que hay movería la cuenta de todas las
  /// demás, y con ella el orden en que llegan. Lo que pase de un extremo se
  /// queda en el extremo.
  static const List<(int, int)> _costRange = [(5, 10), (11, 18), (18, 33)];

  /// Un número estable a partir de un texto. FNV-1a, que es corto y reparte
  /// bien.
  ///
  /// De aquí sale todo: la puntuación de un hito depende de su nombre y no de
  /// dónde esté escrito, y por eso el catálogo puede crecer, reordenarse o
  /// perder entradas sin que a los demás les pase nada.
  static int idHash(String id) {
    var h = 0x811c9dc5;
    for (final c in id.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0x7fffffff;
    }
    return h;
  }

  /// Cuándo le toca a un hito, en este pueblo. Un número y ya.
  ///
  /// Es la pieza central de todo esto. El orden en que un pueblo construye es
  /// **ordenar el catálogo por este número**, y nada más: ni cadencias por
  /// posición, ni turnos que ruedan de un nivel a otro cuando se agota, ni
  /// nada que dependa de cuántos hitos haya. Todo eso cascadea — meter uno
  /// cambiaba cuándo se vaciaba su nivel, y eso movía los turnos de los otros
  /// dos.
  ///
  /// Ordenar por un número que sólo depende del hito y del pueblo no puede
  /// cascadear: meter uno nuevo lo mete en su sitio de la lista ordenada y a
  /// los demás no les toca ni el orden relativo. Eso es exactamente lo que
  /// hacía falta.
  ///
  /// **Lo chico primero y lo grande al final.** Un pueblo nuevo empieza con
  /// obras de cinco a diez piezas —un pozo, un palomar, una cruz—, que le
  /// llegan seguido y lo hacen un sitio; las medianas vienen después, y las
  /// grandes —la catedral, el castillo, el coso— quedan para el pueblo que ya
  /// es grande. Una obra de treinta piezas en un pueblo de sesenta es medio
  /// pueblo, y lo que se ve es un caserío con un monumento encima; en uno de
  /// cuatrocientas es lo que le da categoría.
  ///
  /// Hubo una lista de obras «de apertura» que se saltaban el orden, y metía
  /// el coso o el castillo de cincuenta y dos piezas entre las primeras.
  ///
  /// Esto ordena dentro de cada nivel, y [tierFor] dice de qué nivel toca
  /// cada hito. Lo más caro de cada nivel tiende a salir al final de él.
  double _when(Landmark l) {
    final r = hash01(character.order, 0x51, idHash(l.id));
    final (lo, hi) = _costRange[l.tier];
    final caro = ((l.cost - lo) / (hi - lo)).clamp(0.0, 1.0);
    final triste = _somber.contains(l.id) ? 1.0 : 0.0;
    return l.tier * 0.8 + r * 0.7 + caro * 0.5 + triste;
  }

  /// De qué tamaño es el hito número [no] de este pueblo: 0 chico, 1
  /// mediano, 2 grande.
  ///
  /// Sorteado, con la suerte cargando hacia lo grande según crece el pueblo.
  /// Los tres primeros son siempre chicos; el cuarto y el quinto pueden ser
  /// medianos; desde el sexto —unas ciento cincuenta piezas— **puede** salir
  /// una grande, y cada vez es más probable. Puede, no tiene por qué: hay
  /// pueblos a los que la primera catedral les llega pronto y otros que se
  /// hacen despacio, y esa es la diferencia entre dos pueblos.
  ///
  /// Por número de hito y no por piezas, porque el número ya lo dice: los
  /// hitos llegan a un ritmo fijo.
  int tierFor(int no) {
    if (no < 3) return 0;
    // Mezclado dos veces: con una sola, hitos seguidos sacaban casi el mismo
    // número y un pueblo encadenaba siete medianos.
    final h = hash01(hash32(character.order * 7919 + seed, 0x71e7, no), no);
    if (no < 5) return h < 0.65 ? 0 : 1;
    // Y si al décimo todavía no salió ninguna grande, ésa lo es: la suerte
    // decide cuándo llega la primera, no si llega.
    if (no == 9 && ![for (var k = 5; k < 9; k++) tierFor(k)].contains(2)) {
      return 2;
    }
    if (no < 8) return h < 0.25 ? 0 : (h < 0.70 ? 1 : 2);
    if (no < 12) return h < 0.15 ? 0 : (h < 0.55 ? 1 : 2);
    return h < 0.10 ? 0 : (h < 0.40 ? 1 : 2);
  }

  /// El catálogo entero en el orden en que este pueblo lo construye.
  ///
  /// Se guarda, pero atado al tamaño del catálogo: en la app no cambia nunca
  /// en marcha, y en un test que le mete uno se rehace.
  List<String> get order {
    if (_order != null && _orderOf == landmarks.length) return _order!;
    final all = [...landmarks]
      ..sort((a, b) {
        final c = _when(a).compareTo(_when(b));
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    _orderOf = landmarks.length;
    return _order = [for (final l in all) l.id];
  }

  List<String>? _order;
  int? _orderOf;

  /// El hito número `no` de este pueblo cuando nadie contesta: la primera de
  /// las dos que se le habrían ofrecido.
  ///
  /// Que sea una de las dos y no «la primera de la lista» es lo que hace que
  /// el pueblo que se ve venir sea el mismo que el que se pregunta. Un pueblo
  /// al que nunca se le conteste se construye solo, como siempre.
  String landmarkFor(int no, Set<String> used) =>
      landmarkChoices(no, used).first;

  /// De cuántas se sortean las dos que se ofrecen.
  ///
  /// Seis. Las seis primeras de su propio orden que el pueblo todavía no
  /// levantó, y de ahí salen dos.
  ///
  /// La ventana existe por el precio. El catálogo va por niveles —un pozo son
  /// seis piezas y una catedral treinta y seis— y sortear entre las sesenta
  /// sería ofrecerle a un pueblo de tres semanas elegir entre un corral y una
  /// obra de un año. Con seis, las dos que salen son las que le tocaban de
  /// todas formas por ahí, así que ninguna de las dos es una trampa.
  static const int choiceWindow = 6;

  /// Las obras entre las que el pueblo puede elegir para su hito número [no].
  ///
  /// **Dos al azar de entre las que le tocan pronto**, y no las dos primeras
  /// de la lista. La diferencia importa y es la que se pidió: con las dos
  /// primeras, la que no elegías era exactamente la que salía la próxima vez,
  /// así que elegir no decidía nada — sólo cambiaba el orden de dos cosas que
  /// ibas a construir igual, una detrás de la otra. Ahora la que dejás puede
  /// volver a salir o no, que es lo que hace que la pregunta sea una pregunta.
  ///
  /// El sorteo sale de la semilla del pueblo y del número del hito, así que
  /// las mismas dos salen siempre: cerrar la app y volver a abrirla no reparte
  /// otra vez, y dos hábitos de la misma región no ven lo mismo.
  ///
  /// **Y a cada una se le da su propio número, en vez de barajar la lista.**
  /// Parece lo mismo y no lo es. Sacándolas por índice —«la que esté en el
  /// puesto que salga de este azar»— el resultado depende de *cuántas* haya y
  /// de *quiénes* sean las otras cinco, así que meter una obra nueva en el
  /// catálogo reordenaba la cola entera por delante: cada actualización
  /// cambiaba lo que el pueblo iba a construir dentro de un año. Con un número
  /// por obra, la nota de cada una no depende de las demás, y una obra nueva
  /// sólo puede hacer una cosa: presentarse a la rifa como una más.
  List<String> landmarkChoices(int no, Set<String> used, {int count = 2}) {
    // Primero las del nivel que toca, en el orden del pueblo; y si de ése ya
    // no quedan bastantes, las del nivel más cercano. Un pueblo que ya
    // levantó todo lo chico no se queda sin hito por eso.
    final quiere = tierFor(no);
    final libres = [
      for (final id in order)
        if (!used.contains(id)) id,
    ];
    int lejos(String id) => (TownPlan.landmarkOf(id)!.tier - quiere).abs();
    final porNivel = [...libres]
      ..sort((a, b) {
        final c = lejos(a).compareTo(lejos(b));
        return c != 0 ? c : libres.indexOf(a).compareTo(libres.indexOf(b));
      });
    final cerca = <String>[];
    for (final id in porNivel) {
      // La ventana no cruza de nivel mientras el que toca tenga para
      // ofrecer dos: si no, una catedral asomaba entre los palomares.
      if (cerca.length >= count && lejos(id) > lejos(cerca.first)) break;
      cerca.add(id);
      if (cerca.length == choiceWindow) break;
    }
    if (cerca.length <= count) {
      // Queda menos que elegir que opciones que ofrecer: el catálogo entero
      // construido, que son sesenta obras y muchos años. Vuelve a empezar en
      // vez de dejar al pueblo sin nada que hacer.
      final out = [...cerca];
      for (var k = 0; out.length < count; k++) {
        final id = order[(no + k) % order.length];
        if (!out.contains(id)) out.add(id);
      }
      return out;
    }
    final papeleta = {
      for (final id in cerca)
        id: hash01(character.order, 0x9E37, idHash(id), no),
    };
    cerca.sort((a, b) {
      final c = papeleta[a]!.compareTo(papeleta[b]!);
      return c != 0 ? c : a.compareTo(b);
    });
    return cerca.take(count).toList();
  }

  /// Las cuatro de antes del primer hito, barajadas y **sin repetir**.
  ///
  /// Un pueblo tiene que empezar por lo humilde, en eso no hay nada que
  /// sortear: un valle que abre con una posada es un valle que ya estaba ahí.
  /// Pero que las cuatro primeras fueran siempre las mismas y en el mismo
  /// orden —cobertizo, casa, taller, casa— hacía que dos hábitos distintos se
  /// vieran idénticos hasta el primer hito, que son varias semanas de mirar el
  /// mismo pueblo dos veces.
  ///
  /// Barajar sin reponer, y no sortear cuatro veces: sorteando salían dos
  /// talleres seguidos la mitad de las veces, y dos iguales de entrada se leen
  /// como un error antes que como azar.
  List<BuildingKind> get _opening {
    const humildes = [
      BuildingKind.cottage,
      BuildingKind.shed,
      BuildingKind.workshop,
      BuildingKind.granary,
      BuildingKind.house,
    ];
    final baraja = List<BuildingKind>.of(humildes);
    for (var i = baraja.length - 1; i > 0; i--) {
      final j = hashInt(i + 1, seed, 0x09E4, i);
      final t = baraja[i];
      baraja[i] = baraja[j];
      baraja[j] = t;
    }
    return baraja.take(_firstLandmark).toList();
  }

  List<BuildingKind>? _openingCache;

  BuildingKind kindFor(int b) {
    if (b < _firstLandmark) return (_openingCache ??= _opening)[b];
    // Ordinary houses get grander as the town does, but never so much that a
    // small one stops appearing: a town of nothing but mansions is a suburb.
    final List<BuildingKind> pool;
    if (b < 7) {
      pool = const [
        BuildingKind.shed,
        BuildingKind.cottage,
        BuildingKind.cottage,
        BuildingKind.workshop,
      ];
    } else if (b < 22) {
      pool = const [
        BuildingKind.cottage,
        BuildingKind.house,
        BuildingKind.workshop,
        BuildingKind.house,
        BuildingKind.granary,
        BuildingKind.shed,
      ];
    } else {
      pool = const [
        BuildingKind.house,
        BuildingKind.townhouse,
        BuildingKind.cottage,
        BuildingKind.townhouse,
        BuildingKind.inn,
        BuildingKind.granary,
        BuildingKind.workshop,
        BuildingKind.house,
      ];
    }
    return pool[hash32(b, 0x71c3, 5 + seed) % pool.length];
  }

  /// Lo que se construye en el turno `b`, sabiendo lo que ya se construyó.
  String decide(int b, Set<String> used) => isLandmarkSlot(b)
      ? landmarkFor(landmarkNumber(b), used)
      : '$kindMark${kindFor(b).name}';

  /// El hito de esa anotación, o nulo si era un edificio corriente.
  ///
  /// Por índice y no recorriendo el catálogo: esto se pregunta una vez por
  /// edificio, y un pueblo de cinco años tiene doscientos cincuenta. Buscar a
  /// mano entre ciento y pico eran sesenta mil comparaciones de texto por
  /// pueblo, y se notaba en el fotograma en que cae una pieza.
  static Landmark? landmarkOf(String id) {
    if (id.startsWith(kindMark)) return null;
    if (_byId == null || _byIdOf != landmarks.length) {
      _byId = {for (final l in landmarks) l.id: l};
      _byIdOf = landmarks.length;
    }
    return _byId![id];
  }

  static Map<String, Landmark>? _byId;
  static int? _byIdOf;

  static BuildingKind kindOf(String id) {
    final want = id.startsWith(kindMark) ? id.substring(1) : id;
    for (final k in BuildingKind.values) {
      if (k.name == want) return k;
    }
    return BuildingKind.house;
  }

  static int costOfId(String id) =>
      landmarkOf(id)?.cost ?? buildingCost[kindOf(id)]!;

  /// Lo mismo, pero con la palabra que use esta región. Lo que lee el cartel
  /// de «se está levantando» tiene que decir lo mismo que dirá el edificio
  /// cuando esté en pie.
  String nameOf(String id) =>
      landmarkOf(id)?.name ??
      character.houseNames?[kindOf(id)] ??
      buildingName[kindOf(id)]!;

  /// La obra del pueblo, turno a turno.
  ///
  /// Lee de la crónica mientras alcance y decide de ahí en adelante. Lo que
  /// devuelve más allá de lo ya empezado es una previsión, y puede cambiar si
  /// mañana se añade algo al catálogo — que es justo lo que tiene que poder
  /// pasar, y por eso lo empezado se anota y lo previsto no.
  Iterable<Works> walk(List<String> chronicle) sync* {
    final used = <String>{};
    var from = 0;
    for (var b = 0; b < 20000; b++) {
      // El arranque se deriva siempre de la semilla, aunque esté escrito.
      //
      // La crónica existe para protegerse de que cambie el catálogo: un hito
      // nuevo no le puede mover las casas a quien ya las levantó. Las cuatro
      // primeras no salen del catálogo sino de la semilla del pueblo, que es
      // tan inmutable como la propia crónica, así que no necesitan que nadie
      // las proteja — y leerlas de lo escrito era justo lo que dejaba a todos
      // los pueblos ya construidos empezando igual.
      final id = (b >= _firstLandmark && b < chronicle.length)
          ? chronicle[b]
          : decide(b, used);
      if (!id.startsWith(kindMark)) used.add(id);
      final cost = costOfId(id);
      yield Works(b, id, cost, from);
      from += cost;
    }
  }

  /// En qué pieza empieza la primera obra del pueblo: desde ahí está el
  /// taller del maestro de obras en la plaza. Las casas de antes no dependen
  /// de nada que se elija, pero **se leen de lo escrito**: un pueblo que
  /// anotó sus casas con un catálogo de antes las tiene distintas de las que
  /// saldrían hoy, y contando con las de hoy su primera obra caía más tarde
  /// de lo que cayó de verdad —y el taller no aparecía—.
  int firstWorkFrom([List<String> chronicle = const []]) {
    for (final w in walk(chronicle)) {
      if (landmarkOf(w.id) != null) return w.from;
    }
    return 1 << 30;
  }

  /// Si este pueblo ya terminó el hito [id] con [placed] piezas puestas.
  ///
  /// Terminado, no empezado: un observatorio a medio construir no tiene todavía
  /// una cúpula desde la que mirar.
  bool hasFinished(String id, int placed, [List<String> chronicle = const []]) {
    for (final w in walk(chronicle)) {
      if (w.from >= placed) return false;
      if (w.id == id) return w.from + w.cost <= placed;
    }
    return false;
  }

  /// Hasta dónde llega la crónica que hace falta para `placed` piezas.
  ///
  /// Se anota todo edificio que ya se pueda ver o leer: el que tiene piezas
  /// puestas y el que está a punto de empezar, porque su nombre ya está en la
  /// cabecera. Lo que viene después queda abierto, y ahí es donde entra lo que
  /// se añada mañana.
  ///
  /// Con una parada, y dura exactamente una pieza: en el instante en que un
  /// hito **empezaría** y nadie ha dicho cuál, esto no lo escribe. Ése es el
  /// hueco donde cabe la pregunta. Mientras tanto `walk` sigue dando la
  /// primera opción, así que el pueblo se ve igual que siempre y nada se queda
  /// a medias — simplemente todavía no está escrito, y por eso se puede
  /// cambiar.
  ///
  /// Una pieza y no más, y eso importa. Con la parada abierta mientras el hito
  /// tuviera piezas puestas, un pueblo al que nadie le contestara se quedaba
  /// con la crónica congelada para siempre — y una crónica congelada es
  /// exactamente lo que la crónica existe para que no pase: un hito nuevo en
  /// el catálogo le cambiaría las casas a alguien que ya las tiene levantadas.
  /// En cuanto cae la pieza siguiente, la pregunta caducó y se escribe lo que
  /// se hubiera escrito siempre.
  List<String> chronicleFor(int placed, List<String> chronicle) {
    final out = <String>[];
    for (final w in walk(chronicle)) {
      if (w.from > placed) break;
      if (w.from == placed && w.at >= chronicle.length && w.landmark != null) {
        break;
      }
      out.add(w.id);
    }
    return out;
  }

  /// Las dos obras que el pueblo puede empezar ahora, si es que toca elegir.
  ///
  /// Devuelve nulo mientras no haya nada que preguntar: cuando lo siguiente es
  /// una casa corriente, cuando el hito que viene todavía queda lejos, o
  /// cuando ya está escrito cuál es y por lo tanto ya no se toca.
  ///
  /// El momento es exactamente aquél en que el hito empezaría, ni antes ni
  /// después. Antes sería preguntar por algo que no se ve venir; después ya
  /// habría piezas puestas de una obra que se elegiría luego, y una pieza no
  /// se mueve nunca.
  /// Y caduca en cuanto cae la pieza siguiente: si la obra ya tiene una piedra
  /// puesta, se acabó la pregunta. Una pieza no se mueve nunca, y menos de
  /// sitio.
  (int at, List<String> options)? choiceFor(int placed, List<String> chron) {
    final used = <String>{};
    var from = 0;
    for (var b = 0; b < 20000; b++) {
      final written = b < chron.length;
      final id = written ? chron[b] : decide(b, used);
      if (!written && from >= placed) {
        if (from > placed) return null;
        if (landmarkOf(id) != null) {
          // Se pregunta por todas, chicas y grandes. Sólo por las grandes, un
          // colmenar o un palomar aparecían sin que nadie los eligiera, y la
          // obra que se empieza es tuya: siempre se elige entre dos.
          return (b, landmarkChoices(landmarkNumber(b), used));
        }
      }
      if (!id.startsWith(kindMark)) used.add(id);
      from += costOfId(id);
    }
    return null;
  }

  /// What the town is putting up right now, how much of it is left, and
  /// whether it is one of the catalogue's landmarks.
  (String, int, bool)? underway(
    int placed, [
    List<String> chronicle = const [],
  ]) {
    for (final w in walk(chronicle)) {
      if (placed < w.from + w.cost) {
        return (
          nameOf(w.id),
          w.from + w.cost - placed,
          landmarkOf(w.id) != null,
        );
      }
    }
    return null;
  }

  /// Si el pueblo ya terminó este hito.
  bool built(
    String landmarkId,
    int placed, [
    List<String> chronicle = const [],
  ]) {
    for (final w in walk(chronicle)) {
      // En cuanto uno no está terminado, no lo está ninguno de los de después.
      if (w.from + w.cost > placed) return false;
      if (w.id == landmarkId) return true;
    }
    return false;
  }
}

/// Un turno de obra: qué edificio es, qué cuesta y en qué pieza empieza.
class Works {
  const Works(this.at, this.id, this.cost, this.from);

  /// Su número de orden en el pueblo.
  final int at;

  /// Lo que quedó anotado: el `id` de un hito, o el nombre de una clase de
  /// edificio con una almohadilla delante.
  final String id;
  final int cost;

  /// La pieza en la que empieza.
  final int from;

  Landmark? get landmark => TownPlan.landmarkOf(id);
}

class TownLayout {
  TownLayout(
    this.placed,
    this.character, {
    this.cx = 0,
    this.cz = 0,
    this.chronicle = const [],
    this.folk = const [],
    this.notices = const [0, 3, 6],
    this.seed = 0,
  }) : plan = TownPlan.of(character, seed: seed),
       plotPitch = character.plotPitch,
       solo = false {
    _build();
  }

  /// En qué huecos del tablón de la plaza hay papel clavado ahora mismo.
  ///
  /// El pueblo no sabe leerlos —de eso se encarga el tablón de cerca— pero sí
  /// cuántos hay y dónde están, que es lo que hace falta para que su silueta
  /// diga la verdad desde el otro lado del valle. Los tres de por defecto son
  /// los de adorno que tenía, y son los que usa el expositor, que no tiene un
  /// hábito detrás del que sacar notas.
  ///
  /// **Se puede cambiar sin volver a hacer el plano**, y tiene que poder.
  /// Era `final`, y ahí estaba el fallo: el plano se guarda por hábito y por
  /// cuenta de piezas, así que mover un papel —que no cambia ninguna de las
  /// dos— devolvía el plano de antes con los huecos de antes, y el pueblo no
  /// tenía manera de enterarse. Se veía al cerrar y abrir la app, que es
  /// cuando el plano se hace de cero, y no antes.
  ///
  /// Mover un papel no mueve un vértice: lo único que cambia es esta lista y
  /// las calcomanías que [renotice] vuelve a estampar sobre la plancha.
  List<int> notices;

  /// Qué fue cada edificio, escrito el día que se empezó.
  ///
  /// Vacía quiere decir «decidilo todo ahora», que es lo que hace el expositor
  /// y lo que hacía la app entera antes de que esto existiera. Un pueblo de
  /// verdad la trae llena hasta donde llegó, y por eso lo que ya levantó no lo
  /// puede mover ningún cambio del catálogo.
  final List<String> chronicle;

  /// El padrón: quién vive aquí, cómo se llama y desde cuándo.
  ///
  /// Una línea por vecino, escrita el día que se remató su casa y no tocada
  /// nunca más. Vacía quiere decir «sacalo del plano», que es lo que hace el
  /// expositor y lo que hacen los tests: la gente sale igual, sólo que sin
  /// fecha de nacimiento y con el nombre que le tocaría hoy.
  final List<String> folk;

  /// De qué pueblo es éste.
  ///
  /// La semilla del hábito, y de ella salen las cuatro primeras estructuras y
  /// el sorteo de los solares. Cero es el pueblo de ejemplo: el del expositor
  /// y el de los tests, que no tienen un hábito detrás.
  final int seed;

  /// One structure on its own, in an empty world.
  ///
  /// Nothing about the catalogue is visible from inside a town: a landmark
  /// turns up once every few hundred achievements, and half of them nobody
  /// will reach for a year. This builds exactly one of them, at the origin, so
  /// every recipe can be looked at, walked around, and watched going up piece
  /// by piece — which is the only way to catch a chimney standing on thin air
  /// before somebody earns it.
  TownLayout.showcase(
    this.character, {
    Landmark? landmark,
    BuildingKind? kind,
    required this.placed,
    this.seed = 0,
  }) : plan = TownPlan.of(character, seed: seed),
       plotPitch = character.plotPitch,
       cx = 0,
       cz = 0,
       chronicle = const [],
       folk = const [],
       notices = const [0, 3, 6],
       solo = true {
    final building = TownBuilding(
      index: 0,
      kind: landmark == null ? (kind ?? BuildingKind.house) : null,
      landmark: landmark,
      firstPiece: 0,
      cx: 0,
      cz: 0,
      seed: hash32(seed, 0x5A11, 7),
      spread: character.spread,
      roof: _roofOf(hash32(seed, 0x5A11, 7)),
      names: character.houseNames,
    );
    for (final p in _piecesOf(building)) {
      if (pieces.length > placed) break;
      pieces.add(
        TownPiece(
          index: pieces.length,
          building: 0,
          kind: p.kind,
          cx: p.cx,
          cz: p.cz,
          w: p.w,
          d: p.d,
          y0: p.y0,
          y1: p.y1,
          seed: hash32(building.seed, pieces.length, 31),
          alongX: p.alongX,
          motif: p.motif,
        ),
      );
      if (p.y1 > building.peakY) building.peakY = p.y1;
    }
    final built = math.min(pieces.length, placed);
    building.placedPieces = built;
    buildings.add(building);
    radius = building.reach + 1.5;
  }

  /// True for one structure standing on its own in an empty world. A town has
  /// a plaza with a notice board in it; a thing on a plinth in an exhibition
  /// hall does not.
  final bool solo;

  /// Where in the valley this town stands. Every habit has its own plot, so
  /// several towns can be looked at side by side without any of them moving.
  final double cx, cz;

  /// What kind of place this is: how tall its houses stand, how tight its
  /// streets run, and the order it meets the catalogue.
  final TownCharacter character;
  final TownPlan plan;

  /// En qué pieza aparece el taller del maestro de obras: la de la primera
  /// obra. Ver [TownPlan.firstWorkFrom].
  late final int workshopAt = solo ? 1 << 30 : plan.firstWorkFrom(chronicle);

  /// Si con [placed] piezas ya está el taller en la plaza.
  bool hasWorkshop(int placed) => placed >= workshopAt;

  /// One extra piece is always laid out so the app can show a ghost of where
  /// the next one goes.
  final int placed;

  final List<TownPiece> pieces = [];
  final List<TownBuilding> buildings = [];

  /// El edificio de este hito, si está en pie. Para las cosas que un pueblo
  /// desbloquea al terminar algo, y para poder señalarlas en pantalla.
  TownBuilding? standing(String landmarkId) {
    for (final b in buildings) {
      if (b.landmark?.id == landmarkId && b.finished) return b;
    }
    return null;
  }

  /// How far the town reaches from its centre, for framing the camera.
  double radius = 4;

  /// How high this town reaches, counting only what is actually standing.
  ///
  /// A sign hung over a town has to clear it, and «a bit above the middle» is
  /// not the same height for a hamlet as for a place with a cathedral in it.
  double get tallest {
    var top = 0.0;
    for (final b in buildings) {
      if (b.placedPieces > 0 && b.peakY > top) top = b.peakY;
    }
    return top;
  }

  TownPiece? pieceFor(int index) =>
      index >= 0 && index < pieces.length ? pieces[index] : null;

  /// How close together the plots are laid here.
  final double plotPitch;

  /// El claro de la plaza: dentro de este radio no se levanta nada.
  ///
  /// El tablón es lo más importante que hay en el pueblo y también lo más
  /// pequeño, así que en cuanto empezaban a levantarse casas quedaba escondido
  /// entre ellas: había que orbitar buscándolo. El botón lo arreglaba para el
  /// dedo pero no para el ojo, y lo que se estaba perdiendo era el sitio.
  ///
  /// Así que un pueblo se funda con su plaza, y ningún solar puede meter la
  /// huella dentro. En metros y no en anchos de parcela a propósito: una plaza
  /// es del tamaño de la gente que la cruza y del mueble que hay en medio, no
  /// de lo apretado que esté el caserío. Todas las regiones tienen la misma.
  static const double plazaReach = 2.55;

  /// Los caminos de tierra: uno por obra empezada, de su puerta hacia la
  /// plaza.
  ///
  /// No van todos derechos a la plaza, que sería una rueda de radios. Cada
  /// obra busca lo más cerca que tenga entre la plaza y las obras de antes
  /// que estén más adentro que ella, y tira su camino hasta ahí: si la vecina
  /// de al lado ya tiene camino, se une al suyo. Así crecen como ramas, igual
  /// que en un pueblo de verdad, donde nadie abre un camino nuevo si tiene
  /// uno a veinte pasos. Todos acaban, de rama en rama, en la plaza.
  ///
  /// Se hacen en orden de obra y cada uno mira sólo a los de antes, así que
  /// un camino trazado no cambia nunca porque llegue otra casa. Un poco
  /// curvos, cada uno a su manera y siempre igual: un camino de tierra lo
  /// pisa la gente, y la gente no camina con regla.
  ///
  /// En metros, medidos en el valle.
  late final List<List<(double, double)>> paths = _trazarCaminos();

  List<List<(double, double)>> _trazarCaminos() {
    if (solo) return const [];
    final out = <List<(double, double)>>[];
    final hechos = <TownBuilding>[];
    for (final b in buildings) {
      if (b.placedPieces <= 0) continue;
      final dx = b.cx - cx, dz = b.cz - cz;
      final lejos = math.sqrt(dx * dx + dz * dz);
      if (lejos < 1e-6) continue;
      // Hasta la plaza, por derecho, y **de largo por debajo de ella**: la
      // losa lo tapa. Terminaba justo en el borde, y como el borde es un
      // octógono y el camino llega de cualquier lado, entre la punta y el
      // bordillo quedaba un corte a la vista. Metido medio radio adentro, el
      // camino se mete bajo la plaza como un camino de verdad.
      var tx = cx + dx / lejos * plazaReach * 0.6;
      var tz = cz + dz / lejos * plazaReach * 0.6;
      var mejor = (lejos - plazaReach) * 0.85;
      // O hasta una de antes que esté más adentro y más a mano.
      for (final k in hechos) {
        final kx = k.cx - cx, kz = k.cz - cz;
        if (math.sqrt(kx * kx + kz * kz) > lejos - 1.0) continue;
        final ex = k.cx - b.cx, ez = k.cz - b.cz;
        final d = math.sqrt(ex * ex + ez * ez);
        if (d < mejor) {
          mejor = d;
          tx = k.cx;
          tz = k.cz;
        }
      }
      hechos.add(b);
      // La curva: el medio se aparta un poco hacia un lado.
      final ax = b.cx, az = b.cz;
      final lx = tx - ax, lz = tz - az;
      final largo = math.sqrt(lx * lx + lz * lz);
      if (largo < 0.3) continue;
      final sesgo = hashRange(-0.22, 0.22, b.seed, 0xCA41) * largo;
      final mx = (ax + tx) / 2 - lz / largo * sesgo;
      final mz = (az + tz) / 2 + lx / largo * sesgo;
      // Un punto cada treinta centímetros: es lo que deja que el pintor le
      // muerda los bordes sin que se vean los tramos.
      final tramos = math.max(4, (largo / 0.3).ceil());
      out.add([
        for (var i = 0; i <= tramos; i++)
          () {
            final t = i / tramos, u = 1 - t;
            return (
              u * u * ax + 2 * u * t * mx + t * t * tx,
              u * u * az + 2 * u * t * mz + t * t * tz,
            );
          }(),
      ]);
    }
    return out;
  }

  void _build() {
    final want = placed + 1;

    // Qué es cada edificio: leído de la crónica mientras alcance, decidido
    // después. Un pueblo ya construido lee la suya entera y no decide nada.
    final works = <Works>[];
    var total = 0;
    for (final w in plan.walk(chronicle)) {
      works.add(w);
      total += w.cost;
      if (total >= want) break;
    }
    final count = math.max(works.length, 1);

    final plots = _plots(works);
    var index = 0;
    for (var b = 0; b < count; b++) {
      final mark = works[b].landmark;
      final seed = hash32(b, 0x9e37, 17);
      final building = TownBuilding(
        index: b,
        kind: mark == null ? TownPlan.kindOf(works[b].id) : null,
        landmark: mark,
        firstPiece: index,
        cx: cx + plots[b].$1,
        cz: cz + plots[b].$2,
        seed: seed,
        spread: character.spread,
        roof: _roofOf(seed),
        names: character.houseNames,
      );
      final made = _piecesOf(building);
      for (final p in made) {
        if (index >= want) break;
        pieces.add(
          TownPiece(
            index: index,
            building: b,
            kind: p.kind,
            cx: p.cx,
            cz: p.cz,
            w: p.w,
            d: p.d,
            y0: p.y0,
            y1: p.y1,
            seed: hash32(seed, index, 31),
            alongX: p.alongX,
            motif: p.motif,
          ),
        );
        if (p.y1 > building.peakY) building.peakY = p.y1;
        index++;
      }
      // The last piece of the town is the ghost of the next one: it is drawn
      // as an outline standing where the piece will go, and it is not built
      // yet. Counting it would give a plot its yard, and a wall the roof that
      // covers it, a whole achievement early.
      _layYard(building, made);
      final built = math.min(index, placed);
      building.placedPieces = math.max(0, built - building.firstPiece);
      buildings.add(building);
      final out = math.sqrt(
        (building.cx - cx) * (building.cx - cx) +
            (building.cz - cz) * (building.cz - cz),
      );
      if (out + building.reach > radius) radius = out + building.reach;
      if (index >= want) break;
    }
  }

  /// Los solares, de la plaza hacia afuera.
  ///
  /// **Sueltos, y no en manzanas.** Eran una rejilla de manzanas de tres por
  /// tres con calles entre ellas, y un pueblo de cien piezas se leía como un
  /// barrio de ciudad: casas pegadas en fila, todas mirando igual, con el
  /// prado reducido a pasillos. Un pueblo de campo no es eso. Ahora el suelo
  /// se parte en casillas de un metro, cada una con un punto sorteado dentro,
  /// y cada edificio se queda con el punto libre más cercano a la plaza —con
  /// algo de azar en la cuenta, para que el borde no sea un círculo— que deje
  /// aire de sobra con todos los demás. No hay filas porque no hay rejilla
  /// que se vea: los puntos caen donde caen.
  ///
  /// El aire es la huella de cada uno más un hueco que depende de la comarca:
  /// las de parcelas anchas dejan más prado entre casa y casa.
  ///
  /// Un solar se elige mirando sólo lo que ya está en pie, así que nada de lo
  /// construido tiene que moverse cuando llega lo siguiente. Y las casillas no
  /// dependen de cuántos edificios haya: el alcance sale de cuántos hay, pero
  /// con margen de sobra, y lo que añade un alcance mayor son casillas de más
  /// afuera, que nadie de antes llegó a mirar.
  List<(double, double)> _plots(List<Works> works) {
    const celda = 1.0;
    final hueco = plotPitch * 0.6;
    final alcance = 12 + math.sqrt(works.length) * (2.6 + hueco) * 1.3;
    final n = (alcance / celda).ceil();
    final lado = 2 * n + 1;
    // Una casilla por punto: [donde] dice qué punto cayó en cada casilla, o
    // -1, y es lo que deja descartar de una vez los que rodean a una casa.
    final donde = List<int>.filled(lado * lado, -1);
    final xs = <double>[], zs = <double>[], keys = <double>[];
    for (var i = -n; i <= n; i++) {
      for (var j = -n; j <= n; j++) {
        final h = hash32(i + 4099, j + 4099, 0x501a, seed);
        final x = (i + hash01(h, 1)) * celda;
        final z = (j + hash01(h, 2)) * celda;
        final d = math.sqrt(x * x + z * z);
        if (d > alcance) continue;
        final c = (i + n) * lado + (j + n);
        donde[c] = xs.length;
        xs.add(x);
        zs.add(z);
        keys.add(d + hashRange(0, 3.4, h, 3));
      }
    }
    final orden = List<int>.generate(xs.length, (i) => i)
      ..sort((a, b) {
        final c = keys[a].compareTo(keys[b]);
        if (c != 0) return c;
        final d = xs[a].compareTo(xs[b]);
        return d != 0 ? d : zs[a].compareTo(zs[b]);
      });

    final muerto = List<bool>.filled(xs.length, false);
    // Lo más chico que puede pedir un edificio: con eso, un punto demasiado
    // cerca de una casa para lo más chico lo está para todo, y se tira para
    // siempre. Sin esto, cada casa nueva volvía a mirar —y a descartar— los
    // mismos cientos de puntos: un pueblo de mil ochocientas piezas tardaba
    // cuatro segundos en hacer su plano.
    final chico = 1.3 * character.spread;
    void descartar(double x, double z, double r) {
      final radio = (chico + r) * 0.72 + hueco;
      final ci = (x / celda).floor(), cj = (z / celda).floor();
      final m = (radio / celda).ceil() + 1;
      for (var i = ci - m; i <= ci + m; i++) {
        if (i < -n || i > n) continue;
        for (var j = cj - m; j <= cj + m; j++) {
          if (j < -n || j > n) continue;
          final k = donde[(i + n) * lado + (j + n)];
          if (k < 0) continue;
          final dx = xs[k] - x, dz = zs[k] - z;
          if (dx * dx + dz * dz < radio * radio) muerto[k] = true;
        }
      }
    }

    final out = <(double, double)>[];
    final reaches = <double>[];
    // Los edificios puestos, por cajas del tamaño del aire más grande que
    // puede pedir uno contra otro.
    final caja = (6.4 * character.spread) * 2 * 0.72 + hueco;
    final cajas = <int, List<int>>{};
    var from = 0;
    for (var b = 0; b < works.length; b++) {
      // Stretched wider on the ground, a building needs more ground. The
      // plot has to know what the mason is going to do to it.
      final r = (works[b].landmark?.room ?? 1.3) * character.spread;
      var placedIt = false;
      for (var o = from; o < orden.length; o++) {
        final i = orden[o];
        if (muerto[i]) continue;
        final x = xs[i], z = zs[i];
        // Fuera de la plaza, y con la huella entera: lo que tiene que quedar
        // despejado no es el punto del solar sino lo que se levanta encima,
        // y un poco de prado alrededor de la plaza para que se lea como plaza.
        // (x, z) van medidos desde el centro del pueblo, que es donde está
        // la plaza: esto se monta en el origen y el pueblo entero se
        // traslada después.
        if (math.sqrt(x * x + z * z) - r * 0.72 < plazaReach + hueco * 0.6) {
          continue;
        }
        // Sólo los vecinos de las nueve cajas de alrededor: nadie pide más
        // aire que una caja.
        var ok = true;
        final bi = (x / caja).floor(), bj = (z / caja).floor();
        for (var di = -1; di <= 1 && ok; di++) {
          for (var dj = -1; dj <= 1 && ok; dj++) {
            final hay = cajas[(bi + di) * 100003 + (bj + dj)];
            if (hay == null) continue;
            for (final k in hay) {
              final dx = x - out[k].$1, dz = z - out[k].$2;
              final need = (r + reaches[k]) * 0.72 + hueco;
              if (dx * dx + dz * dz < need * need) {
                ok = false;
                break;
              }
            }
          }
        }
        if (!ok) continue;
        muerto[i] = true;
        cajas.putIfAbsent(bi * 100003 + bj, () => []).add(out.length);
        out.add((x, z));
        reaches.add(r);
        descartar(x, z, r);
        placedIt = true;
        while (from < orden.length && muerto[orden[from]]) {
          from++;
        }
        break;
      }
      // No quedó sitio, que sólo pasa en un pueblo mucho más grande que
      // cualquiera que se vaya a levantar. Mejor una esquina apretada que
      // ningún solar.
      if (!placedIt) {
        final i = orden[(orden.length - 1 - b) % orden.length];
        out.add((xs[i], zs[i]));
        reaches.add(r);
      }
    }
    return out;
  }

  /// Which of the three this building roofs with, from the character's mix.
  /// Deterministic in the building's own seed, so it never changes under a
  /// town that is already standing.
  RoofStuff _roofOf(int seed) {
    final t = hash01(seed, 3);
    final (tile, slate, _) = character.roofMix;
    if (t < tile) return RoofStuff.tile;
    return t < tile + slate ? RoofStuff.slate : RoofStuff.thatch;
  }

  /// Turns this building's roofs to straw where straw is what it roofs with.
  ///
  /// Done here rather than in every recipe: a mason lays a roof, and what
  /// region he is standing in decides what it is made of. Which is also how
  /// it worked.
  ///
  /// **Y lo que asoma del tejado sube con la paja.** La chimenea y la
  /// buhardilla se colocan contra un tejado de tejas, y la paja no es eso: es
  /// gruesa, con un alero que se levanta y una pendiente más alta en todo su
  /// largo (ver `thatchFaces`). Puestas igual, la paja se las tragaba —de la
  /// chimenea asomaba un dedo y de la buhardilla sólo el triángulo de arriba—
  /// en todas las comarcas que techan con paja, no sólo en la más empinada.
  /// Así que suben lo que la paja sube sobre su sitio.
  List<Spec> _straw(TownBuilding b, List<Spec> specs) {
    if (b.roof != RoofStuff.thatch) return specs;
    final techos = [
      for (final p in specs)
        if (p.kind == PieceKind.roof) p,
    ];
    double sube(Spec p) {
      var mas = 0.0;
      for (final r in techos) {
        mas = math.max(mas, _thatchOver(r, p.cx, p.cz));
      }
      return mas;
    }

    return [
      for (final p in specs)
        if (p.kind == PieceKind.chimney || p.kind == PieceKind.dormer)
          Spec(
            kind: p.kind,
            cx: p.cx,
            cz: p.cz,
            w: p.w,
            d: p.d,
            // La chimenea sigue saliendo de dentro de la casa; la buhardilla,
            // que está apoyada en las tejas, sube entera.
            y0: p.kind == PieceKind.dormer ? p.y0 + sube(p) : p.y0,
            y1: p.y1 + sube(p),
            alongX: p.alongX,
          )
        else if (p.kind == PieceKind.pediment)
          // El frontón, de paja como el tejado de al lado.
          Spec(
            kind: p.kind,
            cx: p.cx,
            cz: p.cz,
            w: p.w,
            d: p.d,
            y0: p.y0,
            y1: p.y1,
            alongX: p.alongX,
            motif: Motif.straw,
          )
        else if (p.kind != PieceKind.roof)
          p
        else
          Spec(
            kind: PieceKind.thatch,
            cx: p.cx,
            cz: p.cz,
            w: p.w,
            d: p.d,
            y0: p.y0,
            y1: p.y1,
            alongX: p.alongX,
          ),
    ];
  }

  /// Gives a house its yard, if this is a place that has them.
  ///
  /// It goes beside the house, clear of it, and clear of the neighbour: the
  /// far edge is kept inside half a plot so no garden ever ends up in
  /// somebody else's kitchen. Where the house is too big for its plot to have
  /// any room left, it simply has no yard, which is also what happens in a
  /// town where the houses got bigger.
  /// Si algo de este tamaño plantado aquí se metería en la plaza.
  ///
  /// La huerta y el árbol se plantan al lado de la casa mirando sólo a la
  /// casa, así que una parcela que da a la plaza le puede echar el manzano
  /// dentro. El solar respeta el claro; lo que se planta encima también.
  bool _inPlaza(double x, double z, double half) {
    final dx = x - cx, dz = z - cz;
    return math.sqrt(dx * dx + dz * dz) - half < plazaReach;
  }

  void _layYard(TownBuilding b, List<Spec> made) {
    if (solo || b.isLandmark || made.isEmpty) return;
    final wantGarden = hash01(b.seed, 42) < character.gardens;
    final wantTree = hash01(b.seed, 43) < character.trees;
    if (!wantGarden && !wantTree) return;

    var half = 0.0;
    for (final p in made) {
      final x = (p.cx - b.cx).abs() + p.w / 2;
      final z = (p.cz - b.cz).abs() + p.d / 2;
      if (x > half) half = x;
      if (z > half) half = z;
    }
    final dir = (hash01(b.seed, 41) * 4).floor() % 4;
    const step = [(1.0, 0.0), (0.0, 1.0), (-1.0, 0.0), (0.0, -1.0)];

    // A garden wants clear ground: whatever is left over between this house
    // and the next one, minus a path to walk down. It is the size of the room
    // there is for one, and where the houses grew until there is none the plot
    // simply has no garden — which is what happens to a street that fills in.
    if (wantGarden) {
      final room = plotPitch - 2 * half - 0.24;
      final size = math.min(plotPitch * 0.34, room);
      if (size >= 0.38) {
        final off = half + size / 2 + 0.10;
        final x = b.cx + step[dir].$1 * off;
        final z = b.cz + step[dir].$2 * off;
        if (!_inPlaza(x, z, size / 2)) {
          b.yardX = x;
          b.yardZ = z;
          b.yardSize = size;
        }
      }
    }

    // A tree wants far less than a garden: somewhere to stand its trunk. It
    // goes on the corner of the plot, which is both where the room is and
    // where anybody would put one.
    //
    // **Con la copa fuera de la casa.** Se dejaba asomar por encima del
    // tejado, y en el Robledal —casas altas, árboles en casi todas— las hojas
    // atravesaban las paredes y se pisaban con las piezas. Ahora el tronco va
    // lo bastante lejos de la esquina para que la copa entera quede fuera, y
    // si no cabe en el solar, el árbol es más chico; si ni así, no hay árbol.
    if (wantTree) {
      const corner = [(1.0, 1.0), (-1.0, 1.0), (-1.0, -1.0), (1.0, -1.0)];
      final c = corner[(dir + (wantGarden ? 2 : 1)) % 4];
      // Lo que mide de medio ancho la copa más ancha de un árbol de [size]:
      // ver [Yard.treeAt].
      const copa = 0.41 * 1.14;
      var size = math.min(plotPitch * 0.34, 1.05);
      // Hasta dónde puede llegar sin meterse en lo del vecino.
      final tope = plotPitch * 0.72;
      if (half + 0.05 + 2 * copa * size > tope) {
        size = (tope - half - 0.05) / (2 * copa);
      }
      final off = half + 0.05 + copa * size;
      final x = b.cx + c.$1 * off;
      final z = b.cz + c.$2 * off;
      if (size >= 0.4 && !_inPlaza(x, z, size * 0.6)) {
        b.treeX = x;
        b.treeZ = z;
        b.treeSize = size;
      }
    }
  }

  List<Spec> _piecesOf(TownBuilding b) {
    final s = b.seed;
    // Every building sits a little differently on its plot, so a grid of them
    // never lines up into a barracks. A landmark sits square: it is the thing
    // the street is arranged around, not one more house on it.
    final jitter = b.isLandmark ? 0.0 : 0.22;
    // Un monumento se levanta en sus propias proporciones: ver [Landmark.rigid].
    // Y mirando de frente, además — una cruz que unas veces cae de canto y
    // otras de perfil es la misma cruz torcida.
    final propio = b.landmark?.rigid ?? false;
    // Y toda obra se arma en el sentido en que está escrita.
    //
    // Las recetas se escriben con lo largo a lo ancho —una arcada de diez es
    // diez a lo ancho salvo que diga lo contrario—, y el sentido al azar es
    // cosa de las casas corrientes, para que una calle no salga en fila. A
    // una obra el azar le giraba las arcadas, las escaleras y las ruedas que
    // no dicen su sentido, pero no le movía nada de sitio: en la mitad de los
    // pueblos el coso tenía dos lienzos de arcada cruzándole la arena por el
    // medio, y el taller de obras —que la arma siempre derecha— no lo
    // enseñaba.
    final derecha = b.isLandmark;
    // Y lo apretadas que van las grandes: ver [Landmark.scale].
    final aprieto = b.landmark?.scale ?? 1.0;
    final m = Mason(
      b.cx + hashRange(-jitter, jitter, s, 3),
      b.cz + hashRange(-jitter, jitter, s, 4),
      s,
      derecha ? true : hash01(s, 5) < 0.5,
      spread: (propio ? 1.0 : character.spread) * aprieto,
      storey: (propio ? 1.0 : character.storey) * aprieto,
      pitch: propio ? 1.0 : character.pitch,
      size: aprieto,
      objectSpread: propio ? 1.0 : TownCharacter.reference.spread,
      objectStorey: propio ? 1.0 : TownCharacter.reference.storey,
    );

    final mark = b.landmark;
    if (mark != null) {
      mark.build(m);
      return _straw(b, m.finish(mark.cost));
    }

    // An ordinary house, in the units every recipe is written in. What makes
    // it a Sierra house or a Ribera house is the mason, not this.
    //
    // The spread here is deliberately narrow — a house differs from its
    // neighbour by a twentieth, not by a fifth. It used to be ±11%, which is
    // the same size as the difference between two whole regions, so standing
    // in a street you could not tell which region you were in: the noise was
    // as loud as the signal. A town is houses that agree with each other.
    final wide = hashRange(1.52, 1.74, s, 6);
    final deep = hashRange(1.44, 1.64, s, 7);
    final storey = hashRange(0.96, 1.06, s, 8);
    const pitch = 1.0;

    switch (b.kind!) {
      case BuildingKind.shed:
        m.floor(wide * 0.8, deep * 0.8, storey * 0.78);
        m.roof(wide * 0.86, deep * 0.86, 0.42 * pitch);
      case BuildingKind.cottage:
        m.floor(wide, deep, storey);
        m.roof(wide + 0.16, deep + 0.16, 0.62 * pitch);
        m.chimney(0.26, 0.75, dx: wide * 0.28, dz: deep * 0.18);
      case BuildingKind.workshop:
        m.floor(wide, deep, storey);
        m.floor(wide, deep, storey * 0.85);
        m.roof(wide + 0.16, deep + 0.16, 0.58 * pitch);
      case BuildingKind.house:
        m.floor(wide, deep, storey);
        m.floor(wide, deep, storey * 0.92);
        m.roof(wide + 0.18, deep + 0.18, 0.7 * pitch);
        m.chimney(0.28, 0.9, dx: -wide * 0.3, dz: deep * 0.2);
        m.dormer(0.5, 0.42, dz: deep * 0.28);
      case BuildingKind.granary:
        m.plinth(wide + 0.3, deep + 0.3, 0.34);
        m.floor(wide, deep, storey * 1.15);
        m.floor(wide, deep, storey);
        m.roof(wide + 0.22, deep + 0.22, 0.78 * pitch);
        m.dormer(0.42, 0.4, dz: -deep * 0.28);
      case BuildingKind.townhouse:
        m.plinth(wide + 0.22, deep + 0.22, 0.28);
        m.floor(wide, deep, storey);
        m.floor(wide, deep, storey * 0.95);
        m.floor(wide, deep, storey * 0.9);
        m.roof(wide + 0.2, deep + 0.2, 0.72 * pitch);
        m.dormer(0.46, 0.4, dz: deep * 0.26);
      case BuildingKind.inn:
        m.floor(wide * 1.15, deep, storey * 1.1);
        m.floor(wide * 1.15, deep, storey);
        m.roof(wide * 1.25, deep + 0.2, 0.72 * pitch);
        // The side wing stands on the ground beside the inn, not on its roof.
        m.box(
          PieceKind.floor,
          wide * 0.6,
          deep * 0.7,
          storey * 0.9,
          dx: wide * 0.8,
          ridge: true,
          at: 0,
        );
        m.roof(
          wide * 0.66,
          deep * 0.76,
          0.44,
          dx: wide * 0.8,
          at: storey * 0.9,
          along: !m.alongX,
        );
        m.chimney(0.3, 1.0, dx: -wide * 0.4);
        m.chimney(0.26, 0.8, dx: wide * 0.2);
    }

    return _straw(b, m.finish(b.cost));
  }
}

/// Lo que la paja de [roof] queda por encima de unas tejas del mismo tejado
/// en el punto ([x], [z]): cero fuera de él. Las mismas cuentas que
/// `thatchFaces` —el alero levantado y el lomo enrollado— contra las de un
/// tejado a dos aguas.
double _thatchOver(Spec roof, double x, double z) {
  final dx = (x - roof.cx).abs(), dz = (z - roof.cz).abs();
  if (dx > roof.w / 2 || dz > roof.d / 2) return 0;
  final rise = roof.y1 - roof.y0;
  final across = roof.alongX ? roof.d : roof.w;
  final t = roof.alongX ? dz : dx;
  final medio = across / 2;
  final tejas = rise * (1 - t / medio);
  final lip = math.min(rise * 0.30, across * 0.11);
  final roll = across * 0.06;
  final paja = t <= roll
      ? rise
      : lip + (rise - lip) * (1 - (t - roll) / (medio - roll));
  return math.max(0.0, paja - tejas);
}
