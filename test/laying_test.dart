import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:la_muralla/core/math3.dart';
import 'package:la_muralla/data/character.dart';
import 'package:la_muralla/engine/camera.dart';
import 'package:la_muralla/engine/palette.dart';
import 'package:la_muralla/engine/renderer.dart';
import 'package:la_muralla/engine/scene.dart';
import 'package:la_muralla/engine/solids.dart';
import 'package:la_muralla/engine/town.dart';
import 'package:la_muralla/fx/effects.dart';

// Lo que se veía: al poner una chimenea, el rectángulo entero a través del
// tejado mientras caía y durante el segundo largo que tarda en asentarse; y
// al terminar, un salto, con el faldón tapándole de golpe la mitad de abajo.
//
// La pieza que se mueve no puede estar archivada en el árbol de su edificio,
// así que se pintaba aparte, después de él — o sea encima de todo él. Ahora
// baja por los mismos árboles que lo demás, cortada en cada plano que cruza.
//
// `depth_test` mira eso en la lista de caras, que es donde se decide. Esto
// mira lo que queda en la pantalla, con el pintor de verdad: que el pintor
// reparta la pieza por donde dice esa lista no lo puede saber nadie más.

const int _w = 480, _h = 480;

Future<ByteData> _frame(
  TownLayout layout,
  int placed,
  OrbitCamera cam,
  PlacementFx? fx,
) async {
  final scene = TownScene(
    placed: placed,
    palette: Palette.forMoment(13, 1.0),
    camera: cam,
    integrity: 1,
    time: 0,
    hourOfDay: 13,
    effects: EffectSystem(),
    labelledBricks: const {},
    budget: 60000,
    // Ni gente ni nombres: lo que se compara son dos fotogramas del mismo
    // sitio, y un vecino que pasa por delante no es la chimenea.
    folk: false,
    labels: false,
    fx: fx,
    towns: [
      TownEntry(
        layout: layout,
        name: 'Prueba',
        symbol: 'libro',
        integrity: 1,
        placed: placed,
      ),
    ],
    active: 0,
  );
  final rec = ui.PictureRecorder();
  TownPainter(
    scene,
    TouchMap(),
  ).paint(Canvas(rec), const Size(_w * 1.0, _h * 1.0));
  final img = await rec.endRecording().toImage(_w, _h);
  final data = await img.toByteData();
  img.dispose();
  return data!;
}

/// Cuántos píxeles de [where] cambian de un fotograma a otro.
int _differ(ByteData a, ByteData b, Rect where, {int by = 24}) {
  final x0 = math.max(0, where.left.floor());
  final x1 = math.min(_w, where.right.ceil());
  final y0 = math.max(0, where.top.floor());
  final y1 = math.min(_h, where.bottom.ceil());
  var n = 0;
  for (var y = y0; y < y1; y++) {
    for (var x = x0; x < x1; x++) {
      final i = (y * _w + x) * 4;
      for (var c = 0; c < 3; c++) {
        if ((a.getUint8(i + c) - b.getUint8(i + c)).abs() > by) {
          n++;
          break;
        }
      }
    }
  }
  return n;
}

/// La silueta que tendría una pieza si nada la tapase: el casco convexo de
/// todos sus vértices, ya en la pantalla. Devuelve la caja y la superficie.
(Rect, double) _outline(
  Projector p,
  TownLayout layout,
  int k, {
  double lift = 0,
}) {
  final pts = <Offset>[];
  for (final s in solidsOf(
    layout.pieces[k],
    place: layout.character,
    lift: lift,
  )) {
    for (final f in s.faces) {
      for (final v in f.v) {
        final q = p.project(v);
        if (q != null) pts.add(Offset(q.x, q.y));
      }
    }
  }
  pts.sort(
    (a, b) => a.dx != b.dx ? a.dx.compareTo(b.dx) : a.dy.compareTo(b.dy),
  );
  double turn(Offset o, Offset a, Offset b) =>
      (a.dx - o.dx) * (b.dy - o.dy) - (a.dy - o.dy) * (b.dx - o.dx);
  final hull = <Offset>[];
  for (final half in [pts, pts.reversed.toList()]) {
    final from = hull.length;
    for (final q in half) {
      while (hull.length >= from + 2 &&
          turn(hull[hull.length - 2], hull.last, q) <= 0) {
        hull.removeLast();
      }
      hull.add(q);
    }
    hull.removeLast();
  }
  var twice = 0.0;
  var box = Rect.fromPoints(hull.first, hull.first);
  for (var i = 0; i < hull.length; i++) {
    final a = hull[i], b = hull[(i + 1) % hull.length];
    twice += a.dx * b.dy - b.dx * a.dy;
    box = box.expandToInclude(Rect.fromPoints(a, b));
  }
  return (box, twice.abs() / 2);
}

/// Una chimenea, el pueblo en el que acaba de caer, el mismo pueblo un
/// momento antes, y una cámara al otro lado del caballete: baja, para que el
/// faldón de delante le tape el pie.
typedef _Case = (int k, TownLayout con, TownLayout sin, OrbitCamera cam);

List<_Case> _chimneys() {
  final place = TownCharacter.all.first;
  final big = TownLayout(400, place, seed: 21);
  final out = <_Case>[];
  for (final q in big.pieces) {
    if (q.kind != PieceKind.chimney) continue;
    TownPiece? roof;
    for (final r in big.pieces) {
      if (r.index >= q.index) break;
      if (r.building != q.building) continue;
      if (r.kind == PieceKind.roof || r.kind == PieceKind.thatch) roof = r;
    }
    if (roof == null) continue;
    // A un lado del caballete, que si está encima no hay faldón que la tape.
    final off = roof.alongX ? q.cz - roof.cz : q.cx - roof.cx;
    if (off.abs() < 0.15) continue;
    final yaw = roof.alongX
        ? (off > 0 ? math.pi : 0.0)
        : (off > 0 ? -math.pi / 2 : math.pi / 2);
    final cam = OrbitCamera()
      ..yaw = yaw + 0.35
      ..pitch = 0.16
      ..distance = 7.5
      ..travel = q.cx
      ..focusZ = q.cz
      ..focusY = q.y1 - 0.4;
    final k = q.index;
    out.add((
      k,
      TownLayout(k + 1, place, seed: 21),
      // Con una pieza menos, y no el mismo con una sin poner: así no sale el
      // contorno de «la que viene», que es otra cosa pintada en ese sitio.
      TownLayout(k, place, seed: 21),
      cam,
    ));
    if (out.length == 3) break;
  }
  return out;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('una chimenea recién puesta ya está detrás de su tejado', () async {
    final cases = _chimneys();
    expect(cases, hasLength(3), reason: 'no hay chimeneas que mirar');
    var tapadas = 0;
    for (final (k, con, sin, cam) in cases) {
      expect(con.pieces[k].kind, PieceKind.chimney);
      final p = cam.projector(_w * 1.0, _h * 1.0, 0);
      final (box, whole) = _outline(p, con, k);
      final around = box.inflate(8);

      // Casi al final de asentarse: el rebote, el aplastado y el destello ya
      // se apagaron, así que lo único que puede distinguirla de la que lleva
      // ahí un año es el orden en que se pintó.
      final recien = PlacementFx(k)
        ..t = 1
        ..sinceImpact = 0.9;
      expect(recien.done, isFalse, reason: 'tiene que seguir colocándose');
      final nueva = await _frame(con, k + 1, cam, recien);
      final quieta = await _frame(con, k + 1, cam, null);
      final antes = await _frame(sin, k, cam, null);

      // Que la prueba mire algo: la chimenea se ve, y el tejado le tapa un
      // buen trozo. Si no tapase nada, pintarla encima daría lo mismo.
      final seVe = _differ(quieta, antes, around, by: 12);
      if (seVe > whole * 0.10 && seVe < whole * 0.75) tapadas++;

      // Lo que sí puede cambiar es una raya de un píxel en alguna arista:
      // cada cara se pinta con un filo de su color para cerrar la rendija con
      // la de al lado, y en la arista que comparten gana la que se pinta
      // después. Recién puesta y archivada salen en dos órdenes distintos y
      // los dos son buenos, así que el filo puede ser de la otra. Eso es un
      // tres por ciento de la silueta; pintarla encima del tejado era de un
      // tercio para arriba.
      final distinto = _differ(nueva, quieta, around);
      expect(
        distinto,
        lessThan(whole * 0.10),
        reason:
            'chimenea #$k: recién puesta y asentada se distinguen en '
            '$distinto px, y entera mide ${whole.round()} px (asentada se '
            'le ven $seVe): se está pintando por delante del tejado',
      );
    }
    expect(
      tapadas,
      greaterThanOrEqualTo(2),
      reason: 'desde aquí el tejado no tapa a casi ninguna: no se midió nada',
    );
  });

  test('y mientras cae está arriba, no en su sitio', () async {
    // Lo otro que el pintor tiene que seguir haciendo bien: llevarla por el
    // aire. Si la altura no llegase a las caras que reparte, la pieza estaría
    // quieta en su sitio todo el tiempo, y bien ordenada.
    for (final (k, con, _, cam) in _chimneys()) {
      final cae = PlacementFx(k)..t = 0.86;
      final p = cam.projector(_w * 1.0, _h * 1.0, 0);
      final (alto, whole) = _outline(p, con, k, lift: cae.yOffset);
      final (suelo, _) = _outline(p, con, k);
      expect(
        alto.bottom,
        lessThan(suelo.top),
        reason: 'a esa altura tiene que estar despegada del todo',
      );
      expect(alto.top, greaterThan(0), reason: 'se sale del cuadro');

      final enElAire = await _frame(con, k + 1, cam, cae);
      final quieta = await _frame(con, k + 1, cam, null);
      // No entera: a esa altura todavía puede tener delante el alero de la
      // casa de al lado, y entonces le toca quedar detrás — que es de lo que
      // va todo esto.
      final arriba = _differ(enElAire, quieta, alto, by: 12);
      expect(
        arriba,
        greaterThan(whole * 0.3),
        reason:
            'chimenea #$k: donde tendría que estar cayendo sólo cambian '
            '$arriba px de ${whole.round()}',
      );
    }
  });
}
