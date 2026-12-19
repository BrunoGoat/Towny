// Una obra sola, fotografiada como en el expositor, para revisarla.
//
//   flutter test tool/obra_shot_test.dart \
//     --dart-define=OBRAS=gallinero,potro --dart-define=OUT=/tmp/obras.png
//
// Una fila por obra y cuatro columnas: de frente, de tres cuartos por cada
// lado y desde atrás. `ZOOM=60` acerca la cámara (100 es la del expositor). `REGION=0..7` elige la comarca (0 es la Ribera, el
// pueblo de referencia) y `REGIONES=1` pone en cada columna una comarca
// distinta, todas de tres cuartos, para ver que la obra aguanta el estirón.
// `PASOS=1` muestra una sola obra subiendo pieza a pieza: una columna por
// pieza, en el orden en que se ponen.
import 'dart:io';
import 'dart:math' as math;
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('obras', () async {
    const out = String.fromEnvironment('OUT', defaultValue: '/tmp/obras.png');
    const ids = String.fromEnvironment('OBRAS', defaultValue: 'gallinero');
    const region = int.fromEnvironment('REGION', defaultValue: 0);
    const regiones = bool.fromEnvironment('REGIONES');
    const pasos = bool.fromEnvironment('PASOS');
    const w = pasos ? 300.0 : 520.0, h = pasos ? 300.0 : 440.0;
    // `DIST=9` pone la cámara a la misma distancia para todas, para comparar
    // tamaños entre obras.
    const dist = int.fromEnvironment('DIST');
    const yaws = [0.0, 0.62, -0.62, 2.6];
    final obras = ids.split(',');
    final cols = pasos
        ? TownPlan.landmarkOf(obras.first.trim())!.cost
        : regiones
        ? TownCharacter.all.length
        : yaws.length;

    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    for (var f = 0; f < obras.length; f++) {
      final landmark = TownPlan.landmarkOf(obras[f].trim());
      if (landmark == null) fail('no hay obra «${obras[f]}»');
      for (var c = 0; c < cols; c++) {
        final ch = TownCharacter
            .all[(regiones ? c : region) % TownCharacter.all.length];
        final layout = TownLayout.showcase(
          ch,
          landmark: landmark,
          placed: pasos ? c + 1 : landmark.cost,
        );
        final entera = TownLayout.showcase(
          ch,
          landmark: landmark,
          placed: landmark.cost,
        );
        var top = 1.0;
        for (final p in entera.pieces) {
          if (p.y1 > top) top = p.y1;
        }
        final cam = OrbitCamera()
          ..travelTarget = 0
          ..focusZTarget = const int.fromEnvironment('FZ') / 10
          ..focusYTarget = const bool.hasEnvironment('FZ') ? 0.1 : top * 0.45
          ..distanceTarget = dist > 0
              ? dist * 1.0
              : (math.max(entera.radius * 2.1, top * 2.6).clamp(6, 60) *
                    const int.fromEnvironment('ZOOM', defaultValue: 100) /
                    100)
          ..yawTarget = regiones || pasos ? 0.62 : yaws[c]
          ..pitchTarget = 0.38
          ..wallLength = entera.radius * 2;
        cam.snap();
        final painter = TownPainter(
          TownScene(
            placed: pasos ? c + 1 : landmark.cost,
            palette: Palette.forMoment(11),
            camera: cam,
            time: const int.fromEnvironment('T', defaultValue: 30) / 10,
            hourOfDay: 11,
            effects: EffectSystem(),
            budget: 22000,
            towns: [
              TownEntry(
                layout: layout,
                name: landmark.nameEs,
                symbol: 'tower',
                placed: pasos ? c + 1 : landmark.cost,
              ),
            ],
            active: 0,
            labels: false,
          ),
          TouchMap(),
        );
        canvas.save();
        canvas.translate(c * w, f * h);
        canvas.clipRect(const Rect.fromLTWH(0, 0, w, h));
        painter.paint(canvas, const Size(w, h));
        canvas.restore();
      }
    }
    final img = await rec.endRecording().toImage(
      (w * cols).round(),
      (h * obras.length).round(),
    );
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File(out)
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  }, timeout: const Timeout(Duration(minutes: 5)));
}
