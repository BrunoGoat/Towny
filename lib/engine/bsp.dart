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

  /// Lo mismo, pero soltando por el camino cosas que no son caras de este
  /// sólido: la gente que anda entre sus paredes.
  ///
  /// **Por qué hace falta.** Una persona y un edificio se ordenaban comparando
  /// a la persona con la *caja envolvente* del edificio, y una caja no es un
  /// edificio: hay hojas cuya caja abarca media parcela —las que llevan el
  /// sembrado, el agua o una bandera— y ahí dentro cae todo el mundo, así que
  /// no había ningún eje que separase y todos acababan pintados por delante.
  /// De ahí que se viera a la gente a través de unos edificios y de otros no:
  /// dependía de lo apretada que fuera la caja de cada uno.
  ///
  /// Con el árbol no hay caja que valga. El árbol son los planos de las
  /// propias paredes, y un punto comparado con un plano está de un lado o del
  /// otro sin discusión — es el mismo criterio exacto con el que se ordenan
  /// entre sí las caras del edificio. Cuesta lo que cuesta repartir una lista
  /// de cuatro vecinos por un árbol que ya se estaba recorriendo de todas
  /// formas.
  ///
  /// [reach] da, para cada pasajero y cada plano, hasta dónde llega por los
  /// dos lados: una persona no es un punto —mide lo suyo de alto— y contra un
  /// plano horizontal a media altura está en los dos lados a la vez.
  ///
  /// **Y lo que está en el aire.** [adrift] son las caras de algo que se mueve
  /// —la pieza que se está colocando— y que por eso no puede estar archivado
  /// en ningún árbol: su sitio cambia cada fotograma. Antes se pintaba entera
  /// después del edificio, o sea encima de todo él, y una chimenea se veía de
  /// cuerpo entero a través del tejado del que sale hasta que terminaba de
  /// asentarse, un segundo después.
  ///
  /// Bajan con el recorrido igual que la gente, pero una cara no es un punto:
  /// la que cruza un plano se **corta** en él, y cada mitad sigue por su lado.
  /// Es la misma cuenta con la que se archivó el edificio, hecha al vuelo
  /// sobre las veinte caras de una pieza. Lo que queda detrás del faldón se
  /// pinta antes que el faldón y lo que asoma se pinta después, en la caída,
  /// en el rebote y quieta — y por eso ya no hay salto al final.
  ///
  /// Tienen que llegar en un orden de pintor válido entre ellas (el de su
  /// propio árbol, visto desde [eye]): repartirlas lo conserva, y un trozo de
  /// una cara tapa lo mismo o menos que la cara entera, así que lo que valía
  /// para las caras vale para sus trozos. Salen por [emitAdrift].
  void paintWith<T>(
    V3 eye,
    List<T> riders,
    (double lo, double hi) Function(T rider, V3 n, double d) reach,
    void Function(Facet) emit,
    void Function(List<T>) drop, {
    List<Facet> adrift = const [],
    void Function(Facet)? emitAdrift,
  }) {
    final loose = emitAdrift ?? emit;
    final n = _root;
    if (n == null) {
      drop(riders);
      adrift.forEach(loose);
      return;
    }
    _walkWith<T>(n, eye, riders, reach, emit, drop, adrift, loose);
  }

  static void _walkWith<T>(
    _Node node,
    V3 eye,
    List<T> riders,
    (double lo, double hi) Function(T rider, V3 n, double d) reach,
    void Function(Facet) emit,
    void Function(List<T>) drop,
    List<Facet> adrift,
    void Function(Facet) loose,
  ) {
    // Nada que repartir de aquí para abajo: es el recorrido de siempre, sin
    // una lista nueva por nodo.
    if (riders.isEmpty && adrift.isEmpty) {
      _walk(node, eye, emit);
      return;
    }
    final side = node.n.dot(eye) - node.d;
    final nearIsFront = side >= 0;

    var mine = <T>[];
    var theirs = <T>[];
    if (riders.isNotEmpty) {
      final cerca = <T>[], lejos = <T>[];
      for (final r in riders) {
        final (lo, hi) = reach(r, node.n, node.d);
        if (lo > _eps) {
          (nearIsFront ? cerca : lejos).add(r);
        } else if (hi < -_eps) {
          (nearIsFront ? lejos : cerca).add(r);
        } else {
          // A caballo del plano, que es lo que le pasa a cualquiera contra el
          // suelo de la casa de al lado. No hay orden correcto, así que se
          // elige el que menos duele: el lado del ojo, que se pinta el último.
          // Lo que pasa entonces es que asoma por delante de un escalón; al
          // revés, lo que pasa es que media pared le cae encima.
          cerca.add(r);
        }
      }
      mine = cerca;
      theirs = lejos;
    }

    var here = const <Facet>[],
        beyond = const <Facet>[],
        flush = const <Facet>[];
    if (adrift.isNotEmpty) {
      final front = <Facet>[], back = <Facet>[], on = <Facet>[];
      partAdrift(adrift, node.n, node.d, front, back, on);
      here = nearIsFront ? front : back;
      beyond = nearIsFront ? back : front;
      flush = on;
    }

    final near = nearIsFront ? node.front : node.back;
    final far = nearIsFront ? node.back : node.front;

    // Donde ya no hay más árbol, lo que quede cae junto: primero la gente y
    // después lo que está en el aire. Ahí ningún plano los separa y no hay
    // orden exacto; lo que cae del cielo está por encima de quien anda por el
    // suelo, y la cámara nunca mira desde abajo.
    if (far != null) {
      _walkWith<T>(far, eye, theirs, reach, emit, drop, beyond, loose);
    } else {
      if (theirs.isNotEmpty) drop(theirs);
      beyond.forEach(loose);
    }
    for (final f in node.on) {
      emit(f);
    }
    // Lo que cae justo sobre el plano va con lo del plano: lo del lado lejano
    // no puede taparlo y lo del lado del ojo sí, que es lo que acaba de pasar
    // y lo que va a pasar ahora.
    flush.forEach(loose);
    if (near != null) {
      _walkWith<T>(near, eye, mine, reach, emit, drop, here, loose);
    } else {
      if (mine.isNotEmpty) drop(mine);
      here.forEach(loose);
    }
  }
}

/// Reparte caras sueltas a los dos lados de un plano, cortando las que lo
/// cruzan, y sin cambiarles el orden en que llegaron.
///
/// «Sueltas» son las de algo que se mueve y que por eso no está archivado en
/// ningún árbol. El plano es `n · p = d`: [front] es el lado al que mira [n].
///
/// Las que caen justo encima van a [on] si se da. Si no —un plano que separa
/// dos edificios no tiene dónde guardar nada— se van con su propio cuerpo: una
/// cara mira hacia fuera, así que el sólido al que pertenece está del lado
/// contrario al que mira.
void partAdrift(
  List<Facet> adrift,
  V3 n,
  double d,
  List<Facet> front,
  List<Facet> back, [
  List<Facet>? on,
]) {
  for (final f in adrift) {
    switch (_classify(f, n, d)) {
      case _Side.front:
        front.add(f);
      case _Side.back:
        back.add(f);
      case _Side.on:
        if (on != null) {
          on.add(f);
        } else {
          (f.n.dot(n) > 0 ? back : front).add(f);
        }
      case _Side.spanning:
        final cut = _cut(f, n, d, withDecals: true);
        if (cut.$1 != null) front.add(cut.$1!);
        if (cut.$2 != null) back.add(cut.$2!);
    }
  }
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
    final c = faces[i];
    final n = c.n;
    final d = c.planeD;
    var splits = 0, f = 0, b = 0, on = 0;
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
      }
    }
    if (f == 0 && b == 0 && splits == 0 && on == faces.length && depth > 0) {
      // Everything is on this plane; it separates nothing.
      continue;
    }
    final axis = (n.x.abs() > 0.999 || n.y.abs() > 0.999 || n.z.abs() > 0.999);
    final score = splits * 9.0 + (f - b).abs() * 0.5 + (axis ? 0.0 : 1.5);
    if (score < bestScore) {
      bestScore = score;
      best = c;
    }
  }
  return best ?? faces.first;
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
///
/// Con una excepción, que dura un segundo: la pieza que se está colocando. Se
/// mueve, así que no hay árbol en el que pueda estar ya cortada, y sus caras
/// se cortan cada fotograma mientras cae y se asienta — ver [partAdrift]. Son
/// las caras de una pieza, no las de un pueblo.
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
