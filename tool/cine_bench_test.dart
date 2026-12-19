// El banco de medida de la calidad máxima.
//
// Tres cosas, cada una con su nombre:
//
//  - `huella`: un número por escena, hecho de todos sus píxeles —144
//    escenas: tres tamaños de valle, cuatro horas, tres ángulos, cerca y
//    lejos, con calidad máxima y sin ella—. Es la prueba de que un cambio
//    para ir más rápido **no cambia lo que se ve**: se guarda antes, se
//    guarda después, y los dos archivos tienen que ser iguales.
//
//        flutter test tool/cine_bench_test.dart --plain-name huella \
//            --dart-define=SALIDA=/ruta/huella.txt
//
//  - `tabla`: lo que tarda en armarse un fotograma en cada caso. En una
//    máquina compartida baila mucho; para comparar dos versiones de verdad
//    está `tool/cine_web_bench.dart`, que además mide donde importa.
//
//  - `perfil`: en qué se va ese tiempo, función por función.
//
//        flutter test --enable-vmservice tool/cine_bench_test.dart \
//            --plain-name perfil --dart-define=CASO=600,1,14.0
import 'dart:developer' as dev;
import 'dart:io';
import 'dart:isolate' as di;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towny/data/character.dart';
import 'package:towny/engine/camera.dart';
import 'package:towny/engine/palette.dart';
import 'package:towny/engine/renderer.dart';
import 'package:towny/engine/scene.dart';
import 'package:towny/engine/town.dart';
import 'package:towny/fx/effects.dart';
import 'package:towny/model/habit.dart';
import 'package:vm_service/vm_service.dart';
import 'package:vm_service/vm_service_io.dart';

const _size = Size(390, 844);

final Map<(int, int), List<TownEntry>> _pueblos = {};

TownScene escena(
  int piezas, {
  int pueblos = 1,
  double hora = 14,
  double yaw = 0.6,
  double cerca = 1.9,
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
    ..pitch = 0.46
    ..distance = (home.radius * cerca).clamp(9.0, 60.0)
    ..travel = home.cx
    ..focusZ = home.cz
    ..focusY = 1.4;
  cam.wallLength = home.radius * 2;
  return TownScene(
    placed: piezas,
    palette: Palette.forMoment(hora),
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

double cronometra(TownScene Function(double t) hacer, {int vueltas = 60}) {
  final hits = TouchMap();
  for (var i = 0; i < 25; i++) {
    final rec0 = ui.PictureRecorder();
    TownPainter(hacer(3.0 + i / 30), hits).paint(Canvas(rec0), _size);
    rec0.endRecording().dispose();
  }
  final reloj = Stopwatch()..start();
  for (var i = 0; i < vueltas; i++) {
    final rec = ui.PictureRecorder();
    TownPainter(hacer(3.1 + i / 30), hits).paint(Canvas(rec), _size);
    rec.endRecording().dispose();
  }
  reloj.stop();
  return reloj.elapsedMicroseconds / vueltas / 1000.0;
}

/// Lo que tarda cada fotograma, uno por uno: (el décimo más rápido, el del
/// medio). En una máquina compartida la media baila con lo que hagan los
/// demás; el décimo más rápido es lo que cuesta de verdad.
(double, double) reparto(
  TownScene Function(double t) hacer, {
  int vueltas = 240,
}) {
  final hits = TouchMap();
  for (var i = 0; i < 30; i++) {
    final rec0 = ui.PictureRecorder();
    TownPainter(hacer(3.0 + i / 30), hits).paint(Canvas(rec0), _size);
    rec0.endRecording().dispose();
  }
  final ms = <double>[];
  final reloj = Stopwatch();
  for (var i = 0; i < vueltas; i++) {
    // Los mismos instantes siempre, en vueltas: el mismo trabajo cada vez.
    final t = 3.1 + (i % 60) / 30;
    reloj
      ..reset()
      ..start();
    final rec = ui.PictureRecorder();
    TownPainter(hacer(t), hits).paint(Canvas(rec), _size);
    rec.endRecording().dispose();
    reloj.stop();
    ms.add(reloj.elapsedMicroseconds / 1000.0);
  }
  ms.sort();
  return (ms[ms.length ~/ 10], ms[ms.length ~/ 2]);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // La huella de lo que se ve: un número por escena, hecho de todos sus
  // píxeles. Si un cambio no toca la imagen, no cambia ninguno.
  test('huella', () async {
    final binding = TestWidgetsFlutterBinding.instance;
    const salida = String.fromEnvironment('SALIDA', defaultValue: '');
    final lineas = <String>[];
    await binding.runAsync(() async {
      for (final (n, p) in [(200, 1), (600, 1), (300, 4)]) {
        for (final h in [9.0, 14.0, 19.3, 22.5]) {
          for (final yaw in [0.6, 2.4, 4.4]) {
            for (final cine in [true, false]) {
              for (final (t, cerca) in [(3.0, 1.9), (47.0, 0.8)]) {
                final rec = ui.PictureRecorder();
                TownPainter(
                  escena(
                    n,
                    pueblos: p,
                    hora: h,
                    yaw: yaw,
                    cine: cine,
                    time: t,
                    cerca: cerca,
                  ),
                  TouchMap(),
                ).paint(Canvas(rec), _size);
                final pic = rec.endRecording();
                final img = await pic.toImage(390, 844);
                final data = (await img.toByteData(
                  format: ui.ImageByteFormat.rawRgba,
                ))!;
                final b = data.buffer.asUint8List();
                var a = 0x811c9dc5, c = 0x1234567;
                for (var i = 0; i < b.length; i++) {
                  a = ((a ^ b[i]) * 0x01000193) & 0xFFFFFFFF;
                  c = ((c * 31) + b[i] + (i & 0xFF)) & 0xFFFFFFFF;
                }
                img.dispose();
                pic.dispose();
                lineas.add(
                  '$n,$p,$h,$yaw,$cine,$t,$cerca ${a.toRadixString(16)}${c.toRadixString(16)}',
                );
              }
            }
          }
        }
      }
    });
    if (salida.isNotEmpty)
      File(salida).writeAsStringSync('${lineas.join('\n')}\n');
    print('huellas: ${lineas.length}');
  }, timeout: const Timeout(Duration(minutes: 15)));

  test('tabla', () {
    final casos = [
      (200, 1, 14.0),
      (600, 1, 14.0),
      (600, 1, 19.3),
      (600, 1, 22.5),
      (300, 4, 14.0),
      (300, 4, 22.5),
      (1500, 1, 14.0),
    ];
    for (final (n, p, h) in casos) {
      final r = <(double, double)>[];
      for (final cine in [false, true]) {
        r.add(
          reparto((t) => escena(n, pueblos: p, hora: h, time: t, cine: cine)),
        );
      }
      String f((double, double) x) =>
          '${x.$1.toStringAsFixed(1)} (medio ${x.$2.toStringAsFixed(1)})';
      print('TABLA $n piezas x$p ${h}h  normal ${f(r[0])}  maxima ${f(r[1])}');
    }
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('perfil', () async {
    const caso = String.fromEnvironment('CASO', defaultValue: '600,1,14.0');
    final partes = caso.split(',');
    final n = int.parse(partes[0]), p = int.parse(partes[1]);
    final h = double.parse(partes[2]);
    final binding = TestWidgetsFlutterBinding.instance;
    await binding.runAsync(() async {
      var info = await dev.Service.getInfo();
      if (info.serverUri == null) {
        info = await dev.Service.controlWebServer(enable: true);
      }
      final uri = info.serverUri!;
      final ws = uri.replace(scheme: 'ws', path: '${uri.path}ws');
      final vm = await vmServiceConnectUri(ws.toString());
      final iso = dev.Service.getIsolateId(di.Isolate.current)!;
      cronometra((t) => escena(n, pueblos: p, hora: h, time: t), vueltas: 40);
      final t0 = (await vm.getVMTimelineMicros()).timestamp!;
      final ms = cronometra(
        (t) => escena(n, pueblos: p, hora: h, time: t),
        vueltas: 400,
      );
      final t1 = (await vm.getVMTimelineMicros()).timestamp!;
      final cpu = await vm.getCpuSamples(iso, t0, t1 - t0);
      final fs = cpu.functions!;
      final total = cpu.sampleCount!;
      String nombre(ProfileFunction f) {
        final fn = f.function;
        if (fn is FuncRef) {
          final o = fn.owner;
          final due = o is ClassRef ? '${o.name}.' : '';
          return '$due${fn.name}';
        }
        if (fn is NativeFunction) return '[nativo] ${fn.name}';
        return '$fn';
      }

      print(
        '\n== $n piezas, $p pueblo(s), ${h}h: ${ms.toStringAsFixed(2)} ms/fotograma, $total muestras',
      );
      final ex = [...fs]
        ..sort((a, b) => b.exclusiveTicks!.compareTo(a.exclusiveTicks!));
      print('-- propio');
      for (final f in ex.take(60)) {
        print(
          '  ${(100 * f.exclusiveTicks! / total).toStringAsFixed(1).padLeft(5)}%  ${nombre(f)}',
        );
      }
      final inc = [...fs]
        ..sort((a, b) => b.inclusiveTicks!.compareTo(a.inclusiveTicks!));
      print('-- con lo que llama');
      for (final f in inc.skip(19).take(150)) {
        print(
          '  ${(100 * f.inclusiveTicks! / total).toStringAsFixed(1).padLeft(5)}%  ${nombre(f)}',
        );
      }
      await vm.dispose();
    });
  }, timeout: const Timeout(Duration(minutes: 15)));
}
