import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:towny/core/math3.dart';
import 'package:towny/data/character.dart';
import 'package:towny/data/doings.dart';
import 'package:towny/data/folknames.dart';
import 'package:towny/data/landmarks.dart';
import 'package:towny/engine/bsp.dart';
import 'package:towny/engine/folk.dart';
import 'package:towny/engine/folk_body.dart';
import 'package:towny/engine/solid.dart';
import 'package:towny/engine/solids.dart';
import 'package:towny/engine/town.dart';
import 'package:towny/engine/world.dart';

/// Every structure the town can build: the seven houses and the hundred and
/// twelve landmarks, the same list the exhibition hall shows.
List<(String, Landmark?, BuildingKind?, int)> _catalogue() => [
  for (final k in BuildingKind.values)
    (buildingName[k]!, null, k, buildingCost[k]!),
  for (final m in landmarks) (m.name, m, null, m.cost),
];

/// The same structure as each of the six regions would build it.
///
/// It used to be built once, in Ribera, and that was a hole: the region is no
/// longer only a coat of paint. It stretches every recipe on the ground and in
/// height, it steepens every roof, and where it roofs in straw the roof is a
/// different solid altogether. A structure checked in one region is a
/// structure checked in one sixth of the cases.
TownLayout _show(
  Landmark? mark,
  BuildingKind? kind,
  int pieces, [
  TownCharacter? place,
]) => TownLayout.showcase(
  place ?? TownCharacter.all.first,
  landmark: mark,
  kind: kind,
  placed: pieces,
  // Six different seeds as well as six regions, so the roll that decides tile
  // from slate from straw lands every way round somewhere in the sweep.
  seed: place == null ? 0 : place.order,
);

void main() {
  group('nothing is ever a shell', () {
    // A face can only go missing at some angle if the thing it belongs to is
    // open somewhere — a roof with no floor, a dome with no base. Culling the
    // faces turned away from the camera is exact and free, but only on a solid
    // that is genuinely shut: on a shell it leaves a hole you can see the
    // grass through, which is precisely how half a roof used to disappear.
    //
    // Shut means every edge is walked twice, once each way. Nothing else has
    // to be checked, and nothing weaker is enough.
    test('every piece of every structure is a closed solid', () {
      final open = <String>[];
      for (final place in TownCharacter.all) {
        for (final (name, mark, kind, cost) in _catalogue()) {
          final layout = _show(mark, kind, cost, place);
          for (final piece in layout.pieces) {
            for (final solid in solidsOf(piece)) {
              final edges = <String, int>{};
              for (final f in solid.faces) {
                for (var i = 0; i < f.v.length; i++) {
                  final a = f.v[i], b = f.v[(i + 1) % f.v.length];
                  final key = '${_k(a)}|${_k(b)}';
                  edges[key] = (edges[key] ?? 0) + 1;
                }
              }
              for (final e in edges.entries) {
                final parts = e.key.split('|');
                final back = '${parts[1]}|${parts[0]}';
                if (e.value != 1 || edges[back] != 1) {
                  open.add('${place.region} $name ${piece.kind.name}');
                  break;
                }
              }
            }
          }
        }
      }
      expect(
        open,
        isEmpty,
        reason: 'these are open shells, and a shell loses faces: $open',
      );
    });
  });

  group('a face knows where its own plane is', () {
    // A normal that is not square to its own face is not a shading nicety gone
    // slightly wrong: it is a lie about where the plane of that face lies, and
    // what is culled, how the tree is cut and what order things come out in
    // are all built on that plane being the truth. Two of these were sitting
    // in the town for as long as there have been roofs — a whole orientation
    // of gable lit as though it were shallow when it is steep, and a dome
    // whose faces each claimed a plane none of them was on — and neither was
    // ever going to be caught by looking at a picture.
    test('every normal is square to the face it belongs to', () {
      final bent = <String>[];
      for (final place in TownCharacter.all) {
        for (final (name, mark, kind, cost) in _catalogue()) {
          for (final piece in _show(mark, kind, cost, place).pieces) {
            for (final solid in solidsOf(piece)) {
              for (final f in solid.faces) {
                final d = f.n.dot(f.v.first);
                for (final p in f.v) {
                  if ((f.n.dot(p) - d).abs() > 1e-6) {
                    bent.add(
                      '$name ${piece.kind.name} @${piece.index} '
                      '${f.surface.name} n=${f.n}',
                    );
                    break;
                  }
                }
                if ((f.n.length - 1).abs() > 1e-6) {
                  bent.add(
                    '$name ${piece.kind.name} @${piece.index} '
                    'normal is not a unit vector',
                  );
                }
              }
            }
          }
        }
      }
      expect(bent.toSet().toList(), isEmpty);
    });
  });

  group('a whole town, plaza and all', () {
    // The exhibits stand on their own; a town has streets, neighbours and a
    // notice board in the middle of it, and the order between all of that is
    // the same question asked of a much messier scene.
    test('nothing in a real town is painted over what is in front of it', () {
      // Dos regiones y no una: la más ancha y la más apretada no plantean el
      // mismo problema. Donde esto se rompe es entre dos cajas que se solapan
      // en profundidad, y eso depende de lo juntas que estén las casas.
      final bad = <String>[];
      for (final c in [TownCharacter.all.first, TownCharacter.all.last]) {
        for (final n in [1, 12, 90, 300]) {
          final layout = TownLayout(n, c);
          for (var yi = 0; yi < 6 && bad.isEmpty; yi++) {
            for (var pi = 0; pi < 2 && bad.isEmpty; pi++) {
              final where = _fault(
                layout,
                n,
                yi * math.pi / 3 + 0.21,
                0.18 + pi * 0.5,
                math.max(9.0, layout.radius * 1.4),
                1.2,
              );
              if (where != null) {
                bad.add('${c.region}, $n piezas: $where');
              }
            }
          }
        }
      }
      expect(bad, isEmpty, reason: bad.join('\n'));
    });
  });

  group('the cost of cutting', () {
    // Cutting geometry is what makes the order exact, and cutting badly is the
    // one way this could get expensive: a splitting plane chosen carelessly
    // slices half the town in two and every frame pays for it from then on.
    // Almost everything in a town is a box standing clear of the next one, and
    // between two of those the plane is the street — it cuts nothing at all.
    // Only what genuinely runs through something else gets cut.
    test('filing a town away does not run the faces away with it', () {
      final layout = TownLayout(400, TownCharacter.all.first);
      var raw = 0;
      for (var i = 0; i < 400; i++) {
        for (final s in solidsOf(layout.pieces[i])) {
          for (final f in s.faces) {
            raw += 1 + (f.decals?.length ?? 0);
          }
        }
      }
      var cut = 0;
      for (final c in builtTown(layout, 400).clusters) {
        cut += c.faces;
      }
      expect(cut, greaterThan(0));
      expect(
        cut,
        lessThan(raw * 8 ~/ 5),
        reason: 'cutting turned $raw faces into $cut',
      );
    });

    test('y ningún pueblo es un solo nudo', () {
      // Lo que se rompió una vez, dicho directamente y barato.
      //
      // Dos edificios se ordenan solos cuando un plano los separa. Cuando se
      // atraviesan no lo hay, y hay que meterlos en el mismo árbol y cortarlos
      // entre sí — y ese árbol se vuelve a cortar entero cada vez que el
      // pueblo crece. Al probar una región de casas mucho más anchas sin
      // ensancharle el solar, todos los edificios se tocaban: el pueblo entero
      // era un nudo de cinco grupos, y poner una pieza pasó de once a
      // quinientos doce milisegundos con cuatrocientas piezas, y a casi cinco
      // segundos con mil ochocientas.
      //
      // Eso lo cazó el cronómetro de aquí abajo, pero sólo con mil ochocientas
      // piezas y por el peor de los seis, que es tarde y es vago. Esto lo dice
      // en la forma en que pasa: si un pueblo tiene ciento y pico edificios y
      // el filtrado saca cinco grupos, están todos metidos unos dentro de
      // otros.
      //
      // El umbral es un suelo contra el desastre, no una medida de lo apretado
      // que está el pueblo: un pueblo sano saca del orden de un grupo por
      // edificio o más, y el nudo que hubo sacaba trece para ciento trece.
      // Cualquier cosa por debajo de la mitad es que se están atravesando.
      for (final c in TownCharacter.all) {
        final layout = TownLayout(400, c);
        final casas = layout.buildings.length;
        final grupos = builtTown(layout, 400).clusters.length;
        expect(
          grupos,
          greaterThan(casas ~/ 2),
          reason:
              '${c.region}: $casas edificios en $grupos grupos — se están '
              'atravesando, y cada pieza nueva vuelve a cortarlos a todos',
        );
      }
    });

    // And laying a piece re-files that piece's own corner of the town, not the
    // town. The world is append-only: the two hundred houses that did not
    // change did not need looking at.
    test('one more achievement costs one more achievement', () {
      // Los seis y no uno, y por la mediana.
      //
      // Esto medía un solo pueblo contra un número de milisegundos, y ese
      // número estaba afinado a los edificios que a ese pueblo le tocaban.
      // Cambiar el orden de las obras —que es algo que va a pasar cada vez que
      // se añada una estructura— le cambiaba los edificios, y el test se caía
      // sin que nada estuviera roto. Peor: tapaba lo contrario, que un pueblo
      // se pusiera lento por un reparto desafortunado.
      //
      // Había además un precipicio debajo de todo esto. Cuando ningún plano
      // separa a un grupo de edificios hay que cortarlos en un solo árbol, y
      // un pueblo grande en molinete —cada casa tapando la calle de la de al
      // lado— no tenía ninguno: el pueblo entero era un nudo de cuarenta mil
      // caras, y cada pieza costaba dos segundos. Ahora se cortan sólo los
      // edificios que pisa la mejor recta (`_wedge` en `world.dart`), y el
      // peor caso es del orden de la mediana. El techo de abajo está para que
      // el precipicio no vuelva sin que nadie se entere.
      //
      // Y de cada comarca, la más rápida de tres piezas seguidas. Lo que se
      // mide es lo que cuesta el archivado, no lo ocupada que estaba la
      // máquina: con la suite entera corriendo en paralelo, una sola medida
      // salía a veces un diez por ciento más lenta sin que nada cambiara.
      final took = <int>[];
      for (final c in TownCharacter.all) {
        builtTown(TownLayout(1800, c), 1800);
        var best = 1 << 30;
        for (var n = 1801; n <= 1803; n++) {
          final clock = Stopwatch()..start();
          final after = builtTown(TownLayout(n, c), n);
          clock.stop();
          expect(after.clusters, isNotEmpty, reason: c.region);
          best = math.min(best, clock.elapsedMilliseconds);
        }
        took.add(best);
      }
      took.sort();
      final middle = took[took.length ~/ 2];
      expect(
        middle,
        lessThan(90),
        reason: 'la mediana de los seis fue de ${middle}ms: $took',
      );
      expect(
        took.last,
        lessThan(400),
        reason: 'el peor de los seis fue de ${took.last}ms: $took',
      );
    });
  });

  group('the order is right from every angle', () {
    // The whole reason this renderer was rebuilt. It has no depth buffer: it
    // paints polygons one after another, so the order they go down in *is* the
    // depth test. The old order was a guess — how far away the middle of each
    // face was — and a guess is wrong exactly when two faces overlap in depth,
    // which is what a chimney standing on a roof does.
    //
    // So: put every structure on a turntable, and for every pair of polygons
    // that land on top of each other on screen, check the one painted second
    // is genuinely the nearer of the two where they overlap. That is the bug
    // the eye kept catching, asked of the machine instead.
    test('nothing is painted over something that stands in front of it', () {
      final bad = <String>[];
      for (final (name, mark, kind, cost) in _catalogue()) {
        final layout = _show(mark, kind, cost);
        var top = 1.0;
        for (final p in layout.pieces) {
          if (p.y1 > top) top = p.y1;
        }
        final dist = math.max(6.0, top * 2.6);
        for (var yi = 0; yi < 8 && bad.isEmpty; yi++) {
          for (var pi = 0; pi < 3 && bad.isEmpty; pi++) {
            final yaw = yi * math.pi / 4 + 0.21;
            final pitch = 0.10 + pi * 0.42;
            final where = _fault(layout, cost, yaw, pitch, dist, top * 0.5);
            if (where != null) {
              bad.add(
                '$name: $where '
                '(yaw ${(yaw * 57.3).round()}°, '
                'pitch ${(pitch * 57.3).round()}°)',
              );
            }
          }
        }
      }
      expect(bad, isEmpty, reason: bad.join('\n'));
    });

    test('ni en una estructura levantada pieza a pieza, que es como se '
        'levanta', () {
      // El barrido de arriba levanta cada estructura de una vez, entera, y el
      // pueblo de verdad no se levanta así: crece de a una pieza, y cada
      // pieza reaprovecha lo que ya estaba cortado. Ese reaprovechar tenía un
      // agujero que de una vez no se ve nunca.
      //
      // Un enredo —dos grupos sin plano que los separe— se guardaba con el
      // nombre de las piezas que lo forman, y dos enredos distintos pueden
      // estar hechos de las mismas piezas: una pieza no es un sólido, y las
      // dos mitades de un pajar partido por un plano se llaman igual que las
      // del sólido de al lado. A la pieza siguiente los dos recibían el árbol
      // de uno solo: unas caras dos veces, las otras ninguna, y pintadas en el
      // turno equivocado.
      //
      // Dos preguntas en cada paso. La exacta, en las ocho comarcas: que lo
      // que hay en las hojas del orden sea lo que se archivó, ni una cara de
      // más ni una de menos. Y la de siempre, desde un sitio que va girando:
      // que nada se pinte encima de lo que tiene delante.
      final bad = <String>[];
      var pasos = 0;
      for (final place in TownCharacter.all) {
        final mira = identical(place, TownCharacter.all.first);
        for (final (name, mark, kind, cost) in _catalogue()) {
          final layout = _show(mark, kind, cost, place);
          var top = 1.0;
          for (final p in layout.pieces) {
            if (p.y1 > top) top = p.y1;
          }
          final dist = math.max(6.0, top * 2.6);
          for (var q = 1; q <= cost && q <= layout.pieces.length; q++) {
            pasos++;
            final lost = _misfiled(builtTown(layout, q));
            if (lost != null) {
              bad.add('${place.region}, $name con $q piezas: $lost');
              break;
            }
            // Girar la cámara sobre cada paso de cada comarca es pagar ocho
            // veces lo mismo: la comarca cambia las medidas, no el orden.
            if (!mira) continue;
            final yaw = q * 3 * math.pi / 4 + 0.21;
            final pitch = 0.10 + (q % 3) * 0.42;
            final where = _fault(layout, q, yaw, pitch, dist, top * 0.5);
            if (where != null) {
              bad.add(
                '$name con $q piezas: $where '
                '(yaw ${(yaw * 57.3).round()}°, '
                'pitch ${(pitch * 57.3).round()}°)',
              );
              break;
            }
          }
        }
      }
      expect(pasos, greaterThan(4000), reason: 'casi no se midió nada');
      expect(bad, isEmpty, reason: bad.take(8).join('\n'));
    });

    test('ni se pierde una cara por el camino en un pueblo que crece', () {
      // Lo mismo en un pueblo entero, donde los enredos son entre casas
      // vecinas y cada solar trae además su jardín y su árbol, que no son de
      // ninguna pieza: un enredo que se traga uno crece sin cambiar de nombre.
      // Hasta setecientas piezas, que es más de dos años: los nudos que se
      // llaman igual no aparecen hasta que el pueblo se aprieta.
      final bad = <String>[];
      for (final c in TownCharacter.all) {
        final layout = TownLayout(700, c);
        for (var q = 0; q <= 700; q++) {
          final lost = _misfiled(builtTown(layout, q));
          if (lost != null) {
            bad.add('${c.region} con $q piezas: $lost');
            break;
          }
        }
      }
      expect(bad, isEmpty, reason: bad.join('\n'));
    });
  });

  group('y la pieza que se está colocando tampoco', () {
    // Lo que se veía: al poner una chimenea, el rectángulo entero a través del
    // tejado durante la caída y el segundo largo que tarda en asentarse, y al
    // terminar un salto a su sitio, con el faldón tapándole la mitad.
    //
    // Mientras se mueve, la pieza no puede estar archivada en ningún árbol, y
    // se pintaba aparte: después de su edificio, o sea encima de todo él. El
    // barrido de arriba no lo veía porque sólo mira pueblos quietos. Éste mira
    // lo mismo —que nada se pinte encima de lo que tiene delante— con cada
    // pieza de cada estructura en el aire, en seis momentos de la colocación.
    test('ninguna pieza de ninguna estructura atraviesa lo que ya hay', () {
      final bad = <String>[];
      var medidas = 0;
      for (final (name, mark, kind, cost) in _catalogue()) {
        final layout = _show(mark, kind, cost);
        for (var k = 0; k < cost && k < layout.pieces.length; k++) {
          final piece = layout.pieces[k];
          final dist = math.max(5.0, (piece.y1 - piece.y0 + piece.w) * 2.4);
          for (var i = 0; i < _instants.length; i++) {
            // Dos miradas por instante y no veinticuatro: lo que da cobertura
            // aquí es que son miles de piezas, cada una desde un sitio
            // distinto, no que cada una se mire desde todas partes.
            for (var a = 0; a < 2; a++) {
              final turn = k * 5 + i * 3 + a * 4;
              final yaw = turn * math.pi / 4 + 0.21;
              final pitch = 0.10 + ((k + i + a) % 3) * 0.42;
              medidas++;
              final where = _faultAdrift(
                layout,
                k + 1,
                k,
                _instants[i],
                yaw,
                pitch,
                dist,
              );
              if (where != null && bad.length < 12) {
                bad.add(
                  '$name, pieza $k (${piece.kind.name}) a '
                  '${_instants[i]}: $where '
                  '(yaw ${(yaw * 57.3).round()}°, '
                  'pitch ${(pitch * 57.3).round()}°)',
                );
              }
            }
          }
        }
      }
      expect(medidas, greaterThan(10000), reason: 'casi no se midió nada');
      expect(bad, isEmpty, reason: bad.join('\n'));
    });

    test('ni en un pueblo entero, con sus vecinos alrededor', () {
      // En el expositor una estructura está sola. En un pueblo la pieza cae
      // entre otras casas, y mientras está alta cruza los planos que separan a
      // su edificio de los de al lado: ahí el orden no lo decide su árbol sino
      // el del pueblo.
      final bad = <String>[];
      for (final c in [TownCharacter.all.first, TownCharacter.all.last]) {
        final layout = TownLayout(300, c);
        // De las últimas treinta, que es donde el pueblo ya está apretado.
        for (var k = 270; k < 300; k++) {
          final piece = layout.pieces[k];
          final dist = math.max(6.0, (piece.y1 - piece.y0 + piece.w) * 3.0);
          for (var i = 0; i < _instants.length; i++) {
            final yaw = (k * 5 + i * 3) * math.pi / 4 + 0.21;
            final pitch = 0.12 + ((k + i) % 3) * 0.40;
            final where = _faultAdrift(
              layout,
              k + 1,
              k,
              _instants[i],
              yaw,
              pitch,
              dist,
            );
            if (where != null && bad.length < 12) {
              bad.add(
                '${c.region}, pieza $k (${piece.kind.name}) a '
                '${_instants[i]}: $where',
              );
            }
          }
        }
      }
      expect(bad, isEmpty, reason: bad.join('\n'));
    });

    test('quieta y sin aplastar, sale lo mismo que archivada', () {
      // Los trozos que deja repartir una pieza por el árbol tienen que tapar
      // exactamente lo que tapaba la pieza entera: ni una cara de más, ni una
      // perdida en un corte. Se mide en superficie, que es lo que no cambia
      // por cortar.
      double area(Iterable<Facet> fs, int piece) {
        var total = 0.0;
        for (final f in fs) {
          if (f.piece != piece) continue;
          var x = 0.0, y = 0.0, z = 0.0;
          for (var i = 1; i + 1 < f.v.length; i++) {
            final c = (f.v[i] - f.v[0]).cross(f.v[i + 1] - f.v[0]);
            x += c.x;
            y += c.y;
            z += c.z;
          }
          total += math.sqrt(x * x + y * y + z * z) / 2;
        }
        return total;
      }

      // Archivada, una pieza pierde las caras que le quedan enterradas en lo
      // que ya había —no se van a ver nunca—, y en el aire las lleva todas,
      // porque mientras cae sí se ven. Para comparar lo mismo con lo mismo se
      // archiva aquí sin enterrar nada.
      buryHidden = false;
      forgetTowns();
      addTearDown(() {
        buryHidden = true;
        forgetTowns();
      });
      var medidas = 0;
      for (final (name, mark, kind, cost) in _catalogue()) {
        final layout = _show(mark, kind, cost);
        final top = layout.pieces.fold(1.0, (t, p) => math.max(t, p.y1));
        final eye = V3(top * 1.9, top * 1.3 + 2, top * 2.3);
        for (var k = 0; k < cost && k < layout.pieces.length; k += 2) {
          final quieta = area(paintSequence(layout, k + 1, eye), k);
          final suelta = area(paintSequence(layout, k + 1, eye, flying: k), k);
          medidas++;
          expect(
            suelta,
            closeTo(quieta, 1e-6 + quieta * 1e-6),
            reason:
                '$name, pieza $k: en el aire se ven '
                '${suelta.toStringAsFixed(4)} de superficie y archivada '
                '${quieta.toStringAsFixed(4)}',
          );
        }
      }
      expect(medidas, greaterThan(500));
    });
  });

  group('y la gente tampoco', () {
    // Lo que esto caza, y que estaba roto: las cajas de una persona se pintaban
    // en el orden en que se crean, y lo que lleva se crea el último — así que
    // el libro se pintaba **siempre** encima de quien lo leía. De frente
    // colaba, porque el libro está delante; desde detrás se veía el libro
    // atravesando a la persona que lo tenía.
    //
    // Se mide sobre lo que se lleva por delante del cuerpo, que es donde el
    // orden lo decide la cámara y no la lista: con el ojo delante, el objeto
    // tapa a la persona; con el ojo detrás, la persona tapa al objeto. Antes
    // salía lo primero en los dos casos, que es el fallo.
    test('lo que se lleva delante se pinta detrás al mirar de espaldas', () {
      var medidos = 0;
      for (final d in Doing.all) {
        if (d.prop == PropKind.none) continue;
        final who = Townsfolk.showcase(d);
        final at = who.at(0);
        final creados = folkSolids(who, at, 1.0);
        final cuerpo = creados.first;
        final caja = Aabb.of(cuerpo.faces)!;

        int puesto(Solid s, V3 eye) =>
            folkInPaintOrder(creados, eye).indexWhere((x) => identical(x, s));

        for (final cosa in creados.sublist(3)) {
          final suya = Aabb.of(cosa.faces)!;
          // Sólo lo que queda limpiamente por delante del cuerpo **y a su
          // altura de ancho**. Una banqueta va debajo y no delante: ahí no es
          // la cámara quien decide el orden y no hay nada que exigir. Y un
          // palo de la cuerda de tender va a medio metro hacia el costado, y
          // la cuerda misma pasa por encima de la cabeza: están por delante,
          // sí, pero el cuerpo no los puede tapar ni mirándolos de espaldas,
          // porque no están detrás de él. Lo que esta prueba vigila es lo que
          // se lleva **encima**: lo que cae dentro de la silueta del cuerpo
          // mirándolo de frente, que es donde el orden lo decide de qué lado
          // está la cámara y no la lista.
          if (suya.z0 <= caja.z1 + 0.004) continue;
          if (suya.x0 > caja.x1 + 0.004 || suya.x1 < caja.x0 - 0.004) continue;
          if (suya.y0 > caja.y1 + 0.004 || suya.y1 < caja.y0 - 0.004) continue;
          medidos++;

          for (final pitch in [0.0, 0.5, -0.3]) {
            final alto = math.sin(pitch) * 3.2 + 0.5;
            final hondo = math.cos(pitch) * 3.2;

            final delante = V3(0, alto, hondo);
            expect(
              puesto(cosa, delante),
              greaterThan(puesto(cuerpo, delante)),
              reason:
                  '${d.id}: mirando de frente, lo que lleva tiene que '
                  'pintarse encima del cuerpo',
            );

            final detras = V3(0, alto, -hondo);
            expect(
              puesto(cosa, detras),
              lessThan(puesto(cuerpo, detras)),
              reason:
                  '${d.id}: mirando de espaldas, el cuerpo tiene que tapar '
                  'lo que lleva — esto es lo que estaba al revés',
            );
          }
        }
      }
      expect(medidos, greaterThan(0), reason: 'no se midió ni un objeto');
    });

    // Y contra los edificios, que es lo que se veía de verdad: gente andando
    // al otro lado de una casa y visible a través de la pared.
    //
    // Pasaba con unos edificios y con otros no, y el «unos sí y otros no» era
    // la pista: a la gente se la comparaba con la **caja envolvente** de la
    // hoja del árbol, no con el edificio. Hay hojas cuya caja abarca media
    // parcela —las que llevan el sembrado, el agua o una bandera— y ahí dentro
    // cae todo el mundo, así que no había ningún eje que separase a nadie y
    // todos se pintaban por delante. Con la caja apretada salía bien por
    // casualidad.
    // Y contra los edificios, que es lo que se veía de verdad: gente andando
    // al otro lado de una casa y visible a través de la pared.
    //
    // Pasaba con unos edificios y con otros no, y el «unos sí y otros no» era
    // la pista: a la gente se la comparaba con la **caja envolvente** de la
    // hoja del árbol, no con el edificio. Hay hojas cuya caja abarca media
    // parcela —las que llevan el sembrado, el agua o una bandera— y ahí dentro
    // cae todo el mundo, así que no había ningún eje que separase a nadie y
    // todos se pintaban por delante. Con la caja apretada salía bien por
    // casualidad.
    //
    // Se mide con el mismo detector de solapes que la mampostería, y no
    // exigiendo que la persona salga la primera: un árbol de partición da un
    // orden de **pintor**, no un orden total por distancia, así que hay caras
    // que salen antes que ella sin taparla porque caen a un lado. Lo que no
    // puede pasar es que una cara se pinte encima de ella estando ella delante.
    test('no se ve a nadie a través de una pared', () {
      final bad = <String>[];
      for (final (name, mark, kind, cost) in _catalogue()) {
        final layout = _show(mark, kind, cost);
        final caras = <Facet>[];
        for (final piece in layout.pieces) {
          for (final solid in solidsOf(piece)) {
            caras.addAll(solid.faces);
          }
        }
        final caja = Aabb.of(caras);
        if (caja == null) continue;
        final arbol = BspTree.build(caras);
        final ancho = math.max(caja.x1 - caja.x0, caja.z1 - caja.z0);

        for (var k = 0; k < 8; k++) {
          final yaw = k * math.pi / 4 + 0.17;
          final donde = _folkVsWall(arbol, caja, ancho, yaw);
          if (donde != null) {
            bad.add('$name: $donde (yaw ${(yaw * 57.3).round()}°)');
          }
        }
      }
      expect(bad, isEmpty, reason: bad.join('\n'));
    });
  });

  // **La regla, en el pueblo de verdad.** Gente de verdad, en su ronda y
  // haciendo lo que hace, con todo lo que lleva, en pueblos de verdad y desde
  // la cámara que la sigue: que ninguna cara de una persona se pinte encima
  // de algo que tiene delante, ni al revés.
  //
  // Lo que esto caza se vio en la web: alguien en la plaza con el bordillo
  // pintado por encima del cuerpo, alguien sentado en su puerta con la pared
  // encima, la comba por delante de la valla que tenía delante. Pasaba porque
  // cada persona bajaba por el árbol como el punto de sus pies y salía entera
  // por ahí; ahora baja cara a cara, partiéndose donde cruza un plano.
  group('la gente en el pueblo de verdad', () {
    test('nada de nadie se pinta por delante de lo que tiene delante', () {
      final bad = <String>[];
      var medidos = 0;
      var partidas = 0;
      for (final c in [TownCharacter.all[0], TownCharacter.all[3]]) {
        // Un pueblo chico y uno mediano, y uno de cada ocho vecinos: cada uno
        // se mira en todo lo que hace y desde doce sitios, y con eso ya sale
        // cualquier pieza mal ordenada. Mirar a uno de cada tres tardaba un
        // minuto y medio y no encontraba nada que éste no encuentre.
        for (final placed in [24, 160]) {
          final layout = TownLayout(placed, c, seed: 77);
          final built = builtTown(layout, placed);
          final root = built.root!;
          final talla = folkTalla(c);
          final gente = folkOf(layout, placed);
          for (var i = 0; i < gente.length; i += 8) {
            final who = gente[i];
            // Cada parada de su ronda, haciendo lo que hace en ella, y un
            // momento andando.
            final momentos = <FolkAt>[];
            String? antes;
            var anduvo = false;
            for (var t = 0.0; t < who.period; t += 0.9) {
              final at = who.at(t);
              if (at.moving) {
                if (!anduvo) momentos.add(at);
                anduvo = true;
                antes = null;
                continue;
              }
              final que = at.act?.id;
              if (que != null && que != 'quieto' && que != antes) {
                momentos.add(at);
              }
              antes = que;
            }
            for (final at in momentos) {
              final y0 = Plaza.floorAt(
                at.x,
                at.z,
                layout.cx,
                layout.cz,
                TownLayout.plazaReach,
              );
              for (var k = 0; k < 6; k++) {
                final yaw = k * math.pi / 3 + 0.3;
                for (final (pitch, dist) in [(0.75, 4.6), (0.32, 3.0)]) {
                  final target = V3(at.x, talla * 0.6, at.z);
                  final cp = math.cos(pitch);
                  final eye =
                      target +
                      V3(
                            math.sin(yaw) * cp,
                            math.sin(pitch),
                            math.cos(yaw) * cp,
                          ) *
                          dist;
                  final forward = (target - eye).normalized;
                  var right = forward.cross(const V3(0, 1, 0));
                  right = right.normalized;
                  final up = right.cross(forward).normalized;
                  bool mira(Facet f) {
                    final a = f.v.first;
                    return (eye.x - a.x) * f.n.x +
                            (eye.y - a.y) * f.n.y +
                            (eye.z - a.z) * f.n.z >
                        0;
                  }

                  final suyas = <Rider>[];
                  for (final sol in folkInPaintOrder(
                    folkSolids(who, at, talla, lift: y0),
                    eye,
                  )) {
                    for (final f in sol.faces) {
                      if (mira(f)) suyas.add(Rider(f, suyas.length, 1));
                    }
                  }
                  final seq = <Facet>[];
                  final deEl = <Facet>{};
                  void suelta(List<Rider> rs) {
                    final orden = [...rs]
                      ..sort((a, b) => a.seq.compareTo(b.seq));
                    for (final r in orden) {
                      seq.add(r.f);
                      deEl.add(r.f);
                    }
                  }

                  walkOrderRiders(root, eye, suyas, (leaf, aqui) {
                    final cl = leaf.cluster;
                    if (cl == null) {
                      suelta(aqui);
                      return;
                    }
                    cl.tree.paintRiders(eye, aqui, (f) {
                      if (!mira(f)) return;
                      seq.add(f);
                      final d = f.decals;
                      if (d != null) seq.addAll(d);
                    }, suelta);
                  });
                  medidos++;
                  if (deEl.length > suyas.length) partidas++;
                  final mal = _clashOf(
                    seq,
                    deEl,
                    eye,
                    right,
                    up,
                    forward,
                    640.0,
                    0.03,
                  );
                  if (mal != null) {
                    bad.add(
                      '${c.region} $placed, ${who.name} '
                      '(${at.act?.id ?? 'andando'}) yaw ${(yaw * 57.3).round()} '
                      'pitch $pitch: $mal',
                    );
                  }
                }
              }
            }
          }
        }
      }
      // ignore: avoid_print
      print('medidos $medidos, con alguna cara partida $partidas');
      expect(medidos, greaterThan(100));
      expect(
        bad,
        isEmpty,
        reason: '${bad.length} encuadres:\n${bad.take(6).join('\n')}',
      );
    });
  });

  // Y una persona contra sí misma, de cerca. Lo que se vio en la web: según
  // el ángulo, trozos del pelo desaparecían o la cara salía por encima de él.
  // Era que las cajas de una persona se ordenaban por su centro, que sólo vale
  // si no se tocan, y el pelo estaba metido en la cabeza. De cerca, el orden
  // lo da un árbol de planos como el de los edificios, y eso es lo que se mide.
  group('una persona de cerca', () {
    test('ninguna parte de nadie tapa a otra que tiene delante', () {
      final bad = <String>[];
      var medidos = 0;
      for (final d in [Doing.idle, ...Doing.all]) {
        for (final ella in [true, false]) {
          var sd = 7;
          while (folkIsWoman(Townsfolk.showcase(d, seed: sd).seed) != ella) {
            sd++;
          }
          final who = Townsfolk.showcase(d, seed: sd, kid: d.who == Who.kid);
          for (final t in [0.4, 1.7]) {
            final at = who.at(t);
            for (var k = 0; k < 12; k++) {
              for (final pitch in [0.15, 0.7]) {
                final yaw = k * math.pi / 6 + 0.1;
                const target = V3(0, 0.6, 0);
                final cp = math.cos(pitch);
                final eye =
                    target +
                    V3(
                          math.sin(yaw) * cp,
                          math.sin(pitch),
                          math.cos(yaw) * cp,
                        ) *
                        2.2;
                final forward = (target - eye).normalized;
                final right = forward.cross(const V3(0, 1, 0)).normalized;
                final up = right.cross(forward).normalized;
                bool mira(Facet f) {
                  final a = f.v.first;
                  return (eye.x - a.x) * f.n.x +
                          (eye.y - a.y) * f.n.y +
                          (eye.z - a.z) * f.n.z >
                      0;
                }

                final caras = [
                  for (final s in folkSolids(who, at, 1.0, eye: eye))
                    for (final f in s.faces)
                      if (mira(f)) f,
                ];
                final seq = <Facet>[];
                BspTree.build(caras).paint(eye, (f) {
                  if (mira(f)) seq.add(f);
                });
                medidos++;
                final mal = _clash(seq, eye, right, up, forward, 640.0, 0.004);
                if (mal != null) {
                  bad.add(
                    '${d.id} ${ella ? 'ella' : 'él'} yaw '
                    '${(yaw * 57.3).round()} pitch $pitch: $mal',
                  );
                }
              }
            }
          }
        }
      }
      // Noventa y seis por actividad: ocho actividades desde que se sacaron
      // las de las estructuras fijas.
      expect(medidos, greaterThanOrEqualTo(96 * (Doing.all.length + 1)));
      expect(bad, isEmpty, reason: '${bad.length}:\n${bad.take(4).join('\n')}');
    });
  });
}

String _k(V3 p) =>
    '${p.x.toStringAsFixed(6)},${p.y.toStringAsFixed(6)},${p.z.toStringAsFixed(6)}';

/// Looks for one polygon painted over another that stands in front of it, and
/// says which two if it finds a pair.
String? _fault(
  TownLayout layout,
  int placed,
  double yaw,
  double pitch,
  double dist,
  double focusY,
) {
  final target = V3(0, focusY, 0);
  final cp = math.cos(pitch);
  final eye =
      target +
      V3(math.sin(yaw) * cp, math.sin(pitch), math.cos(yaw) * cp) * dist;
  final forward = (target - eye).normalized;
  var right = forward.cross(const V3(0, 1, 0));
  right = right.length < 1e-4 ? const V3(1, 0, 0) : right.normalized;
  final up = right.cross(forward).normalized;
  const focal = 640.0;

  return _clash(
    paintSequence(layout, placed, eye),
    eye,
    right,
    up,
    forward,
    focal,
  );
}

/// Lo que hay mal archivado en un pueblo, o null si no hay nada.
///
/// Lo que cuelga de las hojas del orden tiene que ser lo que se archivó: la
/// cara que está en dos hojas se pinta dos veces, y la que no está en ninguna
/// no se pinta. No se puede comparar cara por cara, porque una hoja puede ser
/// la mitad de un grupo partido por un plano y sus caras son trozos; lo que no
/// cambia por cortar es cuánta superficie hay y **dónde** está, así que se
/// compara eso: la superficie y la superficie por su centro, que es lo que
/// distingue cinco estacas de las cinco de enfrente.
String? _misfiled(BuiltTown built) {
  final root = built.root;
  if (root == null) return null;
  var a = 0.0, mx = 0.0, my = 0.0, mz = 0.0;
  void add(Iterable<Facet> faces, double sign) {
    for (final f in faces) {
      for (var i = 1; i + 1 < f.v.length; i++) {
        final t =
            (f.v[i] - f.v[0]).cross(f.v[i + 1] - f.v[0]).length / 2 * sign;
        a += t;
        mx += t * (f.v[0].x + f.v[i].x + f.v[i + 1].x) / 3;
        my += t * (f.v[0].y + f.v[i].y + f.v[i + 1].y) / 3;
        mz += t * (f.v[0].z + f.v[i].z + f.v[i + 1].z) / 3;
      }
    }
  }

  var all = 0.0;
  for (final c in built.clusters) {
    add(c.source, 1);
  }
  all = a;
  void walk(Order o) {
    switch (o) {
      case OrderLeaf(:final cluster):
        if (cluster != null) add(cluster.source, -1);
      case OrderSplit(:final low, :final high):
        walk(low);
        walk(high);
      case OrderBoth(:final first, :final then):
        walk(first);
        walk(then);
    }
  }

  walk(root);
  final slack = 1e-6 * (1 + all);
  if (a.abs() <= slack &&
      mx.abs() <= slack * 40 &&
      my.abs() <= slack * 40 &&
      mz.abs() <= slack * 40) {
    return null;
  }
  return 'de ${all.toStringAsFixed(2)} de superficie archivada, en las hojas '
      'del orden sobran ${(-a).toStringAsFixed(4)} y lo que hay está corrido '
      '(${(-mx).toStringAsFixed(3)}, ${(-my).toStringAsFixed(3)}, '
      '${(-mz).toStringAsFixed(3)})';
}

/// Un instante de la colocación: cuánto le falta por bajar y cuánto está
/// aplastada. Es todo lo que la animación le hace a una pieza.
typedef _Instant = (double lift, double squash);

/// Los momentos por los que pasa una pieza al colocarse, de arriba abajo.
///
/// Bien alta, que es donde cruza los planos que separan a su edificio de lo
/// que tiene alrededor. A media caída y casi llegando, que es donde atraviesa
/// lo que ya hay puesto. Hundida y aplastada, estirada, y quieta: el rebote.
/// La última es la que se veía mal un segundo entero.
const List<_Instant> _instants = [
  (3.1, 1.0),
  (1.3, 1.0),
  (0.27, 1.0),
  (-0.03, 0.84),
  (0.011, 1.13),
  (0.0, 1.0),
];

/// Lo mismo que [_fault], con la pieza [flying] en el aire y mirándola a ella.
///
/// Sólo se miran los pares en los que entra: contra todo lo demás del pueblo,
/// y sus propias caras entre sí.
String? _faultAdrift(
  TownLayout layout,
  int placed,
  int flying,
  _Instant when,
  double yaw,
  double pitch,
  double dist,
) {
  final piece = layout.pieces[flying];
  final target = V3(piece.cx, (piece.y0 + piece.y1) / 2, piece.cz);
  final cp = math.cos(pitch);
  final eye =
      target +
      V3(math.sin(yaw) * cp, math.sin(pitch), math.cos(yaw) * cp) * dist;
  final forward = (target - eye).normalized;
  var right = forward.cross(const V3(0, 1, 0));
  right = right.length < 1e-4 ? const V3(1, 0, 0) : right.normalized;
  final up = right.cross(forward).normalized;

  return _clash(
    paintSequence(
      layout,
      placed,
      eye,
      flying: flying,
      lift: when.$1,
      squash: when.$2,
    ),
    eye,
    right,
    up,
    forward,
    640.0,
    0.012,
    flying,
  );
}

/// La misma comprobación sobre una secuencia de caras ya ordenada, venga de
/// donde venga: la mampostería la saca de [paintSequence] y la gente contra los
/// edificios de [BspTree.paintRiders]. Es el mismo fallo en los dos sitios.
String? _clash(
  Iterable<Facet> seq,
  V3 eye,
  V3 right,
  V3 up,
  V3 forward,
  double focal, [
  double tol = 0.012,
  int only = -1,
]) {
  final polys = <_Poly>[];
  for (final f in seq) {
    final p = _Poly.of(f, eye, right, up, forward, focal);
    if (p != null) polys.add(p);
  }

  for (var j = 1; j < polys.length; j++) {
    final later = polys[j];
    for (var i = 0; i < j; i++) {
      final under = polys[i];
      // Con [only], sólo los pares en los que entra esa pieza: lo demás ya lo
      // mira el barrido de la mampostería quieta, y mirarlo otra vez por cada
      // pieza de cada estructura es pagar cien veces la misma respuesta.
      if (only >= 0 && later.piece != only && under.piece != only) continue;
      if (!later.touches(under)) continue;
      // Sample inside the polygon painted second: if any of those points falls
      // inside the one painted first, the later one is covering it there, and
      // it had better be the nearer of the two.
      for (final s in later.samples) {
        if (!under.holds(s)) continue;
        final a = later.depthAt(s, focal);
        final b = under.depthAt(s, focal);
        if (a == null || b == null) continue;
        if (a > b + tol) {
          return 'a ${later.what} was painted over a ${under.what} '
              'standing ${(a - b).toStringAsFixed(2)} in front of it'
              '\n  painted second: ${later.world}'
              '\n  painted first:  ${under.world}';
        }
      }
    }
  }
  return null;
}

/// Lo mismo que [_clash], pero mirando sólo los pares en los que una de las
/// dos caras es de [these]: la gente contra el pueblo, sin volver a medir el
/// pueblo contra sí mismo, que ya lo mide su propio barrido.
String? _clashOf(
  List<Facet> seq,
  Set<Facet> these,
  V3 eye,
  V3 right,
  V3 up,
  V3 forward,
  double focal,
  double tol,
) {
  final polys = <(_Poly, bool)>[];
  for (final f in seq) {
    final p = _Poly.of(f, eye, right, up, forward, focal);
    if (p != null) polys.add((p, these.contains(f)));
  }
  for (var j = 1; j < polys.length; j++) {
    final (later, lf) = polys[j];
    for (var i = 0; i < j; i++) {
      final (under, uf) = polys[i];
      if (lf == uf) continue;
      if (!later.touches(under)) continue;
      for (final s in later.samples) {
        if (!under.holds(s)) continue;
        final a = later.depthAt(s, focal);
        final b = under.depthAt(s, focal);
        if (a == null || b == null) continue;
        if (a > b + tol) {
          return '${lf ? 'la persona' : 'el pueblo'} (${later.what}) se pinta '
              'sobre ${uf ? 'la persona' : 'el pueblo'} (${under.what}) '
              'estando ${(a - b).toStringAsFixed(2)} detrás'
              '\n  encima: ${later.world}\n  debajo: ${under.world}';
        }
      }
    }
  }
  return null;
}

/// One face, projected, with the plane it came from kept in camera space so
/// its depth can be asked for at any point on screen.
class _Poly {
  _Poly(
    this.xs,
    this.ys,
    this.n,
    this.d,
    this.what,
    this.samples,
    this.x0,
    this.y0,
    this.x1,
    this.y1,
    this.world,
    this.piece,
  );

  static _Poly? of(Facet f, V3 eye, V3 right, V3 up, V3 forward, double focal) {
    final cam = <V3>[];
    for (final p in f.v) {
      final v = p - eye;
      final c = V3(v.dot(right), v.dot(up), v.dot(forward));
      if (c.z < 0.2) return null; // behind or across the near plane
      cam.add(c);
    }
    final n = V3(f.n.dot(right), f.n.dot(up), f.n.dot(forward));
    final d = n.dot(cam.first);
    final xs = <double>[], ys = <double>[];
    var x0 = double.infinity, y0 = double.infinity;
    var x1 = -double.infinity, y1 = -double.infinity;
    for (final c in cam) {
      final sx = c.x * focal / c.z, sy = -c.y * focal / c.z;
      xs.add(sx);
      ys.add(sy);
      if (sx < x0) x0 = sx;
      if (sx > x1) x1 = sx;
      if (sy < y0) y0 = sy;
      if (sy > y1) y1 = sy;
    }
    if (x1 - x0 < 0.5 || y1 - y0 < 0.5) return null; // edge-on, nothing to see
    var mx = 0.0, my = 0.0;
    for (var i = 0; i < xs.length; i++) {
      mx += xs[i];
      my += ys[i];
    }
    mx /= xs.length;
    my /= ys.length;
    // Points well inside, so a shared edge never reads as an overlap.
    final samples = <(double, double)>[(mx, my)];
    for (var i = 0; i < xs.length; i++) {
      samples.add((mx + (xs[i] - mx) * 0.72, my + (ys[i] - my) * 0.72));
    }
    return _Poly(
      xs,
      ys,
      n,
      d,
      f.surface.name,
      samples,
      x0,
      y0,
      x1,
      y1,
      'piece=${f.piece} n=${f.n} ${f.v.map((q) => '(${q.x.toStringAsFixed(2)},${q.y.toStringAsFixed(2)},${q.z.toStringAsFixed(2)})').join(' ')}',
      f.piece,
    );
  }

  final List<double> xs, ys;
  final V3 n;
  final double d;
  final String what;
  final List<(double, double)> samples;
  final double x0, y0, x1, y1;
  final String world;
  final int piece;

  bool touches(_Poly o) => x0 < o.x1 && o.x0 < x1 && y0 < o.y1 && o.y0 < y1;

  bool holds((double, double) s) {
    var inside = false;
    final n = xs.length;
    for (var i = 0, j = n - 1; i < n; j = i++) {
      final yi = ys[i], yj = ys[j];
      if ((yi > s.$2) != (yj > s.$2)) {
        final x = xs[i] + (s.$2 - yi) / (yj - yi) * (xs[j] - xs[i]);
        if (s.$1 < x) inside = !inside;
      }
    }
    return inside;
  }

  /// How far away this face's plane is along the ray through a screen point.
  double? depthAt((double, double) s, double focal) {
    final dir = V3(s.$1 / focal, -s.$2 / focal, 1);
    final den = n.dot(dir);
    if (den.abs() < 1e-9) return null;
    final t = d / den;
    return t <= 0 ? null : t;
  }
}

/// Una persona plantada al otro lado de un edificio, mirada desde [yaw]: se
/// recorre el árbol como lo recorre el render y se comprueba que ninguna cara
/// del edificio se pinte encima de ella estando ella delante.
String? _folkVsWall(BspTree arbol, Aabb caja, double ancho, double yaw) {
  final cx = (caja.x0 + caja.x1) / 2, cz = (caja.z0 + caja.z1) / 2;
  final lejos = ancho + 12.0;
  final eye = V3(
    cx + math.sin(yaw) * lejos,
    (caja.y0 + caja.y1) / 2 + 2.5,
    cz + math.cos(yaw) * lejos,
  );
  // Al otro lado, justo pasada la caja, y en línea con el ojo.
  final fuera = ancho * 0.5 + 1.2;
  final who = Townsfolk.showcase(Doing.idle);
  final at = FolkAt(
    cx - math.sin(yaw) * fuera,
    cz - math.cos(yaw) * fuera,
    yaw,
    0,
    false,
  );
  const talla = 1.5;

  final target = V3(cx, (caja.y0 + caja.y1) / 2, cz);
  final forward = (target - eye).normalized;
  var right = forward.cross(const V3(0, 1, 0));
  right = right.length < 1e-4 ? const V3(1, 0, 0) : right.normalized;
  final up = right.cross(forward).normalized;

  List<Facet> visibles(Iterable<Facet> fs) => [
    for (final f in fs)
      if ((eye.x - f.v.first.x) * f.n.x +
              (eye.y - f.v.first.y) * f.n.y +
              (eye.z - f.v.first.z) * f.n.z >
          0)
        f,
  ];

  final seq = <Facet>[];
  var caras = 0;
  final drops = <int>[];
  // De cerca, como en el render: el orden de sus propias caras lo da un
  // árbol de planos.
  final suyas = <Rider>[];
  BspTree.build([
    for (final s in folkSolids(who, at, talla, eye: eye)) ...visibles(s.faces),
  ]).paint(eye, (f) => suyas.add(Rider(f, suyas.length, 0)));
  arbol.paintRiders(
    eye,
    suyas,
    (f) {
      seq.add(f);
      caras++;
    },
    (gente) {
      drops.add(caras);
      seq.addAll([
        for (final r in [...gente]..sort((a, b) => a.seq.compareTo(b.seq))) r.f,
      ]);
    },
  );
  // Un cuarto de unidad de margen, y está medido, no puesto a ojo.
  //
  // Con el criterio del pie, todo el catálogo desde ocho ángulos deja tres
  // encuadres con un roce: de 0,02, 0,03 y 0,20 — alguien que está tocando un
  // arbusto del Coso, el agua de la Presa o la madera del Monasterio, y donde
  // se tocan no hay orden que valga. Ninguno es una pared.
  //
  // Lo que esto vigila es lo otro. El fallo que había medía **2,64**: alguien
  // a casi tres unidades por detrás de una fachada, visible a través de ella.
  // Con este margen, cualquier cosa de ese tamaño vuelve a saltar.
  final bad = _clash(visibles(seq), eye, right, up, forward, 640.0, 0.25);
  return bad == null ? null : '[la persona se soltó en $drops de $caras] $bad';
}
