// El banco de medida de la calidad máxima, **en el navegador**.
//
// Lo que se mide es lo que tarda en armarse un fotograma —recorrer el
// pueblo, ordenar, sombrear, proyectar y dejarlo todo anotado para la
// tarjeta gráfica— compilado igual que la web que se publica. La máquina de
// pruebas de Dart no sirve para esto: lo que allí es barato aquí puede no
// serlo, y al revés.
//
//   flutter build web --profile -O 4 --no-web-resources-cdn \
//       -t tool/cine_web_bench.dart -o <carpeta>
//
// y abrir `index.html?caso=600,1,14.0,1&vueltas=240` desde un servidor
// local. Los resultados salen por la consola, en líneas que empiezan por
// `TABLA`; la última línea es `FIN`.
//
// Con `?espera=1` no corre nada solo: deja en la ventana la función
// `cineCorre(caso, desde, vueltas)`, que pinta esos fotogramas y devuelve
// lo que tardó cada uno. Es para comparar dos versiones **intercaladas**
// —un rato una, un rato la otra, en el mismo navegador—, que es la única
// forma de que el ruido de la máquina les toque igual a las dos.
import 'dart:js_interop';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:towny/data/character.dart';
import 'package:towny/engine/camera.dart';
import 'package:towny/engine/palette.dart';
import 'package:towny/engine/renderer.dart';
import 'package:towny/engine/scene.dart';
import 'package:towny/engine/season.dart';
import 'package:towny/engine/town.dart';
import 'package:towny/fx/effects.dart';
import 'package:towny/model/habit.dart';

const _size = Size(390, 844);

final Map<(int, int), List<TownEntry>> _pueblos = {};

TownScene escena(
  int piezas, {
  int pueblos = 1,
  double hora = 14,
  double yaw = 0.6,
  double pitch = 0.46,
  double cerca = 1.9,
  double estacion = 0.5,
  bool cine = true,
  double time = 3.0,
  int budget = 18000,
}) {
  final towns = _pueblos[(piezas, pueblos)] ??= [
    for (var k = 0; k < pueblos; k++)
      () {
        final (cx, cz) = Habit.centreOf(k);
        final l = TownLayout(
          piezas,
          TownCharacter.forSlot(k),
          cx: cx,
          cz: cz,
          seed: 7 + k,
        );
        return TownEntry(
          layout: l,
          name: 'Pueblo $k',
          symbol: 'book',
          placed: piezas,
        );
      }(),
  ];
  final home = towns.first.layout;
  final cam = OrbitCamera()
    ..yaw = yaw
    ..pitch = pitch
    ..distance = (home.radius * cerca).clamp(9.0, 60.0)
    ..travel = home.cx
    ..focusZ = home.cz
    ..focusY = 1.4;
  cam.wallLength = home.radius * 2;
  return TownScene(
    placed: piezas,
    palette: Palette.forMoment(hora, season: Season(estacion)),
    camera: cam,
    time: time,
    hourOfDay: hora,
    effects: EffectSystem(),
    towns: towns,
    active: 0,
    budget: budget,
    cinematic: cine,
  );
}

void _pinta(TownScene s, TouchMap hits) {
  final rec = ui.PictureRecorder();
  TownPainter(s, hits).paint(Canvas(rec), _size);
  rec.endRecording().dispose();
}

/// Lo que tarda cada fotograma, uno por uno: (el décimo más rápido, el del
/// medio). La cámara gira despacio, como cuando alguien la mueve con el
/// dedo, y los instantes son siempre los mismos.
Future<(double, double)> reparto(
  int n,
  int p,
  double h,
  bool cine, {
  int vueltas = 240,
}) async {
  final hits = TouchMap();
  TownScene hacer(int i) => escena(
    n,
    pueblos: p,
    hora: h,
    cine: cine,
    time: 3.1 + (i % 60) / 30,
    yaw: 0.6 + (i % 120) * 0.004,
  );
  for (var i = 0; i < 40; i++) {
    _pinta(hacer(i), hits);
  }
  await Future<void>.delayed(Duration.zero);
  final ms = <double>[];
  final reloj = Stopwatch();
  for (var i = 0; i < vueltas; i++) {
    final s = hacer(i);
    reloj
      ..reset()
      ..start();
    _pinta(s, hits);
    reloj.stop();
    ms.add(reloj.elapsedMicroseconds / 1000.0);
    if (i % 40 == 39) await Future<void>.delayed(Duration.zero);
  }
  ms.sort();
  return (ms[ms.length ~/ 10], ms[ms.length ~/ 2]);
}

@JS('cineCorre')
external set _cineCorre(JSFunction f);

@JS('cineListo')
external set _cineListo(JSBoolean b);

final _toques = TouchMap();

/// Pinta [vueltas] fotogramas del [caso] —`piezas,pueblos,hora,calidad`—
/// empezando en el número [desde], y devuelve los milisegundos de cada uno.
JSArray<JSNumber> _corre(JSString caso, JSNumber desde, JSNumber vueltas) {
  final partes = caso.toDart.split(',');
  final n = int.parse(partes[0]), p = int.parse(partes[1]);
  final h = double.parse(partes[2]);
  final cine = partes.length < 4 || partes[3] == '1';
  // Y dos datos más, para mirar otra cosa que lo de siempre: cuánto más
  // girada va la cámara y cuánto inclinada. Con `-2.78,0.2` a las 7.25
  // queda mirando al sol, que es cuando hay rayos.
  final giro = partes.length > 4 ? double.parse(partes[4]) : 0.0;
  final pitch = partes.length > 5 ? double.parse(partes[5]) : 0.46;
  final d = desde.toDartInt, m = vueltas.toDartInt;
  final ms = <JSNumber>[];
  final reloj = Stopwatch();
  for (var i = d; i < d + m; i++) {
    final s = escena(
      n,
      pueblos: p,
      hora: h,
      cine: cine,
      time: 3.1 + (i % 60) / 30,
      yaw: 0.6 + (i % 120) * 0.004 + giro,
      pitch: pitch,
    );
    reloj
      ..reset()
      ..start();
    _pinta(s, _toques);
    reloj.stop();
    ms.add((reloj.elapsedMicroseconds / 1000.0).toJS);
  }
  return ms.toJS;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Future<void>.delayed(const Duration(milliseconds: 300));
  final q = Uri.base.queryParameters;
  if (q['espera'] != null) {
    _cineCorre = _corre.toJS;
    _cineListo = true.toJS;
    return;
  }
  final vueltas = int.tryParse(q['vueltas'] ?? '') ?? 240;
  final casos = q['caso'] != null
      ? [q['caso']!]
      : [
          '200,1,14.0',
          '600,1,14.0',
          '600,1,19.3',
          '600,1,22.5',
          '300,4,14.0',
          '300,4,22.5',
          '1500,1,14.0',
        ];
  String f((double, double) x) =>
      '${x.$1.toStringAsFixed(1)} (medio ${x.$2.toStringAsFixed(1)})';
  for (final caso in casos) {
    final partes = caso.split(',');
    final n = int.parse(partes[0]), p = int.parse(partes[1]);
    final h = double.parse(partes[2]);
    // Con un cuarto dato, sólo esa calidad: 1 la máxima, 0 la normal.
    final solo = partes.length > 3 ? partes[3] == '1' : null;
    final normal = solo == true
        ? null
        : await reparto(n, p, h, false, vueltas: vueltas);
    final maxima = solo == false
        ? null
        : await reparto(n, p, h, true, vueltas: vueltas);
    // ignore: avoid_print
    print(
      'TABLA $n piezas x$p ${h}h'
      '${normal == null ? '' : '  normal ${f(normal)}'}'
      '${maxima == null ? '' : '  maxima ${f(maxima)}'}',
    );
  }
  // ignore: avoid_print
  print('FIN');
}
