import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../core/math3.dart';
import '../core/rng.dart';
import '../data/character.dart';
import '../data/doings.dart';
import '../fx/effects.dart';
import '../model/perf_guard.dart';
import 'backdrop.dart';
import 'bsp.dart';
import 'camera.dart';
import 'cinema.dart';
import 'fiesta_painter.dart';
import 'folk.dart';
import 'folk_body.dart';
import 'fountain.dart';
import 'fountain_birds.dart';
import 'palette.dart';
import 'pigeons.dart';
import 'render_debug.dart';
import 'scene.dart';
import 'sigils.dart';
import 'solid.dart';
import 'solids.dart';
import 'tones.dart';
import 'town.dart';
import 'world.dart';
import 'world_text.dart';

int _ch(double v) {
  final i = (v * 255.0).round();
  return i < 0 ? 0 : (i > 255 ? 255 : i);
}

class _Face {
  final Float32List pts = Float32List(56);
  int n = 0;
  int color = 0;

  /// De quién es, para el dedo: ver [TouchMap.faceOwner] y
  /// [TouchMap.regionData].
  int owner = TouchMap.nobody;
  int data = 0;

  /// La altura de cada vértice en el mundo, y si la cara es una pared. Sólo
  /// en calidad máxima: es lo que oscurece el pie de los muros.
  final Float32List ys = Float32List(28);
  bool wall = false;
}

/// La última cara que pintó un edificio en este fotograma: su número en la
/// lista. Ver [TownPainter._lastFaceOf].
class _Ultima {
  int cara = 0;
}

/// The three colours a house is painted in.
class _Tone {
  const _Tone(this.wall, this.stone, this.tile);
  final Color wall, stone, tile;
}

/// Las sombras de la plaza de un pueblo en un fotograma, con lo que cada
/// trozo de suelo les pregunta ya contestado.
///
/// Cada trozo del suelo de la plaza recorre todas las sombras para ver
/// cuáles le caen encima, y a cada una le volvía a sacar la caja y —si la
/// tocaba— el contorno. Con treinta trozos y cien sombras eran tres mil
/// cajas por pueblo y por fotograma para cien sombras que no se habían
/// movido entre un trozo y el siguiente. Aquí la caja se saca una vez al
/// empezar, y el contorno una vez, la primera que alguien lo pide.
class _Sombras {
  _Sombras(this.caras)
    : cajas = Float64List(caras.length * 4),
      _contornos = List.filled(caras.length, null) {
    for (var i = 0; i < caras.length; i++) {
      var a0 = double.infinity, a1 = -double.infinity;
      var b0 = double.infinity, b1 = -double.infinity;
      for (final v in caras[i].v) {
        if (v.x < a0) a0 = v.x;
        if (v.x > a1) a1 = v.x;
        if (v.z < b0) b0 = v.z;
        if (v.z > b1) b1 = v.z;
      }
      cajas[i * 4] = a0;
      cajas[i * 4 + 1] = a1;
      cajas[i * 4 + 2] = b0;
      cajas[i * 4 + 3] = b1;
    }
  }

  final List<Facet> caras;

  /// De cada sombra: x mínima y máxima, z mínima y máxima.
  final Float64List cajas;
  final List<List<(double, double)>?> _contornos;

  bool get isNotEmpty => caras.isNotEmpty;

  List<(double, double)> contorno(int i) =>
      _contornos[i] ??= convexHull([for (final v in caras[i].v) (v.x, v.z)]);
}

/// Un edificio y lo que pide para pintarse: cuánta pantalla ocupa, cuántas
/// caras cuesta y si es del pueblo que se está mirando.
class _Gasto {
  const _Gasto(this.cluster, this.layout, this.area, this.faces, this.mine);
  final BuiltCluster cluster;
  final TownLayout layout;
  final double area;
  final int faces;
  final bool mine;
}

/// Un bulto de la versión simple de un edificio: un cuerpo con su tejado, o
/// un árbol. Se ordenan entre ellos por distancia al ojo, de lejos a cerca.
class _Bulto {
  const _Bulto(this.x, this.y, this.z, this.faces);
  final double x, y, z;
  final List<Facet> faces;
}

/// Draws the whole world: sky, ground, the wall in full detail nearby, and its
/// own silhouette receding into the haze when it gets long.
class TownPainter extends CustomPainter {
  TownPainter(this.scene, this.hits);

  final TownScene scene;

  /// Lo que el fotograma deja marcado para que se pueda tocar.
  final TouchMap hits;

  List<BoardHit> get boards => hits.boards;
  List<SkyHit> get skies => hits.skies;

  /// Lo que se escribe sobre el valle en este fotograma: los nombres de los
  /// hitos, los carteles de los pueblos y el de la constelación. Todo pasa
  /// por aquí, que es lo que lo tiene clavado a lo que nombra: ver
  /// [WorldTexts].
  WorldTexts? _texts;

  /// Lo que se llegó a escribir en el último fotograma, para las pruebas.
  List<WorldText> get written => _texts?.written ?? const [];

  /// Filled every frame: where each town's sign is, for the gesture layer.

  /// And where each town's notice board is.

  /// Se rellena al pintar: dónde cayó la constelación de esta noche.

  /// Y dónde cayó cada cúpula.

  /// Room for everything the budget can ask for, with slack. A face that does
  /// not fit here is silently not drawn, which is a hole in a house — so the
  /// pool has to stay ahead of the budget rather than the other way round.
  static final List<_Face> _facePool = List.generate(26000, (_) => _Face());
  static final Float64List _clipA = Float64List(96);
  static final Float64List _clipB = Float64List(96);
  static final Path _scratch = Path();

  int _faceCount = 0;

  /// El lienzo de este fotograma, para saber qué cae fuera.
  double _canvasW = 0, _canvasH = 0;

  /// Lo que se le perdona al borde: la costura que cierra cada cara es un
  /// trazo de un píxel de ancho, o sea medio a cada lado.
  static const double _borde = 1.5;

  /// Cuántas caras se tiraron por caer fuera del lienzo. No lo lee la app;
  /// lo lee el banco de pruebas.
  int culled = 0;

  /// Y cuántos edificios se quedaron sin pintar, separando los dos motivos:
  /// los que no tocan la pantalla —que no cuestan nada y no se ven— y los que
  /// no cupieron en el presupuesto, que son los únicos que alguien podría
  /// echar de menos.
  int offScreenWorks = 0, unaffordableWorks = 0;

  /// Y cuántos se pintaron en su versión simple porque enteros no cabían.
  int simplifiedWorks = 0;

  /// La llave para apagar las versiones simples, que existe para que un test
  /// pueda comparar con lo de antes: sin ellas, lo que no cabe no se pinta.
  static bool simplifying = true;

  /// Los edificios que este fotograma pinta en su versión simple.
  final Set<Object> _lod = {};

  /// La llave para apagar el recorte, que existe **para poder demostrar que no
  /// se nota**: la prueba pinta la misma escena con él y sin él y exige que no
  /// cambie ni un píxel. Fuera de esa prueba no la toca nadie.
  static bool clipping = true;

  /// Esta cara lleva una lámpara apuntada y no se puede tirar aunque caiga
  /// fuera: el halo de una ventana mide hasta cien píxeles de radio, así que
  /// una ventana que se sale por el canto sigue alumbrando dentro.
  bool _lampHeld = false;

  /// Los edificios que este fotograma no pinta: los que no tocan la pantalla y
  /// los que no entraron en el presupuesto. Por identidad del grupo, que es lo
  /// que el recorrido tiene a mano.
  final Set<Object> _skip = {};

  /// Where the lit windows landed on screen this frame, so their light can be
  /// laid over the town after the masonry is down. x, y, radius, strength.
  final List<double> _lamps = [];

  /// Cuántos números lleva cada lámpara: dónde cae, cómo de grande, cuánto
  /// alumbra y a qué cara pertenece.
  static const int _lampStride = 5;

  /// True while the town being painted is the one being built, so a tap is
  /// only ever resolved against a piece of that town.
  bool _picking = false;

  /// The colours each house is painted in, worked out once per town.
  final Map<int, _Tone> _tone = {};

  /// Pieces already given a tap target this frame.

  /// How high the finishing wave has climbed, and how bright it still is.
  double _sweep = -1;
  double _sweepFade = 0;

  /// La pieza que está en el aire, hecha caras nuevas cada fotograma porque
  /// es lo único del pueblo que se mueve. Bajan por el orden con la gente:
  /// ver [adriftRiders].
  List<Rider> _adrift = const [];
  int _fallingPiece = -1;

  /// Cómo se pinta una cara de esa pieza en el pueblo que se está pintando, o
  /// null si no es el suyo. La gente se pinta lisa y ella es mampostería: lleva
  /// su cal, sus ventanas y el dedo, como archivada.
  void Function(Facet)? _paintAdrift;

  _Face? _nextFace() {
    if (_faceCount >= _facePool.length) return null;
    return _facePool[_faceCount++];
  }

  @override
  void paint(Canvas canvas, Size size) {
    final reloj = Stopwatch()..start();
    _paintTimed(canvas, size);
    RenderDebug.instance.painted(reloj.elapsedMicroseconds, _faceCount);
  }

  void _paintTimed(Canvas canvas, Size size) {
    if (!scene.cinematic || size.isEmpty) {
      _paintWorld(canvas, size, overlays: true);
      return;
    }
    // En calidad máxima el mundo se graba en vez de pintarse, pasa por la
    // cámara y después van encima los rótulos, que son interfaz y no tienen
    // por qué brillar ni cambiar de color con la hora.
    final rec = ui.PictureRecorder();
    final p = _paintWorld(
      Canvas(rec, Offset.zero & size),
      size,
      overlays: false,
    );
    final world = rec.endRecording();
    Cinema(scene.palette, p, size).compose(canvas, world);
    world.dispose();
    final town = scene.town;
    _drawTownGhost(canvas, p, size, town);
    _drawTownLabels(canvas, _texts!, town);
    _drawTownSigns(canvas, _texts!);
  }

  /// **El fotograma en dos mitades**, para quien puede poner algo en medio:
  /// ésta es la de abajo —el mundo— y [paintOver] la de arriba —la lente y
  /// los rótulos—.
  ///
  /// Lo que va en medio es el resplandor liviano, y lo que devuelve esto son
  /// sus dos filtros; null si no hay resplandor que poner. Ver
  /// [Cinema.lightGlow] para la idea y `TownCanvas` para quien lo arma. Lo
  /// que se ve es lo mismo que con [paint] salvo el resplandor, que sale de
  /// lo que ya hay pintado en vez de pintar el pueblo dos veces más.
  ///
  /// **El mundo va sin corregir de color**: la corrección es [colour], y la
  /// pone quien arma las capas, alrededor de esto y del resplandor.
  ({ui.ImageFilter cerca, ui.ImageFilter lejos})? paintUnder(
    Canvas canvas,
    Size size,
  ) {
    _reloj
      ..reset()
      ..start();
    _camara = null;
    if (!scene.cinematic || size.isEmpty) {
      _paintWorld(canvas, size, overlays: true);
      _reloj.stop();
      return null;
    }
    // Sin grabarlo: el mundo se pintaba en una grabación porque el
    // resplandor la volvía a pasar dos veces. Si nadie la repite, va
    // derecho al lienzo.
    final p = _paintWorld(canvas, size, overlays: false);
    final cine = _camara = Cinema(scene.palette, p, size);
    _reloj.stop();
    return RenderDebug.instance.bloom ? cine.lightGlow() : null;
  }

  /// La corrección de color de este fotograma, si la lleva: para quien lo
  /// pinta en dos mitades. Ver [paintUnder].
  List<double>? get colour => scene.cinematic && RenderDebug.instance.grade
      ? Cinema.grade(scene.palette)
      : null;

  /// La mitad de arriba de [paintUnder]: lo que va encima del resplandor.
  void paintOver(Canvas canvas, Size size) {
    final cine = _camara;
    if (cine != null) {
      _reloj.start();
      cine.over(canvas);
      final town = scene.town;
      _drawTownGhost(canvas, cine.p, size, town);
      _drawTownLabels(canvas, _texts!, town);
      _drawTownSigns(canvas, _texts!);
      _reloj.stop();
    }
    RenderDebug.instance.painted(_reloj.elapsedMicroseconds, _faceCount);
  }

  /// La cámara del fotograma que se está pintando en dos mitades, y lo que
  /// lleva costando.
  Cinema? _camara;
  final Stopwatch _reloj = Stopwatch();

  Projector _paintWorld(Canvas canvas, Size size, {required bool overlays}) {
    hits.clear();
    _faceCount = 0;
    _lamps.clear();
    _lampOwner.clear();
    _litWindows.clear();
    _lastFaceOf.clear();
    _lastNow = null;
    _canvasW = size.width;
    _canvasH = size.height;

    final p = scene.camera.projector(size.width, size.height, scene.time);
    final texts = _texts = WorldTexts(p, size);
    final fondo = Backdrop(scene, hits, texts);
    final horizonY = horizonOf(p, size);
    final town = scene.town;

    if (scene.backdrop) {
      fondo.drawSky(canvas, size, p, horizonY);
      fondo.drawGround(canvas, size, horizonY);
      fondo.drawTufts(canvas, p, size, horizonY);
    }
    // La fugaz va antes que las cordilleras: si alguna vez su recorrido
    // tocara una, pasa por detrás, que es donde está de verdad. El recorrido
    // ya se calcula para que no toque ninguna (ver `ShootingStar`); esto es
    // por si la cuenta falla, o si no hay cielo libre donde quepa.
    if (scene.backdrop) {
      fondo.drawShootingStar(canvas, size, p, horizonY);
      fondo.drawRanges(canvas, p, size, horizonY);
    }
    // Los rayos de sol, en calidad máxima: detrás del pueblo, que los tapa
    // él solo. Salen del cielo y los montes, no del cuadro entero: ver
    // [Cinema.raysBehind].
    if (!overlays && scene.cinematic && RenderDebug.instance.rays) {
      final cine = Cinema(scene.palette, p, size);
      if (cine.raysWanted) {
        final rec = ui.PictureRecorder();
        final cielo = Canvas(rec, Offset.zero & size);
        final solo = Backdrop(scene, TouchMap());
        solo.drawSky(cielo, size, p, horizonY);
        // El prado también, aunque no eche rayos: sin él, el cielo llega
        // hasta abajo y lo claro de las copias le cae encima al pasto.
        solo.drawGround(cielo, size, horizonY);
        solo.drawRanges(cielo, p, size, horizonY);
        final skyline = rec.endRecording();
        cine.raysBehind(canvas, skyline);
        skyline.dispose();
      }
    }
    // La gente se resuelve una vez por fotograma y se usa dos: para su sombra
    // en el suelo, que va debajo de todo, y para pintarla en su sitio del
    // orden, que va entre los edificios. Resolverla dos veces sería que la
    // sombra estuviera medio paso por detrás del pie.
    _folkNow.clear();
    final solo = scene.soloFolk;
    if (solo != null) {
      final talla = folkHeight(scene.towns.first.layout.character);
      final at = solo.at(scene.time);
      final screen = p.project(V3(at.x, talla * 0.6, at.z));
      if (screen != null) {
        _folkNow[0] = [
          _Walker(
            solo,
            at,
            talla,
            p.focal / math.max(screen.depth, 0.01) * talla,
            screen.depth,
            // Un vecino solo, posando para el retrato de los ajustes: ahí no
            // hay pueblo ni plaza, así que pisa el prado.
            0,
          ),
        ];
      }
    } else {
      for (var i = 0; i < scene.towns.length; i++) {
        final e = scene.towns[i];
        final take = math.min(e.placed, e.layout.pieces.length);
        // Con cero piezas también, si ya se fundó: el consejero está en la
        // plaza desde el primer día.
        final fundado =
            take > 0 || (e.founded && FoundingShow.settled(scene.founding));
        if (fundado && RenderDebug.instance.folk) {
          _folkNow[i] = _folkOut(
            p,
            e,
            scene.palette,
            take,
            size,
            mine: i == scene.active,
          );
        }
      }
    }
    // Lo que se mueve, resuelto una vez: se usa para su sombra, que va
    // debajo de todo, y después para pintarlo en su sitio del orden.
    _gentePintada.clear();
    _aguaPintada.clear();
    _sombraMovil.clear();
    if (solo == null) {
      for (var i = 0; i < scene.towns.length; i++) {
        final e = scene.towns[i];
        final take = math.min(e.placed, e.layout.pieces.length);
        if (take <= 0 && !e.founded) continue;
        // En puñados, para repartirlos por el árbol de una vez y no cara a
        // cara: ver [grouped].
        _gentePintada[i] = grouped(
          _folkRiders(p, e, _folkNow[i] ?? const <_Walker>[], i),
        );
        _aguaPintada[i] = grouped(
          _plazaRiders(p, e, scene.palette, shadows: false),
        );
        // Sólo si se van a pintar sombras: fuera de la calidad máxima nadie
        // las pide, y armarlas es de lo más caro de lo que se mueve.
        _sombraMovil[i] = !scene.cinematic
            ? const []
            : [
                ..._casterDe(_gentePintada[i]!),
                ..._sombraAgua(e.layout, scene.palette, _aguaPintada[i]!),
              ];
      }
    }
    // Los caminos de tierra, lo primero sobre la hierba: las sombras caen
    // encima de ellos y las casas los tapan donde llegan a su puerta.
    for (final e in scene.towns) {
      if (e.placed > 0) _drawTownPaths(canvas, p, e.layout);
    }
    if (scene.cinematic && RenderDebug.instance.shadows) {
      drawCastShadows(canvas, p, scene.palette, [
        for (var i = 0; i < scene.towns.length; i++)
          // Con la plaza ya en el suelo, aunque no haya nada más: la fuente
          // echa sombra desde el día que se funda.
          if (scene.towns[i].placed > 0 ||
              (scene.towns[i].founded && FoundingShow.settled(scene.founding)))
            (
              scene.towns[i].layout,
              scene.towns[i].placed,
              [
                ...builtTown(
                  scene.towns[i].layout,
                  math.min(
                    scene.towns[i].placed,
                    scene.towns[i].layout.pieces.length,
                  ),
                ).casters,
                ..._sombraMovil[i] ?? const [],
              ],
            ),
      ]);
    }
    for (var i = 0; i < scene.towns.length; i++) {
      _drawTownGround(
        canvas,
        p,
        scene.towns[i].layout,
        _folkNow[i] ?? const [],
      );
    }
    _drawRings(canvas, p, town, overlay: false);
    _collectTown(p, size);
    _lampsAfterBuildings();
    _flush(canvas, size);
    _keepFaces();
    _drawBirds(canvas, p, size, town);
    _drawRings(canvas, p, town, overlay: true);
    if (overlays) {
      _drawTownGhost(canvas, p, size, town);
      _drawTownLabels(canvas, texts, town);
      _drawTownSigns(canvas, texts);
    }
    _findBoards(p, size);
    _drawParticles(canvas, p);
    fondo.drawAtmosphere(canvas, size, horizonY);
    fondo.drawStarLight(canvas, size, p);
    final fiesta = scene.fiesta;
    if (fiesta != null) {
      paintFiesta(canvas, p, size, scene.palette, fiesta, fiesta.t);
    }
    return p;
  }

  // ------------------------------------------------------------- far wall

  void _quad(Projector p, V3 a, V3 b, V3 c, V3 d, int color) {
    final pts = [a, b, c, d];
    for (var i = 0; i < 4; i++) {
      final cp = p.cameraOf(pts[i]);
      _clipA[i * 3] = cp.x;
      _clipA[i * 3 + 1] = cp.y;
      _clipA[i * 3 + 2] = cp.z;
    }
    _emit(p, _clipA, 4, color);
  }

  /// Clips a camera-space polygon, projects it and queues it.
  ///
  /// Queues, not sorts. Faces are painted in the order they arrive here, and
  /// the order they arrive in is already the right one: that is what the tree
  /// walk and the box ordering are for. A depth number per face was the old
  /// way, and a single number cannot say which of two faces that overlap in
  /// depth is in front — there is no such number, which is why every bug this
  /// renderer ever had came back at a different angle.
  void _emit(Projector p, Float64List cam, int count, int color) {
    final conLampara = _lampHeld;
    _lampHeld = false;
    final m = clipNear(cam, count, _clipB, p.near);
    if (m < 3) return;
    final f = _nextFace();
    if (f == null) return;
    var x0 = double.infinity, y0 = double.infinity;
    var x1 = -double.infinity, y1 = -double.infinity;
    for (var i = 0; i < m; i++) {
      final z = _clipB[i * 3 + 2];
      final x = p.screenX(_clipB[i * 3], z);
      final y = p.screenY(_clipB[i * 3 + 1], z);
      f.pts[i * 2] = x;
      f.pts[i * 2 + 1] = y;
      if (x < x0) x0 = x;
      if (x > x1) x1 = x;
      if (y < y0) y0 = y;
      if (y > y1) y1 = y;
    }
    // **Lo que cae entero fuera del lienzo no se guarda.**
    //
    // Se pintaba igual: se proyectaba, se sombreaba, se le armaba el trazado y
    // se mandaban dos llamadas de dibujo para que la tarjeta gráfica la
    // descartara. Medido con la cámara donde la pone la app, **la mitad de las
    // caras de un fotograma no tocan ni un píxel**: 1 741 de 3 378 con
    // doscientas piezas.
    //
    // Y no puede cambiar lo que se ve, que es lo que hay que exigirle a algo
    // así. El recorte contra el plano cercano ya pasó, así que todos los
    // vértices están delante de la cámara y su proyección es finita; un
    // polígono convexo cabe entero dentro del rectángulo de sus vértices, de
    // modo que si ese rectángulo no toca el lienzo, el polígono tampoco. El
    // margen es por la costura, que sobresale medio píxel.
    //
    // Esto **no toca el orden**: quita de la lista caras que no pintan nada,
    // y el orden lo siguen decidiendo los planos del árbol como siempre.
    if (clipping &&
        !conLampara &&
        (x1 < -_borde ||
            y1 < -_borde ||
            x0 > _canvasW + _borde ||
            y0 > _canvasH + _borde)) {
      _faceCount--;
      culled++;
      return;
    }
    f.n = m;
    f.color = color;
    f.owner = TouchMap.nobody;
    f.data = 0;
    if (scene.cinematic) _heights(p, f, m);
  }

  /// Para la oclusión: a qué altura del mundo está cada vértice de la cara y
  /// si la cara es una pared. Sale de las coordenadas de cámara que acaban de
  /// recortarse, deshaciendo la cámara, así que no hay que pasar nada más.
  void _heights(Projector p, _Face f, int m) {
    final ey = p.eye.y, ry = p.right.y, uy = p.up.y, fy = p.forward.y;
    var nx = 0.0, ny = 0.0, nz = 0.0;
    for (var i = 0; i < m; i++) {
      final x = _clipB[i * 3], y = _clipB[i * 3 + 1], z = _clipB[i * 3 + 2];
      f.ys[i] = ey + ry * x + uy * y + fy * z;
      final j = (i + 1) % m;
      final x2 = _clipB[j * 3], y2 = _clipB[j * 3 + 1], z2 = _clipB[j * 3 + 2];
      nx += (y - y2) * (z + z2);
      ny += (z - z2) * (x + x2);
      nz += (x - x2) * (y + y2);
    }
    final l = math.sqrt(nx * nx + ny * ny + nz * nz);
    if (l < 1e-9) {
      f.wall = false;
      return;
    }
    // La componente vertical de la normal, llevada de la cámara al mundo.
    final wy = (ry * nx + uy * ny + fy * nz) / l;
    f.wall = wy.abs() < 0.35;
  }

  /// Cuánto se oscurece un vértice de pared a esta altura: el pie del muro
  /// recoge menos cielo que la cornisa, y eso es lo que lo asienta en el
  /// suelo.
  static double _occlusion(double y) {
    if (y >= 1.4) return 1.0;
    final t = clampD(y / 1.4, 0, 1);
    return 0.70 + 0.30 * t * t * (3 - 2 * t);
  }

  static int _darken(int c, double k) {
    if (k >= 0.999) return c;
    final r = ((c >> 16) & 0xFF) * k, g = ((c >> 8) & 0xFF) * k;
    final b = (c & 0xFF) * k;
    return (c & 0xFF000000) | (r.round() << 16) | (g.round() << 8) | b.round();
  }

  // --------------------------------------------------------------- stones

  /// The lanes between the blocks, and the shadow each building sits in.
  /// Los caminos de tierra de [TownLayout.paths], pintados sobre la hierba.
  ///
  /// Cada uno es una cinta en el suelo y no una raya en la pantalla: así se
  /// estrecha con la distancia como se estrecha todo, y de lejos se pierde en
  /// vez de quedarse del mismo grosor que de cerca.
  void _drawTownPaths(Canvas canvas, Projector p, TownLayout town) {
    final rutas = town.paths;
    if (rutas.isEmpty) return;
    final pal = scene.palette;
    // Color miel, pastel: el de los caminos de tierra apisonada de una aldea
    // de juguete, más claro y cálido que el prado. Algo de la luz del prado
    // le llega igual, para que de noche no brille.
    final tierra = Color.lerp(
      const Color(0xFFD9B678),
      pal.ground,
      0.18 + 0.5 * (1 - pal.daylight),
    )!;
    final ancho = 0.2 * town.character.spread;
    // Sin contorno: la orilla más oscura lo recortaba del prado como una
    // pegatina, y un camino de tierra se funde con la hierba.
    final relleno = Paint()..color = tierra;
    final orillas = _orillas[town] ??= [
      for (final ruta in rutas) _orillaDe(ruta, ancho),
    ];
    final eye = p.eye, right = p.right, up = p.up, forward = p.forward;
    final ex = eye.x, ey = eye.y, ez = eye.z;
    final fuera = _fuera;
    for (var r = 0; r < rutas.length; r++) {
      final ruta = rutas[r];
      // De lejos no: una cinta de medio píxel es ruido.
      final c = p.project(V3(ruta.first.$1, 0, ruta.first.$2));
      if (c == null || p.focal / c.depth * ancho * 2 < 0.7) continue;
      final orilla = orillas[r];
      final n = orilla.length ~/ 4;
      if (n < 2) continue;
      // Las dos orillas a la pantalla: la izquierda de ida y la derecha de
      // vuelta, que es el contorno de la cinta. Las mismas cuentas que
      // [Projector.project], punto por punto.
      final cinta = Float64List(n * 4);
      var roto = false;
      var x0 = double.infinity, x1 = -double.infinity;
      var y0 = double.infinity, y1 = -double.infinity;
      for (var i = 0; i < n * 2; i++) {
        // Los `n` primeros son la orilla izquierda; los demás, la derecha.
        final k = i < n ? i * 4 : (i - n) * 4 + 2;
        final dx = orilla[k] - ex, dy = 0.004 - ey, dz = orilla[k + 1] - ez;
        final z = dx * forward.x + dy * forward.y + dz * forward.z;
        if (z < p.near) {
          roto = true;
          break;
        }
        final x = p.screenX(dx * right.x + dy * right.y + dz * right.z, z);
        final y = p.screenY(dx * up.x + dy * up.y + dz * up.z, z);
        // La derecha se anota al revés, desde el final.
        final j = i < n ? i : n * 3 - 1 - i;
        cinta[j * 2] = x;
        cinta[j * 2 + 1] = y;
        if (x < x0) x0 = x;
        if (x > x1) x1 = x;
        if (y < y0) y0 = y;
        if (y > y1) y1 = y;
      }
      if (roto) continue;
      // Lo que cae entero fuera del lienzo no se manda: no pinta nada, y
      // con la cámara cerca son casi todos.
      if (x1 < -fuera ||
          y1 < -fuera ||
          x0 > _canvasW + fuera ||
          y0 > _canvasH + fuera) {
        continue;
      }
      canvas.drawPath(
        Path()..addPolygon([
          for (var i = 0; i < n * 2; i++)
            Offset(cinta[i * 2], cinta[i * 2 + 1]),
        ], true),
        relleno,
      );
    }
  }

  /// Cuánto puede salirse algo del lienzo y todavía contar. Un par de
  /// píxeles, por el borde suavizado; en calidad máxima, lo que alcanza el
  /// resplandor más ancho de la cámara —tres veces su desenfoque—, que
  /// recoge luz de lo que quedó justo fuera de cuadro.
  double get _fuera => scene.cinematic ? 128 : 2;

  /// Si un círculo de radio [r] en ([x], [y]) queda entero fuera del lienzo.
  bool _lejosDelLienzo(double x, double y, double r) {
    final fuera = _fuera + r;
    return x < -fuera ||
        y < -fuera ||
        x > _canvasW + fuera ||
        y > _canvasH + fuera;
  }

  /// Las orillas de cada camino de un pueblo, en el suelo. Un pueblo no
  /// mueve sus caminos, así que se sacan una vez: lo que cambia de un
  /// fotograma a otro es desde dónde se miran.
  static final Expando<List<Float64List>> _orillas = Expando('orillas');

  /// Las dos orillas de [ruta]: por cada punto, `x, z` de la izquierda y
  /// `x, z` de la derecha.
  ///
  /// **Con los bordes comidos.** Una cinta de ancho fijo es una línea
  /// dibujada con regla, y un camino de tierra no lo dibuja nadie: lo pisa
  /// la gente, y se ensancha donde se paran, se angosta donde el pasto le
  /// gana, y cada orilla tiene sus mordidas. Tres cosas, todas sacadas de la
  /// posición de cada punto, así que el camino es siempre el mismo y no
  /// titila:
  ///  - el ancho respira despacio a lo largo del camino;
  ///  - cada orilla tiene su propio diente, punto a punto;
  ///  - y el medio serpentea un poco de lado a lado.
  static Float64List _orillaDe(List<(double, double)> ruta, double ancho) {
    final out = <double>[];
    final semilla = hash32(
      (ruta.first.$1 * 97).round(),
      (ruta.first.$2 * 97).round(),
      0xCA41,
    );
    final fase = hash01(semilla, 1) * 6.28;
    for (var i = 0; i < ruta.length; i++) {
      final a = ruta[i == 0 ? 0 : i - 1],
          b = ruta[i == ruta.length - 1 ? i : i + 1];
      var nx = -(b.$2 - a.$2), nz = b.$1 - a.$1;
      final l = math.sqrt(nx * nx + nz * nz);
      if (l < 1e-9) continue;
      nx /= l;
      nz /= l;
      // Más ancho donde arranca, que es la puerta, y apenas más fino al
      // llegar: afinado del todo, la punta asomaba en el bordillo de la
      // plaza como un lápiz.
      final w =
          ancho *
          (1.15 - 0.12 * i / (ruta.length - 1)) *
          (1 + 0.22 * math.sin(i * 0.55 + fase));
      final (x0, z0) = ruta[i];
      final punta = i == 0 || i == ruta.length - 1;
      final lado = punta ? 0.0 : ancho * 0.35 * math.sin(i * 0.37 + fase * 2);
      final x = x0 + nx * lado, z = z0 + nz * lado;
      final h = hash32((x0 * 211).round(), (z0 * 211).round(), semilla);
      final wi = w * (punta ? 1 : hashRange(0.72, 1.18, h, 1));
      final wd = w * (punta ? 1 : hashRange(0.72, 1.18, h, 2));
      out
        ..add(x + nx * wi)
        ..add(z + nz * wi)
        ..add(x - nx * wd)
        ..add(z - nz * wd);
    }
    return Float64List.fromList(out);
  }

  void _drawTownGround(
    Canvas canvas,
    Projector p,
    TownLayout town, [
    List<_Walker> folk = const [],
  ]) {
    final pal = scene.palette;
    // Debajo de cada casa hubo un ejido de tierra pisada: un polígono pardo de
    // ocho lados, desdibujado, que se pintaba en el suelo alrededor. La idea
    // era el suelo que la gente pisa, gastado junto a la puerta; lo que se veía
    // era una mancha de barro con la casa flotando encima, y ocho de ellas una
    // al lado de otra convertían el prado en un mapa de manchas. El pueblo está
    // sobre hierba y sobre hierba se queda: lo único que hace falta para que
    // una casa no flote es su sombra de contacto, que es la de aquí abajo.

    // A soft pool of shade under each building. The wall gets a real projected
    // shadow; a hundred and fifty houses would cost far too much for that, and
    // at this size a contact shadow is what stops them floating anyway.
    final light = pal.lightDir;
    final drop = clampD(1.0 / math.max(0.25, light.y), 0.8, 2.4);
    for (final b in town.buildings) {
      if (b.placedPieces <= 0 || b.peakY <= 0.05) continue;
      final h = b.peakY;
      final at = p.project(
        V3(
          b.cx - light.x * drop * h * 0.35,
          0.006,
          b.cz - light.z * drop * h * 0.35,
        ),
      );
      if (at == null) continue;
      final r = p.focal / at.depth * (1.3 + h * 0.18);
      if (r < 2) continue;
      // Y la que cae entera fuera del lienzo tampoco: con la cámara cerca
      // son casi todas, y cada una es un degradado hecho para nada.
      if (_lejosDelLienzo(at.x, at.y, r)) continue;
      canvas.drawCircle(
        Offset(at.x, at.y),
        r,
        Paint()
          ..shader = ui.Gradient.radial(Offset(at.x, at.y), r, [
            pal.ink.withValues(alpha: 0.20),
            pal.ink.withValues(alpha: 0),
          ]),
      );
    }

    // Y una debajo de cada vecino, que es lo único que lo pega al suelo.
    //
    // Va aquí, con las de los edificios y antes de la mampostería, y no
    // después: una sombra pintada al final es una mancha encima de la hierba
    // y de todo lo que haya en medio. Pintada aquí la tapa cualquier cosa que
    // esté delante, que es lo que hace una sombra.
    // Y debajo de cada oveja, por lo mismo.
    final tOvejas = pal.isDaylight ? scene.time : 0.0;
    for (final b in town.buildings) {
      for (var k = 0; k < b.placedPieces; k++) {
        final j = b.firstPiece + k;
        if (j >= town.pieces.length) break;
        final piece = town.pieces[j];
        if (piece.kind != PieceKind.sheep) continue;
        for (final (x, z, _, tam) in rebano(piece, tOvejas)) {
          final at = p.project(V3(x, 0.007, z));
          if (at == null) continue;
          final r = p.focal / at.depth * 0.32 * tam;
          if (r < 1.1) continue;
          if (_lejosDelLienzo(at.x, at.y, r)) continue;
          canvas.drawCircle(
            Offset(at.x, at.y),
            r,
            Paint()
              ..shader = ui.Gradient.radial(Offset(at.x, at.y), r, [
                pal.ink.withValues(alpha: 0.26 * pal.daylight),
                pal.ink.withValues(alpha: 0),
              ]),
          );
        }
      }
    }
    for (final b in town.buildings) {
      for (var k = 0; k < b.placedPieces; k++) {
        final j = b.firstPiece + k;
        if (j >= town.pieces.length) break;
        final piece = town.pieces[j];
        if (piece.kind != PieceKind.hens) continue;
        final tam = piece.y1 - piece.y0;
        for (final (x, z, _, _, _) in bandada(piece, tOvejas)) {
          final at = p.project(V3(x, 0.007, z));
          if (at == null) continue;
          final r = p.focal / at.depth * 0.42 * tam;
          if (r < 1.1) continue;
          canvas.drawCircle(
            Offset(at.x, at.y),
            r,
            Paint()
              ..shader = ui.Gradient.radial(Offset(at.x, at.y), r, [
                pal.ink.withValues(alpha: 0.24 * pal.daylight),
                pal.ink.withValues(alpha: 0),
              ]),
          );
        }
      }
    }
    for (final v in folk) {
      final at = p.project(V3(v.at.x, 0.007, v.at.z));
      if (at == null) continue;
      final r = p.focal / at.depth * v.size * 0.42;
      if (r < 1.1) continue;
      if (_lejosDelLienzo(at.x, at.y, r)) continue;
      canvas.drawCircle(
        Offset(at.x, at.y),
        r,
        Paint()
          ..shader = ui.Gradient.radial(Offset(at.x, at.y), r, [
            pal.ink.withValues(alpha: 0.30 * pal.daylight),
            pal.ink.withValues(alpha: 0),
          ]),
      );
    }
  }

  /// A ghost of the piece that is about to be laid.
  ///
  /// The town always shows you the next thing it is waiting for: an outline
  /// standing where the piece will go, breathing on its own and firming up as
  /// the button is held. It is the difference between pressing a button and
  /// finishing something you can already see.
  void _drawTownGhost(Canvas canvas, Projector p, Size size, TownLayout town) {
    if (!scene.ghost) return;
    if (scene.fx != null) return; // one is already in flight
    final piece = town.pieceFor(scene.placed);
    if (piece == null) return;
    final pal = scene.palette;
    final charge = scene.charge;

    // A slow breath when idle, and a firm hold while the button is down.
    final breath = 0.5 + 0.5 * math.sin(scene.time * 2.1);
    final alpha = 0.16 + breath * 0.10 + charge * 0.55;

    final y0 = piece.y0, y1 = piece.y1;
    final x0 = piece.x0, x1 = piece.x1, z0 = piece.z0, z1 = piece.z1;
    if (p.cameraOf(V3(piece.cx, (y0 + y1) / 2, piece.cz)).z <= p.near) return;

    Offset? at(double x, double y, double z) {
      final q = p.project(V3(x, y, z));
      return q == null ? null : Offset(q.x, q.y);
    }

    final lo = [at(x0, y0, z0), at(x1, y0, z0), at(x1, y0, z1), at(x0, y0, z1)];
    final hi = [at(x0, y1, z0), at(x1, y1, z0), at(x1, y1, z1), at(x0, y1, z1)];
    if (lo.contains(null) || hi.contains(null)) return;

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1 + charge * 1.6
      ..strokeCap = StrokeCap.round
      ..color = Color.lerp(
        pal.accent,
        Colors.white,
        0.35 + charge * 0.4,
      )!.withValues(alpha: alpha);

    // Only the uprights and the top: a full cage reads as a bug report.
    final path = Path();
    for (var i = 0; i < 4; i++) {
      path
        ..moveTo(hi[i]!.dx, hi[i]!.dy)
        ..lineTo(hi[(i + 1) % 4]!.dx, hi[(i + 1) % 4]!.dy);
      // The corner posts, drawn as short ticks up from the ground.
      final a = lo[i]!, b = hi[i]!;
      path
        ..moveTo(a.dx, a.dy)
        ..lineTo(a.dx + (b.dx - a.dx) * 0.28, a.dy + (b.dy - a.dy) * 0.28)
        ..moveTo(b.dx - (b.dx - a.dx) * 0.28, b.dy - (b.dy - a.dy) * 0.28)
        ..lineTo(b.dx, b.dy);
    }
    canvas.drawPath(path, line);

    // A patch of light on the ground where it will land, so the eye knows
    // where to look even when the piece itself is a chimney on a far roof.
    final foot = at(piece.cx, math.max(0.02, y0), piece.cz);
    if (foot != null) {
      final q = p.cameraOf(V3(piece.cx, y0, piece.cz));
      final r =
          p.focal / q.z * math.max(piece.w, piece.d) * (0.7 + charge * 0.3);
      if (r > 2) {
        canvas.drawCircle(
          foot,
          r,
          Paint()
            ..shader = ui.Gradient.radial(foot, r, [
              Color.lerp(
                pal.accent,
                Colors.white,
                0.5,
              )!.withValues(alpha: 0.10 + charge * 0.30),
              const Color(0x00000000),
            ]),
        );
      }
    }
  }

  /// The ring that runs out across the ground when something lands or is
  /// finished. Two lines and it is the thing the eye actually follows.
  void _drawRings(
    Canvas canvas,
    Projector p,
    TownLayout town, {
    required bool overlay,
  }) {
    final pal = scene.palette;

    void ring(
      double cx,
      double cz,
      double r,
      double alpha,
      Color c,
      double width,
    ) {
      if (alpha <= 0.01 || r <= 0.02) return;
      const steps = 28;
      final path = Path();
      for (var i = 0; i <= steps; i++) {
        final a = i * 2 * math.pi / steps;
        final at = p.project(
          V3(cx + math.cos(a) * r, 0.02, cz + math.sin(a) * r),
        );
        if (at == null) return;
        if (i == 0) {
          path.moveTo(at.x, at.y);
        } else {
          path.lineTo(at.x, at.y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = c.withValues(alpha: alpha)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.6),
      );
    }

    final fx = scene.fx;

    // The shadow of the piece still in the air, closing under it as it comes
    // down. This is the whole of the anticipation: you can see exactly where it
    // is going and exactly how long it has left.
    if (!overlay && fx != null && !fx.landed) {
      final piece = town.pieceFor(fx.brickIndex);
      if (piece != null) {
        final up = fx.yOffset;
        final t = clampD(1 - up / 2.3, 0, 1);
        final at = p.project(V3(piece.cx, math.max(piece.y0, 0.02), piece.cz));
        if (at != null) {
          final base = math.max(piece.w, piece.d) * 0.55;
          final r = p.focal / at.depth * base * (1.7 - t * 0.85);
          if (r > 1.5) {
            canvas.drawCircle(
              Offset(at.x, at.y),
              r,
              Paint()
                ..shader = ui.Gradient.radial(Offset(at.x, at.y), r, [
                  pal.ink.withValues(alpha: 0.10 + t * 0.30),
                  pal.ink.withValues(alpha: 0),
                ]),
            );
          }
        }
      }
    }

    // The dust ring under a piece that has just landed. Drawn before the
    // masonry, because dust goes behind a wall; the gold below is light, and
    // light goes in front.
    if (!overlay && fx != null && fx.landed) {
      final piece = town.pieceFor(fx.brickIndex);
      if (piece != null) {
        final t = clampD(fx.sinceImpact / 0.55, 0, 1);
        ring(
          piece.cx,
          piece.cz,
          0.25 + t * 2.1,
          (1 - t) * (1 - t) * 0.55,
          Color.lerp(pal.stoneWarm, Colors.white, 0.4)!,
          2.4,
        );
      }
    }

    if (!overlay) return;

    // Two rings out from a building that has just been finished.
    final justDone = scene.finished;
    if (justDone != null && justDone < town.buildings.length) {
      final b = town.buildings[justDone];
      for (var i = 0; i < 2; i++) {
        final t = clampD((scene.finishedAge - i * 0.22) / 1.5, 0, 1);
        if (t <= 0) continue;
        final ease = 1 - math.pow(1 - t, 3).toDouble();
        ring(
          b.cx,
          b.cz,
          0.4 + ease * (b.isLandmark ? 7.5 : 4.4),
          (1 - t) * (1 - t) * (b.isLandmark ? 0.85 : 0.6),
          const Color(0xFFF2C25B),
          b.isLandmark ? 3.0 : 2.2,
        );
      }
    }
  }

  /// La luz que echa una ventana encendida. La mitad de lo que es un pueblo de
  /// noche es el halo alrededor de las ventanas, no las ventanas.
  ///
  /// **Se pinta en su sitio del orden, no al final.** Se pintaba al final,
  /// sobre el pueblo ya levantado, y eso en un rasterizador sin búfer de
  /// profundidad quiere decir exactamente lo que parece: el resplandor de una
  /// ventana de la fila de atrás salía **a través** de la casa de delante, y
  /// desde lejos el pueblo entero se veía con manchas cálidas encima de los
  /// tejados que las tapan. El halo es geometría como todo lo demás y tiene
  /// que ir donde le toca — detrás de lo que está delante.
  void _lampAt(Canvas canvas, Size size, Paint paint, int i) {
    final x = _lamps[i], y = _lamps[i + 1];
    // En calidad máxima la luz de una ventana llega más lejos.
    final mas = scene.cinematic ? 1.2 : 1.0;
    final r = _lamps[i + 2] * 3.0 * mas, k = _lamps[i + 3] * mas;
    if (x < -r || x > size.width + r || y < -r || y > size.height + r) return;
    const warm = Color(0xFFFFC978);
    paint.shader = ui.Gradient.radial(
      Offset(x, y),
      r,
      [
        warm.withValues(alpha: 0.16 * k),
        warm.withValues(alpha: 0.055 * k),
        const Color(0x00000000),
      ],
      [0.0, 0.38, 1.0],
    );
    canvas.drawCircle(Offset(x, y), r, paint);
  }

  /// The sign over each town: its symbol, its name and how much of it is
  /// standing.
  ///
  /// This is the whole reason several towns share a valley. From far enough
  /// back you cannot read a house, but you can read four signs and see under
  /// each one how big and how lit its town is — which is the answer to "me
  /// está yendo bien con esto y mal con lo otro", said in one look.
  ///
  /// (See [_drawTownSigns] below; this doc belongs to it.)

  /// Where each town's notice board landed, so a finger can find it.
  ///
  /// Worked out from the plank's own four corners rather than from a marker
  /// hung over the town: the thing you tap is the thing you can see, and from
  /// far enough away that it is a smudge there is nothing to tap at all.
  ///
  /// Desde cualquier lado, eso sí. Antes sólo se podía tocar desde delante,
  /// porque por detrás la plancha es una plancha; pero uno orbita el pueblo
  /// mirando cosas y al llegar al tablón quiere entrar, no dar media vuelta
  /// primero. De canto sigue sin poder tocarse, y eso lo resuelve solo el
  /// mínimo de doce píxeles: de canto no hay nada a lo que apuntar.
  void _findBoards(Projector p, Size size) {
    for (var i = 0; i < scene.towns.length; i++) {
      final e = scene.towns[i];
      // Aunque no tenga ninguna pieza: un pueblo recién fundado ya tiene su
      // plaza y su tablón. Se saltaban los de cero piezas, de cuando un
      // pueblo sin piezas no tenía plaza, y el tablón de un segundo pueblo
      // recién fundado se veía pero no se abría al tocarlo. Si no se pintó,
      // no hay cara del tablón que tocar, así que esto no abre nada fantasma.
      final l = e.layout;
      // Desde el valle no se tocan los muebles de una plaza.
      //
      // Y esto **no se puede decidir por el tamaño**, que es lo que se intentó
      // primero: en el pueblo más grande que encuadra la app un mueble chico
      // de la plaza ocupa catorce píxeles de alto, y desde el valle el tablón
      // ocupa trece. Se
      // solapan, así que cualquier umbral de píxeles o deja sin blanco a un
      // pueblo crecido o reparte blancos de dedo sobre un valle entero.
      //
      // Lo que sí los separa es de qué se está mirando: a qué distancia tenés
      // el ojo de **esa** plaza. Dentro de un pueblo, de nueve a sesenta;
      // mirando el valle, más de cien. Sesenta es el tope con el que la app
      // encuadra un pueblo, así que la frontera es la misma línea y no un
      // número nuevo: mientras la cámara esté donde estaría mirando este
      // pueblo, sus muebles se tocan.
      // Un cuarto de holgura sobre ese tope: el encuadre deja la cámara justo
      // ahí, así que sin margen el pueblo más grande se queda sin blanco por
      // dos centésimas, y apartarse un dedo de más lo quitaría de golpe.
      const alcance = OrbitCamera.townFraming * 1.25;
      final dx = l.cx - p.eye.x, dz = l.cz - p.eye.z, dy = p.eye.y;
      if (dx * dx + dy * dy + dz * dz > alcance * alcance) continue;
      final board = _screenBox(p, size, NoticeBoard.boxAt(l.cx, l.cz));
      if (board != null) boards.add(BoardHit(i, board));
    }
  }

  /// El rectángulo que ocupa en pantalla una cara del mundo, o nulo si no hay
  /// nada ahí a lo que apuntar.
  ///
  /// Es para el tablón: un mueble pequeño en la plaza cuyas cuatro esquinas se
  /// conocen. Fuera del
  /// encuadre no hay blanco, y más pequeño que la yema de un dedo tampoco:
  /// nadie apuntaba a algo de ocho píxeles, y de canto un tablero no tiene
  /// ancho ninguno.
  ///
  /// **Y nunca más chico que un dedo**, que es lo que no se había pensado.
  ///
  /// La plancha del tablón mira a la fuente, o sea al sudeste; la cámara se
  /// planta en `yaw = 0.62`, que es por donde se entra a un pueblo. Entre las
  /// dos cosas hay cien grados: con el encuadre de siempre —el que te deja la
  /// app sola, sin que toques nada— **el tablón se ve de canto**. Medido en un
  /// pueblo de cuarenta piezas: la plancha ocupa tres píxeles de ancho por
  /// veintiuno de alto.
  ///
  /// Así que el blanco era un pelo vertical en medio de una plaza, y apuntarle
  /// con un pulgar no es que fuera difícil: no era posible. Lo que llegaba al
  /// dedo era la casa de detrás, o el suelo.
  ///
  /// No se arregla midiendo mejor —de canto una tabla mide lo que mide— sino
  /// admitiendo que el blanco de un dedo y la silueta de una cosa no son la
  /// misma cosa. Cuarenta y cuatro píxeles de lado como mínimo, centrados en
  /// lo que se ve. Alrededor del tablón hay plaza vacía, y tocar la plaza no
  /// hace nada, así que lo que se come el blanco es sitio que no valía nada —
  /// y cerca del tablón, lo que uno quería era el tablón.
  Rect? _screenBox(Projector p, Size size, List<V3> face) {
    var x0 = double.infinity, y0 = double.infinity;
    var x1 = -double.infinity, y1 = -double.infinity;
    for (final v in face) {
      final at = p.project(v);
      if (at == null) return null;
      if (at.x < x0) x0 = at.x;
      if (at.x > x1) x1 = at.x;
      if (at.y < y0) y0 = at.y;
      if (at.y > y1) y1 = at.y;
    }
    // El mínimo se mide sobre lo que de verdad ocupa, antes de agrandarlo:
    // así un tablón que desde el otro lado del valle es una mota sigue sin
    // tener blanco, en vez de ganar uno de cuarenta y cuatro píxeles en medio
    // de un pueblo que se ve entero del tamaño de un pulgar.
    if (x1 - x0 < 12 && y1 - y0 < 12) return null;
    if (x1 < 0 || x0 > size.width || y1 < 0 || y0 > size.height) return null;
    return _forFinger(Rect.fromLTRB(x0, y0, x1, y1).inflate(9));
  }

  /// Lo que mide de lado, como poco, algo a lo que se apunta con el dedo.
  ///
  /// Cuarenta y cuatro, que es el mínimo que pide Apple y está cerca del de
  /// Material. No es un número de diseño gráfico: es el ancho de la yema de un
  /// pulgar, y por debajo de eso lo que se toca no lo decide quien toca.
  static const double _finger = 44;

  /// El mismo rectángulo, crecido hasta donde lo pueda encontrar un pulgar.
  ///
  /// Centrado, porque lo que se vio sigue estando en el medio: lo que crece es
  /// el margen de error, no la mentira sobre dónde está la cosa.
  static Rect _forFinger(Rect r) {
    final dx = math.max(0.0, (_finger - r.width) / 2);
    final dy = math.max(0.0, (_finger - r.height) / 2);
    if (dx == 0 && dy == 0) return r;
    return Rect.fromLTRB(r.left - dx, r.top - dy, r.right + dx, r.bottom + dy);
  }

  void _drawTownSigns(Canvas canvas, WorldTexts texts) {
    if (scene.towns.length < 2) return;
    final pal = scene.palette;
    final dark = darkSky(scene.palette);
    final eye = texts.projector.eye;

    // De lejos a cerca: cuando dos carteles se pisan, el del pueblo de
    // delante queda encima —y es el que se toca, que lo último pintado es lo
    // que está debajo del dedo—.
    final rows = <(double, int)>[];
    for (var i = 0; i < scene.towns.length; i++) {
      final l = scene.towns[i].layout;
      final dx = l.cx - eye.x, dz = l.cz - eye.z;
      rows.add((dx * dx + dz * dz, i));
    }
    rows.sort((a, b) => b.$1.compareTo(a.$1));

    for (final (_, i) in rows) {
      final e = scene.towns[i];
      final l = e.layout;
      // Over the top of the town, not over the middle of it.
      //
      // It used to hang at a height guessed from how wide the town is, which
      // for a small one is barely off the ground — so a plate wider than the
      // hamlet under it covered the hamlet completely. Now it clears whatever
      // the tallest thing standing is, and then lifts a fixed distance further
      // up the screen, which holds at any angle and any distance: the valley
      // view is for looking at the towns, so nothing in it may sit on one.
      //
      // Clavado ahí y en ningún otro sitio. Estuvo recortado contra los dos
      // bordes de la pantalla, así que un pueblo que se iba de cuadro dejaba
      // su nombre pegado al canto: girar la cámara se sentía como que el
      // cartel te seguía. Un cartel está clavado en su pueblo; si el pueblo se
      // sale, el cartel se sale con él y se corta como se cortaría un cartel
      // de verdad. De eso se encarga [WorldTexts], que es quien no deja que
      // vuelva a pasar.
      final top = math.max(l.tallest, 2.0) + 0.8;
      final pin = texts.pin(V3(l.cx, top, l.cz), rise: 27.5);
      if (pin == null) continue;

      // Signs matter most from far away; up close the town speaks for itself.
      final near = clampD((pin.depth - 26) / 30, 0, 1);
      if (near <= 0.02) continue;
      final on = i == scene.active;

      final ink = on ? pal.accent : (dark ? Colors.white : pal.ink);
      final fade = (on ? 0.95 : 0.62) * near;
      // No plate and no frame any more: a soft halo, the same one every other
      // piece of type in this app sits on when it stands straight on the
      // scene. A card behind a name is a card in front of a town.
      final shadow = Shadow(
        color: (dark ? Colors.black : const Color(0xFF3A3426)).withValues(
          alpha: (dark ? 0.62 : 0.34) * near,
        ),
        blurRadius: 10,
      );
      // The habit's own drawn mark, painted rather than typed: it is the same
      // hand that drew the landmarks, and it looks the same on every phone.
      // El nombre le guarda sitio a su izquierda, y lo que queda centrado en
      // el pueblo es el conjunto.
      const glyph = 15.0;
      final name = pin.write(
        e.name.toUpperCase(),
        TextStyle(
          color: ink.withValues(alpha: fade),
          fontSize: 11,
          letterSpacing: 2.2,
          fontWeight: FontWeight.w700,
          shadows: [shadow],
        ),
        before: glyph + 8,
      );
      if (name == null) continue;

      // Si pisa a otro, se pisan: cada cartel está clavado en su pueblo y
      // no se mueve ni se esconde. Se escondía el de más lejos, y con dos
      // pueblos casi en fila uno se quedaba sin nombre según el giro; correrlo
      // un renglón lo despegaba de su pueblo.
      final line = name.textAt.dy, tall = name.textSize.height;
      final box = Rect.fromLTWH(
        name.box.left - 8,
        line - 6,
        name.box.width + 16,
        32,
      );
      // Generous: a sign is small and a thumb is not.
      hits.addRect(box.inflate(10), TouchMap.sign, data: i);

      HabitSigils.draw(
        canvas,
        Rect.fromLTWH(name.box.left, line + (tall - glyph) / 2, glyph, glyph),
        e.symbol,
        ink.withValues(alpha: fade),
      );
      name.paint(canvas);

      // Y nada debajo del nombre. Había una regla que se llenaba según lo que
      // el pueblo llevara puesto, y es la clase de cosa que parece informativa
      // y miente: una barra de progreso dibuja un final, y un hábito no tiene
      // final. Lo que hay es cuánto pueblo hay, que se ve mirando el pueblo.
    }
  }

  /// A few birds turning over the town.
  ///
  /// They cost almost nothing and they do something no amount of masonry can:
  /// they make the sky part of the place. A town with birds over it is somewhere
  /// you are looking at; a town without them is a model on a table.
  /// Dónde va un pájaro de una bandada en este instante.
  ///
  /// Alrededor **de su pueblo**, y ése era el fallo: la circunferencia se
  /// trazaba sobre el origen del valle, así que sólo el pueblo que cae ahí
  /// tenía pájaros y los demás los tenían dando vueltas a cientos de unidades,
  /// fuera de cuadro. Se saca aparte para poder comprobarlo sin dibujar nada.
  @visibleForTesting
  static V3 birdAt(
    TownLayout town,
    double t,
    int flock,
    int i,
    double radius,
    double height,
  ) {
    final drift = hash01(flock, 7) * 6.28;
    final a =
        t * (flock == 0 ? 0.085 : -0.062) +
        drift +
        i * 0.34 +
        hash01(flock, i, 3) * 0.5;
    final wobble = math.sin(t * 0.7 + i * 1.3) * 0.9;
    return V3(
      town.cx + math.cos(a) * (radius + wobble),
      height + math.sin(t * 0.55 + i * 0.9) * 0.7,
      town.cz + math.sin(a) * (radius + wobble) * 0.8,
    );
  }

  /// Cuánto se aleja del centro de su pueblo cada bandada, y a qué altura va.
  @visibleForTesting
  static (double radius, double height) flockRing(TownLayout town, int flock) =>
      (town.radius * (flock == 0 ? 0.55 : 0.85) + 4, 7.0 + flock * 4.5);

  void _drawBirds(Canvas canvas, Projector p, Size size, TownLayout town) {
    final pal = scene.palette;
    if (!pal.isDaylight) return;
    final t = scene.time;
    final ink = pal.ink.withValues(alpha: 0.42);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..color = ink;

    // Two loose flocks on wide circles at different heights and speeds.
    for (var flock = 0; flock < 2; flock++) {
      final n = flock == 0 ? 5 : 3;
      final (radius, height) = flockRing(town, flock);
      for (var i = 0; i < n; i++) {
        final at = p.project(birdAt(town, t, flock, i, radius, height));
        if (at == null) continue;
        if (at.x < -40 || at.x > size.width + 40) continue;
        if (at.y < -40 || at.y > size.height + 40) continue;
        final s = clampD(p.focal / at.depth * 0.16, 1.4, 9.0);
        // The beat of the wings, which is the whole animation.
        final beat = math.sin(t * 7.5 + i * 2.1);
        final lift = s * 0.55 * beat;
        paint
          ..strokeWidth = math.max(0.9, s * 0.20)
          ..color = ink.withValues(alpha: clampD(s / 6, 0.12, 0.42));
        final path = Path()
          ..moveTo(at.x - s, at.y - lift * 0.4)
          ..quadraticBezierTo(at.x - s * 0.4, at.y - lift, at.x, at.y)
          ..quadraticBezierTo(
            at.x + s * 0.4,
            at.y - lift,
            at.x + s,
            at.y - lift * 0.4,
          );
        canvas.drawPath(path, paint);
      }
    }
  }

  /// The whole valley's masonry, in the one order that is right.
  ///
  /// Nothing here sorts faces. Each building is a tree that was cut and filed
  /// when its pieces were laid, and walking that tree from wherever the camera
  /// happens to stand gives its own faces in exactly the right order — no
  /// heuristics, no bias, nothing forced in front of anything. The buildings
  /// are then filed behind planes with nothing straddling them, so which side
  /// of each plane is nearer is decided by where the camera stands and by
  /// nothing else. The renderer never guesses which of two things is in front,
  /// because it is never in a position where it has to.
  void _collectTown(Projector p, Size size) {
    final pal = scene.palette;
    final light = pal.lightDir;
    final fx = scene.fx;
    final night = !pal.isDaylight;

    // El expositor de actividades: una persona en el prado y nada más. No hay
    // mampostería que ordenar, así que no hay orden que recorrer.
    if (scene.soloFolk != null) {
      _paintFolk(
        p,
        scene.towns.first,
        _folkNow[0] ?? const [],
        pal,
        light,
        size,
      );
      return;
    }

    // How high the finishing wave has climbed, and how bright it still is.
    _sweep = -1.0;
    _sweepFade = 0.0;
    final justDone = scene.finished;
    final active = scene.town;
    if (justDone != null && justDone < active.buildings.length) {
      final b = active.buildings[justDone];
      const rise = 0.85; // seconds from footings to ridge
      final t = scene.finishedAge / rise;
      if (t < 1.7) {
        _sweep = (b.peakY + 0.6) * t;
        _sweepFade = t <= 1 ? 1.0 : clampD(1 - (t - 1) / 0.7, 0, 1);
      }
    }

    // La pieza en el aire. Es lo único del pueblo que se mueve, así que es lo
    // único que se hace nuevo cada fotograma.
    //
    // Primero se pintó la última, encima del valle entero. Después, justo
    // detrás de su edificio: bien contra las casas de delante, pero encima de
    // **todo su edificio**, y una chimenea se veía de cuerpo entero a través
    // del tejado del que sale durante la caída y el segundo largo que tarda en
    // asentarse. Al terminar daba un salto, con el faldón tapándole de golpe
    // la mitad de abajo.
    //
    // Ahora baja por el orden cara a cara, como la gente, y cada trozo sale
    // por donde le toca: lo que queda detrás del faldón, antes que el faldón.
    _adrift = const [];
    _fallingPiece = -1;
    _paintAdrift = null;
    if (fx != null &&
        fx.brickIndex >= 0 &&
        fx.brickIndex < active.pieces.length &&
        fx.brickIndex < scene.towns[scene.active].placed) {
      final caras = adriftRiders(
        active,
        fx.brickIndex,
        p.eye,
        lift: fx.yOffset,
        squash: fx.squash.$2,
      );
      if (caras.isNotEmpty) {
        _adrift = caras;
        _fallingPiece = fx.brickIndex;
      }
    }

    // **En qué se gasta el fotograma lo que puede pagar.**
    //
    // Se gastaba de cerca a lejos y salía un corte por distancia: a partir de
    // tantos metros, nada. Eso hace exactamente lo que no hay que hacer — con
    // el teléfono justo de fuerzas desaparece medio pueblo de golpe, y
    // desaparece por detrás, que es donde está la mitad que da la sensación de
    // pueblo.
    //
    // Ahora se gasta por **lo que ocupa cada edificio en la pantalla**, y el
    // pueblo que se está mirando va primero entero. Un edificio del pueblo de
    // al lado, que mide doce píxeles al otro lado del valle, se cae de la
    // lista mucho antes que la casa de treinta mil que tenés delante — y a
    // doce píxeles no se nota que falte, que es la diferencia entre recortar y
    // amputar.
    //
    // Y lo que no toca la pantalla no se cuenta ni se recorre: no es una
    // decisión de presupuesto, es que no está.
    _skip.clear();
    final gasto = <_Gasto>[];
    for (var w = 0; w < scene.towns.length; w++) {
      final e = scene.towns[w];
      final take = math.min(e.placed, e.layout.pieces.length);
      if (take <= 0) continue;
      for (final c in builtTown(e.layout, take).clusters) {
        gasto.add(
          _Gasto(
            c,
            e.layout,
            _onScreen(p, c.bounds),
            c.faces,
            w == scene.active,
          ),
        );
      }
    }
    gasto.sort((a, b) {
      if (a.mine != b.mine) return a.mine ? -1 : 1;
      final c = b.area.compareTo(a.area);
      return c != 0 ? c : a.faces.compareTo(b.faces);
    });
    //
    // **Y lo que no cabe entero se pinta simple, no se deja de pintar.** Una
    // casa del pueblo de al lado que no entra en el presupuesto sale como una
    // caja con su tejado —una docena de caras en vez de un centenar— en su
    // sitio y con sus colores. Antes desaparecía, y con el teléfono justo de
    // fuerzas el valle se quedaba con huecos donde había pueblos.
    //
    // En dos pasadas. Primero todo lo que se ve recibe su versión simple, que
    // es lo mínimo para que el valle esté entero; después, con lo que sobra,
    // cada edificio sube a la versión de verdad en el orden de arriba —el
    // pueblo que se mira primero, y lo que más pantalla ocupa antes—. Con
    // presupuesto de sobra todo sube y no cambia nada de lo de siempre.
    _lod.clear();
    var spend = 0;
    offScreenWorks = 0;
    unaffordableWorks = 0;
    simplifiedWorks = 0;
    final visibles = <_Gasto>[];
    for (final g in gasto) {
      if (g.area <= 0) {
        _skip.add(g.cluster);
        offScreenWorks++;
      } else {
        visibles.add(g);
      }
    }
    if (!simplifying) {
      for (final g in visibles) {
        spend += g.faces;
        if (spend > scene.budget) {
          _skip.add(g.cluster);
          unaffordableWorks++;
        }
      }
    } else {
      final simple = [
        for (final g in visibles) _simpleCost(g.cluster, g.layout),
      ];
      // Lo que no tiene versión simple —un sembrado, un patio— no se puede
      // pintar en barato: o entra entero en la segunda pasada o no entra.
      final nivel = List<int>.filled(
        visibles.length,
        0,
      ); // 0 nada, 1 simple, 2 entero
      for (var i = 0; i < visibles.length; i++) {
        final s = simple[i];
        if (s > 0 && spend + s <= scene.budget) {
          spend += s;
          nivel[i] = 1;
        }
      }
      for (var i = 0; i < visibles.length; i++) {
        final extra = visibles[i].faces - (nivel[i] == 1 ? simple[i] : 0);
        if (spend + extra <= scene.budget) {
          spend += extra;
          nivel[i] = 2;
        }
      }
      for (var i = 0; i < visibles.length; i++) {
        final c = visibles[i].cluster;
        if (nivel[i] == 1) {
          _lod.add(c);
          simplifiedWorks++;
        } else if (nivel[i] == 0) {
          _skip.add(c);
          unaffordableWorks++;
        }
      }
    }

    // The towns themselves, farthest first. Each has its own plot with the
    // valley between them, so no two of them interleave and how far away they
    // are is the whole of their order.
    final towns = List<int>.generate(scene.towns.length, (i) => i);
    Aabb? boundsOf(TownEntry e) =>
        builtTown(e.layout, math.min(e.placed, e.layout.pieces.length)).bounds;
    towns.sort(
      (a, b) => _away(
        p,
        boundsOf(scene.towns[b]),
      ).compareTo(_away(p, boundsOf(scene.towns[a]))),
    );

    for (final w in towns) {
      final e = scene.towns[w];
      final take = math.min(e.placed, e.layout.pieces.length);
      // Cero piezas ya no quiere decir que no haya nada: está la plaza, que
      // llega con la fundación. Lo que se salta es el pueblo que ni siquiera
      // se fundó — el hueco vacío del valle.
      if (take <= 0 && !e.founded) continue;
      final root = builtTown(e.layout, take).root;
      if (root == null) continue;

      // El día que se funda, la plaza sube del suelo en vez de estar ya puesta.
      // Con cero piezas lo único que hay en el pueblo es ella, así que se pinta
      // aparte —levantada y en tres tiempos— y el árbol de siempre se salta.
      if (take <= 0 && !FoundingShow.settled(scene.founding)) {
        _tone.clear();
        _paintFounding(p, e, pal, light, night, size);
        continue;
      }
      // Every town limewashes its houses its own way, so the colours are
      // worked out per town and not once for the valley.
      _tone.clear();
      _picking = w == scene.active;
      // La gente va **repartida por el árbol**, como todo lo demás.
      //
      // Lo intenté de la otra manera —llevarlos pendientes e ir soltando, antes
      // de cada hoja, a los que quedaran detrás de ella— y era peor, porque el
      // orden de las hojas no es una lista por distancia: es un orden de pintor,
      // que garantiza cada par pero no un total. Alguien delante de la casa A
      // quedaba detrás de la casa B, se le soltaba antes de B, y luego A
      // —pintada más tarde y de hecho más cerca— le caía encima. En pantalla
      // eso es un vecino al que la pared le tapa el cuerpo y le deja los pies
      // asomando, y se veía sólo desde arriba: desde el suelo el orden salía
      // bien por casualidad.
      //
      // El árbol no tiene ese problema. Un punto baja por los planos hasta una
      // hoja, y para cualquier otra hoja hay un plano que las separa y que lo
      // pone del mismo lado que la suya. Su sitio en el orden es el de su hoja,
      // y eso sí es exacto.
      final gente =
          _gentePintada[w] ??
          _folkRiders(p, e, _folkNow[w] ?? const <_Walker>[], w);
      final agua = _aguaPintada[w] ?? _plazaRiders(p, e, pal, shadows: false);
      // **Las sombras de la plaza van pegadas a su suelo**, no por el árbol
      // con la gente. Iban como una cara más, cuatro milímetros sobre el
      // césped, y donde el orden entre dos ramas se decide por cajas y no por
      // un plano, la sombra salía pintada después de lo que tenía encima: la
      // del viejo tapaba sus migas y la mitad de abajo de las palomas. Ahora
      // cada trozo del suelo de la plaza se pinta con sus sombras encima en el
      // mismo momento, como si fueran parte de él, y todo lo que está parado
      // en la plaza queda por encima de ellas siempre.
      final sombras = _Sombras(
        _plazaShadowFacets(
          e,
          pal,
          _sombraMovil[w] ??
              [..._casterDe(gente), ..._sombraAgua(e.layout, pal, agua)],
        ),
      );
      final animales = [
        ..._abejas(p, e, take, night),
        ..._ovejasQueAndan(p, e, take, night),
      ];
      // Y la pieza que se está colocando, si es de este pueblo: un pasajero
      // más, que se pinta como mampostería cuando le llega el turno.
      final cae = w == scene.active && _adrift.isNotEmpty;
      final vecinos = animales.isEmpty && !cae
          ? gente
          : [...gente, ...animales, if (cae) ..._adrift];
      _paintAdrift = cae
          ? (f) => _paint(p, e, f, pal, light, night, size)
          : null;
      if (cae) _adrift = const [];
      // **El suelo de la plaza, antes que todo lo del pueblo.** Debajo de él
      // no hay nada, así que no puede tapar a nadie que deba verse: lo que
      // está encima —la gente, las palomas, el pan, los muebles— se pinta
      // después y lo tapa a él. Iba por el árbol, y donde el orden entre dos
      // ramas se decide por cajas y no por un plano, el césped salía pintado
      // después de las palomas y les tapaba la mitad de abajo.
      if (!e.layout.solo) {
        for (final f in _plazaFloor(builtTown(e.layout, take), e.layout)) {
          _paint(p, e, f, pal, light, night, size);
          if (sombras.isNotEmpty) _shadowsOn(p, e, f, sombras, pal, light);
        }
      }
      // **El agua no baja por el árbol del pueblo cara a cara.** Son cientos
      // de caras, todas dentro de la fuente, y todas acabarían en la misma
      // hoja: la de la plaza. Así que baja una sola, metida en el pilar, y
      // donde caiga ésa va el agua entera; dentro de la hoja sí se reparte
      // cara a cara por los planos de la piedra, que es donde se juega si un
      // hilo pasa por delante o por detrás del pilar.
      OrderLeaf? fuente;
      if (agua.isNotEmpty) {
        final c = V3(e.layout.cx, 0.55, e.layout.cz);
        final testigo = Facet(
          [c, c + const V3(0.01, 0, 0), c + const V3(0.01, 0.01, 0)],
          const V3(0, 0, 1),
          Surface.own,
        );
        walkOrderRiders(root, p.eye, [Rider(testigo, 0, -1)], (leaf, aqui) {
          if (aqui.isNotEmpty) fuente ??= leaf;
        });
      }
      walkOrderRiders(root, p.eye, vecinos, (leaf, llegan) {
        final aqui = identical(leaf, fuente) ? [...llegan, ...agua] : llegan;
        final box = leaf.bounds;
        if (p.cameraOf(V3(box.cx, box.cy, box.cz)).z + box.radius < p.near) {
          // Se salta la mampostería, no a la gente: alguien puede estar
          // andando por delante de un edificio que la cámara ya dejó atrás.
          _paintRiders(p, aqui, pal, light);
          return;
        }
        final c = leaf.cluster;
        if (c == null) {
          _emitWeather(p, e, e.layout.pieces[leaf.weather], pal, night);
          _paintRiders(p, aqui, pal, light);
          return;
        }
        if (_skip.contains(c)) {
          _paintRiders(p, aqui, pal, light);
          return;
        }
        if (_lod.contains(c)) {
          _paintSimple(p, e, c, pal, light, night, size);
          _paintRiders(p, aqui, pal, light);
          return;
        }
        // Y dentro de su propia hoja, cada cara cae **por el árbol del
        // edificio**: los planos de sus propias paredes, el mismo criterio
        // con el que se ordenan entre sí las caras del edificio.
        //
        // Lo de la plaza —quitar lo que queda bajo el césped, pintar las
        // sombras sobre el bordillo— sólo se le pregunta a lo que la toca.
        // Se le preguntaba a cada cara del pueblo, cada fotograma, y a casi
        // todas para contestar que no: una de cada diez partes del tiempo
        // de pintar se iba en eso.
        final enPlaza = !e.layout.solo && _tocaPlaza(c, e.layout);
        c.tree.paintRiders(p.eye, aqui, (f) {
          // `f.piece >= 0` matters: the town's own furniture is filed under
          // no achievement at all, and "no achievement" must not collide
          // with "the achievement that is in the air right now".
          if (w == scene.active && f.piece >= 0 && f.piece == _fallingPiece) {
            return;
          }
          if (!enPlaza) {
            _paint(p, e, f, pal, light, night, size);
            return;
          }
          // El césped de la plaza ya se pintó, antes que todo; y lo que
          // queda por debajo de él, adentro, no asoma.
          final g = _aboveLawn(e.layout, f);
          if (g == null) return;
          _paint(p, e, g, pal, light, night, size);
          // El bordillo sí va por el árbol, con sus sombras encima.
          if (sombras.isNotEmpty) _shadowsOn(p, e, g, sombras, pal, light);
        }, (gente) => _paintRiders(p, gente, pal, light));
      });
      _paintAdrift = null;
    }

    // Si su pueblo no llegó a recorrerse —fuera de la lista, o sin nada
    // archivado todavía—, la pieza se tiene que ver igual: es lo único que la
    // persona está mirando ahora mismo.
    if (_adrift.isNotEmpty) {
      final e = scene.towns[scene.active];
      _tone.clear();
      _picking = true;
      _paintAdrift = (f) => _paint(p, e, f, pal, light, night, size);
      _paintRiders(p, _adrift, pal, light);
      _paintAdrift = null;
      _adrift = const [];
    }
  }

  // Aquí vivían `_folkSides` y `_behind`, que repartían a la gente de una hoja
  // en «detrás de la caja» y «delante de la caja».
  //
  // Se fueron enteros. Una caja envolvente no es un edificio, y con hojas cuya
  // caja abarca media parcela —el sembrado, el agua, una bandera— no había eje
  // que separase a nadie y todos caían del lado de delante. Ahora el reparto lo
  // hace el árbol del propio edificio, que son los planos de sus paredes: ver
  // [BspTree.paintWith].

  /// La gente que hay ahora mismo en la calle de este pueblo, ya colocada.
  ///
  /// Se resuelve una vez por pueblo y por fotograma, no una vez por hoja del
  /// árbol: el recorrido los reparte, no los vuelve a calcular.
  /// La gente de cada pueblo, ya resuelta para este fotograma.
  /// Lo que se mueve en cada pueblo este fotograma, ya hecho caras: la
  /// gente, y el agua y los pájaros de la fuente. Se hace una vez y se usa
  /// dos: para su sombra y para pintarlo.
  final Map<int, List<Rider>> _gentePintada = {};
  final Map<int, List<Rider>> _aguaPintada = {};
  final Map<int, List<ShadowCaster>> _sombraMovil = {};

  /// La sombra de todo lo que se pinta como jinete del árbol: cada cara la
  /// suya. Es lo que hace que lo que se mueve tenga sombra sin pedirla.
  ///
  /// Menos las caras planas y tumbadas —una onda en el agua, la espuma, la
  /// tapa de una caja—: lo que está acostado sobre algo deja la sombra sobre
  /// eso mismo, y el resto de su cuerpo ya la echa por los lados.
  ///
  /// Juntas por dueño y por trozo de suelo de un palmo: la sombra de cada cara
  /// suelta eran cientos de envolventes por fotograma, y la de las caras de
  /// un mismo vecino en el mismo palmo es la envolvente de todas juntas.
  static Iterable<ShadowCaster> _casterDe(List<Rider> riders) {
    final juntos = <int, (List<V3>, double)>{};
    for (final r in riders) {
      final f = r.f;
      if (f.n.y.abs() >= 0.95) continue;
      final c = casterOf(f);
      var sx = 0.0, sy = 0.0, sz = 0.0;
      for (final v in f.v) {
        sx += v.x;
        sy += v.y;
        sz += v.z;
      }
      // Lo que se transparenta, en trozos más grandes: sus sombras se suman
      // donde se pisan, y en trozos chicos el agua dejaba un rayado.
      final palmo = c.k < 1 ? 0.6 : 0.2;
      final gx = (sx / f.v.length / palmo).floor() & 0x3FF;
      final gz = (sz / f.v.length / palmo).floor() & 0x3FF;
      // Y por alturas, el agua: el chorro sube alto y fino por el medio de
      // la cortina, y juntos en un trozo la envolvente de los dos era una
      // punta de flecha con alas —la sombra larga del chorro con la ancha de
      // la cortina pegada—. Cada altura por su lado, el chorro deja una
      // franja fina y la cortina su anillo.
      final gy = c.k < 1 ? (sy / f.v.length / 0.15).floor() & 0x3F : 0;
      final key =
          (((r.tag & 0xFFFF) << 27) | (gy << 21) | (gx << 11) | (gz << 1)) |
          (c.k < 1 ? 1 : 0);
      final g = juntos.putIfAbsent(key, () => (<V3>[], c.k));
      g.$1.addAll(c.pts);
    }
    return [for (final (pts, k) in juntos.values) (pts: pts, k: k)];
  }

  /// **La sombra del agua, quieta y suave.** Salía del agua de cada
  /// fotograma, y como el velo se rasga en hilos y gotas que nunca caen
  /// iguales, la sombra temblaba entera sobre el enlosado. Ahora es la del
  /// agua en un instante fijo, guardada por pueblo, y más clara que la del
  /// pilón; lo único que se mueve en ella es la del surtidor, que es
  /// lo que sube.
  static Iterable<ShadowCaster> _sombraAgua(
    TownLayout l,
    Palette pal,
    List<Rider> agua,
  ) {
    final quieta = _aguaQuieta.putIfAbsent((l.cx, l.cz, pal.isDaylight), () {
      final hecha = _suave(
        _casterDe([
          for (final f in fountainWater(
            l,
            V3(l.cx + 9, 3, l.cz + 7),
            0,
            pal,
            detail: 0.5,
          ))
            if (!_esSurtidor(l, f)) Rider(f, 0, -1),
        ]),
      ).toList();
      // Marcadas, para reconocerlas después: su sombra sobre la plaza
      // tampoco cambia. Ver [_aguaEnPlaza].
      for (final c in hecha) {
        _esAguaQuieta[c.pts] = true;
      }
      return hecha;
    });
    return [
      ...quieta,
      ..._suave(
        _casterDe([
          for (final r in agua)
            if (_esSurtidor(l, r.f)) r,
        ]),
      ),
    ];
  }

  static final Map<(double, double, bool), List<ShadowCaster>> _aguaQuieta = {};
  static final Expando<bool> _esAguaQuieta = Expando('agua quieta');

  /// La sombra del agua quieta sobre la plaza, guardada mientras el sol no
  /// se mueva: lo que la echa no cambia de un fotograma a otro, así que ella
  /// tampoco. Se rehacía entera cada vez —decenas de trozos de agua
  /// llevados a cada uno de los tres suelos de la plaza, con su envolvente y
  /// su recorte—, y de noche, con cuatro fuentes a la vista, era una de cada
  /// diez partes de armar el fotograma.
  static List<Facet> _aguaEnPlaza(TownLayout l, Palette pal) {
    final d = pal.lightDir;
    final key = (pal.isDaylight, d.x, d.y, d.z, pal.daylight, pal.sunDir.y);
    final hay = _aguasEnPlaza[l];
    if (hay != null && hay.$1 == key) return hay.$2;
    final hecha = plazaShadows(
      l,
      0,
      pal,
      _aguaQuieta[(l.cx, l.cz, pal.isDaylight)] ?? const [],
    );
    _aguasEnPlaza[l] = (key, hecha);
    return hecha;
  }

  static final Expando<
    ((bool, double, double, double, double, double), List<Facet>)
  >
  _aguasEnPlaza = Expando();

  /// Toda de un solo tono, el claro de la fuente ([Plaza.waterShadow]):
  /// cada hilo de agua tapaba según lo transparente que fuera, y la sombra
  /// salía en retazos de grises distintos.
  static Iterable<ShadowCaster> _suave(Iterable<ShadowCaster> c) =>
      c.map((s) => (pts: s.pts, k: Plaza.waterShadow));

  /// Si [f] es del surtidor: lo que sube por el medio, sobre el agua de la
  /// taza de arriba.
  static bool _esSurtidor(TownLayout l, Facet f) {
    var sx = 0.0, sy = 0.0, sz = 0.0;
    for (final v in f.v) {
      sx += v.x;
      sy += v.y;
      sz += v.z;
    }
    final n = f.v.length;
    final dx = sx / n - l.cx, dz = sz / n - l.cz;
    final r = Plaza.bowlOf(TownLayout.plazaReach) * 0.45;
    return sy / n > Plaza.bowlWater + 0.03 && dx * dx + dz * dz < r * r;
  }

  final Map<int, List<_Walker>> _folkNow = {};

  List<_Walker> _folkOut(
    Projector p,
    TownEntry e,
    Palette pal,
    int take,
    Size size, {
    bool mine = false,
  }) {
    if (!scene.folk) return const [];
    final dentro = folkHome(pal.daylight);
    final talla = folkHeight(e.layout.character);
    final out = <_Walker>[];
    for (final who in folkOf(e.layout, take)) {
      // De noche cerrada todos en casa, menos el consejero, que no tiene.
      if (dentro > 0.985 && !who.sage && !who.builder) continue;
      // Quien acaba de nacer todavía no ha salido de casa.
      //
      // La casa cuenta como terminada en cuanto su última pieza entra en la
      // cuenta, y la cuenta sube al soltar la pieza, no al posarla: sin esto,
      // el vecino aparecía en medio del pueblo mientras el tejado seguía en el
      // aire. Se le apunta la hora a la que le toca salir —tres segundos
      // después de que la pieza se pose, que es justo después del confeti— y
      // desde entonces su ronda cuenta desde ahí, así que el segundo en que
      // aparece está en su propia puerta. Ver [Townsfolk.debut].
      if (mine && who.home == scene.newborn && who.debut == null) {
        who.debut =
            scene.time + math.max(0.0, Townsfolk.settleIn - scene.newbornAge);
      }
      // El consejero de un pueblo recién fundado llega sentado en el banco,
      // que es como cae; se levanta, saluda, y desde ahí sigue su ronda.
      if (who.sage && take == 0 && who.debut == null) {
        who.arriveNow(e.layout, scene.time);
      }
      // El constructor del pueblo que se mira: si acaba de empezar una
      // obra, que vaya a buscar la carretilla en vez de aparecer con ella.
      if (mine && who.builder) who.watch(scene.time);
      final nace = who.debut;
      if (nace != null && scene.time < nace) continue;
      // Descartar **antes** de calcular dónde anda.
      //
      // Saber dónde está uno cuesta recorrerle la ronda, y las dos pruebas de
      // más abajo —que se salga del cuadro, que no llegue a dos píxeles de
      // alto— sólo se podían hacer después de haberla pagado. Medido sobre un
      // valle de seis pueblos: quinientos cincuenta y siete vecinos resueltos
      // enteros, cada fotograma, para dibujar cincuenta y dos. Los otros cinco
      // pueblos están al otro lado del valle.
      //
      // Aquí se usa el círculo que contiene la ronda entera de uno, así que
      // las dos pruebas se hacen sobre **el caso más favorable posible**: lo
      // más cerca de la cámara que podría llegar a estar, y lo más adentro del
      // cuadro. Quien no pasa ni así no se ve a ninguna hora del día. Las
      // pruebas exactas siguen debajo y siguen decidiendo — esto sólo se ahorra
      // trabajo, nunca cambia quién sale.
      final ronda = who.reach;
      final medio = V3(ronda.x, talla * 0.6, ronda.z);
      final centro = p.project(medio);
      if (centro == null) {
        // El medio de su ronda queda detrás del ojo. Eso no quiere decir que
        // él también: con la cámara pegada a alguien —que es lo que hace al
        // seguirlo— el centro de su paseo suele quedar a la espalda mientras
        // él está delante. Sólo se descarta si la ronda **entera** queda
        // detrás; si no, decide la prueba exacta de abajo.
        if (p.cameraOf(medio).z + ronda.r < p.near) continue;
      } else {
        final cerca = math.max(centro.depth - ronda.r, 0.01);
        if (p.focal / cerca * talla < 2.2) continue;
        final radio = p.focal / cerca * ronda.r;
        if (centro.x + radio < -60 ||
            centro.y + radio < -60 ||
            centro.x - radio > size.width + 60 ||
            centro.y - radio > size.height + 60) {
          continue;
        }
      }

      // El maestro, el día que llega: cae dentro de su taller, y cuando el
      // taller toca el suelo está en la puerta, saludando.
      final cae = who.builder && mine ? scene.workshopFall : null;
      var subido = 0.0;
      if (cae != null) {
        final dy = WorkshopShow.liftAt(cae);
        if (dy == null || cae < WorkshopShow.lands) continue;
        subido = dy;
      }
      final donde = cae != null
          ? (
              at: FolkAt(
                PlazaWorkshop.doorAt(e.layout.cx, e.layout.cz).$1,
                PlazaWorkshop.doorAt(e.layout.cx, e.layout.cz).$2,
                PlazaWorkshop.turn,
                0,
                false,
                Doing.greet,
                cae - WorkshopShow.lands,
              ),
              sink: 0.0,
            )
          : folkWhere(who, scene.time, dentro);
      if (donde == null) continue;
      var at = donde.at;
      if (at.act == Doing.greet) {
        // Saluda a quien lo mira: se gira hacia la cámara, venga de donde
        // venga.
        final mira = math.atan2(p.eye.x - at.x, p.eye.z - at.z);
        var d = (mira - at.heading) % (2 * math.pi);
        if (d > math.pi) d -= 2 * math.pi;
        at = FolkAt(
          at.x,
          at.z,
          at.heading + d * smoothstep(0, 0.6, at.phase),
          at.gait,
          at.moving,
          at.act,
          at.phase,
        );
      }
      final hunde = donde.sink;
      final screen = p.project(V3(at.x, talla * 0.6, at.z));
      if (screen == null) continue;
      if (screen.x < -60 ||
          screen.y < -60 ||
          screen.x > size.width + 60 ||
          screen.y > size.height + 60) {
        continue;
      }
      // Cuánto se lee de él en pantalla, para no gastar piernas en dos
      // píxeles. Un vecino mide `talla` de alto: esto es lo que ocupa.
      final alto = p.focal / math.max(screen.depth, 0.01) * talla;
      if (alto < 2.2) continue;
      out.add(
        _Walker(
          who,
          at,
          talla * (1 - hunde),
          alto,
          screen.depth,
          // Sobre lo que pise. La plaza es lo único del pueblo que está
          // levantado del prado y por lo que a la vez se puede andar.
          subido +
              (e.layout.solo
                  ? 0.0
                  : Plaza.floorAt(
                      at.x,
                      at.z,
                      e.layout.cx,
                      e.layout.cz,
                      TownLayout.plazaReach,
                    )),
        ),
      );
    }
    // Si no caben todos, se van los de más lejos.
    //
    // Antes se cortaba por orden de lista y se paraba en sesenta, y eso hacía
    // que la gente se esfumara en mitad de la pantalla: quién pasa los filtros
    // cambia al andar —uno se va del cuadro, otro se acerca— y con el corte
    // por orden de lista, el que se cae del sesenta puede ser el que tenés
    // delante. Por distancia, el que se cae es siempre el más chico de todos.
    // Y entre personas pasaba lo mismo que entre las cajas de una: se pintaban
    // en el orden en que salen del plano, que no tiene nada que ver con cuál
    // está delante. Dos vecinos que se cruzan en una calle estrecha se
    // atravesaban según quién viviera en la casa de número más bajo.
    //
    // Ordenados de cerca a lejos se recorta el tope —el que se cae es siempre
    // el más chico— y se pintan del revés, que es el orden en que hay que
    // pintarlos.
    out.sort((a, b) => a.depth.compareTo(b.depth));
    final tope = PerfGuard.instance.off('gente') ? 30 : _folkCap;
    if (out.length > tope) out.length = tope;
    return out.reversed.toList();
  }

  /// Lo que mide una persona hecha, en un pueblo de esta región.
  ///
  /// Medido contra el propio pueblo y no a ojo, que es como estaba y por eso
  /// eran enanos. Las dos reglas salen de lo que el pueblo ya construye:
  ///
  ///  - una planta mide `1.155 * storey` de suelo a techo, y una persona son
  ///    dos tercios largos de eso;
  ///  - una ventana mide el cuarenta por ciento de la planta, o sea
  ///    `0.46 * storey`, y una persona es una ventana y media.
  ///
  /// Las dos dan el mismo número, que es la señal de que el número es ése. Con
  /// el 0.58 que tenía, una persona medía **media planta** y era más baja que
  /// la ventana por la que se asoma. Probado también a 1.0, y ahí pasa lo
  /// contrario: gigantes que le llegan al alero a su propia casa.
  ///
  /// Pública para poder exigirlo en un test contra las medidas de verdad de un
  /// pueblo levantado. Un número a ojo en mitad del render es exactamente la
  /// clase de cosa que nadie vuelve a mirar.
  /// Y un cuarto menos de lo que decía la cuenta, porque lo que la cuenta da
  /// es lo que mide una persona **de verdad**, y aquí las cabezas ocupan media
  /// figura. Con la talla exacta salían gigantes cabezones; a tres cuartos la
  /// silueta se posa bien contra las puertas y los aleros, que es lo que se
  /// mira. Es la única cifra de esto que no sale de una medida sino del ojo, y
  /// por eso va aparte y dicha.
  static double folkHeight(TownCharacter place) => folkTalla(place);

  /// Cuántos se pintan como mucho.
  ///
  /// Un pueblo de dos mil piezas tiene cuatrocientas casas, y cuatrocientas
  /// personas son doce mil caras que se mueven todos los fotogramas. Sesenta
  /// es más gente de la que se distingue en una pantalla de teléfono.
  ///
  /// Subió de sesenta a ochenta cuando la gente empezó a descartar sus caras
  /// traseras: una figura pasó de doce caras a seis y de cuatro cajas a tres,
  /// así que ochenta cuestan hoy menos que sesenta ayer. Y cuanto más alto el
  /// tope, más lejos queda el que se cae de él.
  static const int _folkCap = 80;

  /// A partir de cuántos píxeles de alto se ordenan las caras de una persona
  /// con un árbol de planos y no por el centro de cada caja. Por debajo no se
  /// distingue una costura, y el árbol cuesta.
  static const double _folkExact = 36;

  /// Si quien está en ([x], [z]) se pinta con todo —pelo, barba, lo que
  /// lleva—: siempre que [eye] esté a distancia de mirar un pueblo, y no el
  /// valle.
  static bool folkWhole(V3 eye, double x, double z) {
    const alcance = OrbitCamera.townFraming * 1.25;
    final dx = x - eye.x, dz = z - eye.z, dy = eye.y;
    return dx * dx + dy * dy + dz * dz <= alcance * alcance;
  }

  void _paintFolk(
    Projector p,
    TownEntry e,
    List<_Walker> folk,
    Palette pal,
    V3 light,
    Size size,
  ) => _paintRiders(
    p,
    _folkRiders(p, e, folk, scene.towns.indexOf(e)),
    pal,
    light,
  );

  /// Las caras de la gente de un pueblo, listas para ir por el árbol: ya sin
  /// las que miran para el otro lado, y numeradas en el orden en que se
  /// pintarían solas.
  List<Rider> _folkRiders(
    Projector p,
    TownEntry e,
    List<_Walker> folk,
    int town,
  ) {
    final out = <Rider>[];
    // El taller va entre la gente, de atrás hacia delante con ella: cada
    // caja suya antes de quien esté más cerca, y después de quien esté más
    // lejos.
    final taller = _tallerRiders(p, e);
    var tj = 0;
    void tallerHasta(double lejos) {
      for (; tj < taller.length && taller[tj].$1 >= lejos; tj++) {
        for (final r in taller[tj].$2) {
          out.add(Rider(r.f, out.length, r.tag));
        }
      }
    }

    for (final v in folk) {
      tallerHasta((V3(v.at.x, v.y0 + v.size * 0.4, v.at.z) - p.eye).length);
      // El consejero lleva su propia marca: tocarlo abre lo que te tiene que
      // decir, no la ficha de un vecino.
      // Y el maestro de obras, la suya: tocarlo es ir a hablar con él.
      final tag = v.who.sage
          ? TouchMap.sageTag
          : v.who.builder
          ? TouchMap.workshopTag + town
          : TouchMap.folkData(town, v.who.home);
      // El consejero, cada mucho, da de comer a las palomas desde el banco.
      final pal = scene.palette;
      final feast = v.who.sage || v.who.builder
          ? sageFeast(
              v.who,
              e.layout,
              scene.time,
              h: v.size * v.who.build,
              day: pal.isDaylight && pal.daylight > 0.25,
            )
          : null;
      // Las migas, lo primero: están en el suelo, y lo que anda por encima
      // las tapa. Ni ellas ni las palomas son de nadie: tocarlas no abre al
      // consejero.
      if (feast != null) {
        for (final m in feast.crumbs) {
          const r = 0.010;
          for (final f in boxFaces(
            m.x - r,
            m.y,
            m.z - r,
            m.x + r,
            m.y + r * 1.2,
            m.z + r,
            Surface.own,
            tint: 0xFFE2C68E,
          )) {
            final a = f.v.first;
            if ((p.eye - a).dot(f.n) <= 0) continue;
            out.add(Rider(f..piece = -1, out.length, -1));
          }
        }
      }
      // Y las palomas que quedan detrás del viejo, antes que él.
      final palomas = [
        if (feast != null)
          for (final b in feast.pigeons) ((b.at - p.eye).length, b),
      ]..sort((a, b) => b.$1.compareTo(a.$1));
      final aqui = V3(v.at.x, v.y0 + v.size * 0.4, v.at.z);
      final suyo = (aqui - p.eye).length;
      var pj = 0;
      void palomasHasta(double lejos) {
        for (; pj < palomas.length && palomas[pj].$1 >= lejos; pj++) {
          for (final f in birdFaces(palomas[pj].$2, p.eye)) {
            out.add(Rider(f, out.length, -1));
          }
        }
      }

      palomasHasta(suyo);
      // Dando de comer, mira hacia donde tira las migas: a las palomas. Se
      // vuelve en el asiento lo que da de sí un cuerpo sentado, no más.
      var deCara = v.at;
      final come = feast?.pose;
      if (come != null && feast!.pigeons.isNotEmpty) {
        var sx = 0.0, sz = 0.0;
        for (final b in feast.pigeons) {
          sx += b.at.x;
          sz += b.at.z;
        }
        final n = feast.pigeons.length;
        final hacia = math.atan2(sx / n - v.at.x, sz / n - v.at.z);
        var d = (hacia - v.at.heading) % (2 * math.pi);
        if (d > math.pi) d -= 2 * math.pi;
        deCara = FolkAt.full(
          v.at.x,
          v.at.z,
          v.at.heading + clampD(d, -0.7, 0.7),
          v.at.gait,
          v.at.moving,
          act: v.at.act,
          phase: v.at.phase,
          carry: v.at.carry,
          sink: v.at.sink,
        );
      }
      final solids = folkSolids(
        v.who,
        deCara,
        v.size,
        lift: v.y0,
        eye: p.eye,
        feast: feast?.pose,
        // **Entera mientras se mire el pueblo.** Antes se le iban el pelo, la
        // barba o la capucha según los píxeles que ocupara, y al alejar la
        // cámara a una le desaparecía la melena de golpe. Ahora sólo se
        // simplifica mirando el valle, con la misma frontera que los muebles
        // de la plaza: más allá del encuadre de un pueblo.
        detail: folkWhole(p.eye, v.at.x, v.at.z) ? 1.0 : 0.05,
      );

      // **De atrás hacia delante, y no en el orden en que se hicieron.**
      //
      // Las cajas de una persona son pocas, convexas, del tamaño de un puño y
      // **no se atraviesan entre ellas** —el libro está delante del pecho, el
      // pelo encima de la cabeza—, así que ordenarlas por su centro da el
      // mismo orden que daría un plano de separación. Ese orden es el [Rider.
      // seq] de cada cara, y es el que manda entre caras de la gente que
      // acaban en el mismo hueco del árbol; contra los edificios manda el
      // árbol.
      bool mira(Facet f) {
        // Las que miran para el otro lado, fuera: un sólido cerrado no
        // enseña sus caras de dentro.
        final a = f.v.first;
        return (p.eye.x - a.x) * f.n.x +
                (p.eye.y - a.y) * f.n.y +
                (p.eye.z - a.z) * f.n.z >
            0;
      }

      if (v.pixels > _folkExact) {
        // De cerca, el orden entre sus propias caras lo da un árbol de
        // planos, como el de los edificios: exacto, ángulo a ángulo. El
        // orden por el centro de cada caja vale para cajas que no se tocan
        // y de lejos; de cerca se ven las costuras —el pelo que asoma por
        // la cara, la mano que se esconde tras el palo—, y eso no puede
        // depender de cómo de bien encajen las cajas de cada actividad.
        final caras = [
          for (final solid in solids)
            for (final f in solid.faces)
              if (mira(f)) f,
        ];
        BspTree.build(caras).paint(p.eye, (f) {
          if (mira(f)) out.add(Rider(f, out.length, tag));
        });
        palomasHasta(double.negativeInfinity);
        continue;
      }
      for (final solid in folkInPaintOrder(solids, p.eye)) {
        for (final f in solid.faces) {
          if (mira(f)) out.add(Rider(f, out.length, tag));
        }
      }
      // Y las de delante, después.
      palomasHasta(double.negativeInfinity);
    }
    // Y lo que quede del taller, que está más cerca que todos.
    tallerHasta(double.negativeInfinity);
    return out;
  }

  /// La sombra sobre la plaza de lo que no se mueve —las piezas y los
  /// muebles—, que sólo cambia cuando cambia el sol o se pone una pieza. Se
  /// guarda entre fotogramas: rehacerla cada vez costaba más que pintarla.
  static List<Facet> _plazaQuieta(TownLayout l, int take, Palette pal) {
    final d = pal.lightDir;
    final key = (take, pal.isDaylight, d.x, d.y, d.z, pal.daylight);
    final hay = _quietas[l];
    if (hay != null && hay.$1 == key) return hay.$2;
    final hecha = plazaShadows(l, take, pal, builtTown(l, take).casters);
    _quietas[l] = (key, hecha);
    return hecha;
  }

  static final Expando<
    ((int, bool, double, double, double, double), List<Facet>)
  >
  _quietas = Expando();

  /// Las sombras sobre el suelo de la plaza, las quietas y las de lo que se
  /// mueve: vacío si no se pintan sombras.
  List<Facet> _plazaShadowFacets(
    TownEntry e,
    Palette pal,
    Iterable<ShadowCaster> moving,
  ) {
    final l = e.layout;
    if (l.solo || !scene.cinematic) return const [];
    final take = math.min(e.placed, l.pieces.length);
    return _sombrasEnOrden(l, take, pal, moving);
  }

  /// Las sombras de la plaza en el orden en que se pintan, que es el que
  /// decide cuál queda encima donde se pisan: primero lo que se transparenta
  /// —el agua de la fuente, clara—, después lo quieto y al final la gente.
  /// Iba lo quieto primero, y el agua, que se mueve, tapaba la sombra
  /// oscura del pilón de la fuente.
  static List<Facet> _sombrasEnOrden(
    TownLayout l,
    int take,
    Palette pal,
    Iterable<ShadowCaster> moving,
  ) {
    // El agua quieta, aparte: su sombra está guardada. Va primera, como
    // iba —es la primera de las que se transparentan—, y del mismo tono
    // que la del surtidor, así que entre ellas no hay quién tape a quién.
    final claras = <ShadowCaster>[], enteras = <ShadowCaster>[];
    var quieta = false;
    for (final c in moving) {
      if (c.k >= 1) {
        enteras.add(c);
      } else if (_esAguaQuieta[c.pts] == true) {
        quieta = true;
      } else {
        claras.add(c);
      }
    }
    return [
      if (quieta) ..._aguaEnPlaza(l, pal),
      ...plazaShadows(l, 0, pal, claras),
      ..._plazaQuieta(l, take, pal),
      ...plazaShadows(l, 0, pal, enteras),
    ];
  }

  /// Si [f] es un trozo del suelo de la plaza —el césped, el bordillo o su
  /// canto, mirando arriba—, pinta encima las [sombras] de su altura,
  /// recortadas a él. Lo de cada trozo, sólo sobre él: otro trozo del mismo
  /// suelo se pinta más tarde y taparía lo que se le hubiera salido.
  void _shadowsOn(
    Projector p,
    TownEntry e,
    Facet f,
    _Sombras sombras,
    Palette pal,
    V3 light,
  ) {
    if (!_isPlazaFloor(e.layout, f)) return;
    final y = f.v.first.y;
    final (trozo, x0, x1, z0, z1) = _trozos[f] ??= _trozoDe(f);
    if (trozo.length < 3) return;
    final arriba = y + Plaza.shadowLift;
    final caras = sombras.caras, cajas = sombras.cajas;
    for (var i = 0; i < caras.length; i++) {
      final s = caras[i];
      if ((s.v.first.y - arriba).abs() > 1e-5) continue;
      // Lo que no llega a la caja de este trozo, fuera sin recortar nada.
      if (cajas[i * 4 + 1] < x0 ||
          cajas[i * 4] > x1 ||
          cajas[i * 4 + 3] < z0 ||
          cajas[i * 4 + 2] > z1) {
        continue;
      }
      final c = clipConvex(sombras.contorno(i), trozo);
      if (c.length < 3) continue;
      _plain(
        p,
        Facet(
            [for (final q in c) V3(q.$1, arriba, q.$2)],
            const V3(0, 1, 0),
            s.surface,
            ao: s.ao,
            tint: s.tint,
          )
          ..data = s.data
          ..piece = -1,
        pal,
        light,
      );
    }
  }

  /// El contorno de un trozo de suelo visto desde arriba, y su caja. Sale
  /// de la cara y de nada más, así que se le saca una vez: las caras del
  /// pueblo no cambian después de archivadas.
  static (List<(double, double)>, double, double, double, double) _trozoDe(
    Facet f,
  ) {
    final trozo = convexHull([for (final v in f.v) (v.x, v.z)]);
    var x0 = double.infinity, x1 = -double.infinity;
    var z0 = double.infinity, z1 = -double.infinity;
    for (final (x, z) in trozo) {
      if (x < x0) x0 = x;
      if (x > x1) x1 = x;
      if (z < z0) z0 = z;
      if (z > z1) z1 = z;
    }
    return (trozo, x0, x1, z0, z1);
  }

  static final Expando<(List<(double, double)>, double, double, double, double)>
  _trozos = Expando('contorno del suelo');

  /// Si [f] es un trozo de la cara de arriba de uno de los tres suelos de la
  /// plaza de [l]: el césped, el bordillo o su canto.
  static bool _isPlazaFloor(TownLayout l, Facet f) {
    if (f.n.y < 0.999 || f.v.length < 3) return false;
    final y = f.v.first.y;
    if (!_plazaFloors.any((h) => (h - y).abs() < 1e-5)) return false;
    for (final v in f.v) {
      if ((v.y - y).abs() > 1e-5) return false;
    }
    final dx = f.v.first.x - l.cx, dz = f.v.first.z - l.cz;
    final r = TownLayout.plazaReach * 1.02;
    return dx * dx + dz * dz <= r * r;
  }

  /// Las caras de arriba de los suelos de la plaza de [l], **las mismas que
  /// archivó el pueblo** —enteras, antes de que el árbol las cortara—: así
  /// se pintan exactamente igual que se pintaban desde el árbol. Una vez por
  /// pueblo levantado.
  static List<Facet> _plazaFloor(BuiltTown built, TownLayout l) =>
      _suelos[built] ??= [
        for (final c in built.clusters)
          for (final f in c.source)
            if (_isLawnTop(l, f)) f,
      ];

  /// Si [f] es un trozo de la cara de arriba del césped de la plaza.
  static bool _isLawnTop(TownLayout l, Facet f) {
    if (!_isPlazaFloor(l, f) || (f.v.first.y - Plaza.lawnTop).abs() > 1e-5) {
      return false;
    }
    final c = f.centroid;
    final dx = c.x - l.cx, dz = c.z - l.cz;
    final r = TownLayout.plazaReach * Plaza.lawnOut;
    return dx * dx + dz * dz < r * r;
  }

  /// [f] tal como se pinta con el césped de la plaza ya pintado: nula si es
  /// el césped mismo o si queda entera por debajo de él, y recortada a lo que
  /// asoma si queda en parte. Lo de debajo del césped lo tapaba él; ahora que
  /// se pinta antes que todo, se quita.
  ///
  /// Sólo para lo que cae entero dentro del octógono del césped —con un
  /// pelo de holgura, que la pared de dentro del bordillo está justo en su
  /// borde—: ahí debajo no hay más que césped. Lo de fuera va como siempre.
  static Facet? _aboveLawn(TownLayout l, Facet f) {
    if (l.solo) return f;
    if (_isLawnTop(l, f)) return null;
    final oct = _lawnOctagon[l] ??= convexHull(
      Plaza.ring(l.cx, l.cz, TownLayout.plazaReach * Plaza.lawnOut + 0.002),
    );
    var bajo = double.infinity, alto = -double.infinity;
    for (final v in f.v) {
      for (var i = 0; i < oct.length; i++) {
        final a = oct[i], b = oct[(i + 1) % oct.length];
        final lado =
            (b.$1 - a.$1) * (v.z - a.$2) - (b.$2 - a.$2) * (v.x - a.$1);
        if (lado < 0) return f;
      }
      if (v.y < bajo) bajo = v.y;
      if (v.y > alto) alto = v.y;
    }
    const y = Plaza.lawnTop;
    if (alto <= y + 1e-5) return null;
    if (bajo >= y - 1e-5) return f;
    final quedan = <V3>[];
    for (var i = 0; i < f.v.length; i++) {
      final a = f.v[i], b = f.v[(i + 1) % f.v.length];
      if (a.y >= y) quedan.add(a);
      if ((a.y >= y) != (b.y >= y)) {
        final t = (y - a.y) / (b.y - a.y);
        quedan.add(V3(a.x + (b.x - a.x) * t, y, a.z + (b.z - a.z) * t));
      }
    }
    if (quedan.length < 3) return null;
    return f.withVerts(quedan, carrying: f.decals);
  }

  static final Expando<List<Facet>> _suelos = Expando();
  static final Expando<List<(double, double)>> _lawnOctagon = Expando();
  static final Expando<bool> _enPlaza = Expando('toca la plaza');

  /// Si algo de [c] puede caer sobre la plaza de [l]: si la caja de sus
  /// caras toca el cuadrado que la envuelve. Lo que no la toca no tiene ni
  /// un vértice dentro —las caras del árbol son recortes de éstas, y un
  /// recorte no se sale de la caja de lo recortado—, así que ni es suelo de
  /// la plaza ni queda debajo del césped: [_aboveLawn] se la devolvería
  /// entera y [_shadowsOn] no le pintaría nada. Una vez por grupo, que no
  /// se mueve.
  static bool _tocaPlaza(BuiltCluster c, TownLayout l) => _enPlaza[c] ??= () {
    var x0 = double.infinity, x1 = -double.infinity;
    var z0 = double.infinity, z1 = -double.infinity;
    for (final f in c.source) {
      for (final v in f.v) {
        if (v.x < x0) x0 = v.x;
        if (v.x > x1) x1 = v.x;
        if (v.z < z0) z0 = v.z;
        if (v.z > z1) z1 = v.z;
      }
    }
    // El radio más ancho de los dos que se preguntan —el del suelo de la
    // plaza, que pasa del césped— y un dedo de holgura.
    const r = TownLayout.plazaReach * 1.02 + 0.01;
    return x1 >= l.cx - r && x0 <= l.cx + r && z1 >= l.cz - r && z0 <= l.cz + r;
  }();

  /// Las alturas de los tres suelos de la plaza. Ver `plazaShadows`.
  static const List<double> _plazaFloors = [
    Plaza.lawnTop,
    Plaza.kerbTop,
    Plaza.kerbTop + 0.02,
  ];

  /// Lo que va por el árbol con la gente sin ser gente: el agua de la fuente
  /// y las sombras sobre el césped de la plaza. Van con [Rider.seq] negativo
  /// —antes que cualquier vecino del mismo hueco: la sombra está en el suelo
  /// que él pisa— y con [Rider.tag] negativo, que es no ser de nadie.
  List<Rider> _plazaRiders(
    Projector p,
    TownEntry e,
    Palette pal, {
    bool shadows = true,
    bool water = true,
    Iterable<ShadowCaster> moving = const [],
  }) {
    final l = e.layout;
    if (l.solo) return const [];
    final out = <Rider>[];
    // Las sombras primero y el agua después: el agua cae encima de todo lo
    // que hay en el suelo.
    var seq = (water ? -1 : -2) << 20;
    if (shadows && scene.cinematic) {
      final take = math.min(e.placed, l.pieces.length);
      for (final f in _sombrasEnOrden(l, take, pal, moving)) {
        out.add(Rider(f, seq++, -1));
      }
    }
    // El agua a cualquier distancia, con menos detalle cuanto más lejos.
    // Antes se apagaba por debajo de cierto tamaño, y eso era una fuente que
    // dejaba de correr de golpe al alejar la cámara: mejor un brillo que se
    // mueve que un chorro que desaparece.
    final q = p.cameraOf(V3(l.cx, 0.7, l.cz));
    final px = q.z > p.near ? p.focal / q.z : double.infinity;
    if (water && RenderDebug.instance.water) {
      for (final f in fountainWater(
        l,
        p.eye,
        scene.time,
        pal,
        detail: px > 110 ? 1 : (px > 45 ? 0.5 : 0.2),
        // Dentro del cuadro y de al menos medio píxel: lo que no se vería.
        seen: (at, r) {
          final c = p.cameraOf(at);
          if (c.z <= p.near) return false;
          final radio = p.focal / c.z * r;
          if (radio < 0.5) return false;
          final x = p.screenX(c.x, c.z), y = p.screenY(c.y, c.z);
          return x > -radio &&
              x < 2 * p.cx + radio &&
              y > -radio &&
              y < 2 * p.cy + radio;
        },
      )) {
        out.add(Rider(f, seq++, -1));
      }
    }
    return out;
  }

  /// Las cajas del taller del constructor, cada una con lo lejos que queda
  /// del ojo, de la más lejana a la más cercana. Van con la gente y no con
  /// el agua: el agua se pinta toda en el sitio de la fuente, y el taller ahí
  /// se pintaba encima de quien pasara por delante de él.
  List<(double, List<Rider>)> _tallerRiders(Projector p, TownEntry e) {
    final l = e.layout;
    if (l.solo) return const [];
    final take = math.min(e.placed, l.pieces.length);
    final pueblo = scene.towns.indexOf(e);
    // Y en un ensayo, aunque el pueblo no tenga todavía su primera obra.
    final ensayo = pueblo == scene.active && scene.workshopFall != null;
    if (!l.hasWorkshop(take) && !ensayo) return const [];
    final cae = pueblo == scene.active ? scene.workshopFall : null;
    final dy = cae == null ? 0.0 : WorkshopShow.liftAt(cae);
    if (dy == null) return const [];
    final tag = TouchMap.workshopTag + pueblo;
    double lejos(Solid sol) {
      var x = 0.0, y = 0.0, z = 0.0, n = 0;
      for (final f in sol.faces) {
        for (final v in f.v) {
          x += v.x;
          y += v.y;
          z += v.z;
          n++;
        }
      }
      return (V3(x / n, y / n + dy, z / n) - p.eye).length;
    }

    final out = <(double, List<Rider>)>[];
    for (final sol in _tallerDe(l)) {
      final caras = <Rider>[];
      for (final f in sol.faces) {
        final g = dy.abs() < 1e-4 ? f : f.lifted(dy);
        final a = g.v.first;
        if ((p.eye - a).dot(g.n) <= 0) continue;
        caras.add(Rider(g..piece = -1, 0, tag));
      }
      if (caras.isNotEmpty) out.add((lejos(sol), caras));
    }
    return out..sort((a, b) => b.$1.compareTo(a.$1));
  }

  /// Las cajas del taller de cada pueblo, hechas una vez.
  final Map<(double, double), List<Solid>> _talleres = {};
  List<Solid> _tallerDe(TownLayout l) =>
      _talleres[(l.cx, l.cz)] ??= PlazaWorkshop.solidsAt(l.cx, l.cz);

  /// Pinta caras de la gente que acabaron en el mismo sitio del orden, en el
  /// orden en que se pintarían solas, y le dice al dedo de quién es cada una.
  void _paintRiders(Projector p, List<Rider> caras, Palette pal, V3 light) {
    if (caras.isEmpty) return;
    final orden = caras.length < 2
        ? caras
        : (List<Rider>.of(caras)..sort((a, b) => a.seq.compareTo(b.seq)));
    for (final r in orden) {
      if (r.tag == adriftTag) {
        // La pieza que se está colocando: mampostería que viaja con la gente.
        _paintAdrift?.call(r.f);
        continue;
      }
      final antes = _faceCount;
      _plain(p, r.f, pal, light);
      if (r.tag < 0) continue;
      final taller = TouchMap.workshopOf(r.tag);
      final quien = taller != null
          ? TouchMap.workshop
          : r.tag == TouchMap.sageTag
          ? TouchMap.sage
          : TouchMap.folk;
      for (var k = antes; k < _faceCount; k++) {
        _facePool[k]
          ..owner = quien
          ..data = taller ?? r.tag;
      }
    }
  }

  /// La plaza fundándose, en dos tiempos: primero el enlosado, que es lo que
  /// dice dónde está el centro; después el tablón, que es lo que el pueblo va
  /// a decir de vos.
  ///
  /// **Los dos caen del cielo**, con la misma caída y el mismo rebote que
  /// cualquiera de las seiscientas piezas que vendrán detrás. Antes salían de
  /// debajo, y era la única cosa de toda la app que no caía. El reloj de los
  /// dos está en [FoundingShow], porque esta pintura y el polvo del aterrizaje se tienen
  /// que creer lo mismo.
  ///
  /// Se arma un árbol nuevo cada fotograma, como con la pieza que cae y por lo
  /// mismo: lo único que se mueve en todo el valle no puede salir de una caché
  /// que existe precisamente porque nada se mueve. Son un par de docenas de
  /// caras durante segundo y medio.
  void _paintFounding(
    Projector p,
    TownEntry e,
    Palette pal,
    V3 light,
    bool night,
    Size size,
  ) {
    final l = e.layout;
    final caras = <Facet>[];

    // Lo que cae: se dibuja desde que se suelta y no antes, igual que una
    // pieza no existe hasta que la ponés.
    //
    // Y pasa por `asFurniture`, igual que si lo archivara `world.dart`. Acá se
    // arman los sólidos a mano, y sin eso dos cosas se quedaban sin decir: que
    // esto no es pieza de nadie —`Facet.piece` vale cero mientras nadie diga
    // otra cosa, y cero es una pieza de verdad, así que la plaza se pintaba
    // con el color y el desgaste del primer logro del pueblo y cambiaba de
    // golpe en el fotograma en que acababa de fundarse— y de qué mata es cada
    // hoja, que es lo que hace que el césped sea de un solo color.
    void caer(List<Solid> solidos, double? dy, {bool tablon = false}) {
      if (dy == null) return;
      for (final s in solidos) {
        asFurniture(s);
        if (tablon) asBoard(s);
        for (final f in s.faces) {
          caras.add(dy.abs() < 1e-4 ? f : f.lifted(dy));
        }
      }
    }

    final t = scene.founding;
    caer(
      Plaza.solidsAt(
        l.cx,
        l.cz,
        TownLayout.plazaReach,
        grass: l.character.lawn.toARGB32(),
        mata: l.character.order,
      ),
      FoundingShow.liftAt(t, FoundingShow.plazaAt),
    );
    // El banco cae por su cuenta, el último, como el tablón: y con el
    // consejero sentado, si es el pueblo donde vive.
    caer(
      PlazaBench.solidsAt(l.cx, l.cz),
      FoundingShow.liftAt(t, FoundingShow.benchAt),
    );
    if (hasSage(l)) {
      final sabio = folkOf(l, 0).where((v) => v.sage).firstOrNull;
      if (sabio != null) {
        final (bx, bz) = PlazaBench.seatAt(l.cx, l.cz, -1);
        caer(
          folkSolids(
            sabio,
            FolkAt(bx, bz, PlazaBench.turn, 0, false, Doing.bench, 0),
            folkHeight(l.character),
            lift: Plaza.floorAt(bx, bz, l.cx, l.cz, TownLayout.plazaReach),
            eye: p.eye,
          ),
          FoundingShow.liftAt(t, FoundingShow.benchAt),
        );
      }
    }
    caer(
      NoticeBoard.solidsAt(l.cx, l.cz, sheets: l.notices),
      FoundingShow.liftAt(t, FoundingShow.boardAt),
      tablon: true,
    );
    // Y, ya en el suelo, lo que la plaza tiene de vivo —el agua, las
    // sombras—, igual que lo tendrá en el fotograma siguiente, que ya lo
    // pinta el camino de siempre.
    final plaza = FoundingShow.liftAt(t, FoundingShow.plazaAt);
    final tablon = FoundingShow.liftAt(t, FoundingShow.boardAt);
    final banco = FoundingShow.liftAt(t, FoundingShow.benchAt);
    if (plaza != null &&
        plaza.abs() < 1e-4 &&
        tablon != null &&
        tablon.abs() < 1e-4 &&
        banco != null &&
        banco.abs() < 1e-4) {
      for (final r in _plazaRiders(p, e, pal)) {
        caras.add(r.f);
      }
    }
    if (caras.isEmpty) return;
    BspTree.build(caras).paint(
      p.eye,
      (f) => f.piece == waterPiece
          ? _plain(p, f, pal, light)
          : _paint(p, e, f, pal, light, night, size),
    );
  }

  /// How far a box is from the eye, squared, which is all a sort needs.
  static double _away(Projector p, Aabb? b) {
    if (b == null) return double.infinity;
    final dx = b.cx - p.eye.x, dy = b.cy - p.eye.y, dz = b.cz - p.eye.z;
    return dx * dx + dy * dy + dz * dz;
  }

  /// Cuántos píxeles de pantalla ocupa una caja, o cero si no toca ninguno.
  ///
  /// Se proyectan las ocho esquinas. Si alguna se queda detrás del plano
  /// cercano la cuenta no vale —la cámara está dentro de la caja o casi— y
  /// entonces se devuelve el lienzo entero: ante la duda, es importante.
  ///
  /// **El margen es grande a propósito.** No es para curarse en salud con el
  /// borde: es que una ventana encendida deja un halo de hasta cien píxeles de
  /// radio, así que un edificio que se salió por el canto todavía puede estar
  /// alumbrando dentro. Saltárselo cambiaría lo que se ve, y eso es
  /// exactamente lo que no puede pasar.
  double _onScreen(Projector p, Aabb? b) {
    if (b == null) return 0;
    const halo = 110.0;
    var x0 = double.infinity, y0 = double.infinity;
    var x1 = -double.infinity, y1 = -double.infinity;
    var detras = 0;
    for (var i = 0; i < 8; i++) {
      final at = p.project(
        V3(
          i & 1 == 0 ? b.x0 : b.x1,
          i & 2 == 0 ? b.y0 : b.y1,
          i & 4 == 0 ? b.z0 : b.z1,
        ),
      );
      // Las ocho esquinas detrás del plano cercano quieren decir que la caja
      // entera está detrás —es convexa, no hay forma de que asome— y eso sí
      // se puede saltar. Unas cuantas detrás y otras delante, no: ahí la
      // proyección no acota nada y hay que darla por importante.
      if (at == null) {
        detras++;
        continue;
      }
      if (at.x < x0) x0 = at.x;
      if (at.x > x1) x1 = at.x;
      if (at.y < y0) y0 = at.y;
      if (at.y > y1) y1 = at.y;
    }
    if (detras == 8) return 0;
    if (detras > 0) return _canvasW * _canvasH;
    if (x1 < -halo ||
        y1 < -halo ||
        x0 > _canvasW + halo ||
        y0 > _canvasH + halo) {
      return 0;
    }
    final w = math.min(x1, _canvasW) - math.max(x0, 0.0);
    final h = math.min(y1, _canvasH) - math.max(y0, 0.0);
    // Dentro del margen pero fuera del lienzo: no se ve, pero puede alumbrar,
    // así que cuesta lo mínimo y no se salta.
    if (w <= 0 || h <= 0) return 1;
    return w * h;
  }

  /// The wind-blown half of a piece: what a tree filed once cannot hold.
  void _emitWeather(
    Projector p,
    TownEntry e,
    TownPiece piece,
    Palette pal,
    bool night,
  ) {
    switch (piece.kind) {
      case PieceKind.field:
        _emitField(p, piece, piece.y0, pal);
      case PieceKind.water:
        _emitWater(p, piece, piece.y0, pal, night);
      case PieceKind.sail:
        _emitSails(p, piece, piece.y0, piece.y1, pal.lightDir, pal);
      case PieceKind.banner:
        _emitBanner(p, piece, piece.y0, piece.y1, pal);
      default:
        break;
    }
  }

  /// Paints one face of something built.
  ///
  /// The only visibility decision left in the renderer, and it is the one that
  /// is always right: a face of a closed solid is seen exactly when the eye is
  /// on its outward side. There is no inside of a house here, so every face
  /// has a twin looking the other way and exactly one of the two is turned
  /// towards you — which is why a roof can no longer lose half of itself by
  /// being looked at from the wrong place.
  void _paint(
    Projector p,
    TownEntry e,
    Facet f,
    Palette pal,
    V3 light,
    bool night,
    Size size,
  ) {
    final v = f.v;
    final a = v[0];
    final eye = p.eye;
    if ((eye.x - a.x) * f.n.x + (eye.y - a.y) * f.n.y + (eye.z - a.z) * f.n.z <=
        0) {
      return;
    }
    // The notice board belongs to the town rather than to any achievement, so
    // it has no piece to take its colour from. It takes it from the town.
    if (f.piece < 0) {
      _plain(p, f, pal, light);
      return;
    }
    if (f.piece >= e.layout.pieces.length) return;
    final piece = e.layout.pieces[f.piece];
    // Sólo cuando cambia de edificio: las caras de uno llegan seguidas, y
    // apuntar «de quién es» de nuevo por cada una era hacer la misma ficha
    // miles de veces por fotograma.
    final ya = _buildingNow;
    if (ya == null || ya.$2 != piece.building || !identical(ya.$1, e.layout)) {
      _buildingNow = (e.layout, piece.building);
      _lastNow = null;
    }
    final tone = _toneOf(e, piece, pal);
    final colour = _colourOf(p, f, piece, tone, pal, light, night);
    if (colour == null) return;
    _push(p, v, colour, piece, size);
    final decals = f.decals;
    if (decals == null) return;
    for (final g in decals) {
      final c = _colourOf(p, g, piece, tone, pal, light, night);
      if (c != null) _push(p, g.v, c, piece, size);
    }
  }

  /// A face with no achievement behind it: the town's own furniture.
  void _plain(Projector p, Facet f, Palette pal, V3 light) {
    final antes = _faceCount;
    _plainFaces(p, f, pal, light);
    if (f.piece == boardPiece) {
      for (var k = antes; k < _faceCount; k++) {
        _facePool[k].owner = TouchMap.board;
      }
    }
  }

  void _plainFaces(Projector p, Facet f, Palette pal, V3 light) {
    final at = f.v.first;
    if (f.piece == waterPiece) {
      // El agua trae su color hecho y su transparencia: sólo la bruma de la
      // distancia, y sin la sombra del pie de los muros, que es de la piedra.
      final tint = f.tint ?? 0xFF808080;
      final rgb = hazeAt(Color(tint | 0xFF000000), p, at.x, at.z, pal);
      final antes = _faceCount;
      _push(
        p,
        f.v,
        (rgb.toARGB32() & 0x00FFFFFF) | (tint & 0xFF000000),
        null,
        null,
      );
      for (var k = antes; k < _faceCount; k++) {
        _facePool[k].wall = false;
      }
      return;
    }
    final colour = hazeArgb(
      _shade(f.n, _plainTone(f, pal), light, pal, f.ao, 0, 0, f.surface),
      p,
      at.x,
      at.z,
      pal,
    );
    _push(p, f.v, colour, null, null);
    final decals = f.decals;
    if (decals == null) return;
    for (final g in decals) {
      if (g.surface == Surface.window) {
        // La ventana del taller: oscura de día y encendida de noche, que
        // es cuando el maestro está dentro.
        _buildingNow = null;
        _lastNow = null;
        final c = _window(
          p,
          g,
          at.x,
          at.z,
          pal,
          !pal.isDaylight,
          Color(colour),
        );
        _push(p, g.v, c, null, null);
        continue;
      }
      final c = hazeArgb(
        _shade(g.n, _plainTone(g, pal), light, pal, g.ao, 0, 0, g.surface),
        p,
        at.x,
        at.z,
        pal,
      );
      _push(p, g.v, c, null, null);
    }
  }

  void _push(
    Projector p,
    List<V3> v,
    int colour,
    TownPiece? piece,
    Size? size,
  ) {
    final m = v.length;
    if (m < 3 || m > 24) {
      _lampHeld = false;
      return;
    }
    // Lo mismo que [Projector.cameraOf], cuenta por cuenta, pero escrito
    // aquí: por aquí pasa cada vértice de cada cara de cada fotograma, y
    // dos vectores nuevos por vértice sólo para leerles tres números y
    // tirarlos se notan.
    final eye = p.eye, right = p.right, up = p.up, forward = p.forward;
    final ex = eye.x, ey = eye.y, ez = eye.z;
    for (var i = 0; i < m; i++) {
      final q = v[i];
      final dx = q.x - ex, dy = q.y - ey, dz = q.z - ez;
      _clipA[i * 3] = dx * right.x + dy * right.y + dz * right.z;
      _clipA[i * 3 + 1] = dx * up.x + dy * up.y + dz * up.z;
      _clipA[i * 3 + 2] = dx * forward.x + dy * forward.y + dz * forward.z;
    }
    final before = _faceCount;
    _emit(p, _clipA, m, colour);
    if (piece == null || size == null) return;
    if (_faceCount > before) {
      (_lastNow ??= _lastFaceOf[_buildingNow] ??= _Ultima()).cara = before;
      _facePool[before].owner = _picking ? piece.index : TouchMap.building;
    }
  }

  /// The colours a house is painted in. They belong to the house, not to the
  /// piece: a wall that changes tone halfway up, or a dormer that does not
  /// match its own roof, is the fastest way to make a town look like a pile of
  /// blocks.
  _Tone _toneOf(TownEntry e, TownPiece piece, Palette pal) {
    final key = piece.building;
    final had = _tone[key];
    if (had != null) return had;
    final h = hash32(piece.building, 0x51ed, 3);
    final ch = e.layout.character;
    // A house is plaster over stone: pale walls, a stone base, a warm roof.
    // Plaster takes a limewash, and every town has one it favours: Ribera is
    // white, Marca ochre, Costa indigo. Most houses take the local colour and
    // the rest go their own way, which is what stops a town reading as one
    // material repeated — and what makes two towns two places.
    final warm = hash01(h, 1);
    var wall = Color.lerp(pal.stoneCool, pal.stoneWarm, 0.35 + warm * 0.55)!;
    final wash = hash01(h, 2);
    if (wash < ch.washShare) {
      // At a third of the way the wash was not a colour, it was a hint of one:
      // the pale stone underneath won every time, and a town whose limewash is
      // indigo came out grey while the one whose limewash is ochre came out
      // beige — every region within a twelfth of every other. What varies now
      // is how much of the same wash a house took, not whether it took it, so
      // a street reads as one limewash weathered differently rather than as
      // six houses that never agreed on a colour.
      wall = Color.lerp(wall, ch.wash, 0.52 + hash01(h, 21) * 0.30)!;
    } else if (wash < ch.washShare + 0.07) {
      wall = Color.lerp(wall, const Color(0xFFC9836E), 0.34)!;
    } else if (wash < ch.washShare + 0.12) {
      wall = Color.lerp(wall, const Color(0xFFA8B47A), 0.28)!;
    }
    // What this roof is made of was settled when the town was laid out — the
    // straw ones are a different shape, so it had to be — and this only asks.
    // It used to roll its own hash here from the same mix, which meant two
    // files agreeing by hand about which houses were thatched.
    final b = piece.building;
    final marks = e.layout.buildings;
    final stuff = b >= 0 && b < marks.length ? marks[b].roof : RoofStuff.tile;
    // Del color de la comarca, no del de todas: ver [TownCharacter.tiles].
    final base = switch (stuff) {
      RoofStuff.tile => ch.tiles[hashInt(ch.tiles.length, h, 23)],
      RoofStuff.slate => ch.slate,
      RoofStuff.thatch => ch.thatch,
    };
    return _tone[key] = _Tone(
      wall,
      Color.lerp(pal.stoneCool, pal.stone, 0.55)!,
      Color.lerp(base, pal.stone, 0.08)!,
    );
  }

  /// What one face looks like right now, or null when it is not there at all —
  /// a plank across a window that nobody has abandoned yet.
  int? _colourOf(
    Projector p,
    Facet f,
    TownPiece piece,
    _Tone tone,
    Palette pal,
    V3 light,
    bool night,
  ) {
    final s = piece.seed;
    var flash = 0.0;
    if (_sweep >= 0 && piece.building == scene.finished) {
      final d = (piece.y0 - _sweep).abs();
      if (d < 0.9) flash = (1 - d / 0.9) * (1 - d / 0.9) * _sweepFade;
    }
    final fx = scene.fx;
    if (fx != null && fx.brickIndex == piece.index) flash = fx.flash;

    Color albedo;
    switch (f.surface) {
      case Surface.wall:
        albedo = tone.wall;
      case Surface.stone:
        albedo = tone.stone;
      case Surface.tile:
        albedo = tone.tile;
      case Surface.thatch:
        // Straw is not a painted surface, it is a heaped one: every plane of
        // a thatched roof takes a step of its own so the thing reads as
        // bundles laid by hand and not as a wedge the colour of straw.
        albedo = Color.lerp(
          tone.tile,
          pal.stone,
          hash01(s, 17 + f.data) * 0.16,
        )!;
      case Surface.brick:
        albedo = const Color(0xFF8C6A52);
      case Surface.own:
        albedo = Color(f.tint ?? 0xFF808080);
      case Surface.cloth:
        albedo = Color(f.tint ?? 0xFF808080);
      case Surface.leaf:
        final leaf = leafOfYear(
          Color.lerp(
            const Color(0xFF4E5C3C),
            const Color(0xFF6E7448),
            hash01(s, 11),
          )!,
          s,
          pal.season,
        );
        // Pulled towards the ground's own tone so a tree reads as part of the
        // landscape rather than as a green block dropped onto it.
        albedo = Color.lerp(leaf, pal.ground, 0.28)!;
      case Surface.hollow:
        // The dark inside an arch is a shadow, not a surface: it is not lit,
        // and lighting it is what turns an opening into a grey sticker.
        return hazeArgb(
          Color.lerp(pal.ink, tone.stone, 0.22)!,
          p,
          piece.cx,
          piece.cz,
          pal,
        );
      case Surface.window:
        // La pared de alrededor, para saber cuánta luz le cabe todavía.
        final pared = hazeAt(
          _shade(f.n, tone.wall, light, pal, f.ao, 0, 0, Surface.wall),
          p,
          piece.cx,
          piece.cz,
          pal,
        );
        return _window(p, f, piece.cx, piece.cz, pal, night, pared);
      case Surface.plank:
        // Las tablas de una ventana clausurada. Salían cuando un pueblo se
        // quedaba sin nadie, y un pueblo ya no se queda sin nadie.
        return null;
    }
    return hazeArgb(
      _shade(f.n, albedo, light, pal, f.ao, flash, 0, f.surface),
      p,
      piece.cx,
      piece.cz,
      pal,
    );
  }

  // ------------------------------------------------------- la versión simple

  /// La versión simple de cada grupo de edificios, hecha una vez.
  ///
  /// Colgada del propio grupo: un grupo no cambia una vez archivado —el
  /// pueblo crece archivando grupos nuevos—, así que lo que se calculó para
  /// él vale mientras exista.
  static final Expando<List<_Bulto>> _simple = Expando('versión simple');

  List<_Bulto> _simpleOf(BuiltCluster c, TownLayout l) =>
      _simple[c] ??= _buildSimple(c.members, l);

  int _simpleCost(BuiltCluster c, TownLayout l) => _simpleCosts[c] ??= () {
    var n = 0;
    for (final b in _simpleOf(c, l)) {
      for (final f in b.faces) {
        n += 1 + (f.decals?.length ?? 0);
      }
    }
    return n;
  }();

  /// Lo que cuesta la versión simple de cada grupo, contado una vez: se
  /// pregunta por cada edificio a la vista en cada fotograma.
  static final Expando<int> _simpleCosts = Expando('coste simple');

  /// Los bultos de la versión simple, de lejos a cerca, por el mismo camino
  /// que las caras de verdad: así salen con los colores de su casa, la bruma
  /// de la distancia, el blanco del dedo y, de noche, sus ventanas encendidas.
  void _paintSimple(
    Projector p,
    TownEntry e,
    BuiltCluster c,
    Palette pal,
    V3 light,
    bool night,
    Size size,
  ) {
    final eye = p.eye;
    double lejos(_Bulto b) {
      final dx = b.x - eye.x, dy = b.y - eye.y, dz = b.z - eye.z;
      return dx * dx + dy * dy + dz * dz;
    }

    final orden = [..._simpleOf(c, e.layout)]
      ..sort((a, b) => lejos(b).compareTo(lejos(a)));
    for (final b in orden) {
      for (final f in b.faces) {
        _paint(p, e, f, pal, light, night, size);
      }
    }
  }

  /// Cada edificio del grupo en dos o tres cuerpos: una caja con todo lo que
  /// es pared, un tejado a dos aguas con todo lo que es tejado y una pirámide
  /// por cada aguja o cúpula. Los árboles, un bloque de hoja. Lo chico —la
  /// chimenea, la buhardilla, el estandarte, el sembrado— no se ve a esa
  /// distancia y no se pinta.
  static List<_Bulto> _buildSimple(Set<int> members, TownLayout l) {
    final porCasa = <int, List<TownPiece>>{};
    final out = <_Bulto>[];
    for (final i in members) {
      if (i < 0 || i >= l.pieces.length) continue;
      final pc = l.pieces[i];
      switch (pc.kind) {
        case PieceKind.tree:
          out.add(
            _Bulto(
              pc.cx,
              (pc.y0 + pc.y1) / 2,
              pc.cz,
              _caja(
                pc.x0,
                pc.y0,
                pc.z0,
                pc.x1,
                pc.y1,
                pc.z1,
                pc.index,
                Surface.leaf,
                top: true,
              ),
            ),
          );
        case PieceKind.field:
        case PieceKind.water:
        case PieceKind.banner:
        case PieceKind.sail:
        case PieceKind.wheel:
        case PieceKind.palisade:
        case PieceKind.chimney:
        case PieceKind.dormer:
        case PieceKind.awning:
        case PieceKind.counter:
        case PieceKind.sign:
        case PieceKind.barrel:
        case PieceKind.haystack:
        case PieceKind.cloth:
        case PieceKind.millstone:
        case PieceKind.hens:
        case PieceKind.hive:
        case PieceKind.kettle:
        case PieceKind.sacks:
        case PieceKind.table:
        case PieceKind.well:
        case PieceKind.windlass:
        case PieceKind.woodpost:
        case PieceKind.flowers:
        case PieceKind.bed:
        case PieceKind.scarecrow:
        case PieceKind.bales:
        case PieceKind.strawroof:
        case PieceKind.railfence:
        case PieceKind.sheep:
        case PieceKind.shed:
        case PieceKind.leanto:
        case PieceKind.tools:
        case PieceKind.kiln:
        case PieceKind.pottery:
        case PieceKind.basket:
        case PieceKind.shoeingframe:
        case PieceKind.straps:
        case PieceKind.anvil:
        case PieceKind.shoeboard:
        case PieceKind.horse:
        case PieceKind.coop:
        case PieceKind.trough:
        case PieceKind.dovecote:
        case PieceKind.doves:
        case PieceKind.hiproof:
        case PieceKind.deck:
        case PieceKind.ladder:
        case PieceKind.braces:
        case PieceKind.alarmbell:
          break;
        default:
          porCasa.putIfAbsent(pc.building, () => []).add(pc);
      }
    }
    for (final piezas in porCasa.values) {
      final cuerpo = [
        for (final pc in piezas)
          if (!_tejado(pc.kind) && !_aguja(pc.kind)) pc,
      ];
      final tejado = [
        for (final pc in piezas)
          if (_tejado(pc.kind)) pc,
      ];
      final caras = <Facet>[];
      var cx = 0.0, cy = 0.0, cz = 0.0;
      if (cuerpo.isNotEmpty) {
        final b = _union(cuerpo);
        cx = (b.$1 + b.$4) / 2;
        cy = (b.$2 + b.$5) / 2;
        cz = (b.$3 + b.$6) / 2;
        caras.addAll(
          _caja(
            b.$1,
            b.$2,
            b.$3,
            b.$4,
            b.$5,
            b.$6,
            cuerpo.first.index,
            Surface.wall,
            top: tejado.isEmpty,
            windows: true,
          ),
        );
      }
      if (tejado.isNotEmpty) {
        final b = _union(tejado);
        var mayor = tejado.first;
        for (final pc in tejado) {
          if (pc.w * pc.d > mayor.w * mayor.d) mayor = pc;
        }
        final paja = tejado.any((pc) => pc.kind == PieceKind.thatch);
        caras.addAll(
          _dosAguas(
            b.$1,
            b.$2,
            b.$3,
            b.$4,
            b.$5,
            b.$6,
            mayor.alongX,
            mayor.index,
            paja ? Surface.thatch : Surface.tile,
          ),
        );
        if (cuerpo.isEmpty) {
          cx = (b.$1 + b.$4) / 2;
          cy = (b.$2 + b.$5) / 2;
          cz = (b.$3 + b.$6) / 2;
        }
      }
      for (final pc in piezas) {
        if (!_aguja(pc.kind)) continue;
        caras.addAll(
          _piramide(pc.x0, pc.y0, pc.z0, pc.x1, pc.y1, pc.z1, pc.index),
        );
        if (caras.length <= 4) {
          cx = pc.cx;
          cy = (pc.y0 + pc.y1) / 2;
          cz = pc.cz;
        }
      }
      if (caras.isNotEmpty) out.add(_Bulto(cx, cy, cz, caras));
    }
    return out;
  }

  static bool _tejado(PieceKind k) =>
      k == PieceKind.roof || k == PieceKind.thatch;

  static bool _aguja(PieceKind k) =>
      k == PieceKind.spire || k == PieceKind.dome;

  static (double, double, double, double, double, double) _union(
    List<TownPiece> piezas,
  ) {
    var x0 = double.infinity, y0 = double.infinity, z0 = double.infinity;
    var x1 = -double.infinity, y1 = -double.infinity, z1 = -double.infinity;
    for (final pc in piezas) {
      x0 = math.min(x0, pc.x0);
      y0 = math.min(y0, pc.y0);
      z0 = math.min(z0, pc.z0);
      x1 = math.max(x1, pc.x1);
      y1 = math.max(y1, pc.y1);
      z1 = math.max(z1, pc.z1);
    }
    return (x0, y0, z0, x1, y1, z1);
  }

  static Facet _cara(List<V3> v, V3 n, Surface s, int piece) =>
      Facet(v, n, s)..piece = piece;

  /// Una caja sin suelo. Con [windows], cada pared lleva una ventana pegada
  /// como calcomanía, que es lo que de noche la enciende.
  static List<Facet> _caja(
    double x0,
    double y0,
    double z0,
    double x1,
    double y1,
    double z1,
    int piece,
    Surface s, {
    bool top = true,
    bool windows = false,
  }) {
    final caras = <Facet>[];
    void pared(List<V3> v, V3 n) {
      final f = _cara(v, n, s, piece);
      if (windows && y1 - y0 > 0.5) {
        // El centro de la pared, a media altura y un pelo hacia afuera.
        final a = v[0], b = v[1];
        final mx = (a.x + b.x) / 2 + n.x * 0.01;
        final mz = (a.z + b.z) / 2 + n.z * 0.01;
        final ancho = math.sqrt(
          (b.x - a.x) * (b.x - a.x) + (b.z - a.z) * (b.z - a.z),
        );
        final hw = math.min(ancho * 0.14, 0.32);
        final my = y0 + (y1 - y0) * 0.58;
        final hh = math.min((y1 - y0) * 0.16, 0.36);
        final tx = (b.x - a.x) / ancho, tz = (b.z - a.z) / ancho;
        f.decals = [
          _cara(
            [
              V3(mx - tx * hw, my - hh, mz - tz * hw),
              V3(mx + tx * hw, my - hh, mz + tz * hw),
              V3(mx + tx * hw, my + hh, mz + tz * hw),
              V3(mx - tx * hw, my + hh, mz - tz * hw),
            ],
            n,
            Surface.window,
            piece,
          ),
        ];
      }
      caras.add(f);
    }

    pared([
      V3(x0, y0, z0),
      V3(x1, y0, z0),
      V3(x1, y1, z0),
      V3(x0, y1, z0),
    ], const V3(0, 0, -1));
    pared([
      V3(x1, y0, z1),
      V3(x0, y0, z1),
      V3(x0, y1, z1),
      V3(x1, y1, z1),
    ], const V3(0, 0, 1));
    pared([
      V3(x0, y0, z1),
      V3(x0, y0, z0),
      V3(x0, y1, z0),
      V3(x0, y1, z1),
    ], const V3(-1, 0, 0));
    pared([
      V3(x1, y0, z0),
      V3(x1, y0, z1),
      V3(x1, y1, z1),
      V3(x1, y1, z0),
    ], const V3(1, 0, 0));
    if (top) {
      caras.add(
        _cara(
          [V3(x0, y1, z0), V3(x1, y1, z0), V3(x1, y1, z1), V3(x0, y1, z1)],
          const V3(0, 1, 0),
          s,
          piece,
        ),
      );
    }
    return caras;
  }

  /// Un tejado a dos aguas sobre esa caja: el alero abajo, la cumbrera arriba
  /// y por donde corre la pieza más grande.
  static List<Facet> _dosAguas(
    double x0,
    double y0,
    double z0,
    double x1,
    double y1,
    double z1,
    bool alongX,
    int piece,
    Surface s,
  ) {
    final centro = V3((x0 + x1) / 2, (y0 + y1) / 2 - 0.01, (z0 + z1) / 2);
    Facet cara(List<V3> v) =>
        _cara(v, Facet.normalOf(v, away: centro), s, piece);
    if (alongX) {
      final cz = (z0 + z1) / 2;
      return [
        cara([V3(x0, y0, z0), V3(x1, y0, z0), V3(x1, y1, cz), V3(x0, y1, cz)]),
        cara([V3(x1, y0, z1), V3(x0, y0, z1), V3(x0, y1, cz), V3(x1, y1, cz)]),
        cara([V3(x0, y0, z1), V3(x0, y0, z0), V3(x0, y1, cz)]),
        cara([V3(x1, y0, z0), V3(x1, y0, z1), V3(x1, y1, cz)]),
      ];
    }
    final cx = (x0 + x1) / 2;
    return [
      cara([V3(x0, y0, z1), V3(x0, y0, z0), V3(cx, y1, z0), V3(cx, y1, z1)]),
      cara([V3(x1, y0, z0), V3(x1, y0, z1), V3(cx, y1, z1), V3(cx, y1, z0)]),
      cara([V3(x0, y0, z0), V3(x1, y0, z0), V3(cx, y1, z0)]),
      cara([V3(x1, y0, z1), V3(x0, y0, z1), V3(cx, y1, z1)]),
    ];
  }

  /// Una aguja o una cúpula, de lejos: cuatro caras hasta la punta.
  static List<Facet> _piramide(
    double x0,
    double y0,
    double z0,
    double x1,
    double y1,
    double z1,
    int piece,
  ) {
    final punta = V3((x0 + x1) / 2, y1, (z0 + z1) / 2);
    final centro = V3(punta.x, y0, punta.z);
    final base = [
      V3(x0, y0, z0),
      V3(x1, y0, z0),
      V3(x1, y0, z1),
      V3(x0, y0, z1),
    ];
    return [
      for (var i = 0; i < 4; i++)
        () {
          final v = [base[i], base[(i + 1) % 4], punta];
          return _cara(v, Facet.normalOf(v, away: centro), Surface.tile, piece);
        }(),
    ];
  }

  /// Las caras de este fotograma, copiadas al mapa de toques para que el dedo
  /// sepa qué se ve en cada punto. Copiadas y no apuntadas: el depósito de
  /// caras es de todos los pintores y el siguiente lo pisa. Van detrás del
  /// cielo, el prado y las montañas, que ya se anotaron al pintarse, y antes
  /// de los carteles, que van encima de todo.
  void _keepFaces() {
    for (var k = 0; k < _faceCount; k++) {
      final f = _facePool[k];
      hits.add(f.pts, f.n, f.owner, data: f.data);
    }
  }

  /// De qué edificio es la cara que se está pintando, y la última cara que
  /// pintó cada edificio. Para [_lampsAfterBuildings].
  ///
  /// La última cara va en una ficha por edificio y no suelta en el mapa: la
  /// ficha del edificio que se está pintando se tiene a mano ([_lastNow]) y
  /// apuntar una cara más es escribirle un número. Buscarla en el mapa por
  /// cada cara —con su llave de dos partes— era, en la web, una de cada
  /// treinta partes de armar el fotograma.
  (TownLayout, int)? _buildingNow;
  _Ultima? _lastNow;
  final Map<(TownLayout, int)?, _Ultima> _lastFaceOf = {};

  /// Las ventanas que ya tienen su luz en este fotograma: una por ventana
  /// entera, aunque llegue cortada en pedazos. Por identidad.
  final Set<Facet> _litWindows = Set.identity();

  /// De qué edificio es cada lámpara apuntada, en el mismo orden.
  final List<(TownLayout, int)?> _lampOwner = [];

  /// Las luces de un edificio van detrás de **todo** el edificio, no detrás
  /// de su ventana.
  ///
  /// Iban justo detrás de la ventana, para que las tapara lo que hubiera
  /// delante. Pero «lo que hay delante» incluía al piso de arriba del mismo
  /// edificio, que el árbol pinta como un grupo aparte y después: su pared
  /// cortaba en seco el resplandor de las ventanas de abajo, y de noche cada
  /// pieza quedaba separada de la siguiente por una raya recta. Ahora cada luz
  /// se pinta detrás de la última cara de su edificio, así que la fachada
  /// entera queda alumbrada de una vez; los edificios que están delante se
  /// siguen pintando después y la siguen tapando.
  void _lampsAfterBuildings() {
    final n = _lamps.length ~/ _lampStride;
    if (n == 0) return;
    _shareLight(n);
    var cambio = false;
    for (var i = 0; i < n; i++) {
      final ultima = _lastFaceOf[_lampOwner[i]]?.cara;
      if (ultima != null && ultima > _lamps[i * _lampStride + 4]) {
        _lamps[i * _lampStride + 4] = ultima.toDouble();
        cambio = true;
      }
    }
    if (!cambio) return;
    // Y vuelven a quedar en el orden en que se pintan las caras, que es como
    // las recorre el volcado.
    final orden = List<int>.generate(n, (i) => i)
      ..sort((a, b) {
        final c = _lamps[a * _lampStride + 4].compareTo(
          _lamps[b * _lampStride + 4],
        );
        return c != 0 ? c : a.compareTo(b);
      });
    final copia = List<double>.of(_lamps);
    for (var j = 0; j < n; j++) {
      for (var k = 0; k < _lampStride; k++) {
        _lamps[j * _lampStride + k] = copia[orden[j] * _lampStride + k];
      }
    }
  }

  /// Ventanas juntas se reparten la luz en vez de sumarla.
  ///
  /// Los halos se pintan sumando, y de lejos está bien: cada ventana es un
  /// punto y su luz no pisa la de nadie. De cerca, en cambio, el halo de una
  /// ventana mide cien píxeles y una fachada de ocho ventanas acababa con
  /// seis halos uno encima de otro. La pared se ponía blanca, y en calidad
  /// máxima el resplandor de la cámara —que agarra lo que pasa de cierto
  /// claro— convertía las ventanas de arriba, donde además da la luz de
  /// arriba, en focos.
  ///
  /// Cada halo baja según cuántos otros caen encima de su centro. Una
  /// ventana sola, o un pueblo visto de lejos, no cambia nada.
  void _shareLight(int n) {
    for (var i = 0; i < n; i++) {
      final a = i * _lampStride;
      final x = _lamps[a], y = _lamps[a + 1];
      var encima = 0.0;
      for (var j = 0; j < n; j++) {
        if (j == i) continue;
        final b = j * _lampStride;
        final r = _lamps[b + 2] * 3.0;
        final dx = _lamps[b] - x, dy = _lamps[b + 1] - y;
        final d2 = dx * dx + dy * dy;
        if (d2 >= r * r) continue;
        // Cuánto de esa luz llega hasta aquí: entera en su centro, nada en
        // el borde.
        encima += 1 - math.sqrt(d2) / r;
      }
      if (encima > 0) _lamps[a + 3] /= math.pow(1 + encima, 0.35);
    }
  }

  /// Cuánto halo le cabe a una ventana según lo clara que esté su pared.
  ///
  /// El halo se pinta sumando, y eso de noche, contra una pared oscura, es
  /// justo lo que se busca: la pared se entibia alrededor de la ventana. Pero
  /// las ventanas se encienden ya al atardecer, cuando la pared todavía está
  /// casi blanca de cielo, y ahí sumarle luz la quemaba a blanco puro —y el
  /// resplandor de la cámara, que agarra lo que pasa de cierto claro, la
  /// convertía en un foco—. Contra una pared clara la ventana ya se lee sola.
  static double _cabe(Color pared) {
    final l = pared.computeLuminance();
    return clampD((0.55 - l) / 0.45, 0.08, 1.0);
  }

  /// A window, which is where the town says how you are doing. A lit window is
  /// one achievement showing from the outside; a whole town of them read in a
  /// single glance is the thing the wall could never do. At night every one of
  /// them is lit.
  int _window(
    Projector p,
    Facet f,
    double x,
    double z,
    Palette pal,
    bool night,
    Color pared,
  ) {
    if (!night) {
      final dark = Color.lerp(pal.ink, pal.stoneCool, 0.30)!;
      return hazeAt(dark, p, x, z, pal).toARGB32();
    }
    const colour = Color(0xFFFFD79A);
    // A lit window is a light, not a yellow rectangle. Remember where it fell
    // so a glow can be laid over the town once the walls are down.
    // Una luz por ventana: el árbol de planos puede haberla partido, y cada
    // pedazo llega aquí por su lado. La luz va en el centro de la entera.
    if (_lamps.length < _lampStride * 220 && _litWindows.add(f.whole)) {
      final at = p.project(f.whole.centroid);
      if (at != null) {
        final r = p.focal / at.depth * 0.34;
        if (r > 1.2) {
          _lamps
            ..add(at.x)
            ..add(at.y)
            ..add(math.min(r, 34))
            ..add(_cabe(pared))
            // A qué cara pertenece: la que está a punto de emitirse con este
            // color, que es la ventana misma. De ahí sale su sitio en el
            // orden de pintado.
            ..add(_faceCount.toDouble());
          _lampOwner.add(_buildingNow);
          _lampHeld = true;
        }
      }
    }
    return colour.toARGB32();
  }

  // ------------------------------------------------------------------ wind

  /// One travelling gust, in -1..1.
  ///
  /// Everything that moves in the town moves to this same field, so the grass,
  /// the crops, the trees and the banners all lean the same way at the same
  /// moment. A dozen things each fidgeting to their own clock reads as noise;
  /// a dozen things leaning together reads as weather.
  double _gust(double x, double z, [double phase = 0]) {
    final t = scene.time;
    final a = math.sin(x * 0.36 + z * 0.23 - t * 1.25 + phase);
    final b = math.sin(x * 0.11 - z * 0.17 - t * 0.51 + phase * 0.6);
    return a * 0.62 + b * 0.38;
  }

  /// How hard it is blowing just now, so there are calm spells and gusty ones
  /// instead of one endless breeze.
  double get _windForce =>
      0.42 + 0.58 * (0.5 + 0.5 * math.sin(scene.time * 0.31));

  /// Ploughed rows, and the crop standing in them rippling with the wind.
  void _emitField(Projector p, TownPiece piece, double y0, Palette pal) {
    final s = piece.seed;
    // Real crop colours rather than a wash of the ground tone: young green,
    // ripe barley, the deep green of a kitchen garden.
    final t = hash01(s, 9);
    var crop = t < 0.36
        ? const Color(0xFF6FA341)
        : (t < 0.72 ? const Color(0xFFC9A94A) : const Color(0xFF4E8C46));
    // Un sembrado es lo que más se mueve con el año de todo lo que hay en el
    // valle: brota, madura, se siega y se queda en tierra pelada hasta la
    // primavera. Sin esto, una huerta en pleno enero está verde y lozana
    // debajo de la nieve, que es la clase de detalle que rompe el resto.
    final year = pal.season;
    crop = Color.lerp(crop, const Color(0xFF8FBE4A), year.spring * 0.50)!;
    crop = Color.lerp(crop, const Color(0xFFD9BE62), year.autumn * 0.55)!;
    final soil = const Color(0xFF6B563E);
    // Y en invierno queda la tierra, que es lo que hay en un bancal en enero.
    crop = Color.lerp(crop, soil, year.winter * 0.72)!;
    final along = piece.alongX;
    final across = along ? piece.d : piece.w;
    final rows = clampD(across / 0.26, 3, 14).round();
    final y = y0 + 0.012;
    final sway = 0.055 * _windForce;

    // The rows are sheets lying one behind the other on the ground: paint them
    // starting from the far side and each covers the join of the one before.
    // Which end is the far one depends on where you are standing, and that is
    // the whole of it.
    final back = along ? p.eye.z > piece.cz : p.eye.x > piece.cx;
    for (var k = 0; k < rows; k++) {
      final i = back ? k : rows - 1 - k;
      final lean = _gust(piece.cx, piece.cz, i * 0.5) * sway;
      final a = (i + 0.10) / rows, b = (i + 0.86) / rows;
      final ripe = Color.lerp(
        crop,
        const Color(0xFFE0C86A),
        0.18 * (0.5 + 0.5 * _gust(piece.cx, piece.cz, i * 0.9)),
      )!;
      final c = hazeAt(i.isEven ? ripe : soil, p, piece.cx, piece.cz, pal);
      // The crop stands a little proud of the soil, and leans.
      final h = i.isEven ? y + 0.10 : y;
      final push = i.isEven ? lean : 0.0;
      final V3 q0, q1, q2, q3;
      if (along) {
        final z0 = piece.z0 + across * a, z1 = piece.z0 + across * b;
        q0 = V3(piece.x0 + push, h, z0);
        q1 = V3(piece.x1 + push, h, z0);
        q2 = V3(piece.x1, y, z1);
        q3 = V3(piece.x0, y, z1);
      } else {
        final x0 = piece.x0 + across * a, x1 = piece.x0 + across * b;
        q0 = V3(x0, h, piece.z0 + push);
        q1 = V3(x0, h, piece.z1 + push);
        q2 = V3(x1, y, piece.z1);
        q3 = V3(x1, y, piece.z0);
      }
      _quad(p, q0, q1, q2, q3, c.toARGB32());
    }
  }

  /// Standing water: a colour of its own, bands of light running across it,
  /// and foam where it meets the bank.
  void _emitWater(
    Projector p,
    TownPiece piece,
    double y0,
    Palette pal,
    bool night,
  ) {
    final y = y0 + 0.05;
    final deep = night ? const Color(0xFF1E3A52) : const Color(0xFF35707B);
    final lit = night ? const Color(0xFF33556F) : const Color(0xFF5C9AA0);
    // Foam is water with air in it, not paint: it keeps the water's own colour
    // underneath, which is what stops it reading as a white sticker.
    final foam = Color.lerp(
      night ? const Color(0xFF8FA4B8) : const Color(0xFFE8F4F2),
      deep,
      0.32,
    )!;
    final cx = piece.cx, cz = piece.cz;

    int tint(Color c) => hazeAt(c, p, cx, cz, pal).toARGB32();

    // Every sheet here sits a hair higher than the one before it, and the
    // camera never gets below the waterline, so painting them in the order
    // they are written is painting them bottom up — which is the right order
    // and needs nothing said about depth.
    void plate(double x0, double x1, double z0, double z1, double h, Color c) {
      _quad(
        p,
        V3(x0, h, z1),
        V3(x1, h, z1),
        V3(x1, h, z0),
        V3(x0, h, z0),
        tint(c),
      );
    }

    plate(piece.x0, piece.x1, piece.z0, piece.z1, y, deep);

    // Bands of reflected light travelling across it. Each sits a hair higher
    // than the last so they never fight each other for the same depth.
    final w = piece.w, d = piece.d;
    const bands = 3;
    for (var i = 0; i < bands; i++) {
      final phase = scene.time * 0.33 + i * 0.41 + hash01(piece.seed, 21, i);
      final t = phase - phase.floorToDouble();
      final z = piece.z0 + d * t;
      final thick = d * (0.05 + 0.03 * math.sin(scene.time * 1.1 + i));
      if (z + thick > piece.z1) continue;
      final inset = w * 0.06;
      plate(
        piece.x0 + inset,
        piece.x1 - inset,
        z,
        z + thick,
        y + 0.004 + i * 0.002,
        Color.lerp(deep, lit, 0.55)!,
      );
    }

    // Foam: a frill round the edge that breathes with the wind, so still water
    // still looks alive.
    final swell = 0.014 + 0.012 * _windForce;
    final rim = math.min(math.min(w, d) * (0.05 + 0.025 * _windForce), 0.13);
    if (rim < 0.02) return;
    final fy = y + 0.012;
    for (var side = 0; side < 4; side++) {
      final wob = rim * (0.7 + 0.5 * _gust(cx, cz, side * 1.7).abs());
      switch (side) {
        case 0:
          plate(piece.x0, piece.x1, piece.z0, piece.z0 + wob, fy, foam);
        case 1:
          plate(piece.x0, piece.x1, piece.z1 - wob, piece.z1, fy, foam);
        case 2:
          plate(piece.x0, piece.x0 + wob, piece.z0, piece.z1, fy, foam);
        case 3:
          plate(piece.x1 - wob, piece.x1, piece.z0, piece.z1, fy, foam);
      }
    }
    // And a lick of white further in on the windward side.
    final lick = rim * 0.6 * (0.5 + 0.5 * math.sin(scene.time * 1.7));
    if (lick > 0.01) {
      plate(
        piece.x0 + rim,
        piece.x1 - rim,
        piece.z0 + rim,
        piece.z0 + rim + lick,
        y + swell,
        foam,
      );
    }
  }

  /// A pole with a banner hanging from it. The one piece of the town allowed a
  /// colour that is not stone, plaster or tile.
  void _emitBanner(
    Projector p,
    TownPiece piece,
    double y0,
    double y1,
    Palette pal,
  ) {
    final ht = y1 - y0;
    // The pole is masonry and stands in the tree with everything else; what is
    // left here is the cloth, which is the one thing in the town that flies.
    final pick = hash01(piece.seed, 13);
    final cloth = pick < 0.34
        ? const Color(0xFFC0392B)
        : (pick < 0.67 ? const Color(0xFFE0A32E) : const Color(0xFF2E6FA8));
    // El paño vuela siempre para el lado del viento, mire de donde mire la
    // cámara: antes saltaba de un eje al otro al girarla, y eso se veía como
    // un fallo. Es una tira de cinco tramos cosida al asta; la recorre una
    // onda que crece hacia la punta suelta, y cada tramo toma la luz según
    // para dónde quedó mirando, que es lo que hace leer los pliegues.
    final fase = piece.seed * 0.0007;
    final gust = _gust(piece.cx, piece.cz, fase);
    final fuerza = _windForce;
    final rumbo = 0.57 + 0.22 * gust;
    final dx = math.cos(rumbo), dz = math.sin(rumbo);
    final largo = ht * 0.5;
    final top = y1 - ht * 0.05, alto = ht * 0.32;
    final onda = ht * 0.05 * (0.45 + 0.55 * fuerza);
    final caida = ht * 0.1 * (1 - fuerza);
    const tramos = 5;
    final t = scene.time;
    V3 punto(int k, double y) {
      final u = k / tramos;
      final lado = onda * u * math.sin(u * 5.2 - t * 4.2 + fase);
      return V3(
        piece.cx + dx * (0.045 + largo * u) - dz * lado,
        y - caida * u * u,
        piece.cz + dz * (0.045 + largo * u) + dx * lado,
      );
    }

    final e = p.eye;
    final orden = [for (var k = 0; k < tramos; k++) k];
    double lejos(int k) {
      final m = punto(k, top), n = punto(k + 1, top);
      final mx = (m.x + n.x) / 2 - e.x, mz = (m.z + n.z) / 2 - e.z;
      return mx * mx + mz * mz;
    }

    orden.sort((a, b) => lejos(b).compareTo(lejos(a)));
    for (final k in orden) {
      final a = punto(k, top - alto), b = punto(k + 1, top - alto);
      final c = punto(k + 1, top), d = punto(k, top);
      // Cuánto se tuerce este tramo respecto del rumbo: de ahí su sombra.
      final giro = ((b.x - a.x) * -dz + (b.z - a.z) * dx) / (largo / tramos);
      final sombra = clampD(0.1 + giro * 0.45, 0, 0.24);
      _quad(
        p,
        a,
        b,
        c,
        d,
        hazeAt(
          Color.lerp(cloth, Colors.black, sombra)!,
          p,
          piece.cx,
          piece.cz,
          pal,
        ).toARGB32(),
      );
    }
  }

  /// Dónde está cada animal de un rebaño en el instante [t]: (x, z, rumbo,
  /// tamaño). Dos ovejas grandes y un corderito, cada uno en su rincón del
  /// corral.
  ///
  /// Se mueven como en los juegos de bloques: un rato quietas pastando,
  /// unos pasos cortos hasta otro sitio, y otra vez quietas. Mucho
  /// movimiento se robaba la atención del pueblo. El corderito anda en su
  /// rincón, al lado del de su madre, y arranca un poco después que ella.
  static List<(double, double, double, double)> rebano(
    TownPiece piece,
    double t,
  ) {
    final x0 = piece.x0, z0 = piece.z0;
    final w = piece.x1 - piece.x0, d = piece.z1 - piece.z0;
    const paso = 2.2;
    (double, double, double) anda(
      int k,
      double u0,
      double u1,
      double v0,
      double v1, {
      double atraso = 0,
      (double, double) Function(int n)? destino,
    }) {
      final periodo = 8.0 + 4.0 * hash01(piece.seed, 81, k);
      final tt = t - atraso + periodo * hash01(piece.seed, 83, k);
      final n = (tt / periodo).floor();
      final local = tt - n * periodo;
      (double, double) meta(int m) =>
          destino?.call(m) ??
          (
            x0 + w * (u0 + (u1 - u0) * hash01(piece.seed, 85 + k, m)),
            z0 + d * (v0 + (v1 - v0) * hash01(piece.seed, 87 + k, m)),
          );
      final (ax, az) = meta(n - 1);
      final (bx, bz) = meta(n);
      final (px, pz) = meta(n - 2);
      final arranca = periodo - paso;
      if (local < arranca) {
        // Quieta donde llegó, mirando para donde venía.
        return (ax, az, math.atan2(az - pz, ax - px));
      }
      final s = (local - arranca) / paso;
      final e = s * s * (3 - 2 * s);
      return (
        ax + (bx - ax) * e,
        az + (bz - az) * e,
        math.atan2(bz - az, bx - ax),
      );
    }

    // Cada una tiene su rincón del corral y no sale de él: la madre atrás a
    // la izquierda, la otra grande a la derecha y el corderito adelante a
    // la izquierda, cerca de su madre. Como los rincones no se pisan, nunca
    // se chocan y no hace falta correr a ninguna de golpe.
    final (ax, az, ar) = anda(0, 0.08, 0.36, 0.12, 0.36);
    final (bx, bz, br) = anda(1, 0.7, 0.92, 0.42, 0.88);
    final (cx, cz, cr) = anda(2, 0.08, 0.4, 0.74, 0.9, atraso: 1.3);
    return [(ax, az, ar, 1.0), (bx, bz, br, 1.0), (cx, cz, cr, 0.68)];
  }

  /// Las gallinas de un gallinero en el instante [t]: (x, z, rumbo, color,
  /// cuánto picotea). Cinco, cada una en su pedazo del rectángulo de la
  /// pieza para no chocarse: dan unos pasitos, se quedan, y cada tanto bajan
  /// la cabeza a picotear.
  static List<(double, double, double, int, double)> bandada(
    TownPiece piece,
    double t,
  ) {
    final x0 = piece.x0, z0 = piece.z0;
    final w = piece.x1 - piece.x0, d = piece.z1 - piece.z0;
    const paso = 1.1;
    const zonas = [
      (0.04, 0.16, 0.6, 0.85),
      (0.28, 0.42, 0.05, 0.3),
      (0.5, 0.62, 0.6, 0.85),
      (0.72, 0.82, 0.05, 0.3),
      (0.92, 0.97, 0.6, 0.85),
    ];
    final out = <(double, double, double, int, double)>[];
    for (var k = 0; k < zonas.length; k++) {
      final (u0, u1, v0, v1) = zonas[k];
      final periodo = 4.0 + 3.5 * hash01(piece.seed, 281, k);
      final tt = t + periodo * hash01(piece.seed, 283, k);
      final n = (tt / periodo).floor();
      final local = tt - n * periodo;
      (double, double) meta(int m) => (
        x0 + w * (u0 + (u1 - u0) * hash01(piece.seed, 285 + k, m)),
        z0 + d * (v0 + (v1 - v0) * hash01(piece.seed, 287 + k, m)),
      );
      final (ax, az) = meta(n - 1);
      final (bx, bz) = meta(n);
      final (px, pz) = meta(n - 2);
      final arranca = periodo - paso;
      final color = k.isEven ? 0xFFEDE6D6 : 0xFFA8643A;
      if (local < arranca) {
        // Quieta donde llegó; a mitad de la espera, dos picotazos.
        final q = local / arranca;
        final pica = q > 0.25 && q < 0.75
            ? math.sin((q - 0.25) * 4 * math.pi).abs()
            : 0.0;
        out.add((ax, az, math.atan2(az - pz, ax - px), color, pica));
      } else {
        final s = (local - arranca) / paso;
        final e = s * s * (3 - 2 * s);
        out.add((
          ax + (bx - ax) * e,
          az + (bz - az) * e,
          math.atan2(bz - az, bx - ax),
          color,
          0.0,
        ));
      }
    }
    return out;
  }

  /// Las caras de unos animales de bloques, listas para ir por el árbol: de
  /// cada uno ([donde], sus [caras] en cajas de a seis), del más lejano al
  /// más cercano, y dentro de cada uno, sus cajas igual; de cada caja, sólo
  /// las caras que miran al ojo. Sin eso se pintaban las de atrás encima de
  /// las de delante y el animal parecía transparente.
  void _animalesAlArbol(
    Projector p,
    List<(V3 donde, List<Facet> caras)> animales,
    List<Rider> out,
  ) {
    final eye = p.eye;
    animales.sort((a, b) => (b.$1 - eye).length.compareTo((a.$1 - eye).length));
    for (final (_, caras) in animales) {
      final cajas = <(double, List<Facet>)>[];
      for (var k = 0; k + 6 <= caras.length; k += 6) {
        final caja = caras.sublist(k, k + 6);
        var c = const V3(0, 0, 0);
        for (final f in caja) {
          for (final v in f.v) {
            c = c + v;
          }
        }
        c = c * (1 / 24);
        cajas.add(((c - eye).length, caja));
      }
      cajas.sort((a, b) => b.$1.compareTo(a.$1));
      for (final (_, caja) in cajas) {
        for (final f in caja) {
          final m = eye - f.v[0];
          if (f.n.x * m.x + f.n.y * m.y + f.n.z * m.z <= 0) continue;
          f.piece = -1;
          out.add(Rider(f, 200000 + out.length, -1));
        }
      }
    }
  }

  /// Las ovejas de los corrales y las gallinas de los gallineros de un
  /// pueblo, dibujadas cada fotograma. Van por el árbol como la gente, por
  /// lo mismo que las abejas. De noche se quedan quietas.
  List<Rider> _ovejasQueAndan(Projector p, TownEntry e, int take, bool night) {
    final out = <Rider>[];
    final pieces = e.layout.pieces;
    final t = night ? 0.0 : scene.time;
    TownPiece? casita;
    for (var j = 0; j < take && j < pieces.length; j++) {
      final piece = pieces[j];
      if (piece.kind == PieceKind.sheep) {
        _animalesAlArbol(p, [
          for (final (x, z, rumbo, tam) in rebano(piece, t))
            (V3(x, piece.y0, z), ovejaFacets(x, piece.y0, z, rumbo, tam)),
        ], out);
      } else if (piece.kind == PieceKind.dovecote) {
        casita = piece;
      } else if (piece.kind == PieceKind.doves) {
        // Dos piezas: las posadas en la tablita de la casita, y las del
        // suelo, que de noche duermen.
        final arriba = piece.y0 > 0.3;
        final aves = [
          if (arriba || !night)
            for (final v in palomarBirds(piece, t, casita: casita))
              ((v.at - p.eye).length, v),
        ]..sort((a, b) => b.$1.compareTo(a.$1));
        for (final (_, v) in aves) {
          for (final f in birdFaces(v, p.eye)) {
            out.add(Rider(f..piece = -1, 200000 + out.length, -1));
          }
        }
      } else if (piece.kind == PieceKind.hens) {
        final tam = piece.y1 - piece.y0;
        _animalesAlArbol(p, [
          for (final (x, z, rumbo, color, pica) in bandada(piece, t))
            (
              V3(x, piece.y0, z),
              gallinaFacets(x, piece.y0, z, rumbo, tam, color, pica: pica),
            ),
        ], out);
      }
    }
    return out;
  }

  /// Las abejas de las colmenas de un pueblo: tres por colmena, dando
  /// vueltas por encima de ella a distintas alturas y velocidades, subiendo y
  /// bajando un poco. Cada una es un cuadradito amarillo con su franja
  /// oscura, de cara a quien mira. De noche duermen.
  ///
  /// Van por el árbol como la gente y las palomas —cada una cae en su hoja y
  /// se pinta en su lugar—, no como una hoja más: así no cambian el orden de
  /// nada de lo que ya estaba.
  List<Rider> _abejas(Projector p, TownEntry e, int take, bool night) {
    if (night) return const [];
    final out = <Rider>[];
    final eye = p.eye;
    final pieces = e.layout.pieces;
    for (var j = 0; j < take && j < pieces.length; j++) {
      final piece = pieces[j];
      if (piece.kind != PieceKind.hive) continue;
      final cx = piece.cx, cz = piece.cz;
      final r0 = math.min(piece.w, piece.d) / 2;
      for (var k = 0; k < 3; k++) {
        final fase = hash01(piece.seed, 31 + k) * 6.28;
        final vel = 1.6 + 0.9 * hash01(piece.seed, 41 + k);
        final ang = scene.time * vel * (k.isEven ? 1 : -1) + fase;
        final rad = r0 * (0.45 + 0.4 * hash01(piece.seed, 51 + k));
        final x = cx + math.cos(ang) * rad;
        final z = cz + math.sin(ang) * rad;
        final y =
            piece.y1 +
            0.1 +
            0.08 * k +
            0.05 * math.sin(scene.time * (3.1 + k) + fase);
        // De cara al ojo: el costado perpendicular a la mirada.
        final nx = eye.x - x, nz = eye.z - z;
        final l = math.sqrt(nx * nx + nz * nz);
        if (l < 1e-6) continue;
        final rx = -nz / l, rz = nx / l;
        final n = V3(nx / l, 0, nz / l);
        List<V3> cuadro(double a) => [
          V3(x - rx * a, y - 0.06, z - rz * a),
          V3(x + rx * a, y - 0.06, z + rz * a),
          V3(x + rx * a, y + 0.06, z + rz * a),
          V3(x - rx * a, y + 0.06, z - rz * a),
        ];
        out.add(
          Rider(
            Facet(
              cuadro(0.06),
              n,
              Surface.own,
              tint: 0xFFF2C230,
              decals: [Facet(cuadro(0.018), n, Surface.own, tint: 0xFF2E2418)],
            )..piece = -1,
            100000 + out.length,
            -1,
          ),
        );
      }
    }
    return out;
  }

  /// Four sails on a windmill's cap, turning.
  ///
  /// Drawn as flat quads in the plane of the cap rather than as boxes, which is
  /// what lets them sit at any angle — and a windmill whose sails go round is
  /// the single most alive thing in the town.
  void _emitSails(
    Projector p,
    TownPiece piece,
    double y0,
    double y1,
    V3 light,
    Palette pal,
  ) {
    final r = (y1 - y0) / 2;
    final cy = y0 + r;
    final cx = piece.cx, cz = piece.cz - 0.16;
    const wood = Color(0xFF5A4835);
    final cloth = Color.lerp(const Color(0xFFF6EBD2), pal.stoneWarm, 0.18)!;
    final shade = Color.lerp(cloth, const Color(0xFF8A6E4A), 0.30)!;

    // The wheel turns at the wind's own pace, and freewheels a little when the
    // gust drops, so it never looks like a clock hand.
    //
    // Y despacio: iba a algo más de una vuelta cada cinco segundos con viento
    // fuerte, que en un pueblo de este tamaño se lee como un ventilador. Un
    // molino de verdad da unas diez vueltas por minuto, y eso es lo que hace
    // que mirarlo calme en vez de meter prisa.
    final turn =
        scene.time * (0.22 + 0.34 * _windForce) + hash01(piece.seed, 17) * 6.28;

    void blade(
      double ang,
      double from,
      double to,
      double halfW,
      Color c,
      double ao,
    ) {
      final dx = math.cos(ang), dy = math.sin(ang);
      final nx = -dy * halfW, ny = dx * halfW;
      _quad(
        p,
        V3(cx + dx * from + nx, cy + dy * from + ny, cz),
        V3(cx + dx * to + nx, cy + dy * to + ny, cz),
        V3(cx + dx * to - nx, cy + dy * to - ny, cz),
        V3(cx + dx * from - nx, cy + dy * from - ny, cz),
        hazeAt(
          _shade(const V3(0, 0, -1), c, light, pal, ao, 0, 0),
          p,
          cx,
          cz,
          pal,
        ).toARGB32(),
      );
    }

    for (var i = 0; i < 4; i++) {
      final a = turn + i * math.pi / 2;
      // The cloth first, then the stock over it, so the frame reads on top.
      blade(a, r * 0.30, r * 0.98, r * 0.20, i.isEven ? cloth : shade, 1.06);
      blade(a, r * 0.06, r * 1.0, r * 0.055, wood, 0.95);
    }
  }

  /// The name of each landmark the town has finished.
  void _drawTownLabels(Canvas canvas, WorldTexts texts, TownLayout town) {
    if (!scene.labels) return;
    // From far enough back the valley is about which town is which, not which
    // building is which. The landmark names stand down for the town signs.
    if (scene.towns.length > 1 && scene.camera.distance > 95) return;
    // Nearest first, so when two names collide it is the one further away that
    // gives up its place.
    final show = <(double, WorldPin, String, double)>[];
    for (final b in town.buildings) {
      if (!b.isLandmark || !b.finished) continue;
      if (scene.placed < b.firstPiece + b.cost) continue;
      // The one just finished comes in last so nothing can push it aside, and
      // rises into place rather than blinking on.
      final pop = b.index == scene.finished
          ? clampD(scene.finishedAge / 0.55, 0, 1)
          : 1.0;
      // Sube desde dieciséis píxeles más abajo: eso es lo único que mueve un
      // nombre respecto a su edificio, y dura medio segundo.
      final pin = texts.pin(
        V3(b.cx, b.peakY + 0.5, b.cz),
        rise: -(1 - pop) * 16,
      );
      if (pin == null) continue;
      show.add((
        b.index == scene.finished ? -1.0 : pin.depth,
        pin,
        b.name.toUpperCase(),
        pop,
      ));
    }
    show.sort((a, b) => a.$1.compareTo(b.$1));
    final taken = <Rect>[];
    for (final row in show) {
      _drawLabel(canvas, row.$2, row.$3, taken, pop: row.$4);
    }
  }

  Color _shade(
    V3 n,
    Color albedo,
    V3 light,
    Palette pal,
    double ao,
    double flash,
    double repairGlow, [
    Surface? on,
  ]) {
    final ndl = math.max(0.0, n.dot(light));
    final skyTerm = 0.5 + 0.5 * n.y;
    albedo = snowed(albedo, n, pal, on);
    // Stone in shadow is still stone: the sky term is modulated by the albedo
    // so unlit faces stay pale limestone instead of collapsing to black.
    final k = (0.44 + 0.58 * ndl + 0.26 * skyTerm) * ao * pal.contrast;
    var r =
        albedo.r * k +
        pal.sun.r * ndl * 0.06 +
        pal.skyLight.r * skyTerm * 0.045;
    var g =
        albedo.g * k +
        pal.sun.g * ndl * 0.06 +
        pal.skyLight.g * skyTerm * 0.045;
    var b =
        albedo.b * k +
        pal.sun.b * ndl * 0.06 +
        pal.skyLight.b * skyTerm * 0.045;
    if (flash > 0) {
      r = lerpD(r, 1.0, flash * 0.85);
      g = lerpD(g, 0.97, flash * 0.85);
      b = lerpD(b, 0.82, flash * 0.85);
    }
    if (repairGlow > 0) {
      r = lerpD(r, 1.0, repairGlow * 0.55);
      g = lerpD(g, 0.92, repairGlow * 0.5);
      b = lerpD(b, 0.68, repairGlow * 0.45);
    }
    return Color.fromARGB(255, _ch(r), _ch(g), _ch(b));
  }

  /// El color de una cara del mobiliario del pueblo: la huerta, el roble de la
  /// parcela, el tablón.
  ///
  /// Estas cosas no son piezas de nadie —nadie se las ganó— así que no tienen
  /// un edificio del que sacar el tono y lo dicen ellas mismas con un tinte.
  /// Pero una hoja es una hoja aunque no sea de nadie: la del roble de la
  /// parcela tiene que dorarse en octubre igual que la del bosque, y la huerta
  /// tiene que quedarse en tierra en enero. Sin esto, en un valle nevado había
  /// setos verde primavera al lado de cada casa.
  ///
  /// La semilla es **la de la mata**, que la pone [asFurniture] cuando archiva
  /// el sólido, y así dos robles vecinos no se doran el mismo día. Salía de la
  /// posición de la cara, que no es lo mismo: cada cara de un mismo seto se
  /// doraba por su cuenta, y lo que en un roble se lee como follaje —dos
  /// metros de hoja con su variedad— en el césped de la plaza se leía como lo
  /// que era, un octógono de ocho ocres distintos y un noveno por arriba.
  Color _plainTone(Facet f, Palette pal) {
    final base = Color(f.tint ?? 0xFF808080);
    if (f.surface != Surface.leaf) return base;
    return leafOfYear(base, f.data, pal.season);
  }

  // ---------------------------------------------------------------- flush

  /// Paints what was collected, in the order it was collected.
  ///
  /// There is no sort here any more and there is not meant to be one: by the
  /// time a face reaches this list its place has already been decided by
  /// geometry rather than guessed from a distance.
  /// Manda las caras de una en una —relleno y costura— o todas juntas.
  ///
  /// Ver [_flushBatched]. Se puede apagar desde aquí porque el cambio es de
  /// los que hay que poder mirar con y sin.
  static bool batched = true;

  /// Cuántos triángulos caben en una tanda. Cuando se llena, se manda y se
  /// empieza otra: así el gasto de memoria no depende del tamaño del pueblo.
  static const int _batch = 16384;
  static final Float32List _verts = Float32List(_batch * 6);
  static final Int32List _tints = Int32List(_batch * 3);
  int _tris = 0;

  void _flush(Canvas canvas, Size size) {
    if (_faceCount == 0) return;
    if (batched) {
      _flushBatched(canvas, size);
      return;
    }
    final paint = Paint()
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;
    // Two neighbouring faces drawn separately with antialiasing leave a
    // hairline of whatever is behind them showing between the two. Cutting the
    // geometry is what makes the order right, and cutting makes more
    // neighbours, so closing the seam matters more here than it ever did:
    // running the same colour round the edge does it.
    final seam = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..strokeJoin = StrokeJoin.round
      ..isAntiAlias = true;
    // Las lámparas van intercaladas, cada una justo detrás de su ventana: las
    // caras se recorren de lejos a cerca, así que todo lo que se pinte después
    // de un halo lo tapa, que es exactamente lo que tiene que pasar. Salen en
    // orden de cara porque se apuntaron durante el mismo recorrido.
    final lampara = Paint()..blendMode = BlendMode.plus;
    var luz = 0;
    for (var k = 0; k < _faceCount; k++) {
      final f = _facePool[k];
      _scratch.reset();
      _scratch.moveTo(f.pts[0], f.pts[1]);
      for (var i = 1; i < f.n; i++) {
        _scratch.lineTo(f.pts[i * 2], f.pts[i * 2 + 1]);
      }
      _scratch.close();
      paint.color = Color(f.color);
      canvas.drawPath(_scratch, paint);
      seam.color = paint.color;
      canvas.drawPath(_scratch, seam);
      while (luz < _lamps.length && _lamps[luz + 4] <= k) {
        _lampAt(canvas, size, lampara, luz);
        luz += _lampStride;
      }
    }
    // Y las que quedaron sin cara: una ventana recortada por el plano cercano
    // no llega a emitirse, y su luz se apuntó igual.
    while (luz < _lamps.length) {
      _lampAt(canvas, size, lampara, luz);
      luz += _lampStride;
    }
  }

  /// **Todas las caras en una sola llamada de dibujo.**
  ///
  /// Cada cara costaba dos: el relleno y un trazo de un píxel alrededor para
  /// cerrar la costura con sus vecinas. A doscientas piezas eso son casi siete
  /// mil llamadas por fotograma, y **dos tercios del tiempo se iban ahí**.
  /// Aquí se convierten en triángulos —una cara convexa es un abanico desde su
  /// primer vértice— y se mandan de una vez con el color en cada vértice.
  ///
  /// **El orden no corre ningún peligro, que es lo primero que hay que
  /// preguntarle a esto.** Los triángulos se rasterizan en el orden de la
  /// lista, uno encima de otro, exactamente igual que las llamadas sueltas: no
  /// hay z-buffer ni reordenamiento, y quien decide el orden sigue siendo el
  /// árbol de planos. Lo único que cambia es cómo se entrega una lista que ya
  /// venía ordenada.
  ///
  /// Y la costura desaparece sin hacer falta: dos triángulos que comparten
  /// vértices exactos no dejan pelo entre ellos. Lo que se pierde es el
  /// suavizado del contorno contra el cielo, que es la única razón por la que
  /// esto se puede apagar y mirar.
  ///
  /// Las lámparas parten la tanda: van con otro modo de fusión y en su sitio
  /// del orden, justo detrás de su ventana.
  void _flushBatched(Canvas canvas, Size size) {
    final paint = Paint();
    final ao = scene.cinematic;
    final lampara = Paint()..blendMode = BlendMode.plus;
    _tris = 0;
    var luz = 0;
    for (var k = 0; k < _faceCount; k++) {
      final f = _facePool[k];
      if (_tris + f.n - 2 > _batch) _sendBatch(canvas, paint);
      for (var i = 1; i < f.n - 1; i++) {
        final at = _tris * 6;
        _verts[at] = f.pts[0];
        _verts[at + 1] = f.pts[1];
        _verts[at + 2] = f.pts[i * 2];
        _verts[at + 3] = f.pts[i * 2 + 1];
        _verts[at + 4] = f.pts[(i + 1) * 2];
        _verts[at + 5] = f.pts[(i + 1) * 2 + 1];
        final c = _tris * 3;
        if (ao && f.wall) {
          _tints[c] = _darken(f.color, _occlusion(f.ys[0]));
          _tints[c + 1] = _darken(f.color, _occlusion(f.ys[i]));
          _tints[c + 2] = _darken(f.color, _occlusion(f.ys[i + 1]));
        } else {
          _tints[c] = f.color;
          _tints[c + 1] = f.color;
          _tints[c + 2] = f.color;
        }
        _tris++;
      }
      while (luz < _lamps.length && _lamps[luz + 4] <= k) {
        _sendBatch(canvas, paint);
        _lampAt(canvas, size, lampara, luz);
        luz += _lampStride;
      }
    }
    _sendBatch(canvas, paint);
    while (luz < _lamps.length) {
      _lampAt(canvas, size, lampara, luz);
      luz += _lampStride;
    }
  }

  void _sendBatch(Canvas canvas, Paint paint) {
    if (_tris == 0) return;
    final v = ui.Vertices.raw(
      ui.VertexMode.triangles,
      Float32List.sublistView(_verts, 0, _tris * 6),
      colors: Int32List.sublistView(_tints, 0, _tris * 3),
    );
    // Sin shader en la brocha, el color de cada vértice pasa tal cual.
    canvas.drawVertices(v, BlendMode.dst, paint);
    v.dispose();
    _tris = 0;
  }

  // ------------------------------------------------------------- extras

  /// A name set straight on the sky with a halo, and a hairline under it to tie
  /// it to the thing it names. No filled pill: that was the last of the heavy
  /// white chrome.
  ///
  /// No recibe el tamaño de la pantalla, y es adrede. Lo recibía, y con él se
  /// apartaba de los bordes y de los botones de la cámara: un nombre cuyo
  /// edificio salía de cuadro se quedaba pegado al canto y se arrastraba con
  /// la cámara ciento veinte píxeles antes de desaparecer de golpe. Es el
  /// mismo fallo que ya habían tenido el cartel del pueblo y el nombre de la
  /// constelación. Ahora está clavado en su edificio como todo lo que se
  /// escribe aquí —ver [WorldTexts]—: si pasa por debajo de un botón, pasa
  /// por debajo, igual que el edificio.
  void _drawLabel(
    Canvas canvas,
    WorldPin pin,
    String name,
    List<Rect> taken, {
    double pop = 1,
  }) {
    // How far a name carries depends on how far back the camera has gone: from
    // across the valley the town should still say what its landmarks are.
    final far = math.max(24.0, scene.camera.distance * 1.15);
    final fade = clampD(1 - (pin.depth - far) / (far * 0.75), 0, 1) * pop;
    if (fade <= 0.02) return;
    final dark = darkSky(scene.palette);
    final glow = pin.write(
      name,
      TextStyle(
        color: (dark ? Colors.white : scene.palette.ink).withValues(
          alpha: 0.88 * fade,
        ),
        fontSize: 9.5,
        letterSpacing: 2.6,
        fontWeight: FontWeight.w600,
        shadows: [
          Shadow(
            color: (dark ? Colors.black : const Color(0xFF3A3426)).withValues(
              alpha: (dark ? 0.6 : 0.34) * fade,
            ),
            blurRadius: 10,
          ),
        ],
      ),
    );
    if (glow == null) return;

    // A town has a lot of names in it. Two of them written across each other
    // are worth less than one of them alone, so a name that would land on one
    // already written simply is not written.
    final box = Rect.fromLTWH(
      glow.box.left - 6,
      glow.box.top - 3,
      glow.box.width + 12,
      glow.box.height + 14,
    );
    for (final other in taken) {
      if (box.overlaps(other)) return;
    }
    taken.add(box);

    glow.paint(canvas);

    // A hairline under it, to tie the name to the thing it names.
    final w = glow.box.width * 0.5;
    canvas.drawLine(
      Offset(pin.x - w / 2, glow.box.bottom + 5),
      Offset(pin.x + w / 2, glow.box.bottom + 5),
      Paint()
        ..strokeWidth = 1
        ..color = (dark ? Colors.white : scene.palette.ink).withValues(
          alpha: 0.30 * fade,
        ),
    );
  }

  // ---------------------------------------------------------- stone marks

  // ------------------------------------------------------------- particles

  /// Cada edificio del pueblo activo metido en una caja.
  ///
  /// Sólo sirve para tapar el humo, que es lo único que se pinta después del
  /// pueblo y está metido dentro de él. Se rehace cuando cambia el pueblo o
  /// cuántas piezas lleva puestas, que es cuando puede haber cambiado una caja;
  /// girar la cámara no lo toca.
  List<_Box>? _boxes;
  TownLayout? _boxesOf;
  int _boxesAt = -1;

  List<_Box> _buildingBoxes() {
    if (scene.active < 0 || scene.active >= scene.towns.length) return const [];
    final e = scene.towns[scene.active];
    final take = math.min(e.placed, e.layout.pieces.length);
    if (_boxes != null && identical(_boxesOf, e.layout) && _boxesAt == take) {
      return _boxes!;
    }
    final por = <int, _Box>{};
    for (var i = 0; i < take; i++) {
      final q = e.layout.pieces[i];
      final caja = por[q.building];
      if (caja == null) {
        por[q.building] = _Box(q.building, q.x0, q.x1, q.z0, q.z1, q.y1)
          ..take(q);
      } else {
        caja.grow(q);
      }
    }
    _boxesOf = e.layout;
    _boxesAt = take;
    return _boxes = por.values.toList();
  }

  /// Si entre el ojo y este punto hay un edificio que no es el suyo.
  ///
  /// El humo se pinta al final, después de que el pueblo entero esté en el
  /// lienzo, porque es lo único que no se puede meter en el orden de caras: no
  /// tiene caras. Sin esto, una columna de humo de la casa de atrás se dibuja
  /// encima de la fachada de la de delante — y eso es exactamente lo que se
  /// veía: una mancha parda subiendo por un muro blanco.
  ///
  /// Se prueba contra la caja de cada edificio y no contra sus piezas: una casa
  /// es prácticamente su caja, y la diferencia —el hueco bajo el alero— cuesta
  /// que una voluta se esconda medio metro antes de lo debido. Lo otro cuesta
  /// recorrer todas las piezas del pueblo por cada partícula.
  bool _hidden(Projector p, V3 at, int owner) {
    final eye = p.eye;
    final dx = at.x - eye.x, dy = at.y - eye.y, dz = at.z - eye.z;
    for (final b in _buildingBoxes()) {
      if (b.building == owner) {
        // La casa de la chimenea no se mira como caja —la chimenea está
        // dentro de ella y la caja lo taparía todo—, sino por sus piezas: las
        // paredes y el tejado a dos aguas. Sin esto el humo de una chimenea
        // del faldón de atrás se veía a través del tejado.
        for (final forma in b.shapes) {
          if (_through(eye, dx, dy, dz, forma)) return true;
        }
        continue;
      }
      var t0 = 0.0, t1 = 1.0;
      var fuera = false;
      for (var eje = 0; eje < 3 && !fuera; eje++) {
        final d = eje == 0 ? dx : (eje == 1 ? dy : dz);
        final o = eje == 0 ? eye.x : (eje == 1 ? eye.y : eye.z);
        final lo = eje == 0 ? b.x0 : (eje == 1 ? 0.0 : b.z0);
        final hi = eje == 0 ? b.x1 : (eje == 1 ? b.y1 : b.z1);
        if (d.abs() < 1e-9) {
          if (o < lo || o > hi) fuera = true;
          continue;
        }
        var a = (lo - o) / d, z = (hi - o) / d;
        if (a > z) {
          final w = a;
          a = z;
          z = w;
        }
        if (a > t0) t0 = a;
        if (z < t1) t1 = z;
        if (t0 > t1) fuera = true;
      }
      // Y el tramo tiene que quedar por delante del ojo. Sin esto, una cámara
      // metida dentro de una caja —que pasa acercándose mucho— sale con el
      // tramo empezando en cero y lo tapa todo.
      if (!fuera && t1 > t0 && t0 > 0.02) return true;
    }
    return false;
  }

  /// Si el tramo del ojo al punto pasa por dentro de [forma]: una figura
  /// convexa dada por planos `a·x + b·y + c·z <= e`.
  static bool _through(
    V3 eye,
    double dx,
    double dy,
    double dz,
    List<(double, double, double, double)> forma,
  ) {
    var t0 = 0.0, t1 = 1.0;
    for (final (a, b, c, e) in forma) {
      final num = e - (a * eye.x + b * eye.y + c * eye.z);
      final den = a * dx + b * dy + c * dz;
      if (den.abs() < 1e-12) {
        if (num < 0) return false;
        continue;
      }
      final t = num / den;
      if (den > 0) {
        if (t < t1) t1 = t;
      } else {
        if (t > t0) t0 = t;
      }
      if (t0 >= t1) return false;
    }
    // Por delante del ojo, y un poco antes del punto: la voluta que acaba de
    // salir roza el tejado y no por eso está detrás de él.
    return t0 > 0.02 && t0 < 0.995;
  }

  void _drawParticles(Canvas canvas, Projector p) {
    final pal = scene.palette;
    final paint = Paint();
    for (final part in scene.effects.live) {
      final pt = p.project(V3(part.x, part.y, part.z));
      if (pt == null) continue;
      if (part.kind == ParticleKind.smoke &&
          _hidden(p, V3(part.x, part.y, part.z), part.owner)) {
        continue;
      }
      final life = (part.life / part.maxLife).clamp(0.0, 1.0);
      final r = part.size * p.focal / pt.depth;
      if (r < 0.3) continue;
      switch (part.kind) {
        case ParticleKind.dust:
          paint
            ..color = Color.lerp(
              pal.stoneWarm,
              pal.haze,
              0.4,
            )!.withValues(alpha: life * 0.42)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
          canvas.drawCircle(Offset(pt.x, pt.y), r * (2.2 - life), paint);
          paint.maskFilter = null;
        case ParticleKind.chip:
          paint.color = pal.stoneCool.withValues(alpha: life);
          canvas.save();
          canvas.translate(pt.x, pt.y);
          canvas.rotate(part.angle);
          canvas.drawRect(
            Rect.fromCenter(center: Offset.zero, width: r * 2, height: r * 1.4),
            paint,
          );
          canvas.restore();
        case ParticleKind.spark:
          paint.color = Color.lerp(
            pal.accent,
            Colors.white,
            0.4,
          )!.withValues(alpha: life);
          canvas.drawCircle(Offset(pt.x, pt.y), r * 1.3, paint);
        case ParticleKind.gold:
          paint.color = const Color(
            0xFFF2C25B,
          ).withValues(alpha: life * life * 0.85);
          canvas.drawCircle(Offset(pt.x, pt.y), r * 0.9, paint);
        case ParticleKind.ember:
          paint.color = Color.lerp(
            const Color(0xFFFF8A3D),
            const Color(0xFFFFD79A),
            life,
          )!.withValues(alpha: life);
          canvas.drawCircle(Offset(pt.x, pt.y), r, paint);
        case ParticleKind.moteRepair:
          paint.color = const Color(0xFFBFE8D0).withValues(alpha: life * 0.8);
          canvas.drawCircle(Offset(pt.x, pt.y), r, paint);
        case ParticleKind.smoke:
          // Thickest just after it leaves the flue, then thinning as it spreads
          // and takes the colour of the air it is drifting through.
          final age = 1 - life;
          final puff = Color.lerp(
            Color.lerp(pal.stoneCool, pal.ink, 0.22)!,
            pal.haze,
            age * 0.8,
          )!;
          paint
            ..color = puff.withValues(alpha: life * life * 0.30)
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, 2 + age * 6);
          canvas.drawCircle(Offset(pt.x, pt.y), r * (1.0 + age * 3.2), paint);
          paint.maskFilter = null;
        case ParticleKind.glint:
          final k = math.sin(life * math.pi);
          paint
            ..color = Color.lerp(
              pal.sun,
              Colors.white,
              0.5,
            )!.withValues(alpha: k * 0.85)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5);
          canvas.drawCircle(Offset(pt.x, pt.y), r * (0.8 + k), paint);
          paint.maskFilter = null;
      }
    }
  }

  @override
  bool shouldRepaint(covariant TownPainter old) => true;
}

/// Un vecino resuelto para este fotograma: quién es, dónde está, lo que mide
/// y lo que ocupa en la pantalla.
class _Walker {
  _Walker(this.who, this.at, this.size, this.pixels, this.depth, this.y0);
  final Townsfolk who;
  final FolkAt at;
  final double size, pixels;

  /// A qué altura tiene los pies.
  ///
  /// Cero en todo el pueblo menos en la plaza, que está levantada un palmo del
  /// prado: quien entra en ella anda por encima del enlosado y no dentro.
  final double y0;

  /// Lo lejos que está del ojo, para que el tope se lleve a los de atrás.
  final double depth;

  /// A media altura, que es por donde se le parte con un plano horizontal.
  double get y => size * 0.5;
}

/// Un edificio metido en una caja, para saber qué humo tapa.
class _Box {
  _Box(this.building, this.x0, this.x1, this.z0, this.z1, this.y1);

  final int building;
  double x0, x1, z0, z1, y1;

  /// Las paredes y los tejados, cada uno como figura convexa: con esto se
  /// tapa el humo de su propia chimenea. Ver [TownPainter._through].
  final List<List<(double, double, double, double)>> shapes = [];

  void grow(TownPiece q) {
    if (q.x0 < x0) x0 = q.x0;
    if (q.x1 > x1) x1 = q.x1;
    if (q.z0 < z0) z0 = q.z0;
    if (q.z1 > z1) z1 = q.z1;
    if (q.y1 > y1) y1 = q.y1;
    take(q);
  }

  void take(TownPiece q) {
    final caja = [
      (-1.0, 0.0, 0.0, -q.x0),
      (1.0, 0.0, 0.0, q.x1),
      (0.0, -1.0, 0.0, -q.y0),
      (0.0, 0.0, -1.0, -q.z0),
      (0.0, 0.0, 1.0, q.z1),
    ];
    switch (q.kind) {
      case PieceKind.floor || PieceKind.plinth:
        shapes.add([...caja, (0.0, 1.0, 0.0, q.y1)]);
      case PieceKind.roof || PieceKind.thatch:
        // A dos aguas: dos planos inclinados que se cortan en la cumbrera.
        final medio = (q.alongX ? q.d : q.w) / 2;
        if (medio <= 0) return;
        final k = (q.y1 - q.y0) / medio;
        final c = q.alongX ? q.cz : q.cx;
        if (q.alongX) {
          shapes.add([
            ...caja,
            (0.0, 1.0, k, q.y1 + k * c),
            (0.0, 1.0, -k, q.y1 - k * c),
          ]);
        } else {
          shapes.add([
            ...caja,
            (k, 1.0, 0.0, q.y1 + k * c),
            (-k, 1.0, 0.0, q.y1 - k * c),
          ]);
        }
      default:
    }
  }
}
