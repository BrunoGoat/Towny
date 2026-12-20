import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;

import '../core/math3.dart';
import '../data/character.dart';
import 'bsp.dart';
import 'solid.dart';
import 'solids.dart';
import 'town.dart';

/// One cluster of built things that has to be ordered from the inside.
///
/// Almost always this is a single solid — a wall, a roof, one stake of a
/// fence. Things only share a cluster when their boxes overlap on all three
/// axes at once, which is the one case where no plane separates them: a
/// chimney and the roof it comes out of, a dormer astride its slope. Those get
/// cut apart in a tree of their own; everything else stays whole.
class BuiltCluster {
  BuiltCluster(
    this.key,
    this.bounds,
    this.tree,
    this.members,
    this.source, {
    this.cutFrom,
  }) : faces = tree.facets;

  /// The achievements it is made of. A name to look a knot up by and nothing
  /// more: two different knots can be made of the same achievements, so what
  /// says one has not changed since the last piece was laid is its faces.
  final String key;

  /// El grupo del que se cortó éste, si es la mitad de uno partido por un
  /// plano: ver [_wedge]. Es lo que dice que una mitad guardada es la de
  /// *este* grupo y no la de otro que se llama igual.
  final BuiltCluster? cutFrom;

  final Aabb bounds;
  final BspTree tree;

  /// Which achievements stand in here, so the detail budget can be spent on
  /// whole buildings instead of half-drawn ones.
  final Set<int> members;

  /// The faces as they were before the tree cut any of them, kept so that a
  /// cluster which later has to join another one is built from whole faces
  /// rather than from somebody else's offcuts.
  final List<Facet> source;

  /// How many faces it costs to paint, cuts included.
  final int faces;

  int get pieces => members.length;
}

/// A place in the order: either something to paint, or a plane with more
/// order on each side of it.
sealed class Order {
  Aabb get bounds;

  /// Si de aquí para abajo hay mampostería, o sólo lo que mueve el viento.
  /// Es lo que dice con qué rama va la pieza que se está colocando donde no
  /// hay plano que las separe: ver [walkOrderRiders].
  bool get masonry;
}

class OrderLeaf extends Order {
  OrderLeaf(this.bounds, {this.cluster, this.weather = -1});
  @override
  final Aabb bounds;

  /// Masonry, or -1 and a piece index for the things that move with the wind.
  final BuiltCluster? cluster;
  final int weather;

  @override
  bool get masonry => cluster != null;
}

/// A plane, and everything on each side of it.
///
/// Nothing straddles it, so which side is nearer is decided by which side the
/// camera is on and by nothing else. That is what makes the order exact rather
/// than sorted, and it is also what makes it impossible for three things to
/// hide each other in a ring — which is a real thing that happens with boxes,
/// and which the old distance sort had no answer to at all.
class OrderSplit extends Order {
  OrderSplit(this.axis, this.at, this.low, this.high, this.bounds)
    : masonry = low.masonry || high.masonry;
  final int axis;
  final double at;
  final Order low, high;
  @override
  final Aabb bounds;
  @override
  final bool masonry;
}

/// Two things with no plane to put between them, painted one after the other.
///
/// The one place left where the order is settled by a rule rather than by
/// geometry, and it is reached only when no plane separates anything in a
/// batch at all. Masonry never ends up here — anything that interleaves is cut
/// apart into a single tree instead — so what this holds is the crops, the
/// water and the flags, which lie flat on the ground or fly over the roofs and
/// do not hide one another.
class OrderBoth extends Order {
  OrderBoth(this.first, this.then, this.bounds)
    : masonry = first.masonry || then.masonry;
  final Order first, then;
  @override
  final Aabb bounds;
  @override
  final bool masonry;
}

/// A town's masonry, cut and filed once for the count of pieces it holds.
class BuiltTown {
  BuiltTown(
    this.root,
    this.clusters,
    this.weather,
    this.weatherBox,
    this.bounds,
    this.placed,
    this.sign, {
    this.knots = const [],
    this.solid = const [],
    this.board = const [],
    this.notices = const [],
    this.casters = const [],
  });

  /// La sombra de todo lo que se archivó como mueble —la plaza, la fuente,
  /// el tablón, los huertos, los árboles de las parcelas—, apuntada al
  /// archivarlo. Ver [ShadowCaster]: lo que se archive mañana entra solo.
  final List<ShadowCaster> casters;

  /// Las caras de la plancha del tablón, que son las que llevan los papeles.
  ///
  /// Se guardan para poder cambiar los papeles de hueco sin volver a levantar
  /// el pueblo: ver [renotice].
  final List<Facet> board;

  /// Qué papeles tiene puestos ahora mismo lo que está archivado.
  List<int> notices;

  /// Las cajas macizas archivadas hasta aquí, con la pieza que las puso.
  ///
  /// Se guardan para que el pueblo pueda seguir creciendo de a una pieza sin
  /// perder lo que ya sabía: una cara nueva se mide contra todo lo que había
  /// antes, y lo que había antes no se vuelve a levantar.
  final List<Massive> solid;
  final Order? root;
  final List<BuiltCluster> clusters;

  /// Los grupos que hubo que fundir por no haber plano que los separase.
  ///
  /// Se guardan aparte porque no son grupos del pueblo sino del árbol de
  /// orden, y porque **son lo más caro que hay aquí**: cortar unos miles de
  /// caras en un solo árbol. Guardarlos es lo que hace que poner una pieza no
  /// vuelva a cortarlos todos: el mundo sólo crece, así que un enredo hecho de
  /// las mismas caras es el mismo enredo y su árbol sigue valiendo. De las
  /// mismas *caras*, no de las mismas piezas: ver [_knot].
  final List<BuiltCluster> knots;

  /// The pieces that only blow in the wind, which carry no masonry and are
  /// painted by hand every frame.
  final List<int> weather;
  final List<Aabb> weatherBox;

  final Aabb? bounds;
  final int placed;

  /// What town, and how far along, this was built for.
  final int sign;
}

/// La llave para archivar también lo enterrado, que existe **para poder
/// demostrar que no se nota**: la prueba levanta el mismo pueblo con ella y
/// sin ella, lo pinta las dos veces y exige que no cambie ni un píxel. Fuera
/// de esa prueba no la toca nadie.
bool buryHidden = true;

/// Tira los pueblos guardados. Sólo hace falta en las pruebas, que levantan
/// el mismo pueblo dos veces con reglas distintas y no pueden quedarse con el
/// de antes.
void forgetTowns() => _cache.clear();

/// Una caja maciza ya archivada, y de qué pieza es.
class Massive {
  const Massive(this.box, this.piece);
  final Aabb box;
  final int piece;
}

/// Si este sólido es una caja recta: seis caras y todas a escuadra.
///
/// Sólo contra ésas se mide lo que se tapa, y es a propósito. Un cuerpo recto
/// **es** su caja envolvente, así que «esta cara está contra ella» quiere
/// decir «esta cara está contra piedra maciza» y no hay que discutirlo. De un
/// tejado a dos aguas o de un cuerpo cualquiera no se puede decir lo mismo con
/// su caja, y de los que no se puede decir, no se dice.
bool _straight(Solid s) {
  if (s.faces.length != 6) return false;
  for (final f in s.faces) {
    final a = f.n.x.abs(), b = f.n.y.abs(), c = f.n.z.abs();
    if (math.max(a, math.max(b, c)) < 0.999) return false;
  }
  return true;
}

/// Todo lo que hace falta para levantar un pueblo, y nada que no se pueda
/// mandar a otro hilo.
///
/// Un plano no se puede mandar: lleva dentro el catálogo de obras, y una obra
/// es una receta, o sea una función. Pero un plano **se deriva** de estos ocho
/// datos y siempre sale el mismo, así que se manda el encargo y el plano se
/// levanta del otro lado. Dos planos construidos con el mismo encargo son el
/// mismo plano pieza por pieza, que es lo que permite que el pueblo que vuelve
/// encaje con el que espera aquí.
class TownOrder {
  const TownOrder({
    required this.placed,
    required this.character,
    required this.cx,
    required this.cz,
    required this.chronicle,
    required this.folk,
    required this.notices,
    required this.seed,
  });

  final int placed;
  final int character;
  final double cx, cz;
  final List<String> chronicle, folk;
  final List<int> notices;
  final int seed;

  TownLayout get layout => TownLayout(
    placed,
    TownCharacter.byOrder(character),
    cx: cx,
    cz: cz,
    chronicle: chronicle,
    folk: folk,
    notices: notices,
    seed: seed,
  );
}

/// Los encargos que están en el horno, para no pedir dos veces el mismo.
final Map<String, Future<void>> _warming = {};

/// Levanta el pueblo **en otro hilo** y lo deja guardado.
///
/// Cortar y ordenar un pueblo de doscientas piezas cuesta doscientos ochenta
/// milisegundos, y hasta ahora se pagaban en el primer fotograma que lo pedía:
/// al abrir la app, la pantalla se quedaba quieta ese rato. No hay forma de
/// que eso sea barato —es la mitad del trabajo de todo el motor— pero sí de
/// que no sea el hilo de la pantalla el que lo pague.
///
/// Cuando vuelve, queda en la misma caché de siempre, así que el primer
/// fotograma que pregunte lo encuentra hecho y no construye nada. Si algo
/// sale mal del otro lado no pasa nada: la caché sigue vacía y el fotograma
/// lo levanta como lo levantaba antes.
Future<void> warmTown(TownOrder order) {
  final key = _keyOf(order.cx, order.cz, order.character);
  final ya = _warming[key];
  if (ya != null) return ya;
  final hecho = _cache[key];
  if (hecho != null && hecho.placed == order.placed) return Future.value();
  // En la web no hay otros hilos: `Isolate.run` revienta en el acto, y
  // reventaba el arranque entero —lo de después no llegaba a hacerse, sonido
  // incluido—. Allí no se adelanta nada y el primer fotograma levanta el
  // pueblo como lo levantaba antes.
  if (kIsWeb) return Future.value();
  // Y envuelto: si algún día falla al arrancar en vez de después, que caiga en
  // el `catchError` de abajo y no en la cara de quien lo pidió.
  final trabajo =
      Future.sync(
            () => Isolate.run(() => _build(order.layout, order.placed, null)),
          )
          .then((built) {
            if (built.placed == order.placed) _cache[key] = built;
          })
          .catchError((Object _) {})
          // **Con llaves, y no con flecha.** `_warming.remove` devuelve lo que
          // quitó, que es este mismo futuro; y `whenComplete` espera al futuro
          // que le devuelvan antes de completarse. Escrito con flecha, la
          // limpieza se quedaba esperándose a sí misma y el encargo no volvía
          // nunca. Tardó en aparecer porque no falla: se cuelga.
          .whenComplete(() {
            _warming.remove(key);
          });
  _warming[key] = trabajo;
  return trabajo;
}

/// Kept from one achievement to the next, so laying a piece re-files that
/// piece's own corner of the town and leaves the rest of it alone. Layouts are
/// thrown away and rebuilt whenever their count moves, which is why the cache
/// is keyed by where the town stands rather than by the object.
final Map<String, BuiltTown> _cache = {};

/// Bajo qué nombre se guarda un pueblo: dónde está y de qué comarca es.
///
/// Una sola función porque lo preguntan dos: el que lo levanta aquí y el que
/// lo encarga a otro hilo. Con dos copias de la misma cadena, el día que una
/// cambie el pueblo que vuelve del otro hilo se guardaría bajo un nombre que
/// nadie busca — y no se rompería nada, que es lo peor que puede pasar.
String _keyOf(double cx, double cz, int character) => '$cx,$cz,$character';

/// Vuelve a clavar los papeles del tablón donde dice [layout], si se movieron.
///
/// **Por qué esto no rehace el pueblo.** Los papeles son calcomanías sobre la
/// cara de la plancha: se pintan justo después de ella y no se ordenan contra
/// nada, así que no tienen caja, no entran en ningún corte y no mueven un solo
/// vértice. Mover uno de hueco es cambiar una lista de cuatro rectángulos.
///
/// Entraban en la firma del pueblo, y por eso arrastrar un papel volvía a
/// cortar y ordenar el pueblo entero —ciento veinte milisegundos con cuarenta
/// piezas, trescientos con trescientas— para enseñar lo mismo con dos
/// rectángulos en otro sitio.
void renotice(BuiltTown town, TownLayout layout) {
  if (town.board.isEmpty) return;
  final quiere = layout.notices;
  final tiene = town.notices;
  if (quiere.length == tiene.length) {
    var igual = true;
    for (var i = 0; i < quiere.length; i++) {
      if (quiere[i] != tiene[i]) {
        igual = false;
        break;
      }
    }
    if (igual) return;
  }
  final papeles = NoticeBoard.sheetsAt(layout.cx, layout.cz, quiere);
  for (final f in town.board) {
    f.decals = papeles;
  }
  town.notices = [...quiere];
}

BuiltTown builtTown(TownLayout layout, int placed) {
  final key = _keyOf(layout.cx, layout.cz, layout.character.order);
  final had = _cache[key];
  if (had != null &&
      had.placed == placed &&
      had.sign == _sign(layout, placed)) {
    renotice(had, layout);
    return had;
  }
  // Carried forward only when the town really is the same town one piece
  // longer. Two different structures can stand in the same spot — the
  // exhibition hall puts a hundred and nineteen of them at the origin, one
  // after another — and building the second one on top of the first's masonry
  // would be a very quiet way of going very wrong.
  final seed =
      had != null &&
          had.placed <= math.min(placed, layout.pieces.length) &&
          had.sign == _sign(layout, had.placed)
      ? had
      : null;
  final made = _build(layout, placed, seed);
  // Un pueblo arrastrado del anterior se trae sus caras de tablón, que son las
  // de antes: puede que los papeles ya no estén donde dicen.
  renotice(made, layout);
  if (_cache.length > 24) _cache.clear();
  _cache[key] = made;
  return made;
}

/// A cheap fingerprint of the first [upto] pieces, so a town carried over from
/// the last frame can be shown to be the same town.
int _sign(TownLayout layout, int upto) {
  final n = math.min(upto, layout.pieces.length);
  // **Una vez por pueblo y por cuenta de piezas, no una vez por pregunta.**
  // Las piezas de un [TownLayout] se escriben al hacerlo y no cambian más,
  // así que su firma tampoco. Se volvía a sacar entera —nueve cuentas por
  // pieza— cada vez que alguien pedía el pueblo, y el fotograma lo pide
  // media docena de veces por pueblo: con cuatro pueblos de trescientas
  // piezas se iba en esto una de cada veinte partes de pintar.
  final hecha = _signed[layout];
  if (hecha != null && hecha.$1 == n) return hecha.$2;
  var h = 0x811c9dc5;
  void feed(int v) {
    h = ((h ^ v) * 0x01000193) & 0x3fffffff;
  }

  feed(n);
  // Si esto es un pueblo o una estructura sola sobre su peana.
  //
  // Hacía falta desde que la plaza existe con cero piezas: el expositor planta
  // lo suyo en el origen y el primer pueblo del valle también está en el
  // origen, así que con la misma comarca y las mismas piezas compartían llave
  // **y** firma, y el segundo en preguntar se llevaba el pueblo del primero.
  // Antes daba igual porque con cero piezas los dos estaban vacíos. Lo
  // encontró un test que no iba a esto.
  feed(layout.solo ? 7919 : 104729);
  // Los papeles del tablón **no** entran aquí, aunque se vean.
  //
  // Entraban, y por eso mover un papel de hueco volvía a cortar y a ordenar el
  // pueblo entero: ciento veinte milisegundos con cuarenta piezas y trescientos
  // con trescientas, cada vez que alguien arrastra un papel. Y no hacía falta
  // para nada: los papeles son calcomanías sobre la cara de la plancha, así
  // que mover uno no mueve ni un vértice ni cambia una sola caja. Lo que hay
  // que rehacer es la lista de calcomanías de esa cara, y eso lo hace
  // [renotice] en un pestañeo.
  for (var i = 0; i < n; i++) {
    final p = layout.pieces[i];
    feed(p.kind.index);
    feed(p.alongX ? 1 : 2);
    feed(p.building);
    for (final v in [p.cx, p.cz, p.w, p.d, p.y0, p.y1]) {
      feed((v * 8192).round());
    }
  }
  _signed[layout] = (n, h);
  return h;
}

/// La última firma que se le sacó a cada pueblo: cuántas piezas y cuál.
final Expando<(int, int)> _signed = Expando('firma');

BuiltTown _build(TownLayout layout, int placed, BuiltTown? before) {
  final take = math.min(placed, layout.pieces.length);

  // What is to be filed: every closed solid, and every cluster already filed
  // last time that can simply be carried over. A town is append-only, so
  // laying a piece changes one corner of one building and nothing else — and
  // re-cutting the other two hundred houses to find that out would be the most
  // expensive way imaginable of learning nothing.
  final faces = <List<Facet>>[];
  final bounds = <Aabb>[];
  final held = <Set<int>>[];
  final kept = <BuiltCluster?>[];
  final weather = <int>[];
  final weatherBox = <Aabb>[];
  var from = 0;
  final sombras = <ShadowCaster>[];
  if (before != null && before.placed <= take && before.clusters.isNotEmpty) {
    from = before.placed;
    sombras.addAll(before.casters);
    for (final c in before.clusters) {
      faces.add(c.source);
      bounds.add(c.bounds);
      held.add(c.members);
      kept.add(c);
    }
    weather.addAll(before.weather);
    weatherBox.addAll(before.weatherBox);
  }

  // **Las caras que no se ven nunca no se archivan.**
  //
  // Un pueblo es piedra apilada: el suelo de un piso está contra el techo del
  // de abajo, la casa apoya en su zócalo, el zócalo apoya en la tierra. Todas
  // esas caras se cortaban, se ordenaban, se proyectaban y se pintaban, y
  // ninguna se ha visto jamás. Medido sobre un pueblo de doscientas piezas
  // son **una de cada cuatro**.
  //
  // Dos reglas, las dos exactas:
  //
  // 1. La cara que mira hacia abajo y está en la tierra. La cámara no baja del
  //    horizonte —el ángulo está limitado por encima de cero— así que el culo
  //    de lo que está apoyado en el suelo no se puede ver desde ningún sitio.
  // 2. La cara pegada contra una caja maciza que la cubre entera. Si del otro
  //    lado hay piedra hasta más allá de sus bordes, lo que la tapa es la
  //    piedra, y da igual desde dónde se mire.
  //
  // **Y sólo tapa lo que es más viejo que ella.** No es una cautela: la pieza
  // que está cayendo se dibuja aparte, levantada en el aire, y si hubiera
  // dejado un agujero debajo al archivarse, ese agujero se vería durante todo
  // el vuelo. La que cae es siempre la última, así que con esta regla nunca es
  // la que tapa a nadie.
  final macizos = <Massive>[];
  final rejilla = <int, List<int>>{};
  if (before != null && before.placed <= take) {
    macizos.addAll(before.solid);
  }
  void indexar(int at) {
    final b = macizos[at].box;
    for (var x = (b.x0 / 6).floor(); x <= (b.x1 / 6).floor(); x++) {
      for (var z = (b.z0 / 6).floor(); z <= (b.z1 / 6).floor(); z++) {
        rejilla.putIfAbsent(x * 100003 + z, () => <int>[]).add(at);
      }
    }
  }

  for (var i = 0; i < macizos.length; i++) {
    indexar(i);
  }

  /// Si esta cara está enterrada y no hace falta archivarla.
  bool enterrada(Facet f, int piece) {
    var x0 = double.infinity, y0 = double.infinity, z0 = double.infinity;
    var x1 = -double.infinity, y1 = -double.infinity, z1 = -double.infinity;
    for (final q in f.v) {
      if (q.x < x0) x0 = q.x;
      if (q.y < y0) y0 = q.y;
      if (q.z < z0) z0 = q.z;
      if (q.x > x1) x1 = q.x;
      if (q.y > y1) y1 = q.y;
      if (q.z > z1) z1 = q.z;
    }
    if (f.n.y < -0.999 && y1 <= 0.002) return true;
    final eje = f.n.x.abs() > 0.999
        ? 0
        : f.n.y.abs() > 0.999
        ? 1
        : f.n.z.abs() > 0.999
        ? 2
        : -1;
    if (eje < 0) return false;
    final hacia = switch (eje) {
      0 => f.n.x,
      1 => f.n.y,
      _ => f.n.z,
    };
    final plano = switch (eje) {
      0 => x0,
      1 => y0,
      _ => z0,
    };
    final vistos = <int>{};
    for (var cx = (x0 / 6).floor(); cx <= (x1 / 6).floor(); cx++) {
      for (var cz = (z0 / 6).floor(); cz <= (z1 / 6).floor(); cz++) {
        for (final at in rejilla[cx * 100003 + cz] ?? const <int>[]) {
          if (!vistos.add(at)) continue;
          final m = macizos[at];
          if (m.piece > piece) continue;
          final b = m.box;
          final borde = hacia < 0
              ? switch (eje) {
                  0 => b.x1,
                  1 => b.y1,
                  _ => b.z1,
                }
              : switch (eje) {
                  0 => b.x0,
                  1 => b.y0,
                  _ => b.z0,
                };
          if ((borde - plano).abs() > 1e-3) continue;
          final cubre = switch (eje) {
            0 =>
              b.y0 <= y0 + 1e-4 &&
                  b.y1 >= y1 - 1e-4 &&
                  b.z0 <= z0 + 1e-4 &&
                  b.z1 >= z1 - 1e-4,
            1 =>
              b.x0 <= x0 + 1e-4 &&
                  b.x1 >= x1 - 1e-4 &&
                  b.z0 <= z0 + 1e-4 &&
                  b.z1 >= z1 - 1e-4,
            _ =>
              b.x0 <= x0 + 1e-4 &&
                  b.x1 >= x1 - 1e-4 &&
                  b.y0 <= y0 + 1e-4 &&
                  b.y1 >= y1 - 1e-4,
          };
          if (cubre) return true;
        }
      }
    }
    return false;
  }

  /// Archiva un sólido: poda lo que no se va a ver y apunta su caja.
  void file(Solid solid, Aabb box, Set<int> mine) {
    final visibles = buryHidden
        ? <Facet>[
            for (final f in solid.faces)
              if (!enterrada(f, solid.piece)) f,
          ]
        : solid.faces;
    if (_straight(solid)) {
      macizos.add(Massive(box, solid.piece));
      indexar(macizos.length - 1);
    }
    if (visibles.isEmpty) return;
    faces.add(visibles);
    bounds.add(box);
    held.add(mine);
    kept.add(null);
  }

  /// Files one lot of furniture: not a piece, so it belongs to no achievement.
  void furnish(
    List<Solid> solids, {
    bool board = false,
    double Function(Aabb box)? tono,
  }) {
    for (final solid in solids) {
      final box = Aabb.of(solid.faces);
      if (box == null) continue;
      asFurniture(solid, box);
      if (board) asBoard(solid);
      final sombra = casterOfSolid(solid);
      if (sombra != null) {
        sombras.add(tono == null ? sombra : (pts: sombra.pts, k: tono(box)));
      }
      file(solid, box, const <int>{});
    }
  }

  // La plaza y sus dos muebles. Nada de esto es una pieza ni se gana: está
  // desde el primer logro, en el claro alrededor del cual se reparten los
  // solares, y se archiva con todo lo demás para que una casa por delante lo
  // tape igual que tapa cualquier otra cosa.
  //
  // El enlosado primero, que es lo que dice dónde está el centro desde
  // cualquier punto del pueblo; después el tablón, que es lo que el pueblo
  // dice de vos.
  //
  // **Desde que se funda, no desde la primera pieza.** Antes hacía falta que
  // hubiera al menos una pieza puesta, y eso era una plaza que aparecía de la
  // nada a la vez que la primera casa. Un pueblo se funda con su plaza: es el
  // claro alrededor del cual se reparten los solares, y existe antes que
  // cualquier cosa que se levante en ellos.
  // Las caras que llevan los papeles, apuntadas al pasar: es lo que permite
  // cambiarlos de hueco después sin tocar nada más. Ver [renotice].
  var tablon = before?.board ?? const <Facet>[];
  if (from == 0 && !layout.solo) {
    furnish(
      Plaza.solidsAt(
        layout.cx,
        layout.cz,
        TownLayout.plazaReach,
        grass: layout.character.lawn.toARGB32(),
        mata: layout.character.order,
      ),
      // La fuente echa dos sombras: oscura la del pilón de abajo, y clara
      // —la misma que la del agua— la de lo que asoma por encima: el pilar,
      // la taza y el caño, que se leen junto con el agua que cae.
      tono: (b) => Plaza.isFountainTop(b, layout.cx, layout.cz)
          ? Plaza.waterShadow
          : 1.0,
    );
    furnish(PlazaBench.solidsAt(layout.cx, layout.cz));
    final board = NoticeBoard.solidsAt(
      layout.cx,
      layout.cz,
      sheets: layout.notices,
    );
    tablon = [
      for (final s in board)
        for (final f in s.faces)
          if (f.decals != null) f,
    ];
    furnish(board, board: true);
  }

  for (var i = from; i < take; i++) {
    final piece = layout.pieces[i];
    // The plot's yard arrives with the house that stands on it — on its first
    // achievement, once, which is what keeps it out of the way of building the
    // world one piece at a time.
    final b = piece.building;
    if (b >= 0 && b < layout.buildings.length) {
      final lot = layout.buildings[b];
      if (lot.firstPiece == i) {
        if (lot.yardSize > 0) {
          furnish(Yard.gardenAt(lot.yardX, lot.yardZ, lot.yardSize, lot.seed));
        }
        if (lot.treeSize > 0) {
          furnish(
            Yard.treeAt(lot.treeX, lot.treeZ, lot.treeSize, lot.seed ^ 0x5bd1),
          );
        }
      }
    }
    if (hasWeather(piece.kind)) {
      weather.add(i);
      if (piece.kind == PieceKind.sail) {
        // **Las aspas son un disco plano, y con esto se ordenan como tal.**
        //
        // Aquí estaba el fallo que se veía desde detrás del molino: la caja
        // con la que se ordenan las aspas se inflaba lo que miden de ancho en
        // las dos direcciones del suelo, así que un aspa de cuatro metros
        // llevaba una caja de doce por doce alrededor de la torre. Una caja
        // que se traga al edificio no se puede separar de él con ningún
        // plano, y sin plano que los separe el orden entre los dos lo decide
        // el azar: de frente salía bien y de espaldas las aspas se pintaban
        // **encima** de la torre, cruzándola de lado a lado.
        //
        // Lo que se dibuja es un disco en un plano, a dieciséis centímetros
        // por delante del centro de la pieza. Ésa es su caja: ancha y alta
        // como el disco, y **plana**, porque las cuatro aspas se dibujan con
        // los cuatro vértices en la misma zeta y no hay nada fuera de ese
        // plano. Con eso sí hay plano que las separe de la torre, y desde
        // atrás la torre las tapa.
        //
        // Delgada además por una razón de dibujo: cuanto más fina la caja, más
        // cerca de la pared se pueden poner las aspas sin que se pierda el
        // plano que las separa — y unas aspas que giran a medio metro de la
        // torre son unas aspas volando.
        const grosor = 0.06;
        final cz = (piece.z0 + piece.z1) / 2 + (piece.alongX ? -0.16 : 0.16);
        weatherBox.add(
          Aabb(
            piece.x0,
            piece.y0,
            cz - grosor,
            piece.x1,
            piece.y1,
            cz + grosor,
          ),
        );
      } else {
        final reach = piece.kind == PieceKind.banner
            ? math.max(piece.w, piece.y1 - piece.y0)
            : 0.0;
        weatherBox.add(
          Aabb(
            piece.x0 - reach,
            piece.y0,
            piece.z0 - reach,
            piece.x1 + reach,
            piece.y1,
            piece.z1 + reach,
          ),
        );
      }
    }
    for (final solid in solidsOf(piece, place: layout.character)) {
      final b = Aabb.of(solid.faces);
      if (b == null) continue;
      for (final f in solid.faces) {
        f.piece = solid.piece;
        final d = f.decals;
        if (d != null) {
          for (final g in d) {
            g.piece = solid.piece;
          }
        }
      }
      file(solid, b, {solid.piece});
    }
  }
  if (faces.isEmpty && weather.isEmpty) {
    return BuiltTown(
      null,
      const [],
      weather,
      weatherBox,
      null,
      placed,
      _sign(layout, take),
      solid: macizos,
      board: tablon,
      notices: [...layout.notices],
      casters: sombras,
    );
  }

  // Grow the groups until no two of them overlap on all three axes. A box
  // sitting inside another box has no separating plane either, so it is not
  // enough to ask whether the pieces themselves run through one another: a
  // post standing clear of everything is still swallowed by the box round the
  // forge beside it, and that is a chance to get the order wrong.
  final n = faces.length;
  final owner = List<int>.generate(n, (i) => i);
  final box = List<Aabb>.of(bounds);
  int root(int k) {
    var r = k;
    while (owner[r] != r) {
      r = owner[r] = owner[owner[r]];
    }
    return r;
  }

  // Swept along x over the groups themselves, so two things at opposite ends
  // of the valley are never compared at all, and a group that has grown to
  // reach further left is still compared against what is now beside it.
  var moved = true;
  while (moved) {
    moved = false;
    final roots = <int>[];
    for (var i = 0; i < n; i++) {
      if (root(i) == i) roots.add(i);
    }
    roots.sort((a, b) => box[a].x0.compareTo(box[b].x0));
    for (var a = 0; a < roots.length; a++) {
      final i = roots[a];
      if (root(i) != i) continue;
      for (var b = a + 1; b < roots.length; b++) {
        final j = roots[b];
        if (box[j].x0 > box[i].x1) break;
        if (root(j) != j || root(i) != i) continue;
        if (!box[i].overlaps(box[j])) continue;
        owner[j] = i;
        box[i] = box[i].union(box[j]);
        moved = true;
      }
    }
  }

  final grouped = <int, List<int>>{};
  for (var i = 0; i < n; i++) {
    grouped.putIfAbsent(root(i), () => <int>[]).add(i);
  }

  final clusters = <BuiltCluster>[];
  for (final entry in grouped.entries) {
    final mine = entry.value;
    // A group that is one cluster and nothing else is the same cluster it was
    // before: it keeps its tree, cuts and all.
    if (mine.length == 1 && kept[mine.first] != null) {
      clusters.add(kept[mine.first]!);
      continue;
    }
    final source = <Facet>[];
    final members = <int>{};
    for (final i in mine) {
      source.addAll(faces[i]);
      members.addAll(held[i]);
    }
    final list = members.toList()..sort();
    clusters.add(
      BuiltCluster(
        list.join(','),
        box[entry.key],
        BspTree.build(source),
        members,
        source,
      ),
    );
  }

  final leaves = <OrderLeaf>[
    for (final c in clusters) OrderLeaf(c.bounds, cluster: c),
    for (var i = 0; i < weather.length; i++)
      OrderLeaf(weatherBox[i], weather: weather[i]),
  ];
  var whole = leaves.first.bounds;
  for (final l in leaves) {
    whole = whole.union(l.bounds);
  }
  final knots = <BuiltCluster>[];
  final again = <String, List<BuiltCluster>>{};
  for (final c in before?.knots ?? const <BuiltCluster>[]) {
    (again[c.key] ??= []).add(c);
  }
  return BuiltTown(
    _order(leaves, again, knots),
    clusters,
    weather,
    weatherBox,
    whole,
    placed,
    _sign(layout, take),
    knots: knots,
    solid: macizos,
    board: tablon,
    notices: [...layout.notices],
    casters: sombras,
  );
}

/// Files everything that stands in a town behind a series of planes.
///
/// Every plane has nothing straddling it, so at any node the near side and the
/// far side are decided by where the camera is and by nothing else. Between
/// separate buildings such a plane is simply the street between them and costs
/// nothing at all — no geometry is cut to make it. Only when no plane can be
/// found does anything get cut, and then it is cut once, here, and never
/// thought about again.
Order _order(
  List<OrderLeaf> leaves,
  Map<String, List<BuiltCluster>> again,
  List<BuiltCluster> knots,
) {
  if (leaves.length == 1) return leaves.first;
  final cut = _separator(leaves);
  var b = leaves.first.bounds;
  for (final l in leaves) {
    b = b.union(l.bounds);
  }
  if (cut == null) {
    // Ningún plano los separa **a todos a la vez**. Pero eso no quiere decir
    // que todos se enreden con todos: casi siempre son dos o tres edificios
    // metidos uno en otro y doscientas casas que no tienen nada que ver.
    //
    // Fundir el grupo entero por eso era cortar cuarenta mil caras para
    // resolver un enredo entre dos, y volver a hacerlo con cada pieza que
    // caía: novecientos milisegundos por logro en un pueblo de cinco años.
    // Así que primero se busca quién se enreda con quién —solaparse en los
    // tres ejes, propagado— y se funde cada nudo por separado. Con los nudos
    // hechos un bulto, el resto vuelve a separarse por planos, que es exacto y
    // no cuesta nada.
    final solid = [
      for (final l in leaves)
        if (l.cluster != null) l,
    ];
    if (solid.length > 1) {
      final parts = _knots(solid);
      if (parts.length > 1) {
        final next = <OrderLeaf>[
          for (final k in parts)
            if (k.length == 1) k.first else _tie(k, again, knots),
          for (final l in leaves)
            if (l.cluster == null) l,
        ];
        if (next.length < leaves.length) return _order(next, again, knots);
      }
    }

    // Y si nadie se enreda con nadie y aun así no hay plano, es un molinete:
    // cada edificio tapa la calle del de al lado, como las aspas, y ninguna
    // recta cruza el pueblo sin pisar alguno. Fundirlo todo en un árbol era
    // cortar cuarenta mil caras —dos segundos— con cada pieza que caía. Basta
    // con cortar en dos los pocos edificios que pisa la mejor recta.
    final cuna = _wedge(leaves, b, again, knots);
    if (cuna != null) return cuna;

    // No plane separates them: they interleave, so they are filed into one
    // tree, which settles it exactly at the cost of some cutting. Built from
    // whole faces rather than from anybody's offcuts.
    final source = <Facet>[];
    final members = <int>{};
    final under = <OrderLeaf>[];
    final over = <OrderLeaf>[];
    for (final l in leaves) {
      final c = l.cluster;
      if (c == null) {
        // Crops and water lie on the ground and go under everything; a flag
        // flies over the roofs and goes on top.
        (l.bounds.y1 <= 0.35 ? under : over).add(l);
        continue;
      }
      source.addAll(c.source);
      members.addAll(c.members);
    }
    Order? out;
    void after(Order o) => out = out == null ? o : OrderBoth(out!, o, b);
    for (final l in under) {
      after(l);
    }
    if (source.isNotEmpty) {
      // El mismo enredo que la última vez es el mismo árbol.
      //
      // Esto era lo caro de todo el archivado, y se pagaba entero en cada
      // pieza: cortar unos miles de caras en un solo árbol BSP, otra vez, para
      // llegar al mismo resultado. El mundo sólo crece, así que un enredo
      // hecho exactamente de las mismas caras no puede haber cambiado.
      final made = _knot(b, members, source, again);
      knots.add(made);
      after(OrderLeaf(made.bounds, cluster: made));
    }
    for (final l in over) {
      after(l);
    }
    return out ?? leaves.first;
  }
  final (axis, at, low, high) = cut;
  return OrderSplit(
    axis,
    at,
    _order(low, again, knots),
    _order(high, again, knots),
    b,
  );
}

/// Quién se enreda con quién: grupos de hojas que se solapan en los tres ejes,
/// propagado.
///
/// Dos cajas que no se solapan en algún eje tienen un plano entre ellas y no
/// hace falta cortar nada. Las que se solapan en los tres pueden estar una
/// dentro de otra, y ésas —y sólo ésas— hay que resolverlas cortando.
List<List<OrderLeaf>> _knots(List<OrderLeaf> leaves) {
  final n = leaves.length;
  final owner = List<int>.generate(n, (i) => i);
  int root(int k) {
    var r = k;
    while (owner[r] != r) {
      r = owner[r] = owner[owner[r]];
    }
    return r;
  }

  // Barrido por x, igual que el agrupado de más arriba: dos cosas en puntas
  // opuestas del pueblo no llegan a compararse.
  final by = List<int>.generate(n, (i) => i)
    ..sort((a, b) => leaves[a].bounds.x0.compareTo(leaves[b].bounds.x0));
  for (var a = 0; a < n; a++) {
    final i = by[a];
    final bi = leaves[i].bounds;
    for (var b = a + 1; b < n; b++) {
      final j = by[b];
      final bj = leaves[j].bounds;
      if (bj.x0 >= bi.x1) break;
      if (bi.y1 <= bj.y0 || bj.y1 <= bi.y0) continue;
      if (bi.z1 <= bj.z0 || bj.z1 <= bi.z0) continue;
      final ri = root(i), rj = root(j);
      if (ri != rj) owner[ri] = rj;
    }
  }
  final out = <int, List<OrderLeaf>>{};
  for (var i = 0; i < n; i++) {
    (out[root(i)] ??= []).add(leaves[i]);
  }
  return out.values.toList();
}

/// Un nudo, cortado en un solo árbol — o el que ya se cortó la vez pasada.
OrderLeaf _tie(
  List<OrderLeaf> knot,
  Map<String, List<BuiltCluster>> again,
  List<BuiltCluster> knots,
) {
  var b = knot.first.bounds;
  final source = <Facet>[];
  final members = <int>{};
  for (final l in knot) {
    b = b.union(l.bounds);
    final c = l.cluster!;
    source.addAll(c.source);
    members.addAll(c.members);
  }
  final made = _knot(b, members, source, again);
  knots.add(made);
  return OrderLeaf(made.bounds, cluster: made);
}

/// El árbol de un enredo: el de la última vez si es **el mismo enredo**, y si
/// no, uno nuevo.
///
/// «El mismo» quería decir «hecho de las mismas piezas», y eso no alcanza. Una
/// pieza no es un sólido: una empalizada son trece estacas, y cada estaca va a
/// parar al grupo de lo que tiene al lado. En el huerto de los monjes la misma
/// empalizada se enreda con dos cosas distintas, una a cada lado de la
/// puerta, y los dos nudos se llamaban igual — «9». Al poner la pieza
/// siguiente los dos pedían «el nudo 9 de antes» y a los dos se les daba el
/// mismo: unas estacas pintadas dos veces, las otras ninguna, y las repetidas
/// en el turno de las que faltaban, o sea por delante de lo que tenían
/// delante. Sólo pasaba levantando el pueblo pieza a pieza, que es como se
/// levanta de verdad; de una vez no hay «antes» y salía bien, y de una vez es
/// como lo miraba el barrido de ángulos.
///
/// Lo mismo le pasa a un nudo que se traga un árbol del jardín de al lado: el
/// árbol no es de ninguna pieza, así que el nudo crece sin cambiar de nombre.
///
/// Así que el nombre sólo sirve para buscar, y lo que decide son las caras:
/// tienen que ser exactamente las mismas, una por una. Las caras de lo que ya
/// está puesto no se vuelven a crear nunca —el mundo sólo crece—, así que
/// «las mismas» es identidad y no hay que comparar ni un vértice.
BuiltCluster _knot(
  Aabb bounds,
  Set<int> members,
  List<Facet> source,
  Map<String, List<BuiltCluster>> again,
) {
  final list = members.toList()..sort();
  final key = list.join(',');
  final had = again[key];
  if (had != null) {
    Set<Facet>? mine;
    for (final c in had) {
      if (c.source.length != source.length) continue;
      mine ??= Set<Facet>.identity()..addAll(source);
      if (c.source.every(mine.contains)) return c;
    }
  }
  return BuiltCluster(key, bounds, BspTree.build(source), members, source);
}

/// Un plano que casi nada pisa, con lo poco que pisa cortado en dos por él.
///
/// Para cuando no hay ninguno que no pise nada. Los edificios que lo cruzan se
/// parten por el plano —sólo ellos, que son dos o tres— y cada mitad va a su
/// lado: el orden sigue siendo exacto, porque a cada lado del plano no queda
/// nada que lo cruce. Lo que no es mampostería y cruza (un sembrado, una
/// bandera) va debajo o encima de todo, como en un nudo.
Order? _wedge(
  List<OrderLeaf> leaves,
  Aabb b,
  Map<String, List<BuiltCluster>> again,
  List<BuiltCluster> knots,
) {
  final solid = [
    for (final l in leaves)
      if (l.cluster != null) l,
  ];
  final n = solid.length;
  if (n < 6) return null;
  double lo(Aabb q, int axis) => axis == 0 ? q.x0 : q.z0;
  double hi(Aabb q, int axis) => axis == 0 ? q.x1 : q.z1;
  int below(List<double> sorted, double v, {required bool orEqual}) {
    var a = 0, z = sorted.length;
    while (a < z) {
      final m = (a + z) >> 1;
      if (orEqual ? sorted[m] <= v : sorted[m] < v) {
        a = m + 1;
      } else {
        z = m;
      }
    }
    return a;
  }

  int? bestAxis;
  var bestAt = 0.0, bestScore = double.infinity;
  final most = math.max(3, n ~/ 20), least = math.max(2, n ~/ 6);
  for (final axis in const [0, 2]) {
    final los = [for (final l in solid) lo(l.bounds, axis)]..sort();
    final his = [for (final l in solid) hi(l.bounds, axis)]..sort();
    for (final at in his) {
      // Los que quedan enteros abajo, enteros arriba, y los que pisa.
      final low = below(his, at, orEqual: true);
      final high = n - below(los, at, orEqual: false);
      final cross = n - low - high;
      if (cross > most || low < least || high < least) continue;
      final score = cross * 1000.0 + (low - high).abs();
      if (score < bestScore) {
        bestScore = score;
        bestAxis = axis;
        bestAt = at;
      }
    }
  }
  final axis = bestAxis;
  if (axis == null) return null;
  final at = bestAt;
  final normal = axis == 0 ? const V3(1, 0, 0) : const V3(0, 0, 1);

  final low = <OrderLeaf>[], high = <OrderLeaf>[];
  final under = <OrderLeaf>[], over = <OrderLeaf>[];
  for (final l in leaves) {
    final q = l.bounds;
    if (hi(q, axis) <= at) {
      low.add(l);
      continue;
    }
    if (lo(q, axis) >= at) {
      high.add(l);
      continue;
    }
    final c = l.cluster;
    if (c == null) {
      (q.y1 <= 0.35 ? under : over).add(l);
      continue;
    }
    final (front, back) = splitFacets(c.source, normal, at);
    for (final (half, side, list) in [(back, 'lo', low), (front, 'hi', high)]) {
      if (half.isEmpty) continue;
      final key = '${c.key}|$axis@${at.toStringAsFixed(4)}$side';
      final box = Aabb(
        axis == 0 && side == 'lo' ? q.x0 : (axis == 0 ? at : q.x0),
        q.y0,
        axis == 2 && side == 'lo' ? q.z0 : (axis == 2 ? at : q.z0),
        axis == 0 && side == 'hi' ? q.x1 : (axis == 0 ? at : q.x1),
        q.y1,
        axis == 2 && side == 'hi' ? q.z1 : (axis == 2 ? at : q.z1),
      );
      // La mitad de la última vez, si es la de **este** grupo. Sus caras no
      // sirven para reconocerla —las que cruzan el plano se cortan de nuevo
      // cada vez, y son otras—, pero el grupo entero sí: uno que no cambió es
      // el mismo objeto que antes, así que su mitad es la misma mitad.
      BuiltCluster? made;
      for (final k in again[key] ?? const <BuiltCluster>[]) {
        if (identical(k.cutFrom, c)) made = k;
      }
      made ??= BuiltCluster(
        key,
        box,
        BspTree.build(half),
        c.members,
        half,
        cutFrom: c,
      );
      knots.add(made);
      list.add(OrderLeaf(made.bounds, cluster: made));
    }
  }
  if (low.isEmpty || high.isEmpty) return null;
  Order out = OrderSplit(
    axis,
    at,
    _order(low, again, knots),
    _order(high, again, knots),
    b,
  );
  for (final l in under.reversed) {
    out = OrderBoth(l, out, b);
  }
  for (final l in over) {
    out = OrderBoth(out, l, b);
  }
  return out;
}

/// The most even plane that nothing straddles, or null when there is none.
(int, double, List<OrderLeaf>, List<OrderLeaf>)? _separator(
  List<OrderLeaf> leaves,
) {
  (int, double, List<OrderLeaf>, List<OrderLeaf>)? best;
  var bestScore = 1 << 30;
  for (var axis = 0; axis < 3; axis++) {
    double lo(OrderLeaf l) => switch (axis) {
      0 => l.bounds.x0,
      1 => l.bounds.y0,
      _ => l.bounds.z0,
    };
    double hi(OrderLeaf l) => switch (axis) {
      0 => l.bounds.x1,
      1 => l.bounds.y1,
      _ => l.bounds.z1,
    };
    final byHi = List<OrderLeaf>.of(leaves)
      ..sort((a, b) => hi(a).compareTo(hi(b)));
    // The smallest `lo` still to come, from each point in the sweep onward.
    final ahead = List<double>.filled(byHi.length, double.infinity);
    for (var i = byHi.length - 2; i >= 0; i--) {
      ahead[i] = math.min(ahead[i + 1], lo(byHi[i + 1]));
    }
    for (var k = 0; k < byHi.length - 1; k++) {
      final at = hi(byHi[k]);
      if (ahead[k] < at) continue;
      final score = ((k + 1) - (byHi.length - k - 1)).abs();
      if (score < bestScore) {
        bestScore = score;
        best = (axis, at, byHi.sublist(0, k + 1), byHi.sublist(k + 1));
      }
    }
  }
  return best;
}

/// Walks the order from where the camera stands, farthest first.
void walkOrder(Order node, V3 eye, void Function(OrderLeaf) visit) {
  if (node is OrderLeaf) {
    visit(node);
    return;
  }
  if (node is OrderBoth) {
    walkOrder(node.first, eye, visit);
    walkOrder(node.then, eye, visit);
    return;
  }
  final split = node as OrderSplit;
  final e = switch (split.axis) {
    0 => eye.x,
    1 => eye.y,
    _ => eye.z,
  };
  final near = e >= split.at ? split.high : split.low;
  final far = e >= split.at ? split.low : split.high;
  walkOrder(far, eye, visit);
  walkOrder(near, eye, visit);
}

/// Si [f] y la caja [box] se separan por un plano de los ejes, y de qué lado
/// queda el ojo: 1 si la cara está del lado del ojo (la caja, detrás), -1 si
/// la caja está del lado del ojo (la cara, detrás), 0 si no se separan.
///
/// Y 2 si se separan por dos planos que dicen cosas contrarias. No es un
/// empate: quiere decir que **ninguna de las dos puede tapar a la otra** —
/// para tapar hay que estar del lado del ojo de todos los planos que las
/// separan—, así que da igual cuál se pinte antes.
int _facing(Facet f, Aabb box, V3 eye) {
  var x0 = double.infinity, y0 = double.infinity, z0 = double.infinity;
  var x1 = -double.infinity, y1 = -double.infinity, z1 = -double.infinity;
  for (final q in f.v) {
    if (q.x < x0) x0 = q.x;
    if (q.x > x1) x1 = q.x;
    if (q.y < y0) y0 = q.y;
    if (q.y > y1) y1 = q.y;
    if (q.z < z0) z0 = q.z;
    if (q.z > z1) z1 = q.z;
  }
  const e = 1e-4;
  int side(double lo, double hi, double b0, double b1, double eye) {
    // La cara entera por debajo de la caja: el plano es b0.
    if (hi <= b0 + e) return eye < b0 ? 1 : -1;
    // Entera por encima: el plano es b1.
    if (lo >= b1 - e) return eye > b1 ? 1 : -1;
    return 0;
  }

  var delante = false, detras = false;
  for (final s in [
    side(x0, x1, box.x0, box.x1, eye.x),
    side(y0, y1, box.y0, box.y1, eye.y),
    side(z0, z1, box.z0, box.z1, eye.z),
  ]) {
    if (s == 1) delante = true;
    if (s == -1) detras = true;
  }
  if (delante && detras) return 2;
  return delante ? 1 : (detras ? -1 : 0);
}

/// Si el centro de [f] cae dentro de [box], mirándolo en planta.
bool _centreIn(Facet f, Aabb box) {
  var x = 0.0, z = 0.0;
  for (final q in f.v) {
    x += q.x;
    z += q.z;
  }
  x /= f.v.length;
  z /= f.v.length;
  return x >= box.x0 - 0.5 &&
      x <= box.x1 + 0.5 &&
      z >= box.z0 - 0.5 &&
      z <= box.z1 + 0.5;
}

/// Lo mismo, pero llevando de la mano las caras de lo que se mueve.
///
/// El árbol de orden se corta y se archiva cuando cae una pieza, y los vecinos
/// no están en él: andan. Meterlos dentro querría decir volver a cortarlo
/// sesenta veces por segundo, que es justo lo que este archivo existe para no
/// hacer.
///
/// Pero tampoco hace falta. El árbol no es una lista ordenada: es una pila de
/// planos que **parten el espacio**, y un plano que parte el espacio parte
/// también lo que anda por él. Cada cara de una persona baja con el
/// recorrido, repartiéndose en cada plano —y partiéndose si lo cruza—, y sale
/// por la hoja que le toca. Ver [BspTree.paintRiders], que hace lo mismo
/// dentro de cada edificio.
void walkOrderRiders(
  Order node,
  V3 eye,
  List<Rider> riders,
  void Function(OrderLeaf leaf, List<Rider> here) visit,
) {
  if (node is OrderLeaf) {
    visit(node, riders);
    return;
  }
  if (node is OrderBoth) {
    // Sin plano que parta las dos ramas: se pintan una y después la otra, y
    // cada cara tiene que ir con la que la deje bien. Lo que lo decide es de
    // qué lado está el ojo: una cara que tiene **toda la segunda rama por
    // delante** va con la primera, que se pinta antes; una que tiene **toda
    // la primera por detrás** va con la segunda. Sólo cuando ninguna caja se
    // separa de ella por un eje se mira dónde cae, como antes.
    final unos = <Rider>[], otros = <Rider>[];
    final a = node.first.bounds, b = node.then.bounds;
    void reparte(Rider r, int cortes) {
      final fb = _facing(r.f, b, eye), fa = _facing(r.f, a, eye);
      // Dentro de una sola de las dos cajas: va con ésa. Lo que la puede
      // tapar o ser tapado por ella de verdad es lo que tiene pegado —la
      // pared de al lado—, no lo de la otra caja, que está a un lado o a
      // metros por encima y en pantalla casi nunca se le cruza.
      if (fa == 0 && fb != 0) {
        unos.add(r);
        return;
      }
      if (fb == 0 && fa != 0) {
        otros.add(r);
        return;
      }
      // Fuera de las dos: manda lo que obliga —la segunda tapándola, o la
      // primera tapada por ella— y después lo que deja.
      if (fa != 0 && fb != 0) {
        final primera = switch ((fa, fb)) {
          (_, -1) => true,
          (1, _) => false,
          (-1, _) => true,
          (_, 1) => false,
          (2, _) => false,
          _ => true,
        };
        (primera ? unos : otros).add(r);
        return;
      }
      // Y dentro de las dos: se parte por los planos de las cajas, y cada
      // trozo que quede fuera de alguna se decide como arriba.
      if (cortes < 12) {
        for (final box in [b, a]) {
          for (final (n, d) in [
            (const V3(1, 0, 0), box.x0),
            (const V3(1, 0, 0), box.x1),
            (const V3(0, 1, 0), box.y0),
            (const V3(0, 1, 0), box.y1),
            (const V3(0, 0, 1), box.z0),
            (const V3(0, 0, 1), box.z1),
          ]) {
            final (delante, detras) = sortRiders([r], n, d, true);
            if (delante.isEmpty || detras.isEmpty) continue;
            for (final q in [...delante, ...detras]) {
              reparte(q, cortes + 1);
            }
            return;
          }
        }
      }
      (_centreIn(r.f, a) ? unos : otros).add(r);
    }

    // **La pieza que se está colocando va entera con la obra.** Aquí se
    // juntan lo que va por el suelo —sembrados, agua—, la mampostería y lo
    // que vuela por encima, en ese orden, y de los tres lo único que puede
    // taparla de verdad es la mampostería: contra ella tiene que ordenarse.
    // Repartida cara a cara como la gente, las que caían en la caja de un
    // sembrado se pintaban antes que todo el edificio —un árbol entero
    // debajo del claustro que tiene detrás— y las que caían en la de una
    // bandera, después que sus propias hermanas. Entera no se desordena
    // consigo misma, que es lo que más se nota.
    final conLaPrimera = node.first.masonry;
    for (final r in riders) {
      if (r.tag == adriftTag) {
        (conLaPrimera ? unos : otros).add(r);
        continue;
      }
      reparte(r, 0);
    }
    walkOrderRiders(node.first, eye, unos, visit);
    walkOrderRiders(node.then, eye, otros, visit);
    return;
  }
  final split = node as OrderSplit;
  final n = switch (split.axis) {
    0 => const V3(1, 0, 0),
    1 => const V3(0, 1, 0),
    _ => const V3(0, 0, 1),
  };
  final e = switch (split.axis) {
    0 => eye.x,
    1 => eye.y,
    _ => eye.z,
  };
  final nearFirst = e >= split.at;
  final (high, low) = sortRiders(riders, n, split.at, nearFirst);
  walkOrderRiders(
    nearFirst ? split.low : split.high,
    eye,
    nearFirst ? low : high,
    visit,
  );
  walkOrderRiders(
    nearFirst ? split.high : split.low,
    eye,
    nearFirst ? high : low,
    visit,
  );
}

/// La etiqueta que llevan las caras de la pieza que se está colocando cuando
/// bajan por el orden con la gente: ver [adriftRiders]. Negativa, que para el
/// dedo es no ser de nadie; quien las pinta sabe por ella que son mampostería
/// y no una persona.
const int adriftTag = -2;

/// Su puesto entre lo que acaba en el mismo sitio del orden: después de todo
/// lo que anda por el suelo. Donde ningún plano separa a la pieza de alguien
/// no hay orden exacto, y lo que cae del cielo está por encima de quien pasa
/// por debajo — la cámara nunca mira desde abajo.
const int adriftSeq = 1 << 24;

/// La pieza que se está colocando, hecha caras que bajan por el orden.
///
/// Es la pieza [piece] levantada [lift] sobre su sitio y aplastada [squash],
/// que es todo lo que la animación le hace. **Es lo único del pueblo que se
/// mueve**, así que no puede estar archivada en el árbol de su edificio: su
/// sitio cambia cada fotograma. Se pintaba aparte, justo después de su
/// edificio —o sea encima de todo él—, y una chimenea se veía de cuerpo
/// entero a través del tejado del que sale mientras caía y durante el segundo
/// largo que tarda en asentarse; al terminar daba un salto, con el faldón
/// tapándole de golpe la mitad de abajo.
///
/// La gente ya resolvió esto: tampoco está en ningún árbol, y baja por ellos
/// cara a cara, partiéndose en cada plano que cruza ([walkOrderRiders],
/// [BspTree.paintRiders]). La pieza en el aire es un pasajero más. Lo que le
/// queda detrás del faldón se pinta antes que el faldón y lo que asoma,
/// después: en la caída, en el rebote y quieta.
///
/// Salen en el orden de su propio árbol visto desde [eye], que es el que
/// manda entre las que acaban en el mismo sitio. Está aquí y no en el pintor
/// para que el pintor y [paintSequence] saquen la pieza del mismo sitio: lo
/// que mide el test es lo que se pinta.
List<Rider> adriftRiders(
  TownLayout layout,
  int piece,
  V3 eye, {
  double lift = 0,
  double squash = 1.0,
}) {
  final flying = <Facet>[];
  for (final solid in solidsOf(
    layout.pieces[piece],
    place: layout.character,
    lift: lift,
    squash: squash,
  )) {
    for (final f in solid.faces) {
      f.piece = solid.piece;
      final d = f.decals;
      if (d != null) {
        for (final g in d) {
          g.piece = solid.piece;
        }
      }
      flying.add(f);
    }
  }
  final out = <Rider>[];
  BspTree.build(
    flying,
  ).paint(eye, (f) => out.add(Rider(f, adriftSeq + out.length, adriftTag)));
  return out;
}

/// Every face of a town in the exact order it will be painted, culled the way
/// the renderer culls it.
///
/// The renderer walks this same path inline while it shades and projects;
/// pulled out here it is what the angle test drives, so "does anything come
/// out in front of something it is behind?" is a question a machine answers on
/// every build instead of an eye catching it three releases later.
///
/// Con [flying] la pieza de ese índice no está en su sitio sino en el aire,
/// levantada [lift] y aplastada [squash]: sus caras archivadas se saltan y las
/// que se mueven bajan con el recorrido, igual que hace el pintor mientras
/// dura la colocación.
List<Facet> paintSequence(
  TownLayout layout,
  int placed,
  V3 eye, {
  int flying = -1,
  double lift = 0,
  double squash = 1.0,
}) {
  final built = builtTown(layout, placed);
  final out = <Facet>[];
  final root = built.root;
  if (root == null) return out;
  void show(Facet f) {
    final a = f.v[0];
    if ((eye.x - a.x) * f.n.x + (eye.y - a.y) * f.n.y + (eye.z - a.z) * f.n.z <=
        0) {
      return;
    }
    out.add(f);
    final d = f.decals;
    if (d != null) out.addAll(d);
  }

  if (flying < 0) {
    walkOrder(root, eye, (leaf) => leaf.cluster?.tree.paint(eye, show));
    return out;
  }
  void drop(List<Rider> here) {
    if (here.isEmpty) return;
    for (final r in [...here]..sort((a, b) => a.seq.compareTo(b.seq))) {
      show(r.f);
    }
  }

  walkOrderRiders(
    root,
    eye,
    adriftRiders(layout, flying, eye, lift: lift, squash: squash),
    (leaf, here) {
      final c = leaf.cluster;
      if (c == null) {
        drop(here);
        return;
      }
      c.tree.paintRiders(eye, here, (f) {
        if (f.piece >= 0 && f.piece == flying) return;
        show(f);
      }, drop);
    },
  );
  return out;
}
