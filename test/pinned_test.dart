import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:towny/core/math3.dart';
import 'package:towny/data/character.dart';
import 'package:towny/data/constellations.dart';
import 'package:towny/engine/camera.dart';
import 'package:towny/engine/palette.dart';
import 'package:towny/engine/renderer.dart';
import 'package:towny/engine/scene.dart';
import 'package:towny/engine/town.dart';
import 'package:towny/engine/world_text.dart';
import 'package:towny/fx/effects.dart';
import 'package:towny/model/habit.dart';

/// Lo que se escribe sobre el valle está clavado en el valle.
///
/// El fallo que esto atrapa pasó tres veces y no dio error ninguna de las
/// tres, porque no es un error: es un nombre que se queda pegado al borde de
/// la pantalla cuando lo que nombra ya se fue de cuadro, y se arrastra con la
/// cámara. Fue el cartel de cada pueblo, fue el nombre de la constelación y
/// fue el nombre de cada hito. A ojo se ve en dos segundos; un test que no
/// gire la cámara no lo ve nunca.
///
/// Así que esto gira la cámara. Y además vigila que en el motor no haya una
/// segunda manera de escribir, que es por donde entraría la cuarta vez.

const Size _screen = Size(420, 860);
const int _pieces = 260;

/// Nombres que no puede llevar ningún hito, para saber de quién es cada texto.
const _names = ['Leer de noche', 'Correr', 'Dibujar', 'Dormir temprano'];

/// Un valle chico: cuatro pueblos, cada uno con cinco o seis hitos rematados.
final List<TownLayout> _valley = [
  for (var slot = 0; slot < _names.length; slot++)
    () {
      final (cx, cz) = Habit.centreOf(slot);
      return TownLayout(_pieces, TownCharacter.forSlot(slot), cx: cx, cz: cz);
    }(),
];

/// Un fotograma: lo que se escribió y la lente con la que se pintó.
class _Frame {
  _Frame(this.where, this.lens, this.written);
  final String where;
  final Projector lens;
  final List<WorldText> written;
}

_Frame _shot(
  String where, {
  required double yaw,
  required double distance,
  required double x,
  required double z,
  double pitch = 0.3,
}) {
  final cam = OrbitCamera()
    ..yaw = yaw
    ..pitch = pitch
    ..distance = distance
    ..travel = x
    ..focusZ = z;
  final scene = TownScene(
    placed: _pieces,
    palette: Palette.forMoment(12),
    camera: cam,
    time: 0,
    hourOfDay: 12,
    effects: EffectSystem(),
    // Aquí no se mira ni una cara: con pocas basta y el barrido va rápido.
    budget: 4000,
    folk: false,
    ghost: false,
    towns: [
      for (var i = 0; i < _valley.length; i++)
        TownEntry(
          layout: _valley[i],
          name: _names[i],
          symbol: 'book',
          placed: _pieces,
        ),
    ],
    active: 0,
  );
  final rec = ui.PictureRecorder();
  final painter = TownPainter(scene, TouchMap());
  painter.paint(Canvas(rec), _screen);
  rec.endRecording().dispose();
  return _Frame(
    '$where, giro ${yaw.toStringAsFixed(2)}',
    cam.projector(_screen.width, _screen.height, 0),
    painter.written,
  );
}

/// La cámara dando la vuelta entera desde los cuatro sitios en que se mira.
///
/// Dentro del pueblo, donde mandan los nombres de los hitos. Al lado del
/// pueblo, que es lo que los hace cruzar los bordes al girar. A media
/// distancia, donde conviven hitos y carteles. Y desde arriba del valle, donde
/// sólo quedan los carteles.
final List<_Frame> _sweep = () {
  final home = _valley.first;
  final out = <_Frame>[];
  const turns = 72;
  for (var k = 0; k < turns; k++) {
    final yaw = k * 2 * math.pi / turns;
    out
      ..add(
        _shot('en el pueblo', yaw: yaw, distance: 30, x: home.cx, z: home.cz),
      )
      ..add(
        _shot(
          'a un lado del pueblo',
          yaw: yaw,
          distance: 30,
          x: home.cx + home.radius,
          z: home.cz,
        ),
      )
      ..add(
        _shot('a media altura', yaw: yaw, distance: 80, x: home.cx, z: home.cz),
      )
      ..add(
        _shot(
          'sobre el valle',
          yaw: yaw,
          distance: 260,
          x: 40,
          z: -20,
          pitch: 0.5,
        ),
      );
  }
  return out;
}();

/// La constelación de la prueba, y cada fotograma de una vuelta entera de
/// noche en el que salió su nombre: dónde, el texto, y lo que el dedo
/// encuentra en el cielo de ese fotograma.
final Constellation _figure = constellations.firstWhere(
  (c) => c.id == 'casiopea',
);
final List<(String, WorldText, List<SkyHit>)> _night = () {
  final found = <(String, WorldText, List<SkyHit>)>[];
  for (var k = 0; k < 144; k++) {
    final yaw = k * 2 * math.pi / 144;
    final cam = OrbitCamera()
      ..yaw = yaw
      ..pitch = -0.6
      ..distance = 12;
    final l = TownLayout(6, TownCharacter.all.first, seed: 21);
    final hits = TouchMap();
    final painter = TownPainter(
      TownScene(
        placed: 6,
        palette: Palette.forMoment(23),
        camera: cam,
        time: 1,
        hourOfDay: 23,
        effects: EffectSystem(),
        towns: [TownEntry(layout: l, name: 'Leer', symbol: 'book', placed: 6)],
        active: 0,
        labels: false,
        folk: false,
        ghost: false,
        skyNight: 3,
        tonight: _figure,
        skyLabel: 1,
      ),
      hits,
    );
    final rec = ui.PictureRecorder();
    painter.paint(Canvas(rec), _screen);
    rec.endRecording().dispose();
    for (final t in painter.written) {
      found.add(('giro ${yaw.toStringAsFixed(2)}', t, [...hits.skies]));
    }
  }
  return found;
}();

bool _isSign(WorldText t) => _names.any((n) => n.toUpperCase() == t.text);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('lo escrito sobre el valle está clavado', () {
    test('el barrido mide algo: hay carteles y hay nombres de hitos', () {
      // Un test que sólo mira el resultado bueno no distingue «está clavado»
      // de «no se escribió nada».
      var signs = 0, marks = 0;
      for (final f in _sweep) {
        for (final t in f.written) {
          _isSign(t) ? signs++ : marks++;
        }
      }
      expect(signs, greaterThan(200), reason: 'casi no salió ningún cartel');
      expect(marks, greaterThan(200), reason: 'casi no salió ningún hito');
    });

    test('cada nombre cae donde cae su punto, gire como gire la cámara', () {
      for (final f in _sweep) {
        for (final t in f.written) {
          final at = f.lens.project(t.pin.world!);
          expect(at, isNotNull, reason: '${f.where}: «${t.text}»');
          expect(
            t.box.center.dx,
            closeTo(at!.x, 1e-6),
            reason:
                '${f.where}: «${t.text}» está a '
                '${(t.box.center.dx - at.x).toStringAsFixed(1)} px de lado de '
                'su punto. Algo lo movió, y lo único que mueve un nombre es '
                'la cámara',
          );
          expect(
            t.box.center.dy,
            closeTo(at.y - t.pin.rise, 1e-6),
            reason: '${f.where}: «${t.text}» no está a su altura',
          );
        }
      }
    });

    test('y lo que lo despega de su punto no depende de dónde se mire', () {
      // Un cartel flota unos píxeles por encima de su pueblo. Si esos píxeles
      // cambiaran con el ángulo, sería otra manera de seguir a la cámara.
      final rises = <String, Set<double>>{};
      for (final f in _sweep) {
        for (final t in f.written) {
          rises.putIfAbsent(t.text, () => {}).add(t.pin.rise);
        }
      }
      for (final e in rises.entries) {
        expect(
          e.value.length,
          1,
          reason: '«${e.key}» se despega distinto según el ángulo: ${e.value}',
        );
      }
    });

    test('ese punto es el de lo que nombra: su pueblo o su edificio', () {
      final home = _valley.first;
      for (final f in _sweep) {
        for (final t in f.written) {
          final w = t.pin.world!;
          if (_isSign(t)) {
            final town =
                _valley[_names.indexWhere((n) => n.toUpperCase() == t.text)];
            expect(w.x, town.cx, reason: '${f.where}: cartel «${t.text}»');
            expect(w.z, town.cz, reason: '${f.where}: cartel «${t.text}»');
            expect(
              w.y,
              greaterThan(town.tallest),
              reason: '${f.where}: el cartel «${t.text}» tapa su pueblo',
            );
            continue;
          }
          // Lo demás son hitos del pueblo que se está mirando. Un mismo hito
          // puede estar dos veces en un pueblo, así que vale cualquiera de
          // los que se llaman así.
          final same = home.buildings
              .where((b) => b.isLandmark && b.name.toUpperCase() == t.text)
              .toList();
          expect(
            same,
            isNotEmpty,
            reason: '${f.where}: ¿de quién es «${t.text}»?',
          );
          expect(
            same.any((b) => b.cx == w.x && b.cz == w.z && w.y > b.peakY),
            isTrue,
            reason:
                '${f.where}: «${t.text}» no está clavado encima de ningún '
                'edificio que se llame así',
          );
        }
      }
    });

    test(
      'el que se sale de cuadro se sale: el borde lo corta, no lo empuja',
      () {
        // La prueba directa del fallo. Recortados contra los bordes, ni un solo
        // nombre podía quedar a medias en todo el barrido: al llegar al canto se
        // paraba. Clavados, al girar tienen que cruzarlo.
        var signs = 0, marks = 0;
        for (final f in _sweep) {
          for (final t in f.written) {
            final cut = t.box.left < 0 || t.box.right > _screen.width;
            if (!cut) continue;
            _isSign(t) ? signs++ : marks++;
          }
        }
        expect(
          signs,
          greaterThan(10),
          reason: 'ningún cartel cruza el borde: se están quedando dentro',
        );
        expect(
          marks,
          greaterThan(10),
          reason:
              'ningún nombre de hito cruza el borde: se están quedando dentro',
        );
      },
    );

    test('y el que ya no asoma no se escribe', () {
      final screen = Offset.zero & _screen;
      for (final f in _sweep) {
        for (final t in f.written) {
          expect(
            t.box.inflate(WorldTexts.halo).overlaps(screen),
            isTrue,
            reason: '${f.where}: «${t.text}» se pintó entero fuera de cuadro',
          );
        }
      }
    });
  });

  group('y lo del cielo cuelga de su figura', () {
    // La constelación no tiene un punto en el mundo: está infinitamente lejos
    // y sólo gira con la cámara. Su nombre cuelga de la figura, y la figura es
    // la que el dedo encuentra: de ahí sale con qué compararlo.
    test('sale, y es el suyo', () {
      expect(_night.length, greaterThan(8), reason: 'casi no salió el nombre');
      for (final (where, t, skies) in _night) {
        expect(t.text, _figure.name.toUpperCase(), reason: where);
        expect(t.pin.figure, isNotNull, reason: where);
        expect(t.pin.world, isNull, reason: where);
        expect(skies, hasLength(1), reason: where);
      }
    });

    test('bajo el centro de la figura, a doce píxeles, gire como gire', () {
      for (final (where, t, skies) in _night) {
        // Lo que el dedo encuentra es la caja de las estrellas con dieciséis
        // de margen: sin el margen, es la figura.
        final figure = skies.single.rect.deflate(16);
        expect(
          t.box.center.dx,
          closeTo(figure.center.dx, 1e-6),
          reason:
              '$where: el nombre está a '
              '${(t.box.center.dx - figure.center.dx).toStringAsFixed(1)} px '
              'de lado de su figura',
        );
        expect(t.box.top, closeTo(figure.bottom + 12, 1e-6), reason: where);
      }
    });

    test('y si la figura se va por un borde, se va detrás', () {
      final cut = _night.where(
        (f) => f.$2.box.left < 0 || f.$2.box.right > _screen.width,
      );
      expect(
        cut,
        isNotEmpty,
        reason: 'el nombre nunca cruza un borde: se está quedando dentro',
      );
    });
  });

  group('la regla, sin pueblo delante', () {
    const style = TextStyle(fontSize: 10, letterSpacing: 2);
    final cam = OrbitCamera()
      ..yaw = 0.7
      ..pitch = 0.4
      ..distance = 40;
    final lens = cam.projector(_screen.width, _screen.height, 0);

    /// Un punto del suelo que cae a [px] píxeles del borde izquierdo.
    V3 groundAt(double px) {
      // A tientas sobre la lente de verdad, como hace la cámara para encuadrar.
      var lo = -400.0, hi = 400.0;
      V3 on(double s) => cam.target + lens.right * s;
      for (var i = 0; i < 60; i++) {
        final mid = (lo + hi) / 2;
        lens.project(on(mid))!.x < px ? lo = mid : hi = mid;
      }
      return on((lo + hi) / 2);
    }

    test('la pantalla decide si se ve, nunca dónde', () {
      // El mismo punto con la misma lente, y lo único que cambia es cuánta
      // pantalla se dice que hay. Si un borde moviera una letra, saldría aquí.
      final v = groundAt(-30);
      Rect? boxOn(Size screen) =>
          WorldTexts(lens, screen).pin(v)?.write('ACUEDUCTO', style)?.box;
      final here = boxOn(_screen);
      expect(
        here,
        isNotNull,
        reason: 'asoma por la izquierda y no se escribió',
      );
      expect(here!.center.dx, closeTo(-30, 0.01));
      expect(
        here.left,
        lessThan(0),
        reason: 'lo metieron dentro de la pantalla',
      );
      for (final other in const [Size(900, 500), Size(2400, 2400)]) {
        final there = boxOn(other);
        expect(there, isNotNull);
        expect(
          there,
          here,
          reason: 'en una pantalla de $other cae en otro sitio',
        );
      }
    });

    test('lo que se guarda a los lados centra el conjunto, no las letras', () {
      final v = groundAt(200);
      final plain = WorldTexts(lens, _screen).pin(v)!.write('CORRER', style)!;
      final dressed = WorldTexts(
        lens,
        _screen,
      ).pin(v)!.write('CORRER', style, before: 23, after: 17)!;
      expect(dressed.box.center.dx, closeTo(plain.box.center.dx, 1e-9));
      expect(dressed.box.width, closeTo(plain.box.width + 40, 1e-9));
      expect(dressed.textAt.dx, closeTo(dressed.box.left + 23, 1e-9));
      expect(dressed.textSize, plain.textSize);
    });

    test('subir un texto son píxeles hacia arriba y nada más', () {
      final v = groundAt(200);
      final flat = WorldTexts(lens, _screen).pin(v)!;
      final up = WorldTexts(lens, _screen).pin(v, rise: 30)!;
      expect(up.x, flat.x);
      expect(up.y, closeTo(flat.y - 30, 1e-9));
      expect(up.depth, flat.depth);
    });

    test('lo que cuelga de una figura empieza donde ella acaba', () {
      const figure = Rect.fromLTRB(-60, 100, 20, 180);
      Rect? boxOn(Size screen) => WorldTexts(
        lens,
        screen,
      ).under(figure, gap: 12).write('CASIOPEA', style)?.box;
      final here = boxOn(_screen)!;
      expect(here.center.dx, closeTo(-20, 1e-9));
      expect(here.top, closeTo(192, 1e-9));
      expect(here.left, lessThan(0), reason: 'lo metieron dentro');
      expect(boxOn(const Size(2400, 2400)), here);
    });

    test('fuera del todo no hay texto, y detrás del ojo no hay ni punto', () {
      final texts = WorldTexts(lens, _screen);
      expect(texts.pin(groundAt(-900))!.write('ACUEDUCTO', style), isNull);
      expect(texts.pin(groundAt(1400))!.write('ACUEDUCTO', style), isNull);
      expect(texts.pin(lens.eye - lens.forward * 5), isNull);
      // Y sólo cuenta como escrito lo que se pintó.
      final seen = texts.pin(groundAt(200))!.write('ACUEDUCTO', style)!;
      expect(texts.written, isEmpty);
      final rec = ui.PictureRecorder();
      seen.paint(Canvas(rec));
      rec.endRecording().dispose();
      expect(texts.written, [seen]);
    });
  });

  group('en el motor hay una sola manera de escribir', () {
    test('y es world_text.dart', () {
      // La tercera vez entraría así: alguien cuelga un texto nuevo en el valle
      // con su propio TextPainter, lo coloca a mano, y para que «quepa» lo
      // recorta contra la pantalla. El barrido de arriba no lo vería, porque
      // ese texto no pasa por donde se apunta lo escrito. Esto sí.
      final writes = RegExp(
        r'\b(TextPainter|ParagraphBuilder)\s*\(|drawParagraph\s*\(',
      );
      final guilty = <String>[];
      for (final f in Directory('lib/engine').listSync(recursive: true)) {
        if (f is! File || !f.path.endsWith('.dart')) continue;
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final code = lines[i].trimLeft();
          if (code.startsWith('//')) continue;
          if (writes.hasMatch(code)) guilty.add('${f.path}:${i + 1}');
        }
      }
      final files = guilty.map((g) => g.split(':').first).toSet();
      expect(files, contains('lib/engine/world_text.dart'));
      expect(
        files.difference({'lib/engine/world_text.dart'}),
        isEmpty,
        reason:
            'en el motor se escribe a través de WorldTexts, que clava cada '
            'texto en su punto del mundo. Esto escribe por su cuenta:\n  '
            '${guilty.where((g) => !g.startsWith('lib/engine/world_text.dart')).join('\n  ')}',
      );
    });
  });
}
