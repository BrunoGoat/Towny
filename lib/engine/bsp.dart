import 'dart:math' as math;

import '../core/math3.dart';
import 'solid.dart';

/// A binary space partition of one cluster of built things.
///
/// This is what replaced sorting. The old renderer gave every face a single
/// number — how far away its middle was — dropped them all in a heap and
/// painted them in that order. That is only ever right when no two faces
/// overlap in depth, and the moment they do there is no correct order of the
/// two: half of a chimney is nearer than the middle of the slope it stands on
/// and half is further, so whichever way round you paint them, one half is
/// wrong, and which half changes as the camera swings.
///
/// A BSP asks a different question. Every face is filed against a plane, and
/// anything straddling that plane is *cut* at it, once, when the building is
/// built. After that, from any camera position anywhere, walking the tree
/// far-side-first gives an order that is exactly right, with no sorting, no
/// bias and nothing forced in front of anything. The chimney comes out of the
/// roof from every angle because the roof was cut along the chimney's own
/// planes and each piece of it is wholly in front of the brick or wholly
/// behind it.
///
/// The town is append-only and never moves, so all of this is paid once, when
/// an achievement lays a piece — not sixty times a second.
class BspTree {
  BspTree._(this._root, this.facets);

  final _Node? _root;

  /// How many faces the tree ended up holding — cuts and hung decals included,
  /// because what the frame pays for is every polygon it fills. Watched by the
  /// exhibition hall: a build that suddenly costs twice the faces means a
  /// splitting plane was chosen badly.
  final int facets;

  static BspTree build(List<Facet> faces) {
    var count = 0;
    final root = _build(faces, 0, (n) => count += n);
    return BspTree._(root, count);
  }

  /// Walks the tree far to near from [eye], handing every face to [emit] in
  /// the order it must be painted.
  void paint(V3 eye, void Function(Facet) emit) {
    final n = _root;
    if (n != null) _walk(n, eye, emit);
  }

  static void _walk(_Node node, V3 eye, void Function(Facet) emit) {
    final side = node.n.dot(eye) - node.d;
    final near = side >= 0 ? node.front : node.back;
    final far = side >= 0 ? node.back : node.front;
    if (far != null) _walk(far, eye, emit);
    for (final f in node.on) {
      emit(f);
    }
    if (near != null) _walk(near, eye, emit);
  }

  /// Lo mismo, pero soltando por el camino las caras de quien anda entre
  /// sus paredes: la gente, y lo que lleva en la mano.
  ///
  /// **Cara a cara, y partiéndolas donde cruzan un plano.** Antes una persona
  /// bajaba por el árbol como un punto —el de sus pies— y salía entera por
  /// la hoja de ese punto. Para el cuerpo casi siempre daba bien, pero una
  /// persona no es un punto: el taburete, la guadaña a metro y medio, las
  /// gallinas al lado, la caña hasta el agua. Todo eso se pintaba donde le
  /// tocaba a los pies, y en cuanto cruzaba un plano de un edificio —el
  /// bordillo de la plaza, la pared de su propia casa— salía por delante de
  /// lo que tenía delante. No era un caso raro: era la regla, y se veía
  /// cada vez que algo de una persona quedaba a un lado distinto que sus pies.
  ///
  /// Ahora cada cara baja por su cuenta, igual que se ordenaron las caras de
  /// los edificios entre sí, y la que cruza un plano se parte en dos y cada
  /// mitad va por su lado. Es el mismo criterio exacto que el resto del
  /// valle, sin nada que elegir: no hay «a caballo» que resolver.
  void paintRiders(
    V3 eye,
    List<Rider> riders,
    void Function(Facet) emit,
    void Function(List<Rider>) drop,
  ) {
    final n = _root;
    if (n == null) {
      drop(riders);
      return;
    }
    _walkRiders(n, eye, riders, emit, drop);
  }

  static void _walkRiders(
    _Node node,
    V3 eye,
    List<Rider> riders,
    void Function(Facet) emit,
    void Function(List<Rider>) drop,
  ) {
    // Sin nadie que repartir, es el recorrido de siempre: mismo orden y
    // nada que soltar. Casi todas las ramas de casi todos los edificios
    // llegan así, porque la gente cabe en dos o tres.
    if (riders.isEmpty) {
      _walk(node, eye, emit);
      return;
    }
    final nearIsFront = node.n.dot(eye) - node.d >= 0;
    final (front, back) = sortRiders(riders, node.n, node.d, nearIsFront);
    final near = nearIsFront ? node.front : node.back;
    final far = nearIsFront ? node.back : node.front;
    final mine = nearIsFront ? front : back;
    final theirs = nearIsFront ? back : front;
    if (far != null) {
      _walkRiders(far, eye, theirs, emit, drop);
    } else if (theirs.isNotEmpty) {
      drop(theirs);
    }
    for (final f in node.on) {
      emit(f);
    }
    if (near != null) {
      _walkRiders(near, eye, mine, emit, drop);
    } else if (mine.isNotEmpty) {
      drop(mine);
    }
  }
}

/// Una cara que no es de la mampostería y la atraviesa al pintarse: la de una
/// persona o la de lo que lleva. [seq] es su puesto en el orden en que se
/// pintaría sola, que es el que manda entre caras que acaban en el mismo
/// sitio; [tag] dice de quién es, para el dedo.
class Rider {
  Rider(this.f, this.seq, this.tag, [this.group]);
  final Facet f;
  final int seq;
  final int tag;

  /// El puñado de caras vecinas con el que anda, si se le buscó uno: ver
  /// [grouped]. Sólo sirve para repartir más rápido; no cambia a qué lado va.
  RiderGroup? group;
}

/// Una bola que envuelve un puñado de caras vecinas de lo que se mueve.
///
/// Un vecino son doscientas caras en un palmo, y el agua de la fuente
/// trescientas en un metro. Cada plano del pueblo que encontraban por el
/// camino se lo preguntaba a cada una por separado —¿delante o detrás?—,
/// vértice a vértice, cuando casi siempre el vecino entero está a un lado.
/// Con la bola se pregunta una vez por puñado: si el plano no la toca, todas
/// sus caras quedan del mismo lado y van juntas; si la toca, se pregunta
/// cara a cara como siempre. Sale el mismo reparto, con una fracción de las
/// cuentas.
class RiderGroup {
  const RiderGroup(this.x, this.y, this.z, this.r);

  /// El centro, y el radio: nada del puñado queda más lejos del centro.
  final double x, y, z, r;
}

/// Les busca puñado a [riders], en el sitio: caras seguidas del mismo
/// dueño que caben juntas en [span]. Devuelve la misma lista.
///
/// Seguidas porque así vienen —caja a caja de un cuerpo, tramo a tramo de
/// un chorro— y porque el reparto las conserva en orden, que es lo que deja
/// contestar por todo el puñado al llegar a su primera cara.
List<Rider> grouped(List<Rider> riders, {double span = 0.6, int most = 24}) {
  if (riders.length < 3) return riders;
  var desde = 0, tag = 0;
  var x0 = 0.0, x1 = 0.0, y0 = 0.0, y1 = 0.0, z0 = 0.0, z1 = 0.0;
  void cierra(int hasta) {
    // De a una o de a dos no compensa: la bola cuesta lo que ahorra.
    if (hasta - desde < 3) return;
    final dx = x1 - x0, dy = y1 - y0, dz = z1 - z0;
    final g = RiderGroup(
      (x0 + x1) / 2,
      (y0 + y1) / 2,
      (z0 + z1) / 2,
      // Media diagonal de la caja, con un pelo de más por el redondeo.
      math.sqrt(dx * dx + dy * dy + dz * dz) * 0.5 * 1.0001,
    );
    for (var i = desde; i < hasta; i++) {
      riders[i].group = g;
    }
  }

  for (var i = 0; i < riders.length; i++) {
    final r = riders[i];
    var a0 = double.infinity, a1 = -double.infinity;
    var b0 = double.infinity, b1 = -double.infinity;
    var c0 = double.infinity, c1 = -double.infinity;
    for (final v in r.f.v) {
      if (v.x < a0) a0 = v.x;
      if (v.x > a1) a1 = v.x;
      if (v.y < b0) b0 = v.y;
      if (v.y > b1) b1 = v.y;
      if (v.z < c0) c0 = v.z;
      if (v.z > c1) c1 = v.z;
    }
    if (i > desde) {
      final nx0 = a0 < x0 ? a0 : x0, nx1 = a1 > x1 ? a1 : x1;
      final ny0 = b0 < y0 ? b0 : y0, ny1 = b1 > y1 ? b1 : y1;
      final nz0 = c0 < z0 ? c0 : z0, nz1 = c1 > z1 ? c1 : z1;
      final dx = nx1 - nx0, dy = ny1 - ny0, dz = nz1 - nz0;
      if (r.tag == tag &&
          i - desde < most &&
          dx * dx + dy * dy + dz * dz <= span * span) {
        x0 = nx0;
        x1 = nx1;
        y0 = ny0;
        y1 = ny1;
        z0 = nz0;
        z1 = nz1;
        continue;
      }
      cierra(i);
    }
    desde = i;
    tag = r.tag;
    x0 = a0;
    x1 = a1;
    y0 = b0;
    y1 = b1;
    z0 = c0;
    z1 = c1;
  }
  cierra(riders.length);
  return riders;
}

/// Reparte [riders] a los dos lados de un plano: (delante, detrás). La que lo
/// cruza se parte en dos; la que está sobre él va con el lado del ojo
/// ([eyeFront] dice cuál es), porque es una cara de alguien que está ahí
/// delante y no una pared del otro lado.
(List<Rider>, List<Rider>) sortRiders(
  List<Rider> riders,
  V3 n,
  double d,
  bool eyeFront,
) {
  if (riders.isEmpty) return (const [], const []);
  final front = <Rider>[], back = <Rider>[];
  // Lo que mide la normal, por si alguna no es de largo uno: la distancia
  // del centro de un puñado al plano se compara con su radio en la misma
  // vara. Y un margen de sobra sobre el grosor del plano ([_eps]), para que
  // «la bola entera a un lado» quiera decir «todos sus vértices a ese lado,
  // y no sobre el plano» sin que un redondeo pueda decir otra cosa.
  final largo = math.sqrt(n.x * n.x + n.y * n.y + n.z * n.z);
  RiderGroup? visto;
  var lado = 0;
  for (final r in riders) {
    final g = r.group;
    if (g != null) {
      if (!identical(g, visto)) {
        visto = g;
        final s = n.x * g.x + n.y * g.y + n.z * g.z - d;
        final m = g.r * largo + _eps * 3;
        lado = s > m ? 1 : (s < -m ? -1 : 0);
      }
      if (lado > 0) {
        front.add(r);
        continue;
      }
      if (lado < 0) {
        back.add(r);
        continue;
      }
    }
    switch (_classify(r.f, n, d)) {
      case _Side.front:
        front.add(r);
      case _Side.back:
        back.add(r);
      case _Side.on:
        (eyeFront ? front : back).add(r);
      case _Side.spanning:
        // Con lo que lleva pintado encima, partido con ella: la puerta y
        // las ventanas del taller se perdían en cuanto un plano lo cortaba.
        final (a, b) = _cut(r.f, n, d, withDecals: true);
        // Cada mitad sigue en su puñado: un trozo no se sale de la bola de
        // la cara entera.
        if (a != null) front.add(Rider(a, r.seq, r.tag, g));
        if (b != null) back.add(Rider(b, r.seq, r.tag, g));
    }
  }
  return (front, back);
}

class _Node {
  _Node(this.n, this.d);
  final V3 n;
  final double d;
  final List<Facet> on = [];
  _Node? front, back;
}

const double _eps = 1e-4;

_Node? _build(List<Facet> faces, int depth, void Function(int) tally) {
  if (faces.isEmpty) return null;
  final pick = _choose(faces, depth);
  final node = _Node(pick.n, pick.planeD);
  final front = <Facet>[];
  final back = <Facet>[];
  for (final f in faces) {
    switch (_classify(f, node.n, node.d)) {
      case _Side.on:
        node.on.add(f);
      case _Side.front:
        front.add(f);
      case _Side.back:
        back.add(f);
      case _Side.spanning:
        // A last resort, and one nothing in the town reaches: every face is
        // flat and every plane comes from a face, so the recursion always gets
        // somewhere. This is here so a bad recipe cannot take the stack with
        // it, not because it is expected to fire — and it is set well past
        // where two domes running through each other need to go, because
        // stopping early there is exactly how one of them came out in front of
        // the other.
        if (depth > 300) {
          front.add(f);
          break;
        }
        final cut = _cut(f, node.n, node.d, withDecals: true);
        if (cut.$1 != null) front.add(cut.$1!);
        if (cut.$2 != null) back.add(cut.$2!);
    }
  }
  if (node.on.isEmpty &&
      (front.length >= faces.length || back.length >= faces.length)) {
    // No plane in this batch separates anything — which can only happen if a
    // face is not flat. Stop rather than recur for ever; the geometry test is
    // what stops it happening at all.
    node.on.addAll(faces);
    var loose = faces.length;
    for (final f in faces) {
      loose += f.decals?.length ?? 0;
    }
    tally(loose);
    return node;
  }
  var cost = node.on.length;
  for (final f in node.on) {
    cost += f.decals?.length ?? 0;
  }
  tally(cost);
  node.front = _build(front, depth + 1, tally);
  node.back = _build(back, depth + 1, tally);
  return node;
}

/// Picks the plane to file this batch against.
///
/// Cheapest first: the fewer faces a plane cuts in two the smaller the tree
/// and the fewer faces the frame has to paint. A balanced tree matters much
/// less than an uncut one here, because a building is thirty faces and not
/// thirty thousand. Axis-aligned planes win ties, because nearly everything in
/// the town is a box and a box's own planes cut nothing.
Facet _choose(List<Facet> faces, int depth) {
  if (faces.length == 1) return faces.first;
  // Try every face's plane when there are few enough of them, which there
  // nearly always are: a cut that could have been avoided is a face the frame
  // pays for from now on, and a building is thirty faces, not thirty thousand.
  final step = faces.length <= 96 ? 1 : faces.length ~/ 96;
  Facet? best;
  var bestScore = double.infinity;
  for (var i = 0; i < faces.length; i += step) {
    // Con un plano que no corta nada, parte por la mitad y va con los ejes
    // no hay mejor: ninguno puede sacar menos de cero.
    if (bestScore <= 0) break;
    final c = faces[i];
    final n = c.n;
    final d = c.planeD;
    final axis = (n.x.abs() > 0.999 || n.y.abs() > 0.999 || n.z.abs() > 0.999);
    final skew = axis ? 0.0 : 1.5;
    var splits = 0, f = 0, b = 0, on = 0;
    var lost = false;
    for (final o in faces) {
      switch (_classify(o, n, d)) {
        case _Side.on:
          on++;
        case _Side.front:
          f++;
        case _Side.back:
          b++;
        case _Side.spanning:
          splits++;
          // **En cuanto ya no puede ganar, se deja de contar.** Lo que
          // falta por sumar —más cortes, el desequilibrio— sólo sube la
          // nota, así que un plano que con lo cortado hasta aquí ya empata
          // o pierde contra el mejor va a perder igual. Sale el mismo plano
          // que contándolos todos, con una fracción de las cuentas: armar
          // el árbol de un nudo era casi todo esto.
          lost = splits * 9.0 + skew >= bestScore;
      }
      if (lost) break;
    }
    if (lost) continue;
    if (f == 0 && b == 0 && splits == 0 && on == faces.length && depth > 0) {
      // Everything is on this plane; it separates nothing.
      continue;
    }
    final score = splits * 9.0 + (f - b).abs() * 0.5 + skew;
    if (score < bestScore) {
      bestScore = score;
      best = c;
    }
  }
  return best ?? faces.first;
}

/// Parte unas caras por un plano: las de delante y las de detrás, cortando
/// en dos las que lo cruzan. Lo que está sobre el plano va con el sólido al
/// que pertenece, que es el lado contrario al que mira.
(List<Facet>, List<Facet>) splitFacets(List<Facet> faces, V3 n, double d) {
  final front = <Facet>[], back = <Facet>[];
  for (final f in faces) {
    switch (_classify(f, n, d)) {
      case _Side.front:
        front.add(f);
      case _Side.back:
        back.add(f);
      case _Side.on:
        (f.n.dot(n) > 0 ? back : front).add(f);
      case _Side.spanning:
        final cut = _cut(f, n, d, withDecals: true);
        if (cut.$1 != null) front.add(cut.$1!);
        if (cut.$2 != null) back.add(cut.$2!);
    }
  }
  return (front, back);
}

enum _Side { on, front, back, spanning }

_Side _classify(Facet f, V3 n, double d) {
  var front = false, back = false;
  for (final p in f.v) {
    final s = n.dot(p) - d;
    if (s > _eps) front = true;
    if (s < -_eps) back = true;
  }
  if (front && back) return _Side.spanning;
  if (front) return _Side.front;
  if (back) return _Side.back;
  return _Side.on;
}

/// Cuts a facet in two at a plane. This is the one place geometry is ever
/// created, and it happens when the piece is laid, never while drawing.
(Facet?, Facet?) _cut(Facet f, V3 n, double d, {required bool withDecals}) {
  final front = <V3>[];
  final back = <V3>[];
  final v = f.v;
  for (var i = 0; i < v.length; i++) {
    final a = v[i], b = v[(i + 1) % v.length];
    final sa = n.dot(a) - d, sb = n.dot(b) - d;
    if (sa >= -_eps) front.add(a);
    if (sa <= _eps) back.add(a);
    if ((sa > _eps && sb < -_eps) || (sa < -_eps && sb > _eps)) {
      final t = sa / (sa - sb);
      final p = V3(
        a.x + (b.x - a.x) * t,
        a.y + (b.y - a.y) * t,
        a.z + (b.z - a.z) * t,
      );
      front.add(p);
      back.add(p);
    }
  }
  // What is hung on the face is cut with it. Handing the whole row of windows
  // to both halves paints each of them twice, and the second copy takes its
  // turn wherever its half of the wall ended up in the tree — which is a
  // window drawn on the wrong side of the house.
  List<Facet>? frontDecals, backDecals;
  final hung = withDecals ? f.decals : null;
  if (hung != null) {
    for (final g in hung) {
      final cut = _cut(g, n, d, withDecals: false);
      if (cut.$1 != null) (frontDecals ??= <Facet>[]).add(cut.$1!);
      if (cut.$2 != null) (backDecals ??= <Facet>[]).add(cut.$2!);
    }
  }
  return (
    front.length >= 3 ? f.withVerts(front, carrying: frontDecals) : null,
    back.length >= 3 ? f.withVerts(back, carrying: backDecals) : null,
  );
}
