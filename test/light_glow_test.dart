import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:towny/data/character.dart';
import 'package:towny/engine/camera.dart';
import 'package:towny/engine/cinema.dart';
import 'package:towny/engine/palette.dart';
import 'package:towny/engine/render_debug.dart';
import 'package:towny/engine/renderer.dart';
import 'package:towny/engine/scene.dart';
import 'package:towny/engine/town.dart';
import 'package:towny/fx/effects.dart';
import 'package:towny/model/appearance.dart';
import 'package:towny/model/store.dart';
import 'package:towny/ui/town_canvas.dart';
import 'package:towny/ui/town_view.dart';

// El resplandor liviano: el de la calidad máxima sacado de lo que ya está
// pintado, en vez de pintar el pueblo dos veces más. Tiene que verse como
// el de siempre; estas pruebas miden cuánto se le parece.

const int _w = 480, _h = 360;

final TownLayout _pueblo = TownLayout(60, TownCharacter.all.first, seed: 21);

TownScene _escena(double hora, {required bool cine}) {
  final l = _pueblo;
  return TownScene(
    placed: 60,
    palette: Palette.forMoment(hora),
    camera: OrbitCamera()
      ..yaw = 0.6
      ..pitch = 0.46
      ..focusY = 1.4
      ..distance = l.radius * 1.9
      ..wallLength = l.radius * 2,
    time: 3.1,
    hourOfDay: hora,
    effects: EffectSystem(),
    budget: 60000,
    towns: [TownEntry(layout: l, name: 'Leer', symbol: 'book', placed: 60)],
    active: 0,
    cinematic: cine,
  );
}

Widget _clasico(TownScene s) =>
    CustomPaint(painter: TownPainter(s, TouchMap()), size: Size.infinite);

Widget _liviano(TownScene s) => TownCanvas(painter: TownPainter(s, TouchMap()));

/// Lo que se ve de [lienzo], punto por punto.
Future<Uint8List> _foto(WidgetTester tester, Widget lienzo) async {
  final llave = GlobalKey();
  await tester.pumpWidget(
    Center(
      child: RepaintBoundary(
        key: llave,
        child: SizedBox(width: _w * 1.0, height: _h * 1.0, child: lienzo),
      ),
    ),
  );
  final caja = tester.renderObject<RenderRepaintBoundary>(find.byKey(llave));
  late Uint8List px;
  await tester.runAsync(() async {
    final img = await caja.toImage();
    expect((img.width, img.height), (_w, _h));
    final raw = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();
    px = raw!.buffer.asUint8List();
  });
  return px;
}

/// La luz que [a] tiene de más sobre [b], sumada en todo el cuadro, y lo
/// que se diferencian de media por punto y color.
(double luz, double media) _contra(Uint8List a, Uint8List b) {
  var luz = 0.0, dif = 0.0;
  for (var i = 0; i < a.length; i += 4) {
    for (var c = 0; c < 3; c++) {
      final d = a[i + c] - b[i + c];
      luz += d;
      dif += d.abs();
    }
  }
  return (luz, dif / (a.length ~/ 4 * 3));
}

void main() {
  final dbg = RenderDebug.instance;
  tearDown(
    () => dbg.set((d) {
      d.bloom = d.grade = true;
      d.lightGlow = false;
    }),
  );

  test('descontar el color y corregirlo deja la luz como estaba', () {
    for (final hora in [3.0, 7.2, 12.0, 14.0, 18.6, 19.5, 22.5]) {
      final g = Cinema.grade(Palette.forMoment(hora));
      final ida = Cinema.mul(g, Cinema.undone(g));
      for (var f = 0; f < 3; f++) {
        for (var c = 0; c < 3; c++) {
          expect(
            ida[f * 5 + c],
            closeTo(f == c ? 1 : 0, 1e-9),
            reason: 'a las $hora, fila $f columna $c',
          );
        }
      }
      // Y no le suma nada por su cuenta, ni toca la transparencia.
      final u = Cinema.undone(g);
      expect([u[4], u[9], u[14]], [0, 0, 0]);
      expect(u.sublist(15), [0, 0, 0, 1, 0]);
    }
  });

  testWidgets('sin calidad máxima pinta lo mismo que el lienzo de siempre', (
    tester,
  ) async {
    final s = _escena(22.5, cine: false);
    final a = await _foto(tester, _clasico(s));
    final b = await _foto(tester, _liviano(s));
    expect(b, a);
    expect(tester.layers.whereType<BackdropFilterLayer>(), isEmpty);
  });

  for (final hora in [22.5, 14.0]) {
    testWidgets('a las $hora se parece al resplandor de siempre', (
      tester,
    ) async {
      final s = _escena(hora, cine: true);
      final clasico = await _foto(tester, _clasico(s));
      final liviano = await _foto(tester, _liviano(s));
      // Dos capas de las que filtran lo que tienen detrás, una dentro de
      // la otra.
      final capas = tester.layers.whereType<BackdropFilterLayer>().toList();
      expect(capas, hasLength(2));
      expect(capas[1].parent, same(capas[0]));

      dbg.set((d) => d.bloom = false);
      final sin = await _foto(tester, _clasico(s));
      final sinLiviano = await _foto(tester, _liviano(s));
      expect(tester.layers.whereType<BackdropFilterLayer>(), isEmpty);

      // Sin resplandor, los dos lienzos pintan lo mismo: la capa del color
      // es la misma puesta de otra forma.
      final (_, base) = _contra(sinLiviano, sin);
      expect(base, lessThan(0.02), reason: 'sin resplandor difieren $base');

      final (luzClasico, quita) = _contra(clasico, sin);
      final (luzLiviano, _) = _contra(liviano, sin);
      final (_, difiere) = _contra(liviano, clasico);
      // ignore: avoid_print
      print(
        'a las $hora: luz clasico $luzClasico liviano $luzLiviano '
        '(${(luzLiviano / luzClasico).toStringAsFixed(3)}); '
        'liviano-clasico $difiere, sin-clasico $quita',
      );
      // Que haya resplandor que comparar.
      expect(luzClasico, greaterThan(20000));
      // La misma luz, con un margen: ni se apaga ni quema.
      expect(luzLiviano / luzClasico, inInclusiveRange(0.8, 1.2));
      // Y puesta en el mismo sitio: se parece al de siempre mucho más que
      // no tener resplandor.
      expect(difiere, lessThan(quita * 0.5));
    });
  }
  testWidgets('el pueblo de verdad lo usa sólo con el interruptor encendido, '
      'y se sigue pudiendo tocar', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await Appearance.instance.setSoundOff(true);
    await Appearance.instance.setMusicOff(true);
    await Appearance.instance.setCinematic(true);
    final store = Store();
    await store.load();
    store.justFounded = false;
    final mando = TownViewController();
    var tocado = 0;
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TownView(
            store: store,
            controller: mando,
            onTownLandmark: (_, _) {},
            onPlaced: (_) {},
            onStoneTapped: (_) => tocado++,
            onNothingTapped: () => tocado++,
            onCameraMoved: () {},
            onFlewOut: () {},
            onSkyTapped: (_) => tocado++,
            onTownTapped: (_) => tocado++,
            onBoardTapped: (_) => tocado++,
            onWhisper: (_, {duration = Duration.zero}) {},
            onPaletteChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(TownCanvas), findsNothing);

    dbg.set((d) => d.lightGlow = true);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.byType(TownCanvas), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Ocupa lo mismo que ocupaba el lienzo de siempre: la pantalla entera.
    expect(tester.getSize(find.byType(TownCanvas)), const Size(390, 844));

    // Un toque llega: el lienzo nuevo no deja pasar los dedos de largo.
    final g = await tester.startGesture(const Offset(195, 500));
    await tester.pump(const Duration(milliseconds: 90));
    await g.up();
    await tester.pump(const Duration(milliseconds: 350));
    expect(tocado, greaterThan(0));

    dbg.set((d) => d.lightGlow = false);
    await tester.pump(const Duration(milliseconds: 40));
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.byType(TownCanvas), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
