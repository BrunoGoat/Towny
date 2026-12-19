import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:towny/core/math3.dart';
import 'package:towny/engine/palette.dart';
import 'package:towny/engine/tones.dart';

/// La bruma de la distancia se saca de dos maneras: como color
/// ([hazeAt]) y, por donde pasa cada cara de cada fotograma, directamente
/// como número ([hazeArgb]), que hace las mismas cuentas sin armar el color.
/// Tienen que dar lo mismo siempre, bit a bit: si un día la biblioteca
/// cambia su manera de mezclar dos colores, esto se entera antes que la
/// pantalla.
void main() {
  Projector desde(V3 eye) => Projector(
    eye: eye,
    right: const V3(1, 0, 0),
    up: const V3(0, 1, 0),
    forward: const V3(0, 0, 1),
    focal: 600,
    cx: 195,
    cy: 422,
  );

  test('la bruma en número es la bruma en color, bit a bit', () {
    final azar = math.Random(7);
    var mezcladas = 0, intactas = 0;
    for (final hora in [0.5, 6.5, 9.0, 14.0, 19.3, 22.5]) {
      final pal = Palette.forMoment(hora);
      for (var i = 0; i < 4000; i++) {
        final c = Color.fromARGB(
          i % 7 == 0 ? azar.nextInt(256) : 255,
          azar.nextInt(256),
          azar.nextInt(256),
          azar.nextInt(256),
        );
        // De al lado a la otra punta del valle, y más allá.
        final lejos = math.pow(10, azar.nextDouble() * 4 - 1).toDouble();
        final a = azar.nextDouble() * 2 * math.pi;
        final p = desde(V3(azar.nextDouble() * 40 - 20, 3, -8));
        final x = p.eye.x + math.cos(a) * lejos;
        final z = p.eye.z + math.sin(a) * lejos;
        final color = hazeAt(c, p, x, z, pal);
        expect(
          hazeArgb(c, p, x, z, pal),
          color.toARGB32(),
          reason: '$c a $lejos m, a las $hora',
        );
        identical(color, c) ? intactas++ : mezcladas++;
      }
    }
    // Que la prueba pasa por los dos caminos: lo que está cerca no se toca
    // y lo que está lejos se mezcla.
    expect(mezcladas, greaterThan(1000));
    expect(intactas, greaterThan(1000));
  });

  test('y preguntar dos veces por el mismo sitio no cambia la respuesta', () {
    final pal = Palette.forMoment(14);
    final p = desde(const V3(0, 3, -8)), q = desde(const V3(30, 3, -8));
    const c = Color(0xFF8A6A4C);
    final una = hazeArgb(c, p, 60, 40, pal);
    // Otro ojo en medio, y otro sitio: lo guardado no se cuela.
    final otra = hazeArgb(c, q, 60, 40, pal);
    hazeArgb(c, p, -200, 10, pal);
    expect(hazeArgb(c, p, 60, 40, pal), una);
    expect(hazeArgb(c, q, 60, 40, pal), otra);
    expect(una, isNot(otra));
    expect(hazeArgb(c, p, 60, 40, pal), hazeAt(c, p, 60, 40, pal).toARGB32());
  });
}
