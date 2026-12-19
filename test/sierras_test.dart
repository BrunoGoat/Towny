import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towny/data/character.dart';
import 'package:towny/engine/backdrop.dart';
import 'package:towny/engine/camera.dart';
import 'package:towny/engine/landscape.dart';
import 'package:towny/engine/palette.dart';
import 'package:towny/engine/scene.dart';
import 'package:towny/engine/season.dart';
import 'package:towny/engine/tones.dart';
import 'package:towny/engine/town.dart';
import 'package:towny/fx/effects.dart';

/// Las cordilleras, pintadas de verdad.
///
/// Se pintan en triángulos y no como contornos rellenos —que es lo que las
/// hacía tan caras de dibujar: ver `Backdrop.drawRanges`—, y de un contorno
/// relleno había dos cosas que salían solas y ahora hay que hacerlas a
/// mano: el color, que con triángulos sale de mezclar el del pincel con el
/// de los vértices, y el borde suave. Esto mira las dos en lo pintado.

const _size = Size(390, 844);

/// Lo que mide un punto de pantalla, que es contra lo que se suaviza.
double get _dpr =>
    ui.PlatformDispatcher.instance.implicitView?.devicePixelRatio ?? 1.0;

/// Las sierras solas, sobre nada, a la densidad de la pantalla: lo que no
/// es sierra queda transparente. Devuelve los colores sin premultiplicar,
/// de a cuatro (rojo, verde, azul, cuánto tapa), y el ancho en puntos.
Future<(Uint8List, int)> _sierras(double hora, Season estacion) async {
  final layout = TownLayout(40, TownCharacter.forSlot(0), seed: 7);
  // Casi a ras del suelo, que es desde donde se ve el horizonte.
  final cam = OrbitCamera()
    ..yaw = 0.6
    ..pitch = 0.12
    ..distance = (layout.radius * 1.9).clamp(9.0, 60.0)
    ..travel = layout.cx
    ..focusZ = layout.cz
    ..focusY = 1.4;
  cam.wallLength = layout.radius * 2;
  final scene = TownScene(
    placed: 40,
    palette: Palette.forMoment(hora, season: estacion),
    camera: cam,
    time: 3,
    hourOfDay: hora,
    effects: EffectSystem(),
    towns: [
      TownEntry(layout: layout, name: 'Pueblo', symbol: 'book', placed: 40),
    ],
    active: 0,
  );
  final p = cam.projector(_size.width, _size.height, scene.time);
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec)..scale(_dpr);
  Backdrop(scene, TouchMap()).drawRanges(canvas, p, _size, horizonOf(p, _size));
  final picture = rec.endRecording();
  final w = (_size.width * _dpr).round(), h = (_size.height * _dpr).round();
  final image = await picture.toImage(w, h);
  final data = await image.toByteData(
    format: ui.ImageByteFormat.rawStraightRgba,
  );
  image.dispose();
  picture.dispose();
  return (data!.buffer.asUint8List(), w);
}

int _canal(double c) => (c * 255).round();

void main() {
  final cuantas = Landscape.ridges.length;
  const invierno = Season(0);

  test('la nieve es del color de la nieve, y la roca del de la roca', () async {
    // De noche, para que no haya sol en las cumbres y cada cosa sea de un
    // color que se pueda nombrar: la nieve, el suyo liso; la roca, alguno
    // entre el del cuerpo y el del pie de su sierra.
    //
    // Lo que esto ataja: con triángulos, el color del pincel no cuenta
    // cuando los vértices traen el suyo, y la nieve salió blanca pura la
    // primera vez. Y si la mezcla con el degradado fallara, la roca saldría
    // blanca o negra en vez de su color.
    const hora = 23.0;
    final pal = Palette.forMoment(hora, season: invierno);
    final (px, _) = await _sierras(hora, invierno);

    bool entre(int v, double a, double b) {
      final lo = _canal(a < b ? a : b) - 3, hi = _canal(a < b ? b : a) + 3;
      return v >= lo && v <= hi;
    }

    bool esNieve(int r, int g, int b) {
      for (var li = 0; li < cuantas; li++) {
        final c = snowCap(pal, li, cuantas)!.$1;
        if (entre(r, c.r, c.r) && entre(g, c.g, c.g) && entre(b, c.b, c.b)) {
          return true;
        }
      }
      return false;
    }

    bool esRoca(int r, int g, int b) {
      for (var li = 0; li < cuantas; li++) {
        final (body, foot) = rangeTone(pal, li, cuantas);
        if (entre(r, body.r, foot.r) &&
            entre(g, body.g, foot.g) &&
            entre(b, body.b, foot.b)) {
          return true;
        }
      }
      return false;
    }

    var nieve = 0, roca = 0, otro = 0;
    for (var i = 0; i < px.length; i += 4) {
      // Sólo lo macizo: en los bordes se mezclan dos colores.
      if (px[i + 3] != 255) continue;
      if (esNieve(px[i], px[i + 1], px[i + 2])) {
        nieve++;
      } else if (esRoca(px[i], px[i + 1], px[i + 2])) {
        roca++;
      } else {
        otro++;
      }
    }
    expect(nieve, greaterThan(2000), reason: 'en pleno invierno hay nieve');
    expect(roca, greaterThan(2000), reason: 'y roca por debajo');
    // Lo que no es ni una ni otra: los puntos donde el borde de la nieve
    // cae sobre la roca, que son una línea y no una superficie.
    expect(
      otro,
      lessThan((nieve + roca) * 0.03),
      reason: 'hay $otro puntos que no son ni nieve ni roca',
    );
  });

  test('el borde de las cumbres es suave', () async {
    // De día y en verano: roca contra nada. De arriba abajo, lo primero que
    // se encuentra de una sierra tiene que ser un punto a medio tapar, que
    // es el escalón suavizado. Con triángulos pelados no habría ninguno: la
    // sierra empezaría de golpe, entera, en todas las columnas.
    final (px, w) = await _sierras(13, Season.none);
    final h = px.length ~/ 4 ~/ w;
    var columnas = 0, suaves = 0;
    for (var x = 0; x < w; x++) {
      for (var y = 0; y < h; y++) {
        final tapa = px[(y * w + x) * 4 + 3];
        if (tapa == 0) continue;
        columnas++;
        if (tapa < 250) suaves++;
        break;
      }
    }
    expect(columnas, greaterThan(w * 0.9), reason: 'hay sierra a lo ancho');
    expect(
      suaves,
      greaterThan(columnas * 0.8),
      reason: 'sólo $suaves de $columnas columnas empiezan suaves',
    );
  });
}
