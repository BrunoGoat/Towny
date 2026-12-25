import 'dart:math' as math;

import '../core/math3.dart';
import '../core/rng.dart';
import '../data/character.dart';
import 'solid.dart';
import 'town.dart';

/// Turns a piece of a building into closed geometry.
///
/// This file knows nothing about cameras, palettes or canvases. It says where
/// the stone is; the renderer says what it looks like at six in the evening in
/// November. Keeping the two apart is what makes "is this solid closed?" a
/// question a test can answer, and a closed solid is the reason a face can
/// never go missing at some angle: there is no such thing as the inside of a
/// house here, so every face has a twin looking the other way, and exactly one
/// of the two is turned towards you.
List<Solid> solidsOf(
  TownPiece piece, {
  TownCharacter? place,
  double lift = 0,
  double squash = 1.0,
}) {
  final y0 = piece.y0 + lift;
  final y1 = y0 + (piece.y1 - piece.y0) * squash;
  final x0 = piece.x0, x1 = piece.x1, z0 = piece.z0, z1 = piece.z1;
  final i = piece.index;
  final s = piece.seed;

  switch (piece.kind) {
    case PieceKind.floor:
      final faces = boxFaces(x0, y0, z0, x1, y1, z1, Surface.wall);
      _hangWindows(faces, y0, y1, place);
      return [Solid(i, faces)];

    case PieceKind.blindfloor:
      final ciega = boxFaces(x0, y0, z0, x1, y1, z1, Surface.wall);
      // Ciega sólo de frente: es la pared donde se apoya algo. Las otras
      // tres llevan sus ventanas.
      if (piece.motif == Motif.wall) {
        final frente = ciega.where((f) => f.n.z > 0.5).toList();
        final resto = ciega.where((f) => f.n.z <= 0.5).toList();
        _hangWindows(resto, y0, y1, place);
        return [
          Solid(i, [...resto, ...frente]),
        ];
      }
      return [Solid(i, ciega)];

    case PieceKind.stonewall || PieceKind.cellar:
      final piedra = boxFaces(
        x0,
        y0,
        z0,
        x1,
        y1,
        z1,
        Surface.own,
        tint: 0xFFD6C9AE,
        ao: 0.97,
      );
      if (piece.kind == PieceKind.stonewall) {
        _hangWindows(piedra, y0, y1, place);
      }
      return [Solid(i, piedra)];

    case PieceKind.timber:
      return [Solid(i, _entramado(x0, y0, z0, x1, y1, z1, place))];

    case PieceKind.porch:
      // Lo que queda de la palabra «porche» ahora que la puerta se fue: la
      // tarima de un soportal, el embarcadero de una barca, la visera sobre un
      // portal. Cinco sitios, y los cinco son un cuerpo que se pisa o que
      // aguanta la lluvia, o sea piedra.
      //
      // Iban encalados, del mismo color que la fachada de la que salen, y por
      // eso se leían igual que se leía la puerta: como un cubo blanco pegado
      // encima.
      return [
        Solid(i, boxFaces(x0, y0, z0, x1, y1, z1, Surface.stone, ao: 0.88)),
      ];

    case PieceKind.plinth:
      return [
        Solid(i, boxFaces(x0, y0, z0, x1, y1, z1, Surface.stone, ao: 0.86)),
      ];

    case PieceKind.parapet:
      return [
        Solid(i, boxFaces(x0, y0, z0, x1, y1, z1, Surface.stone, ao: 0.95)),
      ];

    case PieceKind.chimney:
      return [
        Solid(i, boxFaces(x0, y0, z0, x1, y1, z1, Surface.brick, ao: 0.92)),
      ];

    case PieceKind.roof:
      return [Solid(i, gableFaces(x0, y0, z0, x1, y1, z1, piece.alongX))];

    case PieceKind.thatch:
      return [Solid(i, thatchFaces(x0, y0, z0, x1, y1, z1, piece.alongX))];

    case PieceKind.spire:
      return [Solid(i, spireFaces(x0, y0, z0, x1, y1, z1))];

    case PieceKind.dome:
      return [
        Solid(i, domeFaces(piece.cx, piece.cz, piece.w, piece.d, y0, y1)),
      ];

    case PieceKind.dormer:
      // A window in the roof, not a crate on it: a low limewashed front with a
      // small roof of its own turned across the slope it comes out of.
      final eaves = y0 + (y1 - y0) * 0.58;
      return [
        Solid(i, boxFaces(x0, y0, z0, x1, eaves, z1, Surface.wall, ao: 0.95)),
        Solid(i, gableFaces(x0, eaves, z0, x1, y1, z1, !piece.alongX)),
      ];

    case PieceKind.stair:
      final out = <Solid>[];
      const steps = 3;
      final rise = (y1 - y0) / steps;
      final run = piece.alongX ? piece.d : piece.w;
      for (var k = 0; k < steps; k++) {
        final shrink = run * (k / steps) * 0.5;
        final w = piece.alongX ? piece.w : piece.w - shrink;
        final d = piece.alongX ? piece.d - shrink : piece.d;
        out.add(
          Solid(
            i,
            boxFaces(
              piece.cx - w / 2,
              y0 + k * rise,
              piece.cz - d / 2,
              piece.cx + w / 2,
              y0 + (k + 1) * rise,
              piece.cz + d / 2,
              Surface.stone,
              ao: 0.9 + k * 0.04,
            ),
          ),
        );
      }
      return out;

    case PieceKind.arcade:
      return _arcade(piece, y0, y1);

    case PieceKind.awning:
      return _toldo(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.counter:
      return _mostrador(i, s, x0, y0, z0, x1, y1, z1);

    case PieceKind.sign:
      return _cartel(i, x0, y0, z0, x1, y1, z1, piece.motif);

    case PieceKind.barrel:
      return _tonel(i, piece, y0, y1);

    case PieceKind.haystack:
      return _almiar(i, piece, y0, y1);

    case PieceKind.cloth:
      return _tendedero(i, x0, y0, z0, x1, y1, z1, piece.alongX);

    case PieceKind.millstone:
      return _muela(i, piece, y0, y1);

    case PieceKind.hens:
      return _gallinas(i, s, x0, y0, z0, x1, y1, z1);

    case PieceKind.hive:
      return _colmena(i, piece, y0, y1);

    case PieceKind.kettle:
      return _caldera(i, piece, y0, y1);

    case PieceKind.sacks:
      return _sacos(i, piece, y0, y1);

    case PieceKind.table:
      return _mesaTaberna(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.flowers:
      return _flores(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.bed:
      return _bancal(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.scarecrow:
      return _espantapajaros(i, piece, y0, y1);

    case PieceKind.bales:
      return _fardos(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.strawroof:
      return _techoPaja(i, piece, x0, y0, z0, x1, y1, z1);

    case PieceKind.railfence:
      return _cerca(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.sheep:
      return _ovejas(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.shed:
      return _cobertizo(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.leanto:
      return [Solid(i, _faldon(x0, y0, z0, x1, y1, z1))];

    case PieceKind.tools:
      return _herramientas(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.adobe:
      final adobe = boxFaces(
        x0,
        y0,
        z0,
        x1,
        y1,
        z1,
        Surface.own,
        ao: 0.97,
        tint: 0xFFD9B88E,
      );
      _hangWindows(adobe, y0, y1, place);
      return [Solid(i, adobe)];

    case PieceKind.kiln:
      return _hornoAlfar(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.pottery:
      return _cacharros(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.basket:
      return _canasto(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.shoeingframe:
      return _armazonPotro(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.straps:
      return _cinchas(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.anvil:
      return _yunque(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.shoeboard:
      return _tablaHerradura(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.horse:
      return _caballo(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.coop:
      return _caseta(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.trough:
      return _comedero(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.dovecote:
      return _palomar(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.doves:
      return _palomas(i, s, x0, y0, z0, x1, y1, z1);

    case PieceKind.hiproof:
      return [Solid(i, _cuatroAguas(x0, y0, z0, x1, y1, z1))];

    case PieceKind.deck:
      return [_caja(i, x0, y0, z0, x1, y1, z1, 0xFF9A7650, ao: 1.0)];

    case PieceKind.hatchdeck:
      return _tablaConHueco(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.towerposts:
      // Postes de 0.18 en las cuatro esquinas de la caja.
      const g = 0.18;
      return [
        for (final x in [x0, x1 - g])
          for (final z in [z0, z1 - g])
            ..._posteMadera(i, x + g / 2, z + g / 2, g, y0, y1),
      ];

    case PieceKind.towerfloor:
      // El tablado ocupa toda la caja, arriba; las vigas, el cuadrado de
      // los postes (lado 1.42) debajo de él.
      const tabla = 0.12, lado = 1.42;
      final cx = (x0 + x1) / 2, cz = (z0 + z1) / 2;
      return [
        ..._riostras(
          i,
          cx - lado / 2,
          y0,
          cz - lado / 2,
          cx + lado / 2,
          y1 - tabla,
          cz + lado / 2,
        ),
        ..._tablaConHueco(i, x0, y1 - tabla, z0, x1, y1, z1),
      ];

    case PieceKind.railring:
      const t = 0.1;
      return [
        ..._cerca(i, x0, y0, z0, x1, y1, z0 + t),
        ..._cerca(i, x0, y0, z1 - t, x1, y1, z1),
        ..._cerca(i, x0, y0, z0 + t, x0 + t, y1, z1 - t),
        ..._cerca(i, x1 - t, y0, z0 + t, x1, y1, z1 - t),
      ];

    case PieceKind.ladder:
      return _escalera(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.braces:
      return _riostras(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.alarmbell:
      return _campanaAviso(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.well:
      return _pozo(i, piece, x0, y0, z0, x1, y1, z1);

    case PieceKind.windlass:
      return _torno(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.woodpost:
      // Asentado en una piedra redonda, un poco más ancha que el poste.
      final pie = math.min(0.16, (y1 - y0) * 0.12);
      return [
        Solid(
          i,
          prismFaces(
            Plaza.ring(piece.cx, piece.cz, (x1 - x0) * 0.95),
            y0,
            y0 + pie,
            Surface.own,
            ao: 0.94,
            tint: 0xFFAFA38A,
          ),
        ),
        Solid(
          i,
          boxFaces(
            x0,
            y0 + pie,
            z0,
            x1,
            y1,
            z1,
            Surface.own,
            ao: 0.92,
            tint: _maderaPozo,
          ),
        ),
      ];

    case PieceKind.olive:
      return _olivo(i, piece, y0, y1);

    case PieceKind.olivebasket:
      return _cestoAceitunas(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.pillars:
      return _pilares(
        i,
        x0,
        y0,
        z0,
        x1,
        y1,
        z1,
        adosado: piece.motif == Motif.wall,
      );

    case PieceKind.stall:
      return _puesto(i, x0, y0, z0, x1, y1, z1, piece.alongX);

    case PieceKind.pediment:
      // De abajo arriba: la planta baja del cuerpo central, la alta, y el
      // frontón. Las alturas, las de la casa de la moneda: plantas de 1,35 y
      // 1,15 y un frontón de 1,3, sobre 3,8 en total.
      final h = y1 - y0;
      final medio = y0 + h * 1.35 / 3.8, alero = y0 + h * 2.5 / 3.8;
      // El cuerpo, un poco más angosto que el frontón y pegado a su cara de
      // delante, metido apenas bajo el alero.
      // La pieza mide lo que la fachada entera, y de ahí sale el cuerpo: sus
      // costados caen justo entre dos ventanas de la pared de atrás (la misma
      // cuenta que hace [_hangWindows]), para no tapar ninguna por la mitad.
      // Deja una ventana a cada lado; donde el pueblo es angosto y así no
      // entraría la moneda en el frontón, ocupa la fachada entera.
      final lo = x0 + 0.2, tramo = x1 - x0 - 0.4;
      final n = math.max(
        1,
        (tramo / (0.62 * (place?.windowGap ?? 1.0))).floor(),
      );
      final entero = n < 4 || tramo * (n - 2) / n < 1.6;
      final bx0 = entero ? x0 : lo + tramo / n;
      final bx1 = entero ? x1 : lo + tramo * (n - 1) / n;
      final bz1 = z1 - 0.12, bz0 = bz1 - 0.5;
      final baja = boxFaces(bx0, y0, bz0, bx1, medio, bz1, Surface.wall);
      _hangWindows(baja, y0, medio, place);
      final alta = boxFaces(bx0, medio, bz0, bx1, alero, bz1, Surface.wall);
      _hangWindows(alta, medio, alero, place);
      return [
        Solid(i, baja),
        Solid(i, alta),
        Solid(
          i,
          piece.motif == Motif.straw
              ? thatchFaces(bx0 - 0.15, alero, z0, bx1 + 0.15, y1, z1, false)
              : gableFaces(bx0 - 0.15, alero, z0, bx1 + 0.15, y1, z1, false),
        ),
      ];

    case PieceKind.bigcoin:
      return _monedaGrande(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.loom:
      return _telar(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.bolts:
      return _telas(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.spinwheel:
      return _rueca(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.cot:
      return _catre(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.stonecross:
      return _cruz(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.jarshelf:
      return _estanteDeFrascos(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.mortartable:
      return _mesaDelAlmirez(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.coinbench:
      return _mesaDeAcunar(i, x0, y0, z0, x1, y1, z1);

    case PieceKind.tree:
      final ht = y1 - y0;
      final trunk = piece.w * 0.16;
      final cx = piece.cx, cz = piece.cz;
      return [
        Solid(
          i,
          boxFaces(
            cx - trunk / 2,
            y0,
            cz - trunk / 2,
            cx + trunk / 2,
            y0 + ht * 0.42,
            cz + trunk / 2,
            Surface.own,
            ao: 0.85,
            tint: 0xFF6B573F,
          ),
        ),
        Solid(
          i,
          boxFaces(
            cx - piece.w * 0.41,
            y0 + ht * 0.36,
            cz - piece.d * 0.41,
            cx + piece.w * 0.41,
            y0 + ht * 0.74,
            cz + piece.d * 0.41,
            Surface.leaf,
            ao: 0.98,
          ),
        ),
        Solid(
          i,
          boxFaces(
            cx - piece.w * 0.26,
            y0 + ht * 0.70,
            cz - piece.d * 0.26,
            cx + piece.w * 0.26,
            y1,
            cz + piece.d * 0.26,
            Surface.leaf,
            ao: 1.08,
          ),
        ),
      ];

    case PieceKind.palisade:
      final along = piece.alongX;
      final len = along ? piece.w : piece.d;
      final n = clampD(len / 0.34, 2, 16).round();
      final step = len / n;
      final start = (along ? x0 : z0) + step / 2;
      final out = <Solid>[];
      for (var k = 0; k < n; k++) {
        final c = start + k * step;
        final top = y1 - hash01(s, 12, k) * (y1 - y0) * 0.18;
        final w = along ? step * 0.6 : piece.w;
        final d = along ? piece.d : step * 0.6;
        final ccx = along ? c : piece.cx;
        final ccz = along ? piece.cz : c;
        out.add(
          Solid(
            i,
            boxFaces(
              ccx - w / 2,
              y0,
              ccz - d / 2,
              ccx + w / 2,
              top,
              ccz + d / 2,
              Surface.own,
              ao: 0.9,
              tint: 0xFF7A6549,
            ),
          ),
        );
      }
      return out;

    case PieceKind.wheel:
      return _wheel(piece, y0, y1);

    case PieceKind.banner:
      // The pole is masonry's business; the cloth flies, and flying things are
      // drawn after the town is standing.
      return [
        Solid(
          i,
          boxFaces(
            piece.cx - 0.045,
            y0,
            piece.cz - 0.045,
            piece.cx + 0.045,
            y1,
            piece.cz + 0.045,
            Surface.own,
            ao: 0.9,
            tint: 0xFF6B573F,
          ),
        ),
      ];

    case PieceKind.sail:
      // El eje: un madero que va **desde dentro de la torre hasta las aspas**.
      //
      // Era un dado de veintidós centímetros de fondo puesto en el plano de
      // las aspas, y por eso lo que giraba parecía colgado del aire: entre el
      // dado y la pared no había nada. Ahora es un madero que llega desde el
      // disco hasta la pared de la torre.
      //
      // **Hasta la pared y ni un milímetro dentro.** Acá no hay z-buffer: el
      // orden sale de cortar el pueblo por planos, y dos cuerpos que se
      // interpenetran no tienen plano que los separe — el eje metido en la
      // fábrica hacía que las aspas se pintaran por encima de la torre y se
      // vieran a través de ella desde el otro lado, que es justo lo que vigila
      // `sail_test.dart`. Así que se queda a cinco milímetros de la cara del
      // último piso del fuste, que a esta escala no se ve y a la vez deja el
      // plano libre.
      final r = (y1 - y0) / 2;
      final cy = y0 + r;
      // Hacia atrás (−z) salvo que miren adelante: ver `Mason.sails`.
      final lado = piece.alongX ? -1.0 : 1.0;
      final disco = piece.cz + lado * 0.16;
      final ejeA = disco - lado * 0.10, ejeB = disco - lado * 0.52;
      return [
        Solid(
          i,
          boxFaces(
            piece.cx - r * 0.14,
            cy - r * 0.14,
            math.min(ejeA, ejeB),
            piece.cx + r * 0.14,
            cy + r * 0.14,
            math.max(ejeA, ejeB),
            Surface.own,
            ao: 0.88,
            tint: 0xFF5A4835,
          ),
        ),
      ];

    case PieceKind.field:
    case PieceKind.water:
      // Ploughed rows and standing water are sheets lying on the ground that
      // move with the wind. They carry no volume and nothing stands on them.
      return const [];
  }
}

/// True when a piece has something that moves, drawn after the masonry.
/// What a plot has on it that nobody earned.
///
/// A kitchen garden and a tree. Neither is a piece: see `TownCharacter.gardens`
/// for why. Both are built as closed solids rather than as ground sheets,
/// because a sheet on the ground is only ever drawn along the wind's own path
/// and this is furniture, not weather.
///
/// Everything here names its own colour. Town furniture is painted by a
/// simpler road through the renderer than a piece is — one that asks the facet
/// what colour it is instead of asking the house it belongs to — so a facet
/// that does not say comes out the grey of nothing in particular, which is
/// what a vegetable bed and an oak both were until they were looked at.
class Yard {
  const Yard._();

  static const int _bark = 0xFF6B573F;
  static const List<int> _greens = [
    0xFF5E7040,
    0xFF6B7A42,
    0xFF54663C,
    0xFF77854C,
  ];

  /// Three raised beds and a pair of stakes. Read from above — which is how
  /// this town is nearly always read — that is a kitchen garden, and a
  /// ploughed field is not: a field is a shape in the distance, a garden is
  /// beds you could walk between.
  static List<Solid> gardenAt(double cx, double cz, double size, int seed) {
    final out = <Solid>[];
    const rows = 3;
    final wide = size * 0.84, deep = size * 0.84;
    final gap = deep / rows;
    for (var r = 0; r < rows; r++) {
      final z = cz - deep / 2 + gap * (r + 0.5);
      final h = size * (0.16 + hash01(seed, 60 + r) * 0.12);
      final w = wide * (0.74 + hash01(seed, 70 + r) * 0.24);
      out.add(
        Solid(
          -1,
          boxFaces(
            cx - w / 2,
            0,
            z - gap * 0.32,
            cx + w / 2,
            h,
            z + gap * 0.32,
            // Hoja y no «color propio»: así la huerta sigue el calendario
            // del año como cualquier otra hoja del valle, en vez de quedarse
            // verde primavera bajo la nieve.
            Surface.leaf,
            ao: 0.94,
            tint: _greens[(seed + r) & 3],
          ),
        ),
      );
    }
    // Two stakes on the corners: what says somebody keeps this, rather than
    // that the weeds happen to have come up in rows.
    for (var k = 0; k < 2; k++) {
      final x = cx + (k == 0 ? -1 : 1) * wide * 0.5;
      out.add(
        Solid(
          -1,
          boxFaces(
            x - 0.035,
            0,
            cz - deep * 0.5 - 0.035,
            x + 0.035,
            size * (0.38 + hash01(seed, 80 + k) * 0.16),
            cz - deep * 0.5 + 0.035,
            Surface.own,
            ao: 0.88,
            tint: _bark,
          ),
        ),
      );
    }
    return out;
  }

  /// One tree over the plot: a trunk and two boxes of leaves, the same tree a
  /// churchyard yew is, because a tree is a tree.
  static List<Solid> treeAt(double cx, double cz, double size, int seed) {
    final ht = size * (1.6 + hash01(seed, 90) * 0.8);
    final w = size * (0.80 + hash01(seed, 91) * 0.34);
    final trunk = w * 0.16;
    final leaf = _greens[seed & 3];
    return [
      Solid(
        -1,
        boxFaces(
          cx - trunk / 2,
          0,
          cz - trunk / 2,
          cx + trunk / 2,
          ht * 0.44,
          cz + trunk / 2,
          Surface.own,
          ao: 0.85,
          tint: _bark,
        ),
      ),
      Solid(
        -1,
        boxFaces(
          cx - w * 0.41,
          ht * 0.38,
          cz - w * 0.41,
          cx + w * 0.41,
          ht * 0.76,
          cz + w * 0.41,
          Surface.leaf,
          ao: 0.96,
          tint: leaf,
        ),
      ),
      Solid(
        -1,
        boxFaces(
          cx - w * 0.27,
          ht * 0.72,
          cz - w * 0.27,
          cx + w * 0.27,
          ht,
          cz + w * 0.27,
          Surface.leaf,
          ao: 1.0,
          tint: _greens[(seed + 1) & 3],
        ),
      ),
    ];
  }
}

bool hasWeather(PieceKind k) =>
    k == PieceKind.field ||
    k == PieceKind.water ||
    k == PieceKind.sail ||
    k == PieceKind.banner;

// --------------------------------------------------------------- the shapes

/// The six faces of a box, wound counter-clockwise seen from outside.
List<Facet> boxFaces(
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
  Surface s, {
  double ao = 1.0,
  int? tint,
  double top = 1.0,
}) => [
  Facet(
    [V3(x0, y0, z1), V3(x1, y0, z1), V3(x1, y1, z1), V3(x0, y1, z1)],
    const V3(0, 0, 1),
    s,
    ao: ao,
    tint: tint,
  ),
  Facet(
    [V3(x1, y0, z0), V3(x0, y0, z0), V3(x0, y1, z0), V3(x1, y1, z0)],
    const V3(0, 0, -1),
    s,
    ao: ao,
    tint: tint,
  ),
  Facet(
    [V3(x1, y0, z1), V3(x1, y0, z0), V3(x1, y1, z0), V3(x1, y1, z1)],
    const V3(1, 0, 0),
    s,
    ao: ao * 0.94,
    tint: tint,
  ),
  Facet(
    [V3(x0, y0, z0), V3(x0, y0, z1), V3(x0, y1, z1), V3(x0, y1, z0)],
    const V3(-1, 0, 0),
    s,
    ao: ao * 0.94,
    tint: tint,
  ),
  Facet(
    [V3(x0, y1, z1), V3(x1, y1, z1), V3(x1, y1, z0), V3(x0, y1, z0)],
    const V3(0, 1, 0),
    s,
    ao: ao * top,
    tint: tint,
  ),
  Facet(
    [V3(x0, y0, z0), V3(x1, y0, z0), V3(x1, y0, z1), V3(x0, y0, z1)],
    const V3(0, -1, 0),
    s,
    ao: ao * 0.55,
    tint: tint,
  ),
];

/// Un prisma recto de base cualquiera, cerrado.
///
/// La base va en sentido antihorario vista desde arriba. Sirve para lo que no
/// es una caja y tampoco un tejado: el enlosado octogonal de la plaza. Se cierra con su tapa y su suelo como todo lo demás, que es lo
/// que permite descartar las caras traseras sin mirar nada más.
List<Facet> prismFaces(
  List<(double, double)> base,
  double y0,
  double y1,
  Surface s, {
  double ao = 1.0,
  int? tint,
  double top = 1.0,
}) {
  var mx = 0.0, mz = 0.0;
  for (final (x, z) in base) {
    mx += x;
    mz += z;
  }
  final mid = V3(mx / base.length, (y0 + y1) / 2, mz / base.length);
  final out = <Facet>[
    Facet(
      [for (final (x, z) in base) V3(x, y1, z)],
      const V3(0, 1, 0),
      s,
      ao: ao * top,
      tint: tint,
    ),
    Facet(
      [for (final (x, z) in base.reversed) V3(x, y0, z)],
      const V3(0, -1, 0),
      s,
      ao: ao * 0.55,
      tint: tint,
    ),
  ];
  for (var i = 0; i < base.length; i++) {
    final (x0, z0) = base[i];
    final (x1, z1) = base[(i + 1) % base.length];
    final v = [V3(x0, y0, z0), V3(x1, y0, z1), V3(x1, y1, z1), V3(x0, y1, z0)];
    out.add(
      Facet(
        v,
        Facet.normalOf(v, away: mid),
        s,
        ao: ao * 0.94,
        tint: tint,
      ),
    );
  }
  return out;
}

/// Gira un punto sobre el eje vertical que pasa por `(cx, cz)`.
///
/// El ángulo se mide de manera que una cara que miraba a `+z` acaba mirando a
/// `(sin a, 0, cos a)`, que es como se piensa cuando lo que se quiere es
/// «que mire hacia allá».
V3 turnedAt(V3 v, double cx, double cz, double sinA, double cosA) {
  final dx = v.x - cx, dz = v.z - cz;
  return V3(cx + dx * cosA + dz * sinA, v.y, cz - dx * sinA + dz * cosA);
}

/// Lo mismo, para una lista entera de sólidos y con sus normales.
///
/// **Y sus normales**, que es el punto. Todo lo que hay aguas abajo —qué caras
/// se descartan, por dónde se corta el árbol, en qué orden sale todo— está
/// construido sobre que la normal de una cara diga de verdad dónde está su
/// plano. Girar los vértices y dejar la normal quieta no es un error de
/// sombreado: es una mentira sobre la geometría.
///
/// Se construye el mueble mirando a `+z`, como si estuviera solo en el mundo,
/// y se gira al plantarlo. Escribir cada caja ya torcida habría sido escribir
/// ocho veces la misma trigonometría.
/// Un tronco de pirámide: [below] abajo, [above] arriba, del mismo número de
/// lados y en el mismo orden. Una taza, un cuenco: lo que se abre al subir.
List<Facet> frustumFaces(
  List<(double, double)> below,
  List<(double, double)> above,
  double y0,
  double y1,
  Surface s, {
  double ao = 1.0,
  int? tint,
}) {
  var mx = 0.0, mz = 0.0;
  for (final (x, z) in above) {
    mx += x;
    mz += z;
  }
  final mid = V3(mx / above.length, (y0 + y1) / 2, mz / above.length);
  final out = <Facet>[
    Facet(
      [for (final (x, z) in above) V3(x, y1, z)],
      const V3(0, 1, 0),
      s,
      ao: ao,
      tint: tint,
    ),
    Facet(
      [for (final (x, z) in below.reversed) V3(x, y0, z)],
      const V3(0, -1, 0),
      s,
      ao: ao * 0.55,
      tint: tint,
    ),
  ];
  for (var i = 0; i < below.length; i++) {
    final j = (i + 1) % below.length;
    final v = [
      V3(below[i].$1, y0, below[i].$2),
      V3(below[j].$1, y0, below[j].$2),
      V3(above[j].$1, y1, above[j].$2),
      V3(above[i].$1, y1, above[i].$2),
    ];
    out.add(
      Facet(
        v,
        Facet.normalOf(v, away: mid),
        s,
        ao: ao * 0.80,
        tint: tint,
      ),
    );
  }
  return out;
}

List<Solid> turnedSolids(
  List<Solid> solids,
  double cx,
  double cz,
  double angle,
) {
  final sinA = math.sin(angle), cosA = math.cos(angle);
  if (sinA.abs() < 1e-9 && cosA > 0) return solids;
  Facet turn(Facet f) => Facet(
    [for (final v in f.v) turnedAt(v, cx, cz, sinA, cosA)],
    turnedAt(V3(cx + f.n.x, f.n.y, cz + f.n.z), cx, cz, sinA, cosA) -
        V3(cx, 0, cz),
    f.surface,
    ao: f.ao,
    tint: f.tint,
    decals: f.decals == null ? null : [for (final d in f.decals!) turn(d)],
  );
  return [
    for (final s in solids) Solid(s.piece, [for (final f in s.faces) turn(f)]),
  ];
}

/// Un anillo recto: un brocal, un pretil, cualquier pared que rodee algo.
///
/// Sale en trozos y no de una pieza porque una pieza con un agujero en medio
/// no es un poliedro convexo ni se cierra con una tapa: cada tramo es su
/// propia caja torcida, cerrada por sí misma, y juntos hacen el anillo. Y es
/// lo que hace falta para que se vea lo que hay dentro — un brocal macizo con
/// agua debajo es un brocal macizo, y el agua no existe.
List<Solid> ringSolids(
  double cx,
  double cz,
  double rIn,
  double rOut,
  double y0,
  double y1,
  Surface s, {
  int sides = 8,
  double ao = 1.0,
  int? tint,
}) {
  final out = <Solid>[];
  // Cada tramo se mete un pelo en el de al lado. Cara de junta contra cara de
  // junta, en el mismo plano, el orden de pintado no sabía cuál iba delante y
  // a veces la ponía sobre el césped: en cada vértice de la plaza asomaba una
  // raya de piedra. Metida dentro del tramo vecino, la tapa él.
  const solape = 0.004;
  for (var k = 0; k < sides; k++) {
    final a0 = math.pi / sides + k * 2 * math.pi / sides - solape;
    final a1 = math.pi / sides + (k + 1) * 2 * math.pi / sides + solape;
    (double, double) at(double r, double a) =>
        (cx + r * math.cos(a), cz - r * math.sin(a));
    final (xi0, zi0) = at(rIn, a0);
    final (xi1, zi1) = at(rIn, a1);
    final (xo0, zo0) = at(rOut, a0);
    final (xo1, zo1) = at(rOut, a1);
    out.add(
      Solid(
        -1,
        hexFaces(
          [
            V3(xi0, y0, zi0),
            V3(xo0, y0, zo0),
            V3(xo1, y0, zo1),
            V3(xi1, y0, zi1),
            V3(xi0, y1, zi0),
            V3(xo0, y1, zo0),
            V3(xo1, y1, zo1),
            V3(xi1, y1, zi1),
          ],
          s,
          ao: ao,
          tint: tint,
        ),
      ),
    );
  }
  return out;
}

/// Una caja torcida: ocho esquinas y seis caras, cerrada.
///
/// Los cuatro primeros son la cara de abajo en sentido antihorario vista desde
/// arriba, y los cuatro siguientes la de arriba, cada uno sobre el suyo. Es lo
/// que hace falta para una tabla inclinada, que no es una caja y no vale fingir que lo es: una
/// normal que no sea perpendicular a su propia cara es una mentira sobre dónde
/// está el plano de la cara, y de eso cuelga todo el orden de pintado.
List<Facet> hexFaces(
  List<V3> c,
  Surface s, {
  double ao = 1.0,
  int? tint,
  double top = 1.0,
}) {
  assert(c.length == 8);
  var mx = 0.0, my = 0.0, mz = 0.0;
  for (final v in c) {
    mx += v.x;
    my += v.y;
    mz += v.z;
  }
  final mid = V3(mx / 8, my / 8, mz / 8);
  Facet side(List<V3> v, double shade) => Facet(
    v,
    Facet.normalOf(v, away: mid),
    s,
    ao: ao * shade,
    tint: tint,
  );
  return [
    side([c[4], c[5], c[6], c[7]], top),
    side([c[3], c[2], c[1], c[0]], 0.55),
    side([c[0], c[1], c[5], c[4]], 0.94),
    side([c[1], c[2], c[6], c[5]], 0.90),
    side([c[2], c[3], c[7], c[6]], 0.94),
    side([c[3], c[0], c[4], c[7]], 0.98),
  ];
}

/// A pitched roof: two slopes, two ends and the floor that closes it.
///
/// The floor is not decoration. Without it a roof is a shell, and a shell
/// cannot be back-face culled — which is exactly how half a roof used to
/// disappear depending on where you stood.
/// A roof in straw.
///
/// Thatch is not tile the colour of straw. Two things say so from across a
/// street, and both are shape: the eaves are a **fat lip** — half a metre of
/// packed straw with a blunt edge, not a tile's thin line — and the ridge is
/// **rounded over** rather than folded to an arris, because straw will not
/// hold an edge and the ridge is where a thatcher lays his thickest bundle.
///
/// So the cross-section is a hexagon, not a triangle: up the outside of the
/// lip, up the slope, across the flat of the ridge, and back down. Extruded
/// along the ridge with a cap at each end, it is a closed solid like
/// everything else here, which is the whole reason the renderer can be sure
/// which of its faces are seen.
List<Facet> thatchFaces(
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
  bool alongX,
) {
  final rise = y1 - y0;
  // Across the slope, the two numbers that make it straw: how deep the eaves
  // hang and how wide the ridge is rolled over.
  final across = alongX ? (z1 - z0) : (x1 - x0);
  final lip = math.min(rise * 0.30, across * 0.11);
  final roll = across * 0.06;
  final m = alongX ? (z0 + z1) / 2 : (x0 + x1) / 2;
  final r0 = m - roll, r1 = m + roll;
  final slope = (across / 2 - roll);
  final up = rise - lip;

  final out = <Facet>[];
  Facet face(List<V3> v, V3 n, Surface k, {double ao = 1.0, int data = 0}) =>
      Facet(v, n, k, ao: ao)..data = data;

  out.add(
    face(
      [V3(x0, y0, z0), V3(x1, y0, z0), V3(x1, y0, z1), V3(x0, y0, z1)],
      const V3(0, -1, 0),
      Surface.thatch,
      ao: 0.55,
    ),
  );

  if (alongX) {
    // the fat edge of the eaves, both sides
    out.add(
      face(
        [
          V3(x0, y0, z1),
          V3(x1, y0, z1),
          V3(x1, y0 + lip, z1),
          V3(x0, y0 + lip, z1),
        ],
        const V3(0, 0, 1),
        Surface.thatch,
        ao: 0.78,
        data: 1,
      ),
    );
    out.add(
      face(
        [
          V3(x1, y0, z0),
          V3(x0, y0, z0),
          V3(x0, y0 + lip, z0),
          V3(x1, y0 + lip, z0),
        ],
        const V3(0, 0, -1),
        Surface.thatch,
        ao: 0.72,
        data: 2,
      ),
    );
    // the two slopes
    out.add(
      face(
        [
          V3(x0, y0 + lip, z1),
          V3(x1, y0 + lip, z1),
          V3(x1, y1, r1),
          V3(x0, y1, r1),
        ],
        V3(0, slope, up).normalized,
        Surface.thatch,
        data: 3,
      ),
    );
    out.add(
      face(
        [
          V3(x1, y0 + lip, z0),
          V3(x0, y0 + lip, z0),
          V3(x0, y1, r0),
          V3(x1, y1, r0),
        ],
        V3(0, slope, -up).normalized,
        Surface.thatch,
        ao: 0.92,
        data: 4,
      ),
    );
    // the roll of the ridge
    out.add(
      face(
        [V3(x0, y1, r0), V3(x1, y1, r0), V3(x1, y1, r1), V3(x0, y1, r1)],
        const V3(0, 1, 0),
        Surface.thatch,
        data: 5,
      ),
    );
    // and a cap at each end
    for (final (x, n, ao) in [
      (x1, const V3(1, 0, 0), 0.86),
      (x0, const V3(-1, 0, 0), 0.80),
    ]) {
      out.add(
        face(
          [
            V3(x, y0, z0),
            V3(x, y0, z1),
            V3(x, y0 + lip, z1),
            V3(x, y1, r1),
            V3(x, y1, r0),
            V3(x, y0 + lip, z0),
          ],
          n,
          Surface.thatch,
          ao: ao,
          data: 6,
        ),
      );
    }
    return out;
  }

  out.add(
    face(
      [
        V3(x1, y0, z0),
        V3(x1, y0, z1),
        V3(x1, y0 + lip, z1),
        V3(x1, y0 + lip, z0),
      ],
      const V3(1, 0, 0),
      Surface.thatch,
      ao: 0.78,
      data: 1,
    ),
  );
  out.add(
    face(
      [
        V3(x0, y0, z1),
        V3(x0, y0, z0),
        V3(x0, y0 + lip, z0),
        V3(x0, y0 + lip, z1),
      ],
      const V3(-1, 0, 0),
      Surface.thatch,
      ao: 0.72,
      data: 2,
    ),
  );
  out.add(
    face(
      [
        V3(x1, y0 + lip, z0),
        V3(x1, y0 + lip, z1),
        V3(r1, y1, z1),
        V3(r1, y1, z0),
      ],
      V3(up, slope, 0).normalized,
      Surface.thatch,
      data: 3,
    ),
  );
  out.add(
    face(
      [
        V3(x0, y0 + lip, z1),
        V3(x0, y0 + lip, z0),
        V3(r0, y1, z0),
        V3(r0, y1, z1),
      ],
      V3(-up, slope, 0).normalized,
      Surface.thatch,
      ao: 0.92,
      data: 4,
    ),
  );
  out.add(
    face(
      [V3(r0, y1, z0), V3(r0, y1, z1), V3(r1, y1, z1), V3(r1, y1, z0)],
      const V3(0, 1, 0),
      Surface.thatch,
      data: 5,
    ),
  );
  for (final (z, n, ao) in [
    (z1, const V3(0, 0, 1), 0.86),
    (z0, const V3(0, 0, -1), 0.80),
  ]) {
    out.add(
      face(
        [
          V3(x0, y0, z),
          V3(x1, y0, z),
          V3(x1, y0 + lip, z),
          V3(r1, y1, z),
          V3(r0, y1, z),
          V3(x0, y0 + lip, z),
        ],
        n,
        Surface.thatch,
        ao: ao,
        data: 6,
      ),
    );
  }
  return out;
}

List<Facet> gableFaces(
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
  bool alongX,
) {
  final mx = (x0 + x1) / 2, mz = (z0 + z1) / 2;
  final rise = y1 - y0;
  final floor = Facet(
    [V3(x0, y0, z0), V3(x1, y0, z0), V3(x1, y0, z1), V3(x0, y0, z1)],
    const V3(0, -1, 0),
    Surface.tile,
    ao: 0.55,
  );
  if (alongX) {
    final run = (z1 - z0) / 2;
    return [
      Facet(
        [V3(x0, y0, z1), V3(x1, y0, z1), V3(x1, y1, mz), V3(x0, y1, mz)],
        V3(0, run, rise).normalized,
        Surface.tile,
      ),
      Facet(
        [V3(x1, y0, z0), V3(x0, y0, z0), V3(x0, y1, mz), V3(x1, y1, mz)],
        V3(0, run, -rise).normalized,
        Surface.tile,
        ao: 0.92,
      ),
      Facet(
        [V3(x1, y0, z1), V3(x1, y0, z0), V3(x1, y1, mz)],
        const V3(1, 0, 0),
        Surface.tile,
        ao: 0.86,
      ),
      Facet(
        [V3(x0, y0, z0), V3(x0, y0, z1), V3(x0, y1, mz)],
        const V3(-1, 0, 0),
        Surface.tile,
        ao: 0.86,
      ),
      floor,
    ];
  }
  final run = (x1 - x0) / 2;
  // The slope climbs `run` across and `rise` up, so its normal leans the other
  // way round: `rise` across and `run` up. Written the obvious way — the same
  // two numbers in the same order as the slope that carried them — every roof
  // whose ridge runs north to south has been lit as though it were shallow
  // when it is steep and steep when it is shallow, ever since there were
  // roofs. Only a test that checks a normal is square to its own face was ever
  // going to catch that; the eye never did.
  return [
    Facet(
      [V3(x1, y0, z0), V3(x1, y0, z1), V3(mx, y1, z1), V3(mx, y1, z0)],
      V3(rise, run, 0).normalized,
      Surface.tile,
    ),
    Facet(
      [V3(x0, y0, z1), V3(x0, y0, z0), V3(mx, y1, z0), V3(mx, y1, z1)],
      V3(-rise, run, 0).normalized,
      Surface.tile,
      ao: 0.92,
    ),
    Facet(
      [V3(x0, y0, z1), V3(x1, y0, z1), V3(mx, y1, z1)],
      const V3(0, 0, 1),
      Surface.tile,
      ao: 0.86,
    ),
    Facet(
      [V3(x1, y0, z0), V3(x0, y0, z0), V3(mx, y1, z0)],
      const V3(0, 0, -1),
      Surface.tile,
      ao: 0.86,
    ),
    floor,
  ];
}

/// A spire: four faces to a point, and the base that closes it.
List<Facet> spireFaces(
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  final mx = (x0 + x1) / 2, mz = (z0 + z1) / 2;
  final apex = V3(mx, y1, mz);
  final rise = y1 - y0;
  final rx = (x1 - x0) / 2, rz = (z1 - z0) / 2;
  return [
    Facet(
      [V3(x0, y0, z1), V3(x1, y0, z1), apex],
      V3(0, rz, rise).normalized,
      Surface.tile,
    ),
    Facet(
      [V3(x1, y0, z0), V3(x0, y0, z0), apex],
      V3(0, rz, -rise).normalized,
      Surface.tile,
      ao: 0.9,
    ),
    Facet(
      [V3(x1, y0, z1), V3(x1, y0, z0), apex],
      V3(rise, rx, 0).normalized,
      Surface.tile,
      ao: 0.95,
    ),
    Facet(
      [V3(x0, y0, z0), V3(x0, y0, z1), apex],
      V3(-rise, rx, 0).normalized,
      Surface.tile,
      ao: 0.95,
    ),
    Facet(
      [V3(x0, y0, z0), V3(x1, y0, z0), V3(x1, y0, z1), V3(x0, y0, z1)],
      const V3(0, -1, 0),
      Surface.tile,
      ao: 0.55,
    ),
  ];
}

/// A rounded cap: rings of quads narrowing to a point, on a closed base.
List<Facet> domeFaces(
  double cx,
  double cz,
  double w,
  double d,
  double y0,
  double y1,
) {
  const rings = 3, sides = 8;
  final rx = w / 2, rz = d / 2, rise = y1 - y0;
  V3 at(int ring, int i) {
    final t = ring / rings;
    final k = math.cos(t * math.pi / 2);
    // Wrapped, not run past the end: the eighth face has to close onto the
    // very same corner the first one started from, or the dome is a shell with
    // a hairline crack down it and nothing downstream can be sure it is shut.
    final a = (i % sides) * 2 * math.pi / sides;
    return V3(
      cx + math.cos(a) * rx * k,
      y0 + math.sin(t * math.pi / 2) * rise,
      cz + math.sin(a) * rz * k,
    );
  }

  final out = <Facet>[];
  final apex = V3(cx, y1, cz);
  // The middle of the dome's own base, so every face can be turned to look
  // away from it.
  final core = V3(cx, y0, cz);
  Facet shell(List<V3> v) =>
      Facet(v, Facet.normalOf(v, away: core), Surface.tile);
  for (var ring = 0; ring < rings; ring++) {
    for (var i = 0; i < sides; i++) {
      final a = at(ring, i), b = at(ring, i + 1);
      if (ring == rings - 1) {
        out.add(shell([a, b, apex]));
      } else {
        // Two triangles, not one quad. Four points on a curved surface are not
        // flat, and a face that is not flat has no plane — which is the one
        // thing everything after this needs it to have.
        final c = at(ring + 1, i + 1), d = at(ring + 1, i);
        out.add(shell([a, b, c]));
        out.add(shell([a, c, d]));
      }
    }
  }
  final base = <V3>[];
  for (var i = sides - 1; i >= 0; i--) {
    base.add(at(0, i));
  }
  out.add(Facet(base, const V3(0, -1, 0), Surface.tile, ao: 0.55));
  return out;
}

// ------------------------------------------------------------- the fiddly bits

/// A run of arches: the piers, the band they carry, and the shadow standing in
/// each opening, set back so the arch reads as a hole rather than a stripe.
List<Solid> _arcade(TownPiece piece, double y0, double y1) {
  final along = piece.alongX;
  final len = along ? piece.w : piece.d;
  final n = clampD(len / 0.95, 1, 8).round();
  final ht = y1 - y0;
  final pierW = len / n * 0.34;
  final step = len / n;
  final start = (along ? piece.x0 : piece.z0) + step / 2;
  final headY = y0 + ht * 0.72;
  final out = <Solid>[
    Solid(
      piece.index,
      boxFaces(
        piece.x0,
        headY,
        piece.z0,
        piece.x1,
        y1,
        piece.z1,
        Surface.stone,
      ),
    ),
  ];
  for (var i = 0; i <= n; i++) {
    final c = start - step / 2 + i * step;
    final w = along ? pierW : piece.w;
    final d = along ? piece.d : pierW;
    final ccx = along ? c : piece.cx;
    final ccz = along ? piece.cz : c;
    out.add(
      Solid(
        piece.index,
        boxFaces(
          ccx - w / 2,
          y0,
          ccz - d / 2,
          ccx + w / 2,
          headY,
          ccz + d / 2,
          Surface.stone,
          ao: 0.92,
        ),
      ),
    );
  }
  const set = 0.035;
  for (var i = 0; i < n; i++) {
    final c = start + i * step;
    final gap = step - pierW;
    final w = along ? gap : piece.w - set * 2;
    final d = along ? piece.d - set * 2 : gap;
    final ccx = along ? c : piece.cx;
    final ccz = along ? piece.cz : c;
    out.add(
      Solid(
        piece.index,
        boxFaces(
          ccx - w / 2,
          y0,
          ccz - d / 2,
          ccx + w / 2,
          headY,
          ccz + d / 2,
          Surface.hollow,
          ao: 0.7,
        ),
      ),
    );
  }
  return out;
}

/// A water wheel: a closed ring of chords, the paddles standing out of it, and
/// the hub.
List<Solid> _wheel(TownPiece piece, double y0, double y1) {
  final r = (y1 - y0) / 2;
  final cy = y0 + r;
  final cx = piece.cx, cz = piece.cz;
  final flat = piece.alongX;
  const spokes = 12;
  final thick = r * 0.16;
  final out = <Solid>[];

  void slab(
    double ccx,
    double ccz,
    double w,
    double d,
    double a,
    double b,
    int tint,
    double ao,
  ) {
    out.add(
      Solid(
        piece.index,
        boxFaces(
          ccx - w / 2,
          a,
          ccz - d / 2,
          ccx + w / 2,
          b,
          ccz + d / 2,
          Surface.own,
          ao: ao,
          tint: tint,
        ),
      ),
    );
  }

  for (var i = 0; i < spokes; i++) {
    final a = (i + 0.5) * 2 * math.pi / spokes;
    final px = math.cos(a) * r * 0.88, py = math.sin(a) * r * 0.88;
    final tangential = math.max(r * 2 * math.pi / spokes * 0.62, 0.08);
    final horiz = math.sin(a).abs() * tangential + math.cos(a).abs() * r * 0.16;
    final vert = math.cos(a).abs() * tangential + math.sin(a).abs() * r * 0.16;
    slab(
      flat ? cx + px : cx,
      flat ? cz : cz + px,
      flat ? horiz : thick,
      flat ? thick : horiz,
      cy + py - vert / 2,
      cy + py + vert / 2,
      0xFF8A7355,
      0.98,
    );
  }
  for (var i = 0; i < spokes ~/ 2; i++) {
    final a = i * 4 * math.pi / spokes;
    final px = math.cos(a) * r * 0.62, py = math.sin(a) * r * 0.62;
    slab(
      flat ? cx + px : cx,
      flat ? cz : cz + px,
      flat ? r * 0.5 : thick * 1.5,
      flat ? thick * 1.5 : r * 0.5,
      cy + py - r * 0.09,
      cy + py + r * 0.09,
      0xFF6E5A42,
      0.9,
    );
  }
  slab(
    cx,
    cz,
    flat ? r * 0.3 : thick * 1.4,
    flat ? thick * 1.4 : r * 0.3,
    cy - r * 0.15,
    cy + r * 0.15,
    0xFF6E5A42,
    0.88,
  );
  return out;
}

/// Windows, hung on the walls they belong to.
///
/// They are not faces of their own with a depth to be argued over: they are
/// carried by the wall's own face and painted the instant after it. A window
/// cannot fight its wall for depth when the question is never asked, which is
/// the end of the flicker that used to come and go as the camera swung round.
/// The windows of one storey.
///
/// How many and how big is where a wall says how thick it is. There is no
/// thickness to a wall in this world — a house is a closed box — so a thick
/// one is read the way a real one is: the opening is narrower, and it is set
/// back far enough to be ringed by its own shadow. A frontier town on the
/// Marca would rather have wall than window and gets both; on the Costa the
/// glass is almost flush and there is twice as much of it.
void _hangWindows(
  List<Facet> faces,
  double y0,
  double y1,
  TownCharacter? place,
) {
  final h = y1 - y0;
  if (h < 0.5) return;
  final thick = place?.wallThick ?? 0.0;
  final gap = place?.windowGap ?? 1.0;

  // Cuántas filas de ventanas lleva este cuerpo.
  //
  // Una por cuerpo mientras el cuerpo mida lo que mide una planta, que es como
  // está construido todo lo que hay hoy. Pero un cuerpo de cinco metros con
  // una sola fila de ventanas tiene ventanas de dos metros de alto, y entonces
  // deja de leerse como alto y pasa a leerse como un muro normal visto de
  // cerca. Un edificio se ve grande porque tiene muchas filas de ventanas
  // chicas, no una grande.
  //
  // El umbral está donde está para no tocar nada de lo que ya estaba: una
  // planta corriente mide entre uno y uno y medio, así que ninguna de las seis
  // regiones llega a dos filas. Está de antemano, para lo que venga.
  final filas = math.max(1, (h / 2.6).floor());
  final alto = h / filas;
  final hw = 0.15 * (1 - 0.28 * thick);
  for (final f in faces) {
    if (f.n.y.abs() > 0.01) continue;
    final onZ = f.n.z.abs() > 0.5;
    // The wall's own span, pulled in from its corners.
    var lo = double.infinity, hi = -double.infinity, out = 0.0;
    for (final p in f.v) {
      final t = onZ ? p.x : p.z;
      if (t < lo) lo = t;
      if (t > hi) hi = t;
      out = onZ ? p.z : p.x;
    }
    lo += 0.2;
    hi -= 0.2;
    final span = hi - lo;
    if (span < 0.5) continue;
    final n = math.max(1, (span / (0.62 * gap)).floor());
    final decals = <Facet>[];
    for (var fila = 0; fila < filas; fila++) {
      final base = y0 + alto * fila;
      final wy0 = base + alto * 0.34, wy1 = base + alto * 0.74;
      for (var i = 0; i < n; i++) {
        final c = lo + span * (i + 0.5) / n;
        List<V3> rect(double a, double b, double p0, double p1) => onZ
            ? [V3(a, p0, out), V3(b, p0, out), V3(b, p1, out), V3(a, p1, out)]
            : [V3(out, p0, a), V3(out, p0, b), V3(out, p1, b), V3(out, p1, a)];
        // Sin el derrame alrededor: era un marco de un color casi igual al de
        // la ventana, y de lejos ensuciaba más de lo que contaba. La ventana
        // es un solo color.
        decals.add(
          Facet(rect(c - hw, c + hw, wy0, wy1), f.n, Surface.window)..data = i,
        );
        // Two planks nailed across it, drawn only once the place has been empty
        // a while. The geometry is always here; whether it is painted is the
        // renderer's business, because neglect changes by the day and stone
        // does not.
        for (var k = 0; k < 2; k++) {
          final py = wy0 + (wy1 - wy0) * (k == 0 ? 0.28 : 0.66);
          final th = (wy1 - wy0) * 0.13;
          decals.add(
            Facet(
              rect(c - hw * 1.25, c + hw * 1.25, py - th, py + th),
              f.n,
              Surface.plank,
            )..data = i,
          );
        }
      }
    }
    if (decals.isEmpty) continue;
    final at = faces.indexOf(f);
    faces[at] = Facet(
      f.v,
      f.n,
      f.surface,
      ao: f.ao,
      tint: f.tint,
      decals: decals,
    );
  }
}

/// The notice board in the plaza.
///
/// Not a piece and never earned: the plots are laid out around a crossing at
/// the middle of the town and this stands in it, from the first achievement
/// on. A town that made you pay an achievement for the place where it tells
/// you things would be charging you to read your own handwriting.
/// Las ocho esquinas de una caja medida en el origen, llevadas a su sitio.
///
/// Para el tablón: se levanta ya girado, así que
/// una caja medida sobre el mueble puesto en el origen vale para el mismo
/// mueble en cualquier plaza con sólo sumarle dónde está esa plaza.
List<V3> _cornersOf(Aabb b, double cx, double cz) => [
  for (final x in [b.x0 + cx, b.x1 + cx])
    for (final y in [b.y0, b.y1])
      for (final z in [b.z0 + cz, b.z1 + cz]) V3(x, y, z),
];

class NoticeBoard {
  /// Half the width of the plank people read.
  /// Two thirds of a metre across and shoulder high, near enough — smaller
  /// than a house wall and bigger than the thumb that has to find it.
  static const double reach = 0.31;
  static const double low = 0.50, high = 0.92;
  static const double _post = 0.06, _top = 0.98;

  /// Dónde queda dentro de la plaza, medido desde su centro.
  ///
  /// A un lado y no en medio: en medio está la fuente. El desplazamiento lo aplica esta clase y no quien la llama, así que
  /// todo el que pregunte por el tablón pasa el centro del pueblo y no tiene
  /// que saber nada de esto.
  /// A la izquierda de la fuente, mirando hacia afuera. Sale del radio de la
  /// plaza y no de un número suelto: si la plaza crece, el tablón se corre con
  /// ella en vez de quedarse pegado a la fuente.
  static double get offX => -TownLayout.plazaReach * Plaza.boardOut;
  static double get offZ => TownLayout.plazaReach * Plaza.boardOut;

  static double xAt(double cx) => cx + offX;
  static double zAt(double cz) => cz + offZ;

  /// Hacia dónde mira: a la fuente.
  ///
  /// Estaba de cara al norte y de espaldas a la plaza, que es donde está la
  /// gente. Un tablón se planta mirando al sitio desde el que se lee, y el
  /// sitio desde el que se lee una plaza es la plaza. Sale de dónde está
  /// puesto y no de un número aparte: si se mueve, se gira solo.
  static double get turn => math.atan2(-offX, -offZ);

  /// The four corners of the plank, front face, counter-clockwise from the
  /// bottom left. The town's mark goes on it and a finger lands on it, and
  /// both want the same rectangle.
  static List<V3> faceAt(double cx, double cz) {
    final x = xAt(cx), z = zAt(cz);
    final a = turn, sinA = math.sin(a), cosA = math.cos(a);
    return [
      for (final v in [
        V3(x - reach, low, z + 0.05),
        V3(x + reach, low, z + 0.05),
        V3(x + reach, high, z + 0.05),
        V3(x - reach, high, z + 0.05),
      ])
        turnedAt(v, x, z, sinA, cosA),
    ];
  }

  /// Las ocho esquinas de la caja que ocupa el mueble **entero**: los postes
  /// desde el suelo, la plancha y el tejadillo.
  ///
  /// La plancha sola no sirve para encontrarlo con el dedo. Mira a la fuente y
  /// la cámara se planta en otro ángulo, así que de lo que se ve es el canto; y
  /// además mide medio metro de alto, cuando el mueble mide uno. Entre las dos
  /// cosas, en un pueblo crecido —la cámara se aleja con el radio— el blanco
  /// bajaba de doce píxeles por los dos lados y se descartaba entero: desde las
  /// seiscientas piezas el tablón no se podía tocar. La caja del mueble es el doble de alta y no depende de hacia
  /// dónde mire.
  ///
  /// Se mide una sola vez, de un mueble levantado en el origen, y se mueve con
  /// sumas: lo que ocupa no cambia nunca, sólo dónde está.
  static final Aabb _extent = Aabb.of([
    for (final s in solidsAt(0, 0)) ...s.faces,
  ])!;

  static List<V3> boxAt(double cx, double cz) => _cornersOf(_extent, cx, cz);

  /// Cuántas hojas caben en la plancha: dos filas de cinco, las mismas que
  /// tiene el tablón de cerca, para que la silueta se corresponda con lo que
  /// hay clavado de verdad.
  static const int rows = 2, cols = 5;
  static const int capacity = rows * cols;

  /// The plank, with the sheets that are actually pinned to it.
  ///
  /// The sheets are geometry and not a picture painted over the town, so a
  /// house standing between you and the board hides them the way it hides
  /// everything else. From across the plaza that is all a notice board is:
  /// pale paper on dark wood.
  ///
  /// [sheets] son los huecos ocupados del tablón de cerca, los mismos y en el
  /// mismo sitio. Así la plaza dice de lejos lo que se ve al acercarse —medio
  /// lleno se ve medio lleno, y con los papeles donde están— en vez de tener
  /// tres papeles de adorno que no querían decir nada.
  static List<Facet> _plank(double cx, double cz, int tint, List<int> sheets) {
    final faces = boxFaces(
      cx - reach,
      low,
      cz - 0.05,
      cx + reach,
      high,
      cz + 0.05,
      Surface.own,
      ao: 1.0,
      tint: tint,
    );
    const paper = 0xFFE9DCBC;
    // El hueco útil de la plancha, y una rejilla de dos por cinco dentro.
    const aire = 0.035;
    final usableW = (reach - aire) * 2, usableH = high - low - aire * 2;
    final colW = usableW / cols, rowH = usableH / rows;
    final w = colW * 0.36, h = w / 1.3;
    final papeles = <Facet>[];
    for (final hueco in sheets) {
      if (hueco < 0 || hueco >= capacity) continue;
      final row = hueco % rows, col = hueco ~/ rows;
      final mx = cx - reach + aire + (col + 0.5) * colW;
      final my = low + aire + (rows - 1 - row + 0.5) * rowH;
      papeles.add(
        Facet(
          [
            V3(mx - w, my - h, cz + 0.05),
            V3(mx + w, my - h, cz + 0.05),
            V3(mx + w, my + h, cz + 0.05),
            V3(mx - w, my + h, cz + 0.05),
          ],
          const V3(0, 0, 1),
          Surface.own,
          ao: 1.06,
          tint: paper,
        ),
      );
    }
    for (var i = 0; i < faces.length; i++) {
      if (faces[i].n.z < 0.9) continue;
      faces[i] = Facet(
        faces[i].v,
        faces[i].n,
        faces[i].surface,
        ao: faces[i].ao,
        tint: faces[i].tint,
        decals: papeles,
      );
    }
    return faces;
  }

  /// Sólo los papeles, ya girados con el tablón.
  ///
  /// Para poder cambiarlos de hueco sin tocar el pueblo: son calcomanías sobre
  /// la cara de la plancha, así que mover uno no mueve geometría ninguna.
  static List<Facet> sheetsAt(double cx, double cz, List<int> sheets) {
    for (final s in solidsAt(cx, cz, sheets: sheets)) {
      for (final f in s.faces) {
        final d = f.decals;
        if (d != null) return d;
      }
    }
    return const [];
  }

  static List<Solid> solidsAt(
    double cxIn,
    double czIn, {
    List<int> sheets = const [0, 3, 6],
  }) {
    final cx = xAt(cxIn), cz = zAt(czIn);
    const wood = 0xFF6B573F;
    const plank = 0xFFC9B896;
    const shingle = 0xFF8A7355;
    Solid post(double at) => Solid(
      -1,
      boxFaces(
        cx + at - _post / 2,
        0,
        cz - _post / 2,
        cx + at + _post / 2,
        _top,
        cz + _post / 2,
        Surface.own,
        ao: 0.88,
        tint: wood,
      ),
    );

    return turnedSolids(
      [
        post(-reach + _post),
        post(reach - _post),
        Solid(-1, _plank(cx, cz, plank, sheets)),
        // A little roof, because paper left out in the rain is not a notice.
        Solid(
          -1,
          gableFaces(
                cx - reach - 0.09,
                high,
                cz - 0.17,
                cx + reach + 0.09,
                high + 0.17,
                cz + 0.17,
                true,
              )
              .map((f) => Facet(f.v, f.n, Surface.own, ao: f.ao, tint: shingle))
              .toList(),
        ),
      ],
      cx,
      cz,
      turn,
    );
  }
}

/// El banco de la plaza: del otro lado de la fuente, frente al tablón, y
/// mirándola.
///
/// Lo puso el consejero, que es el único que se sienta en él a mirar el agua
/// (ver `Townsfolk.sage`). Madera y nada más: un asiento, cuatro patas y un
/// respaldo bajo. Se construye mirando a `+z` y se gira al plantarlo, igual
/// que el tablón.
class PlazaBench {
  /// Lo que se aparta del centro de la plaza, en partes de su radio.
  static const double out = 0.70;

  /// Medio largo del asiento y medio fondo.
  static const double half = 0.42, depth = 0.13;

  /// A qué altura queda el asiento sobre el césped de la plaza.
  static const double seat = 0.22;

  static double get offX =>
      TownLayout.plazaReach * out * math.cos(-math.pi / 4);
  static double get offZ =>
      TownLayout.plazaReach * out * math.sin(-math.pi / 4);
  static double xAt(double cx) => cx + offX;
  static double zAt(double cz) => cz + offZ;

  /// Hacia dónde mira: a la fuente.
  static double get turn => math.atan2(-offX, -offZ);

  /// La altura del asiento en el mundo.
  static double get seatY => Plaza.lawnTop + seat;

  /// Dónde se sienta cada uno: [lado] -1 es la mitad izquierda —la del
  /// consejero—, 1 la derecha —la del maestro de obras—, mirando desde el
  /// banco hacia la fuente.
  static (double, double) seatAt(double cx, double cz, int lado) {
    const corre = 0.17;
    final a = turn;
    return (
      xAt(cx) + math.cos(a) * corre * lado,
      zAt(cz) - math.sin(a) * corre * lado,
    );
  }

  /// El paso de delante de un asiento: donde se para al llegar y al irse.
  static (double, double) frontOf((double, double) asiento) {
    const delante = depth + 0.16;
    return (
      asiento.$1 + math.sin(turn) * delante,
      asiento.$2 + math.cos(turn) * delante,
    );
  }

  static List<Solid> solidsAt(double cxIn, double czIn) {
    final cx = xAt(cxIn), cz = zAt(czIn);
    const madera = 0xFF7A5E40;
    const oscura = 0xFF5E4630;
    final y0 = Plaza.lawnTop;
    Solid caja(
      double x0,
      double ya,
      double z0,
      double x1,
      double yb,
      double z1,
      int tint,
      double ao,
    ) => Solid(
      -1,
      boxFaces(
        cx + x0,
        ya,
        cz + z0,
        cx + x1,
        yb,
        cz + z1,
        Surface.own,
        ao: ao,
        tint: tint,
      ),
    );
    const pata = 0.035;
    return turnedSolids(
      [
        for (final x in [-half + 0.06, half - 0.06])
          for (final z in [-depth + 0.03, depth - 0.03])
            caja(
              x - pata,
              y0,
              z - pata,
              x + pata,
              y0 + seat - 0.035,
              z + pata,
              oscura,
              0.86,
            ),
        // El asiento.
        caja(
          -half,
          y0 + seat - 0.035,
          -depth,
          half,
          y0 + seat,
          depth,
          madera,
          1,
        ),
        // Los dos postes del respaldo, y la tabla.
        for (final x in [-half + 0.06, half - 0.06])
          caja(
            x - pata,
            y0 + seat,
            -depth,
            x + pata,
            y0 + seat + 0.24,
            -depth + 0.045,
            oscura,
            0.9,
          ),
        caja(
          -half,
          y0 + seat + 0.12,
          -depth - 0.005,
          half,
          y0 + seat + 0.24,
          -depth + 0.035,
          madera,
          0.96,
        ),
      ],
      cx,
      cz,
      turn,
    );
  }
}

/// El taller del maestro de obras, en la plaza.
///
/// No es una pieza ni se gana: llega solo, el día en que el pueblo va a
/// empezar su primera obra, y se queda. Es de donde sale el maestro con la
/// carretilla cuando hay obra, y adonde vuelve a martillar cuando no la hay.
///
/// Un galpón chico de madera sobre un zócalo de piedra, con su techo a dos
/// aguas y la puerta mirando a la fuente; a su derecha la mesa de trabajo,
/// que es donde martilla. Del lado de la
/// plaza en que no hay nada: el tablón y el banco están en la otra diagonal.
class PlazaWorkshop {
  /// Lo que se aparta del centro de la plaza, en partes de su radio: lo
  /// justo para que quepa entero sobre la hierba, alero incluido. Más afuera
  /// se pasaba del bordillo.
  static const double out = 0.66;

  /// En qué dirección, desde la fuente.
  static const double _angulo = 225 * math.pi / 180;

  /// Medio ancho y medio fondo del galpón, y alto de la pared y del caballete.
  /// Un tercio más grande de lo que fue: al lado del tablón se perdía, y
  /// es la casa de alguien.
  static const double half = 0.50, depth = 0.32, wall = 0.80, ridge = 1.26;

  /// Lo que sobresale el alero del tejado por los lados y por delante y
  /// detrás.
  static const double _aleroX = 0.08, _aleroZ = 0.08;

  static double get offX => TownLayout.plazaReach * out * math.cos(_angulo);
  static double get offZ => TownLayout.plazaReach * out * math.sin(_angulo);
  static double xAt(double cx) => cx + offX;
  static double zAt(double cz) => cz + offZ;

  /// Hacia dónde mira: a la fuente.
  static double get turn => math.atan2(-offX, -offZ);

  /// La mesa de trabajo, en el sistema del galpón: a su derecha, un poco por
  /// delante.
  static const double _mesaX = half + 0.24, _mesaZ = -0.05;
  static const double _mesaAncho = 0.17, _mesaFondo = 0.09, mesaAlto = 0.24;

  /// Un punto del sistema del galpón —adelante en +z— llevado a la plaza.
  static (double, double) _aPlaza(double cx, double cz, double x, double z) {
    final a = turn, s = math.sin(a), c = math.cos(a);
    final ox = xAt(cx), oz = zAt(cz);
    return (ox + x * c + z * s, oz - x * s + z * c);
  }

  /// Dónde se para el maestro a martillar: del lado de afuera de la mesa,
  /// mirándola y mirando al taller. Del lado de la fuente quedaba en el
  /// camino del consejero, que se paraba a un palmo de él.
  static (double, double) anvilAt(double cx, double cz) =>
      _aPlaza(cx, cz, _mesaX + _mesaAncho + 0.17, _mesaZ);

  /// Hacia dónde mira martillando: a la mesa y al taller.
  static double get anvilFacing => turn - math.pi / 2;

  /// Donde se para con la carretilla para meterse en el taller: un poco
  /// más afuera que [doorAt], para que la carretilla, que va delante, no
  /// atraviese la pared. Desde aquí entra andando y desaparece por la puerta.
  static (double, double) barrowDoorAt(double cx, double cz) =>
      _aPlaza(cx, cz, 0, depth + 0.32);

  /// Lo que anda desde [barrowDoorAt] hasta perderse por la puerta.
  static const double barrowWalkIn = 0.24;

  /// La puerta, por fuera.
  static (double, double) doorAt(double cx, double cz) =>
      _aPlaza(cx, cz, 0, depth + 0.22);

  /// Hacia dónde mira en la puerta: adentro.
  static double get doorFacing => turn + math.pi;

  static List<Solid> solidsAt(double cxIn, double czIn) {
    final cx = xAt(cxIn), cz = zAt(czIn);
    const piedra = 0xFF8C877C;
    const tabla = 0xFF9A7650;
    const viga = 0xFF5E4630;
    const teja = 0xFF8E5A3C;
    const hueco = 0xFF3A2C20;
    const mesa = 0xFF7A5E40;
    final y0 = Plaza.lawnTop;
    Solid caja(
      double x0,
      double ya,
      double z0,
      double x1,
      double yb,
      double z1,
      int tint,
      double ao,
    ) => Solid(
      -1,
      boxFaces(
        cx + x0,
        ya,
        cz + z0,
        cx + x1,
        yb,
        cz + z1,
        Surface.own,
        ao: ao,
        tint: tint,
      ),
    );
    const zocalo = 0.07;
    return turnedSolids(
      [
        // El zócalo de piedra, un poco más ancho que el galpón.
        caja(
          -half - 0.03,
          y0,
          -depth - 0.03,
          half + 0.03,
          y0 + zocalo,
          depth + 0.03,
          piedra,
          0.92,
        ),
        // Las paredes de tabla, y pintado sobre ellas lo que antes eran
        // cajas sueltas: los postes de las esquinas, la puerta y su dintel,
        // y las ventanas. Como cajas, los postes asomaban por encima del
        // alero y el dintel, que sobresalía un dedo, se pintaba delante de
        // quien estuviera en la puerta. Pintados, son la pared.
        Solid(-1, _paredes(cx, cz, y0 + zocalo, tabla, viga, hueco)),
        // El techo, con su alero.
        Solid(
          -1,
          gableFaces(
                cx - half - _aleroX,
                wall,
                cz - depth - _aleroZ,
                cx + half + _aleroX,
                ridge,
                cz + depth + _aleroZ,
                true,
              )
              .map((f) => Facet(f.v, f.n, Surface.own, ao: f.ao, tint: teja))
              .toList(),
        ),
        // La mesa de trabajo: cuatro patas y el tablero.
        for (final dx in [-_mesaAncho + 0.03, _mesaAncho - 0.03])
          for (final dz in [-_mesaFondo + 0.03, _mesaFondo - 0.03])
            caja(
              _mesaX + dx - 0.022,
              y0,
              _mesaZ + dz - 0.022,
              _mesaX + dx + 0.022,
              y0 + mesaAlto - 0.035,
              _mesaZ + dz + 0.022,
              viga,
              0.86,
            ),
        caja(
          _mesaX - _mesaAncho,
          y0 + mesaAlto - 0.035,
          _mesaZ - _mesaFondo,
          _mesaX + _mesaAncho,
          y0 + mesaAlto,
          _mesaZ + _mesaFondo,
          mesa,
          1,
        ),
        // El tejadillo sobre la mesa, de tabla, apoyado en la pared y en dos
        // palos: es lo que dice taller y no cabaña —se trabaja fuera, a
        // cubierto—.
        caja(
          half,
          _tejadillo,
          _mesaZ - _mesaFondo - 0.10,
          _mesaX + _mesaAncho + 0.04,
          _tejadillo + 0.03,
          _mesaZ + _mesaFondo + 0.10,
          viga,
          0.92,
        ),
        for (final dz in [-_mesaFondo - 0.08, _mesaFondo + 0.08])
          caja(
            _mesaX + _mesaAncho + 0.005,
            y0,
            _mesaZ + dz - 0.018,
            _mesaX + _mesaAncho + 0.04,
            _tejadillo,
            _mesaZ + dz + 0.018,
            viga,
            0.86,
          ),
      ],
      cx,
      cz,
      turn,
    );
  }

  /// A qué altura va el tejadillo de la mesa.
  static const double _tejadillo = 0.62;

  /// Las cuatro paredes del galpón, con lo que va pintado encima: los postes
  /// de las esquinas, la puerta de dos hojas con su dintel delante, y una
  /// ventana a cada lado, que de noche se enciende con el maestro dentro.
  static List<Facet> _paredes(
    double cx,
    double cz,
    double y0,
    int tabla,
    int viga,
    int hueco,
  ) {
    const poste = 0.06, ras = 0.004;
    final caras = boxFaces(
      cx - half,
      y0,
      cz - depth,
      cx + half,
      wall,
      cz + depth,
      Surface.own,
      tint: tabla,
    );
    // Un rectángulo sobre la cara [f], de [a] a [b] a lo largo de ella y de
    // [ya] a [yb] de alto, contados desde su primera esquina.
    Facet pinta(
      Facet f,
      double a,
      double b,
      double ya,
      double yb,
      Surface s,
      int tint,
    ) {
      final p0 = f.v[0], p1 = f.v[1];
      final dx = p1.x - p0.x, dz = p1.z - p0.z;
      final l = math.sqrt(dx * dx + dz * dz);
      final tx = dx / l, tz = dz / l;
      final ox = p0.x + f.n.x * ras, oz = p0.z + f.n.z * ras;
      V3 en(double u, double y) => V3(ox + tx * u, y, oz + tz * u);
      return Facet(
        [en(a, ya), en(b, ya), en(b, yb), en(a, yb)],
        f.n,
        s,
        tint: tint,
      );
    }

    for (final f in caras) {
      if (f.n.y.abs() > 0.5) continue;
      final ancho = f.n.z.abs() > 0.5 ? 2 * half : 2 * depth;
      final d = <Facet>[
        // Los postes, en los dos cantos.
        pinta(f, 0, poste, y0, wall, Surface.own, viga),
        pinta(f, ancho - poste, ancho, y0, wall, Surface.own, viga),
      ];
      if (f.n.z > 0.5) {
        // De frente: la puerta ancha, de dos hojas, y el dintel encima.
        final m = ancho / 2;
        d
          ..add(
            pinta(f, m - 0.22, m - 0.01, y0, wall - 0.16, Surface.own, hueco),
          )
          ..add(
            pinta(f, m + 0.01, m + 0.22, y0, wall - 0.16, Surface.own, hueco),
          )
          ..add(
            pinta(
              f,
              m - 0.27,
              m + 0.27,
              wall - 0.16,
              wall - 0.10,
              Surface.own,
              viga,
            ),
          );
      } else if (f.n.x.abs() > 0.5) {
        // A los lados, una ventana.
        final m = ancho / 2;
        d.add(
          pinta(
            f,
            m - 0.09,
            m + 0.09,
            y0 + 0.36,
            y0 + 0.54,
            Surface.window,
            hueco,
          ),
        );
      }
      f.decals = d;
    }
    return caras;
  }
}

/// La plaza: el claro en el centro del pueblo.
///
/// Existe por un motivo concreto y se ve en cuanto un pueblo pasa de diez
/// casas: el tablón es la cosa más importante que hay en el pueblo y es también
/// la más pequeña, así que en cuanto empezaban a levantarse estructuras
/// quedaba escondido entre ellas. Un botón que lo abre lo arregla para el
/// dedo, no para el ojo — y lo que se estaba perdiendo era el sitio, no el
/// botón.
///
/// Así que el pueblo se funda con una plaza y ningún solar puede meter la
/// huella dentro. Y una plaza no es un claro: es un ejido de hierba con un
/// bordillo de piedra alrededor, la fuente en medio y el tablón a un lado.
/// Desde cualquier punto del pueblo se sabe dónde está el
/// centro, y de cerca hay algo que mirar.
///
/// Hierba y no enlosado, que es al revés de como empezó. Un disco de piedra
/// con cuatro lunares verdes se leía como un pavimento con desperfectos; la
/// hierba con su bordillo se lee como un sitio. Y como la hierba va declarada
/// como hoja, la plaza sigue el calendario del año igual que el prado que la
/// rodea, en vez de quedarse verde primavera bajo la nieve.
class Plaza {
  const Plaza._();

  /// Piedra clara, de otro tono que los muros, para que el bordillo se lea
  /// como suelo y no como el cimiento de algo.
  static const int _kerb = 0xFFB9AE97;
  static const int _edge = 0xFF9C917B;

  /// Los tonos del bordillo y de su canto, para quien pinte encima de ellos:
  /// las sombras de la plaza (ver `plazaShadows`).
  static const int kerbTint = _kerb, edgeTint = _edge;

  /// La hierba de la plaza: la misma gama que la del prado y las huertas.
  static const int _grass = 0xFF6B7A42;
  static const int _basin = 0xFFA79B83;
  static const int _rim = 0xFF8E836D;

  /// El mismo verde azulado con el que el pueblo pinta el agua quieta de un
  /// estanque o de un río. Un celeste de piscina en medio de un valle en
  /// tierras y cales se lee como una calcomanía.
  static const int _water = 0xFF3F7C86;

  /// Un octógono de radio [r], en sentido antihorario visto desde arriba.
  static List<(double, double)> ring(
    double cx,
    double cz,
    double r, {
    int sides = 8,
    double turn = 0,
  }) => [
    for (var k = 0; k < sides; k++)
      (
        cx + r * math.cos(turn + math.pi / sides + k * 2 * math.pi / sides),
        cz - r * math.sin(turn + math.pi / sides + k * 2 * math.pi / sides),
      ),
  ];

  /// Dónde va cada cosa, medido desde el centro y en proporción al radio.
  ///
  /// En proporción y no en metros: si mañana la plaza crece o mengua, la
  /// fuente y los muebles se mueven con ella en vez de quedarse amontonados en
  /// el medio.
  static const double boardOut = 0.52;

  /// Lo que ocupa la fuente, en proporción al radio de la plaza. Lo pregunta
  /// quien tenga que rodearla: la gente del pueblo no la atraviesa.
  static double basinOf(double reach) => reach * 0.27 * 1.14;

  /// Lo que levantan del suelo el bordillo y la hierba.
  ///
  /// Con nombre porque los lee quien dibuja la plaza y quien anda por encima
  /// de ella, y dos números iguales escritos en dos sitios son dos números que
  /// un día dejan de serlo.
  static const double kerbTop = 0.085, lawnTop = 0.055;

  /// Cuánto por encima del suelo se pintan las sombras de la plaza: una capa
  /// fina, del color del suelo oscurecido. Ver `plazaShadows`.
  static const double shadowLift = 0.004;

  /// Y cuánto por encima del suelo se apoya lo que está en la plaza: por
  /// encima de las sombras, que si no le tapan los pies. Ver [floorAt].
  static const double standLift = 0.01;

  /// Hasta dónde llega la hierba, en proporción al radio.
  static const double lawnOut = 0.905;

  /// A qué altura se pisa la plaza en un punto, o cero si ahí no hay plaza.
  ///
  /// La usa la gente del pueblo, y parece una obviedad que no lo era: el ejido
  /// tiene cinco centímetros de canto y los vecinos andaban con los pies a
  /// cero, o sea **metidos dentro de la losa**. Dos cuerpos que se atraviesan
  /// no tienen plano que los separe y por tanto no tienen orden; el que salía
  /// era el de la losa, así que cualquiera que entraba en la plaza se borraba
  /// entero al pisarla.
  ///
  /// **Y un pelo por encima de las sombras** ([standLift]). Las sombras de
  /// la plaza son una capa del color del suelo oscurecido, cuatro milímetros
  /// sobre él, y lo que se apoyaba justo en el suelo quedaba con los pies
  /// dentro de esa capa: las migas del viejo, de un centímetro, desaparecían
  /// enteras en su sombra, y las palomas parecían hundidas. Lo que se apoya
  /// en la plaza —gente, palomas, migas, el viejo— pide su altura aquí, así
  /// que con esto vale para todo lo que haya y lo que venga.
  ///
  /// Se mide con el círculo y no con el octágono. La diferencia son veinte
  /// centímetros en los seis vértices, y lo que se juega ahí son los tres
  /// centímetros que el bordillo le saca a la hierba: nada que nadie pueda
  /// ver, contra ocho planos por vecino y por fotograma.
  static double floorAt(
    double x,
    double z,
    double cx,
    double cz,
    double reach,
  ) {
    final dx = x - cx, dz = z - cz;
    final d = math.sqrt(dx * dx + dz * dz);
    if (d > reach) return 0;
    return (d > reach * lawnOut ? kerbTop : lawnTop) + standLift;
  }

  /// La fuente: taza, brocal y el agua dentro.
  ///
  /// Pequeña a propósito. Hay un hito que es una fuente y cuesta sus piezas;
  /// ésta es el pilón de una plaza de pueblo, que es otra cosa y tiene que
  /// parecerlo: un brocal bajo con agua, sin surtidor ni figuras.
  /// Cuánto tapa la luz la sombra clara de la fuente: la del agua y la de lo
  /// que va por encima del pilón. La del pilón es entera (uno).
  static const double waterShadow = 0.55;

  /// Si [b] es de la fuente de la plaza de ([cx], [cz]) y asoma por encima
  /// del brocal del pilón: el pilar, la taza, el caño.
  static bool isFountainTop(Aabb b, double cx, double cz) {
    final r = basinOf(TownLayout.plazaReach);
    final mx = (b.x0 + b.x1) / 2 - cx, mz = (b.z0 + b.z1) / 2 - cz;
    return mx * mx + mz * mz < r * r * 0.25 && b.y1 > _rimTop + 0.01;
  }

  /// Lo alto del brocal del pilón.
  static const double _rimTop = 0.40;

  static List<Solid> _fountain(double cx, double cz, double r) {
    final taza = basinOf(r) / 1.14;
    const suelo = 0.035;
    const alto = _rimTop;
    return [
      // El escalón sobre el que se apoya, que es lo que la levanta del
      // enlosado y le da sombra propia.
      Solid(
        -1,
        prismFaces(
          ring(cx, cz, taza * 1.14, sides: 8),
          suelo,
          suelo + 0.07,
          Surface.stone,
          ao: 0.98,
          tint: _basin,
        ),
      ),
      // El brocal, que es un anillo y no un bloque: por eso se ve el agua.
      ...ringSolids(
        cx,
        cz,
        taza * 0.80,
        taza,
        suelo + 0.07,
        alto,
        Surface.stone,
        ao: 0.94,
        tint: _rim,
      ),
      // El agua, un dedo por debajo del canto: así la piedra asoma por encima
      // y lo de dentro se lee como agua contenida y no como una tapa azul.
      Solid(
        -1,
        prismFaces(
          ring(cx, cz, taza * 0.81, sides: 8),
          suelo + 0.07,
          alto - 0.055,
          Surface.own,
          ao: 1.0,
          tint: _water,
        ),
      ),
      // Y el pilar en medio, que es lo que se ve de lejos.
      Solid(
        -1,
        prismFaces(
          ring(cx, cz, taza * 0.20, sides: 8),
          poolLevel,
          bowlFoot,
          Surface.stone,
          ao: 0.94,
          tint: _basin,
        ),
      ),
      // La taza de arriba, como ⛲: un cuenco que se abre hacia arriba y del
      // que rebosa el agua por todo el borde. Es lo que hace que sea una
      // fuente y no un pilón con un caño.
      Solid(
        -1,
        frustumFaces(
          ring(cx, cz, taza * 0.17),
          ring(cx, cz, taza * bowlOut),
          bowlFoot,
          bowlBase,
          Surface.stone,
          ao: 0.96,
          tint: _basin,
        ),
      ),
      ...ringSolids(
        cx,
        cz,
        taza * (bowlOut - 0.06),
        taza * bowlOut,
        bowlBase,
        bowlLip,
        Surface.stone,
        ao: 1.0,
        tint: _rim,
      ),
      Solid(
        -1,
        prismFaces(
          ring(cx, cz, taza * (bowlOut - 0.055)),
          bowlBase,
          bowlWater,
          Surface.own,
          ao: 1.0,
          tint: _water,
        ),
      ),
      // Y el caño, que asoma del agua de la taza.
      Solid(
        -1,
        prismFaces(
          ring(cx, cz, taza * 0.05, sides: 6),
          bowlWater,
          spoutTop,
          Surface.stone,
          ao: 1.0,
          tint: _rim,
        ),
      ),
    ];
  }

  /// Las alturas de la fuente, que el agua tiene que saber para salir del
  /// caño y caer donde hay agua: el pilón, el pie y el fondo de la taza de
  /// arriba, su canto, su agua y la boca del caño.
  static const double poolLevel = 0.345,
      bowlFoot = 0.70,
      bowlBase = 0.80,
      bowlLip = 0.835,
      bowlWater = 0.822,
      spoutTop = 0.87;

  /// Lo ancha que es la taza de arriba, en tazas del pilón.
  static const double bowlOut = 0.50;

  /// El radio del pilón por dentro, donde está el agua.
  static double poolOf(double reach) => basinOf(reach) / 1.14 * 0.80;

  /// El radio de la taza de arriba por fuera.
  static double bowlOf(double reach) => basinOf(reach) / 1.14 * bowlOut;

  /// Todo lo que hay en el suelo de la plaza.
  ///
  /// El ejido es un sólido de verdad y no una mancha pintada en el suelo:
  /// tiene canto, y ese canto —más el bordillo que lo rodea, que asoma un
  /// dedo por encima— es lo que hace que de perfil se vea que el suelo está
  /// levantado y no que alguien cambió el color de la hierba.
  /// [grass] es el césped de la comarca ([TownCharacter.lawn]), y [mata] de
  /// qué mata es, que es lo que decide hacia qué tono se dora en otoño.
  static List<Solid> solidsAt(
    double cx,
    double cz,
    double reach, {
    int grass = _grass,
    int? mata,
  }) => [
    // El bordillo: un anillo de piedra, no un disco. Un disco debajo de la
    // hierba es un disco que no se ve.
    ...ringSolids(
      cx,
      cz,
      reach * 0.90,
      reach,
      0,
      kerbTop,
      Surface.stone,
      ao: 1.0,
      tint: _kerb,
    ),
    // Y su canto de fuera un tono más oscuro, que es lo que dibuja el octógono
    // desde arriba —que es desde donde se mira casi siempre— en vez de dejar
    // un anillo liso al que hay que adivinarle la forma.
    ...ringSolids(
      cx,
      cz,
      reach * 0.975,
      reach,
      kerbTop,
      kerbTop + 0.02,
      Surface.stone,
      ao: 0.94,
      tint: _edge,
    ),
    // La hierba, hasta donde empieza la piedra.
    Solid(
      -1,
      prismFaces(
        ring(cx, cz, reach * lawnOut),
        0,
        lawnTop,
        Surface.leaf,
        ao: 1.02,
        tint: grass,
      ),
      mata: mata,
    ),
    ..._fountain(cx, cz, reach),
  ];
}

// ------------------------------------------------------------ la panadería

const int _madera = 0xFF7A5634, _hierro = 0xFF3E3E42, _corteza = 0xFFC98A3E;

/// El toldo: tela a rayas que sale de la pared por arriba (en [z0], a [y1])
/// y baja hacia la calle hasta [z1], con el fleco colgando en la punta. Las
/// rayas van de la pared a la calle, alternando crema y rojo.
List<Solid> _toldo(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const grueso = 0.025, fleco = 0.07;
  final bajo = y0 + fleco;
  final out = <Solid>[];
  // Las rayas miden siempre lo mismo: un toldo más largo tiene más rayas,
  // no rayas más anchas. Uno de un metro y medio lleva seis.
  final rayas = math.max(2, ((x1 - x0) / 0.25).round());
  for (var k = 0; k < rayas; k++) {
    final a = x0 + (x1 - x0) * k / rayas, b = x0 + (x1 - x0) * (k + 1) / rayas;
    out.add(
      Solid(
        i,
        hexFaces(
          [
            V3(a, bajo - grueso, z1),
            V3(b, bajo - grueso, z1),
            V3(b, y1 - grueso, z0),
            V3(a, y1 - grueso, z0),
            V3(a, bajo, z1),
            V3(b, bajo, z1),
            V3(b, y1, z0),
            V3(a, y1, z0),
          ],
          Surface.own,
          ao: 1.0,
          tint: k.isEven ? 0xFFEDE3C8 : 0xFFB0413A,
        ),
      ),
    );
  }
  // El fleco de delante, de punta a punta.
  out.add(
    Solid(
      i,
      boxFaces(
        x0,
        y0,
        z1 - 0.02,
        x1,
        bajo,
        z1,
        Surface.own,
        ao: 0.92,
        tint: 0xFFB0413A,
      ),
    ),
  );
  return out;
}

/// El mostrador: un banco de madera a la altura de la cintura, y encima los
/// panes —hogazas redondas y una barra—, dorados.
List<Solid> _mostrador(
  int i,
  int seed,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  final tapa = y0 + (y1 - y0) * 0.72;
  final out = <Solid>[
    Solid(
      i,
      boxFaces(x0, y0, z0, x1, tapa, z1, Surface.own, ao: 0.9, tint: _madera),
    ),
  ];
  final w = x1 - x0, d = z1 - z0, alto = y1 - tapa;
  final cz = (z0 + z1) / 2;
  // Tres hogazas y una barra, a lo largo.
  for (var k = 0; k < 3; k++) {
    final cx = x0 + w * (0.18 + 0.22 * k);
    final r = math.min(d * 0.32, w * 0.09);
    // Redonda y abombada: tres roscos de ocho lados que se cierran hacia
    // arriba. En cajas se leía como una bandeja.
    var ya = tapa;
    for (final (rr, hasta, c) in const [
      (1.0, 0.5, _corteza),
      (0.84, 0.82, 0xFFCF9446),
      (0.55, 1.0, 0xFFD9A055),
    ]) {
      final yb = tapa + alto * hasta;
      out.add(
        Solid(
          i,
          prismFaces(
            Plaza.ring(cx, cz, r * rr),
            ya,
            yb,
            Surface.own,
            ao: 1.04,
            tint: c,
          ),
        ),
      );
      ya = yb;
    }
    // Los cortes de arriba, tostados: dos rayas cruzando la hogaza.
    for (final dz in [-0.3, 0.3]) {
      out.add(
        Solid(
          i,
          boxFaces(
            cx - r * 0.62,
            tapa + alto * 0.82,
            cz + r * dz * 0.9 - r * 0.1,
            cx + r * 0.62,
            tapa + alto * 0.82 + 0.01,
            cz + r * dz * 0.9 + r * 0.1,
            Surface.own,
            ao: 0.9,
            tint: 0xFF8A5424,
          ),
        ),
      );
    }
  }
  out.add(
    Solid(
      i,
      boxFaces(
        x0 + w * 0.74,
        tapa,
        cz - d * 0.16,
        x0 + w * 0.94,
        tapa + alto * 0.45,
        cz + d * 0.16,
        Surface.own,
        ao: 1.02,
        tint: _corteza,
      ),
    ),
  );
  // Y los cortes de la barra, de través.
  for (var k = 0; k < 3; k++) {
    final x = x0 + w * (0.78 + 0.06 * k);
    out.add(
      Solid(
        i,
        boxFaces(
          x - w * 0.012,
          tapa + alto * 0.45,
          cz - d * 0.12,
          x + w * 0.012,
          tapa + alto * 0.45 + 0.006,
          cz + d * 0.12,
          Surface.own,
          ao: 0.9,
          tint: 0xFF8A5424,
        ),
      ),
    );
  }
  return out;
}

/// El cartel: un brazo de hierro que sale de la pared (en [z0]) a lo alto y
/// la tabla colgando de él, con un pan pintado a cada lado.
List<Solid> _cartel(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
  Motif motif,
) {
  final cx = (x0 + x1) / 2;
  const g = 0.03;
  final tablaArriba = y1 - 0.08;
  final zc = z0 + (z1 - z0) * 0.62;
  // Lo que mide la tabla: lo que da de sí el brazo por delante de la pared,
  // y lo que deja de alto.
  final media = math.min((z1 - z0) * 0.34, (tablaArriba - y0) / 2) * 2;
  return [
    // El brazo.
    Solid(
      i,
      boxFaces(
        cx - g / 2,
        y1 - g,
        z0,
        cx + g / 2,
        y1,
        z1,
        Surface.own,
        ao: 0.9,
        tint: _hierro,
      ),
    ),
    // Las dos cadenitas.
    for (final dz in [-0.2, 0.2])
      Solid(
        i,
        boxFaces(
          cx - 0.008,
          tablaArriba,
          zc + dz * media - 0.008,
          cx + 0.008,
          y1 - g,
          zc + dz * media + 0.008,
          Surface.own,
          ao: 0.9,
          tint: _hierro,
        ),
      ),
    // La tabla, de canto a la calle: se lee al pasar por delante.
    Solid(
      i,
      boxFaces(
        cx - 0.02,
        y0,
        zc - media * 0.5,
        cx + 0.02,
        tablaArriba,
        zc + media * 0.5,
        Surface.own,
        ao: 0.95,
        tint: _madera,
      ),
    ),
    // Lo que tiene pintado, a los dos lados.
    ..._emblema(
      i,
      motif == Motif.none ? Motif.bread : motif,
      cx,
      zc,
      y0 + (tablaArriba - y0) / 2,
      media * 0.5 * 0.8,
    ),
  ];
}

/// El dibujo de un cartel, en relieve a los dos lados de la tabla: centrado en
/// ([zc], [ym]) y de [r] de radio, en el plano de la tabla (x = [cx]).
List<Solid> _emblema(
  int i,
  Motif m,
  double cx,
  double zc,
  double ym,
  double r,
) {
  // Rectángulos en unidades del radio: (u0, v0, u1, v1, color), u a lo
  // largo de la tabla y v para arriba.
  const pan = 0xFFC98A3E, hierro = 0xFF3A3A3E, oro = 0xFFE2B33C;
  const barro = 0xFFB4643A, blanco = 0xFFEEE8DA, rojo = 0xFFA8382E;
  const azul = 0xFF3E5E8E, uva = 0xFF6A3A6E, verde = 0xFF5E7A3A;
  final rects = <(double, double, double, double, int)>[
    ...switch (m) {
      Motif.bread ||
      Motif.none ||
      Motif.fruit ||
      Motif.straw ||
      Motif.dye ||
      Motif.wall => [
        (-0.85, -0.35, 0.85, 0.35, pan),
        (-0.6, 0.35, 0.6, 0.6, pan),
      ],
      Motif.horseshoe => [
        (-0.75, -0.8, -0.4, 0.6, hierro),
        (0.4, -0.8, 0.75, 0.6, hierro),
        (-0.75, 0.45, 0.75, 0.8, hierro),
      ],
      Motif.coin => [
        (-0.75, -0.45, 0.75, 0.45, oro),
        (-0.45, -0.75, 0.45, 0.75, oro),
      ],
      Motif.jug || Motif.clay => [
        (-0.5, -0.8, 0.5, 0.35, barro),
        (-0.25, 0.35, 0.25, 0.75, barro),
        (0.5, -0.3, 0.8, 0.2, barro),
      ],
      Motif.oil => [
        (-0.5, -0.8, 0.5, 0.35, verde),
        (-0.25, 0.35, 0.25, 0.75, verde),
      ],
      Motif.mortar => [
        (-0.75, -0.75, 0.75, 0.05, blanco),
        (-0.1, 0.05, 0.15, 0.85, pan),
      ],
      Motif.quill => [
        (-0.15, -0.85, 0.15, 0.85, blanco),
        (-0.45, -0.2, 0.15, 0.6, blanco),
        (-0.6, -0.95, 0.6, -0.75, hierro),
      ],
      Motif.book => [
        (-0.85, -0.6, -0.05, 0.6, rojo),
        (0.05, -0.6, 0.85, 0.6, rojo),
        (-0.8, -0.5, -0.1, 0.5, blanco),
        (0.1, -0.5, 0.8, 0.5, blanco),
      ],
      Motif.bed => [
        (-0.85, -0.5, 0.85, 0.15, rojo),
        (-0.85, 0.15, -0.3, 0.5, blanco),
      ],
      Motif.cloth => [
        (-0.8, -0.8, -0.3, 0.8, azul),
        (-0.25, -0.8, 0.25, 0.8, rojo),
        (0.3, -0.8, 0.8, 0.8, oro),
      ],
      Motif.grapes => [
        (-0.6, 0.0, 0.6, 0.5, uva),
        (-0.4, -0.45, 0.4, 0.0, uva),
        (-0.15, -0.85, 0.15, -0.45, uva),
        (-0.05, 0.5, 0.05, 0.85, verde),
      ],
    },
  ];
  return [
    for (final (u0, v0, u1, v1, c) in rects)
      Solid(
        i,
        boxFaces(
          cx - 0.034,
          ym + v0 * r,
          zc + u0 * r,
          cx + 0.034,
          ym + v1 * r,
          zc + u1 * r,
          Surface.own,
          ao: 1.06,
          tint: c,
        ),
      ),
  ];
}

/// Un tonel de madera de pie con sus aros, o una tinaja de barro (o de
/// aceite, verdosa), más ancha de panza que de boca.
List<Solid> _tonel(int i, TownPiece p, double y0, double y1) {
  final cx = p.cx, cz = p.cz, r = math.min(p.w, p.d) / 2, h = y1 - y0;
  // Redondos de ocho lados: en cajas se leían como cajones.
  Solid caja(double rr, double ya, double yb, int tint, double ao) => Solid(
    i,
    prismFaces(Plaza.ring(cx, cz, rr), ya, yb, Surface.own, ao: ao, tint: tint),
  );
  if (p.motif == Motif.clay || p.motif == Motif.oil) {
    // De barro las dos: la tinaja del aceite es de barro cocido como el
    // cántaro, y en ocre oliva se leía como una colmena.
    final c = p.motif == Motif.clay ? 0xFFB4643A : 0xFFA8603A;
    return [
      caja(r * 0.62, y0, y0 + h * 0.18, c, 0.86),
      caja(r, y0 + h * 0.18, y0 + h * 0.68, c, 0.96),
      caja(r * 0.72, y0 + h * 0.68, y0 + h * 0.86, c, 1.0),
      caja(r * 0.42, y0 + h * 0.86, y1, c, 1.04),
    ];
  }
  const madera = 0xFF8A6238, aro = 0xFF3E3A36;
  if (!p.alongX) {
    // Acostado, de punta a punta en x: el tonel de enseña de una taberna.
    final r = (y1 - y0) / 2, yc = (y0 + y1) / 2, x0 = p.cx - p.w / 2;
    final x1 = p.cx + p.w / 2;
    List<Facet> rodaja(double a, double b, double rr) {
      // Un octógono de canto, en el plano yz, extruido de a a b.
      final pts = [
        for (var k = 0; k < 8; k++)
          (
            cz + rr * math.cos(math.pi / 8 + k * math.pi / 4),
            yc + rr * math.sin(math.pi / 8 + k * math.pi / 4),
          ),
      ];
      final out = <Facet>[];
      for (var k = 0; k < 8; k++) {
        final (z0, y0_) = pts[k];
        final (z1, y1_) = pts[(k + 1) % 8];
        out.add(
          Facet(
            [V3(a, y0_, z0), V3(b, y0_, z0), V3(b, y1_, z1), V3(a, y1_, z1)],
            Facet.normalOf([
              V3(a, y0_, z0),
              V3(b, y0_, z0),
              V3(b, y1_, z1),
            ], away: V3((a + b) / 2, yc, cz)),
            Surface.own,
            tint: madera,
          ),
        );
      }
      for (final (x, sgn) in [(a, -1.0), (b, 1.0)]) {
        final v = [for (final (z, y) in pts) V3(x, y, z)];
        out.add(
          Facet(
            sgn > 0 ? v : v.reversed.toList(),
            V3(sgn, 0, 0),
            Surface.own,
            tint: 0xFFA07A48,
          ),
        );
      }
      return out;
    }

    final w = x1 - x0;
    return [
      Solid(i, rodaja(x0, x0 + w * 0.12, r * 0.88)),
      Solid(i, rodaja(x0 + w * 0.12, x1 - w * 0.12, r)),
      Solid(i, rodaja(x1 - w * 0.12, x1, r * 0.88)),
      Solid(i, [
        for (final f in rodaja(x0 + w * 0.22, x0 + w * 0.29, r * 1.04))
          Facet(f.v, f.n, f.surface, tint: aro),
      ]),
      Solid(i, [
        for (final f in rodaja(x1 - w * 0.29, x1 - w * 0.22, r * 1.04))
          Facet(f.v, f.n, f.surface, tint: aro),
      ]),
    ];
  }
  List<Solid> dePie(double cx, double cz, double r, double y1) {
    final h = y1 - y0;
    Solid caja(double rr, double ya, double yb, int tint, double ao) => Solid(
      i,
      prismFaces(
        Plaza.ring(cx, cz, rr),
        ya,
        yb,
        Surface.own,
        ao: ao,
        tint: tint,
      ),
    );
    return [
      caja(r * 0.88, y0, y0 + h * 0.12, madera, 0.9),
      caja(r, y0 + h * 0.12, y0 + h * 0.88, madera, 0.98),
      caja(r * 0.88, y0 + h * 0.88, y1, madera, 1.02),
      caja(r * 1.03, y0 + h * 0.2, y0 + h * 0.27, aro, 0.85),
      caja(r * 1.03, y0 + h * 0.73, y0 + h * 0.8, aro, 0.85),
    ];
  }

  // Abierto y lleno de manzanas: la tapa no está, y la fruta asoma en
  // montoncito por encima del borde.
  List<Solid> abierto(double cx, double cz, double r) {
    Solid caja(double rr, double ya, double yb, int tint, double ao) => Solid(
      i,
      prismFaces(
        Plaza.ring(cx, cz, rr),
        ya,
        yb,
        Surface.own,
        ao: ao,
        tint: tint,
      ),
    );
    final borde = y0 + h * 0.86;
    return [
      caja(r * 0.88, y0, y0 + h * 0.12, madera, 0.9),
      caja(r, y0 + h * 0.12, borde, madera, 0.98),
      caja(r * 1.03, y0 + h * 0.2, y0 + h * 0.27, aro, 0.85),
      caja(r * 1.03, y0 + h * 0.66, y0 + h * 0.73, aro, 0.85),
      caja(r * 0.9, borde, y0 + h * 0.94, 0xFFB8402F, 1.0),
      caja(r * 0.55, y0 + h * 0.94, y1, 0xFFC94A36, 1.04),
    ];
  }

  // Las tinas de teñir: tres abiertas en fila, cada una con su tinte.
  if (p.motif == Motif.dye) {
    const tintes = [0xFF3E5E8E, 0xFFA8382E, 0xFFD8A83A];
    final r = p.w / 6.6;
    Solid caja(
      double ccx,
      double rr,
      double ya,
      double yb,
      int tint,
      double ao,
    ) => Solid(
      i,
      prismFaces(
        Plaza.ring(ccx, cz, rr),
        ya,
        yb,
        Surface.own,
        ao: ao,
        tint: tint,
      ),
    );
    return [
      for (var k = 0; k < 3; k++) ...[
        caja(cx + (k - 1) * r * 2.2, r * 0.9, y0, y0 + h * 0.12, madera, 0.9),
        caja(
          cx + (k - 1) * r * 2.2,
          r,
          y0 + h * 0.12,
          y0 + h * 0.9,
          madera,
          0.98,
        ),
        caja(
          cx + (k - 1) * r * 2.2,
          r * 1.03,
          y0 + h * 0.55,
          y0 + h * 0.65,
          aro,
          0.85,
        ),
        caja(
          cx + (k - 1) * r * 2.2,
          r * 0.82,
          y0 + h * 0.9,
          y1,
          tintes[k],
          1.05,
        ),
      ],
    ];
  }

  if (p.motif == Motif.fruit) {
    // Hondo: los tres juntos. Atrás, a un lado, la pareja de cerrados; y
    // delante, al otro, el abierto con la fruta.
    if (p.d > p.w * 1.5) {
      final r = p.w * 0.28, rc = r * 0.84;
      final x0 = p.cx - p.w / 2, x1 = p.cx + p.w / 2;
      final z0 = p.cz - p.d / 2, z1 = p.cz + p.d / 2;
      return [
        ...dePie(x1 - r, z0 + p.d * 0.49, r, y1),
        ...dePie(x1 - r, z0 + rc, rc, y0 + h * 0.82),
        ...abierto(x0 + r, z1 - r, r),
      ];
    }
    return abierto(cx, cz, r);
  }

  // La pareja: el grande delante y el chico detrás, en lo hondo de la pieza.
  if (p.d > p.w * 1.5) {
    final rg = p.w / 2, rc = rg * 0.84;
    final z0 = p.cz - p.d / 2, z1 = p.cz + p.d / 2;
    return [
      ...dePie(cx, z1 - rg, rg, y1),
      ...dePie(cx, z0 + rc, rc, y0 + h * 0.82),
    ];
  }
  return [
    caja(r * 0.88, y0, y0 + h * 0.12, madera, 0.9),
    caja(r, y0 + h * 0.12, y0 + h * 0.88, madera, 0.98),
    caja(r * 0.88, y0 + h * 0.88, y1, madera, 1.02),
    caja(r * 1.03, y0 + h * 0.2, y0 + h * 0.27, aro, 0.85),
    caja(r * 1.03, y0 + h * 0.73, y0 + h * 0.8, aro, 0.85),
  ];
}

/// El almiar: la paja apilada en montón alrededor de un palo, cerrándose
/// hacia arriba, con la punta del palo asomando.
List<Solid> _almiar(int i, TownPiece p, double y0, double y1) {
  final cx = p.cx, cz = p.cz, r = math.min(p.w, p.d) / 2, h = y1 - y0;
  const paja = 0xFFD2B262, palo = 0xFF6B573F;
  // El perfil: barrigón abajo y cerrándose en punta redonda, de un solo
  // color, sin escalones. (alto, radio), en fracciones.
  const perfil = [
    (0.0, 0.9),
    (0.22, 1.0),
    (0.5, 0.88),
    (0.74, 0.58),
    (0.9, 0.24),
  ];
  final out = <Solid>[];
  for (var k = 0; k + 1 < perfil.length; k++) {
    final (ha, ra) = perfil[k];
    final (hb, rb) = perfil[k + 1];
    out.add(
      Solid(i, _tronco(cx, cz, r * ra, r * rb, y0 + h * ha, y0 + h * hb, paja)),
    );
  }
  out.add(
    Solid(
      i,
      boxFaces(
        cx - 0.03,
        y0 + h * 0.86,
        cz - 0.03,
        cx + 0.03,
        y1,
        cz + 0.03,
        Surface.own,
        ao: 0.9,
        tint: palo,
      ),
    ),
  );
  return out;
}

/// Un tronco de cono de ocho lados, cerrado arriba y abajo.
List<Facet> _tronco(
  double cx,
  double cz,
  double ra,
  double rb,
  double ya,
  double yb,
  int c,
) {
  final a = Plaza.ring(cx, cz, ra), b = Plaza.ring(cx, cz, rb);
  final mid = V3(cx, (ya + yb) / 2, cz);
  final out = <Facet>[
    Facet(
      [for (final (x, z) in b) V3(x, yb, z)],
      const V3(0, 1, 0),
      Surface.own,
      tint: c,
    ),
    Facet(
      [for (final (x, z) in a.reversed) V3(x, ya, z)],
      const V3(0, -1, 0),
      Surface.own,
      ao: 0.6,
      tint: c,
    ),
  ];
  for (var k = 0; k < a.length; k++) {
    final n = (k + 1) % a.length;
    final v = [
      V3(a[k].$1, ya, a[k].$2),
      V3(a[n].$1, ya, a[n].$2),
      V3(b[n].$1, yb, b[n].$2),
      V3(b[k].$1, yb, b[k].$2),
    ];
    out.add(
      Facet(v, Facet.normalOf(v, away: mid), Surface.own, ao: 0.96, tint: c),
    );
  }
  return out;
}

/// El tendedero de los tejedores: dos palos, la cuerda, y las telas teñidas
/// colgando de colores.
List<Solid> _tendedero(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
  bool along,
) {
  const palo = 0xFF6B573F;
  const colores = [0xFF3E5E8E, 0xFFA8382E, 0xFFD8A83A, 0xFF7A4A8A];
  final out = <Solid>[];
  final largo = along ? x1 - x0 : z1 - z0;
  final cx = (x0 + x1) / 2, cz = (z0 + z1) / 2;
  (double, double, double, double) tramo(double a, double b, double ancho) =>
      along
      ? (x0 + a, cz - ancho, x0 + b, cz + ancho)
      : (cx - ancho, z0 + a, cx + ancho, z0 + b);
  for (final a in [0.0, largo - 0.06]) {
    final (ax, az, bx, bz) = tramo(a, a + 0.06, 0.03);
    out.add(
      Solid(
        i,
        boxFaces(ax, y0, az, bx, y1, bz, Surface.own, ao: 0.9, tint: palo),
      ),
    );
  }
  final (cx0, cz0, cx1, cz1) = tramo(0.06, largo - 0.06, 0.008);
  out.add(
    Solid(
      i,
      boxFaces(
        cx0,
        y1 - 0.03,
        cz0,
        cx1,
        y1 - 0.015,
        cz1,
        Surface.own,
        ao: 0.9,
        tint: palo,
      ),
    ),
  );
  const telas = 4;
  final paso = (largo - 0.2) / telas;
  for (var k = 0; k < telas; k++) {
    final a = 0.1 + k * paso + paso * 0.08,
        b = 0.1 + (k + 1) * paso - paso * 0.08;
    final (tx0, tz0, tx1, tz1) = tramo(a, b, 0.012);
    final cae = (y1 - y0) * (0.45 + 0.12 * (k % 2));
    out.add(
      Solid(
        i,
        boxFaces(
          tx0,
          y1 - 0.03 - cae,
          tz0,
          tx1,
          y1 - 0.03,
          tz1,
          Surface.own,
          ao: 1.0,
          tint: colores[k % colores.length],
        ),
      ),
    );
  }
  return out;
}

/// La muela de la almazara: la pila redonda de piedra, baja y ancha, y
/// encima la rueda de piedra de canto, que gira alrededor del eje empujada
/// por el palo. Lo redondo vale aquí: es un objeto chico.
List<Solid> _muela(int i, TownPiece p, double y0, double y1) {
  final cx = p.cx, cz = p.cz, h = y1 - y0;
  const piedra = 0xFFC9C1B1, pila = 0xFF7A7468, palo = 0xFF6B573F;
  final rp = math.min(p.w, p.d) / 2;
  final alto = h * 0.16;
  final r = h * 0.38, yc = y0 + alto + r, ancho = r * 0.32;
  return [
    // La pila: un aro bajo de piedra.
    Solid(
      i,
      prismFaces(
        Plaza.ring(cx, cz, rp),
        y0,
        y0 + alto,
        Surface.own,
        ao: 0.9,
        tint: pila,
      ),
    ),
    // La rueda, de canto: un ochavo de piedra visto de frente, con el
    // agujero oscuro del eje en el centro de cada cara.
    Solid(i, _discoDeCanto(cx, yc, cz, r, ancho, piedra)),
    Solid(i, _discoDeCanto(cx, yc, cz, r * 0.22, ancho + 0.04, palo)),
    // El eje, que sube del centro de la pila, y el palo de mover la rueda.
    Solid(
      i,
      boxFaces(
        cx - 0.04,
        y0 + alto,
        cz - ancho / 2 - 0.08,
        cx + 0.04,
        y1,
        cz - ancho / 2 - 0.02,
        Surface.own,
        ao: 0.9,
        tint: palo,
      ),
    ),
    // El mayal: el palo largo que sale hacia un lado, de donde tira la
    // mula para que la rueda dé vueltas.
    Solid(
      i,
      boxFaces(
        cx - 0.1,
        y1 - 0.08,
        cz - ancho / 2 - 0.09,
        cx + rp * 1.45,
        y1,
        cz - ancho / 2 - 0.01,
        Surface.own,
        ao: 0.9,
        tint: palo,
      ),
    ),
  ];
}

/// El cesto de las aceitunas: la canasta de mimbre y, encima, el montón de
/// aceitunas oscuras que asoma.
List<Solid> _cestoAceitunas(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const mimbre = 0xFFB08A50, aceituna = 0xFF4A4A2E;
  final h = y1 - y0, cx = (x0 + x1) / 2, cz = (z0 + z1) / 2;
  final r = math.min(x1 - x0, z1 - z0) / 2;
  final borde = y0 + h * 0.72;
  return [
    _caja(
      i,
      cx - r * 0.85,
      y0,
      cz - r * 0.85,
      cx + r * 0.85,
      borde,
      cz + r * 0.85,
      mimbre,
    ),
    _caja(
      i,
      cx - r * 0.72,
      borde,
      cz - r * 0.72,
      cx + r * 0.72,
      y1,
      cz + r * 0.72,
      aceituna,
    ),
  ];
}

/// Pilares cuadrados de piedra en el borde de un rectángulo, uno cada metro
/// más o menos, y arriba la viga corrida que los ata y sostiene el tejado.
List<Solid> _pilares(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1, {
  bool adosado = false,
}) {
  const g = 0.3, viga = 0.32;
  final cabeza = y1 - viga;
  final out = <Solid>[
    // La viga: cuatro tramos que no se pisan.
    Solid(i, boxFaces(x0, cabeza, z0, x1, y1, z0 + g, Surface.stone)),
    Solid(i, boxFaces(x0, cabeza, z1 - g, x1, y1, z1, Surface.stone)),
    Solid(i, boxFaces(x0, cabeza, z0 + g, x0 + g, y1, z1 - g, Surface.stone)),
    Solid(i, boxFaces(x1 - g, cabeza, z0 + g, x1, y1, z1 - g, Surface.stone)),
  ];
  void pilar(double cx, double cz) => out.add(
    Solid(
      i,
      boxFaces(
        cx - g / 2,
        y0,
        cz - g / 2,
        cx + g / 2,
        cabeza,
        cz + g / 2,
        Surface.stone,
        ao: 0.92,
      ),
    ),
  );
  final nx = math.max(1, ((x1 - x0) / 1.25).round());
  final nz = math.max(1, ((z1 - z0) / 1.25).round());
  // Atrás, la fila entera; salvo adosados a una pared, que no llevan.
  if (!adosado) {
    for (var k = 0; k <= nx; k++) {
      final x = x0 + g / 2 + (x1 - x0 - g) * k / nx;
      pilar(x, z0 + g / 2);
    }
  }
  // El frente, sólo con las esquinas, para ver los puestos de adentro.
  pilar(x0 + g / 2, z1 - g / 2);
  pilar(x1 - g / 2, z1 - g / 2);
  for (var k = 1; k < nz; k++) {
    final z = z0 + g / 2 + (z1 - z0 - g) * k / nz;
    pilar(x0 + g / 2, z);
    pilar(x1 - g / 2, z);
  }
  return out;
}

/// Un puesto: mesa de madera sobre cuatro patas y, encima, tres cajones
/// llenos —manzanas, naranjas y coles— a lo largo de la mesa.
List<Solid> _puesto(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
  bool alongX,
) {
  const mesa = 0xFF8A6440, cajon = 0xFFA8875A;
  const frutas = [0xFFB8402F, 0xFFE0902E, 0xFF6E9A3E];
  final h = y1 - y0;
  final tapa = y0 + h * 0.62, tablero = tapa - 0.06;
  const pata = 0.07;
  final out = <Solid>[
    _caja(i, x0, tablero, z0, x1, tapa, z1, mesa),
    for (final (px, pz) in [
      (x0, z0),
      (x1 - pata, z0),
      (x0, z1 - pata),
      (x1 - pata, z1 - pata),
    ])
      _caja(i, px, y0, pz, px + pata, tablero, pz + pata, mesa, ao: 0.85),
  ];
  final largo = alongX ? x1 - x0 : z1 - z0;
  final ancho = alongX ? z1 - z0 : x1 - x0;
  final paso = largo / 3;
  final borde = tapa + (y1 - tapa) * 0.6;
  for (var k = 0; k < 3; k++) {
    final a = (alongX ? x0 : z0) + paso * k + 0.04;
    final b = a + paso - 0.08;
    final c0 = (alongX ? z0 : x0) + ancho * 0.12;
    final c1 = (alongX ? z0 : x0) + ancho * 0.88;
    final (ax0, az0, ax1, az1) = alongX ? (a, c0, b, c1) : (c0, a, c1, b);
    out.add(_caja(i, ax0, tapa, az0, ax1, borde, az1, cajon));
    const m = 0.035;
    out.add(
      _caja(
        i,
        ax0 + m,
        borde,
        az0 + m,
        ax1 - m,
        y1,
        az1 - m,
        frutas[k],
        ao: 1.0,
      ),
    );
  }
  return out;
}

const int _oro = 0xFFE2B33C, _oroOscuro = 0xFFB88A24;

/// La moneda grande: un disco de oro de canto, mirando al frente, con el
/// sello hundido en el centro, sobre un pie corto de hierro.
List<Solid> _monedaGrande(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  final cx = (x0 + x1) / 2, cz = (z0 + z1) / 2;
  final r = math.min(x1 - x0, y1 - y0) / 2;
  final cy = y1 - r;
  final ancho = math.min(z1 - z0, r * 0.3);
  return [
    // El pie, sólo si queda lugar debajo: encastrada en una pared no lleva.
    if (cy - r * 0.9 > y0 + 0.05)
      _caja(
        i,
        cx - 0.05,
        y0,
        cz - 0.05,
        cx + 0.05,
        cy - r * 0.9,
        cz + 0.05,
        _hierro,
      ),
    Solid(i, _discoDeCanto(cx, cy, cz, r, ancho, _oro)),
    Solid(i, _discoDeCanto(cx, cy, cz, r * 0.62, ancho * 1.2, _oroOscuro)),
  ];
}

/// La mesa de acuñar: un banco recio de madera y, encima, tres pilitas de
/// monedas de distinta altura.
List<Solid> _mesaDeAcunar(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const mesa = 0xFF7A5634;
  final h = y1 - y0, w = x1 - x0, cz = (z0 + z1) / 2;
  final tapa = y0 + h * 0.7;
  const pata = 0.09;
  final r = math.min((z1 - z0) * 0.3, w * 0.11);
  return [
    _caja(i, x0, tapa - 0.09, z0, x1, tapa, z1, mesa),
    for (final px in [x0 + 0.03, x1 - 0.03 - pata])
      _caja(
        i,
        px,
        y0,
        z0 + 0.03,
        px + pata,
        tapa - 0.09,
        z1 - 0.03,
        mesa,
        ao: 0.85,
      ),
    for (final (f, alto) in [(0.22, 0.55), (0.5, 1.0), (0.78, 0.75)])
      Solid(
        i,
        prismFaces(
          Plaza.ring(x0 + w * f, cz, r),
          tapa,
          tapa + (y1 - tapa) * alto,
          Surface.own,
          ao: 1.04,
          tint: _oro,
        ),
      ),
  ];
}

/// Un disco de canto, de ocho lados, en el plano XY y de [ancho] en z.
List<Facet> _discoDeCanto(
  double cx,
  double cy,
  double cz,
  double r,
  double ancho,
  int color,
) {
  final mid = V3(cx, cy, cz);
  Facet cara(List<V3> v) =>
      Facet(v, Facet.normalOf(v, away: mid), Surface.own, ao: 1.0, tint: color);
  final z0 = cz - ancho / 2, z1 = cz + ancho / 2;
  final pts = [
    for (var k = 0; k < 8; k++)
      (
        cx + r * math.cos(math.pi / 8 + k * math.pi / 4),
        cy + r * math.sin(math.pi / 8 + k * math.pi / 4),
      ),
  ];
  return [
    cara([for (final (x, y) in pts) V3(x, y, z1)]),
    cara([for (final (x, y) in pts.reversed) V3(x, y, z0)]),
    for (var k = 0; k < 8; k++)
      cara([
        V3(pts[k].$1, pts[k].$2, z0),
        V3(pts[(k + 1) % 8].$1, pts[(k + 1) % 8].$2, z0),
        V3(pts[(k + 1) % 8].$1, pts[(k + 1) % 8].$2, z1),
        V3(pts[k].$1, pts[k].$2, z1),
      ]),
  ];
}

/// Un olivo: el tronco corto, grueso y oscuro, y la copa baja y más ancha
/// que alta, de un verde ceniza, en dos cuerpos.
List<Solid> _olivo(int i, TownPiece p, double y0, double y1) {
  final cx = p.cx, cz = p.cz, w = p.w / 2, d = p.d / 2, h = y1 - y0;
  const tronco = 0xFF5C4A38, hoja = 0xFF667348, hojaClara = 0xFF768451;
  final t = p.w * 0.11;
  return [
    Solid(
      i,
      boxFaces(
        cx - t,
        y0,
        cz - t,
        cx + t,
        y0 + h * 0.45,
        cz + t,
        Surface.own,
        ao: 0.85,
        tint: tronco,
      ),
    ),
    Solid(
      i,
      boxFaces(
        cx - w,
        y0 + h * 0.4,
        cz - d,
        cx + w,
        y0 + h * 0.78,
        cz + d,
        Surface.own,
        ao: 0.98,
        tint: hoja,
      ),
    ),
    Solid(
      i,
      boxFaces(
        cx - w * 0.62,
        y0 + h * 0.78,
        cz - d * 0.62,
        cx + w * 0.62,
        y1,
        cz + d * 0.62,
        Surface.own,
        ao: 1.05,
        tint: hojaClara,
      ),
    ),
  ];
}

/// Las gallinas no se archivan con lo quieto: andan por el gallinero, así
/// que se dibujan cada fotograma (ver `gallinaFacets` y el pintor). La pieza
/// sólo marca el rectángulo por donde picotean, y su alto, el tamaño de una.
List<Solid> _gallinas(
  int i,
  int seed,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) => const [];

/// Una gallina de bloques parada en ([cx], [y0], [cz]) mirando hacia
/// [rumbo] (radianes, cero hacia +x), de [t] de alto y de color [c]: las
/// patas, el cuerpo, la cola levantada, la cabeza con el pico, la cresta y
/// la barbilla. [pica] (de cero a uno) le baja la cabeza a picotear.
/// Cada caja son seis caras seguidas, como en `ovejaFacets`.
List<Facet> gallinaFacets(
  double cx,
  double y0,
  double cz,
  double rumbo,
  double t,
  int c, {
  double pica = 0,
}) {
  const pico = 0xFFE2A83C, rojo = 0xFFB8302A;
  final fx = math.cos(rumbo), fz = math.sin(rumbo);
  final sx = -fz, sz = fx;
  V3 en(double l, double y, double b) =>
      V3(cx + (fx * l + sx * b) * t, y0 + y * t, cz + (fz * l + sz * b) * t);
  final out = <Facet>[];
  void caja(double a0, double a1, double v0, double v1, double b, int col) {
    final v = [
      en(a0, v0, -b),
      en(a1, v0, -b),
      en(a1, v0, b),
      en(a0, v0, b),
      en(a0, v1, -b),
      en(a1, v1, -b),
      en(a1, v1, b),
      en(a0, v1, b),
    ];
    final mid = en((a0 + a1) / 2, (v0 + v1) / 2, 0);
    for (final q in const [
      [0, 1, 2, 3],
      [4, 7, 6, 5],
      [0, 4, 5, 1],
      [1, 5, 6, 2],
      [2, 6, 7, 3],
      [3, 7, 4, 0],
    ]) {
      final f = [for (final k in q) v[k]];
      out.add(Facet(f, Facet.normalOf(f, away: mid), Surface.own, tint: col));
    }
  }

  // La cabeza baja y se adelanta un poco al picotear.
  final dy = -0.3 * pica, dl = 0.1 * pica;
  caja(-0.05, 0.0, 0, 0.24, 0.11, pico);
  caja(0.04, 0.09, 0, 0.24, 0.11, pico);
  caja(-0.3, 0.26, 0.22, 0.62, 0.2, c);
  caja(-0.44, -0.26, 0.48, 0.8, 0.11, c);
  caja(0.16 + dl, 0.38 + dl, 0.55 + dy, 0.92 + dy, 0.13, c);
  caja(0.38 + dl, 0.5 + dl, 0.7 + dy, 0.78 + dy, 0.05, pico);
  caja(0.2 + dl, 0.34 + dl, 0.92 + dy, 1.0 + dy, 0.035, rojo);
  caja(0.38 + dl, 0.44 + dl, 0.58 + dy, 0.7 + dy, 0.04, rojo);
  return out;
}

/// La colmena: un banquito de madera y encima la paja trenzada en roscos que
/// se cierran hacia arriba, con la piquera oscura delante (+z).
List<Solid> _colmena(int i, TownPiece p, double y0, double y1) {
  final cx = p.cx, cz = p.cz, r = math.min(p.w, p.d) / 2, h = y1 - y0;
  const paja = 0xFFC9A55A, banco = 0xFF6B573F;
  final pie = y0 + h * 0.18;
  final out = <Solid>[
    Solid(
      i,
      boxFaces(
        cx - r * 0.85,
        y0,
        cz - r * 0.85,
        cx + r * 0.85,
        pie,
        cz + r * 0.85,
        Surface.own,
        ao: 0.88,
        tint: banco,
      ),
    ),
  ];
  var y = pie;
  for (final (rr, alto) in const [
    (0.92, 0.26),
    (0.84, 0.2),
    (0.68, 0.18),
    (0.46, 0.12),
    (0.22, 0.06),
  ]) {
    final yb = y + (h - (pie - y0)) * alto / 0.82;
    out.add(
      Solid(
        i,
        prismFaces(
          Plaza.ring(cx, cz, r * rr),
          y,
          yb,
          Surface.own,
          ao: 0.94 + (0.92 - rr) * 0.15,
          tint: paja,
        ),
      ),
    );
    y = yb;
  }
  // La piquera.
  out.add(
    Solid(
      i,
      boxFaces(
        cx - r * 0.18,
        pie,
        cz + r * 0.82,
        cx + r * 0.18,
        pie + h * 0.1,
        cz + r * 0.95,
        Surface.own,
        ao: 0.6,
        tint: 0xFF2E2620,
      ),
    ),
  );
  return out;
}

/// Un piso de entramado: la pared encalada, las ventanas, y por encima de la
/// cal sólo el marco de madera oscura —la solera de abajo, la de arriba y los
/// esquineros—. Con pies derechos y riostras en cruz quedaba recargado.
List<Facet> _entramado(
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
  TownCharacter? place,
) {
  // Las vigas, al ras de la pared como las ventanas: si asoman, aunque sea
  // un pelo, de costado la ventana se pinta encima de una viga que tiene
  // delante.
  const cal = 0xFFEDE6D4, madera = 0xFF4E3A2A, ras = 0.0;
  final faces = boxFaces(x0, y0, z0, x1, y1, z1, Surface.own, tint: cal);
  _hangWindows(faces, y0, y1, place);
  final h = y1 - y0, g = math.min(0.07, h * 0.08);
  for (var k = 0; k < faces.length; k++) {
    final f = faces[k];
    if (f.n.y.abs() > 0.01) continue;
    final onZ = f.n.z.abs() > 0.5;
    var lo = double.infinity, hi = -double.infinity, out = 0.0;
    for (final p in f.v) {
      final t = onZ ? p.x : p.z;
      if (t < lo) lo = t;
      if (t > hi) hi = t;
      out = (onZ ? p.z : p.x) + (onZ ? f.n.z : f.n.x) * ras;
    }
    V3 en(double t, double y) => onZ ? V3(t, y, out) : V3(out, y, t);
    Facet viga(List<V3> v) => Facet(v, f.n, Surface.own, tint: madera, ao: 0.9);
    Facet rect(double a, double b, double ya, double yb) =>
        viga([en(a, ya), en(b, ya), en(b, yb), en(a, yb)]);
    final vigas = <Facet>[
      rect(lo, hi, y0, y0 + g),
      rect(lo, hi, y1 - g, y1),
      rect(lo, lo + g, y0, y1),
      rect(hi - g, hi, y0, y1),
    ];
    faces[k] = Facet(
      f.v,
      f.n,
      f.surface,
      ao: f.ao,
      tint: f.tint,
      // Las vigas primero y las ventanas encima: la ventana corta la viga.
      decals: [...vigas, ...?f.decals],
    );
  }
  return faces;
}

/// La caldera de cobre: el fogón de piedra, la panza de cobre con su borde,
/// la campana que se cierra encima y el caño que sube.
List<Solid> _caldera(int i, TownPiece p, double y0, double y1) {
  final cx = p.cx, cz = p.cz, r = math.min(p.w, p.d) / 2, h = y1 - y0;
  const cobre = 0xFFB8733A, cobreClaro = 0xFFD08A48, piedra = 0xFF7E786C;
  Solid aro(double rr, double ya, double yb, int c, double ao) => Solid(
    i,
    prismFaces(Plaza.ring(cx, cz, rr), ya, yb, Surface.own, ao: ao, tint: c),
  );
  return [
    aro(r * 0.92, y0, y0 + h * 0.14, piedra, 0.86),
    aro(r, y0 + h * 0.14, y0 + h * 0.5, cobre, 1.0),
    aro(r * 1.05, y0 + h * 0.5, y0 + h * 0.56, cobreClaro, 1.06),
    aro(r * 0.8, y0 + h * 0.56, y0 + h * 0.66, cobre, 1.02),
    aro(r * 0.52, y0 + h * 0.66, y0 + h * 0.74, cobre, 1.04),
    aro(r * 0.14, y0 + h * 0.74, y1, cobreClaro, 1.0),
  ];
}

/// Los sacos de cebada, apilados de a tres y uno encima.
List<Solid> _sacos(int i, TownPiece p, double y0, double y1) {
  final h = (y1 - y0) / 2;
  const arpillera = 0xFFAE9466, atado = 0xFF6E5C3E;
  final out = <Solid>[];
  final along = p.w >= p.d;
  final largo = along ? p.w : p.d, ancho = along ? p.d : p.w;
  final paso = largo / 3;
  void saco(double t, double ya, double s) {
    final c = -largo / 2 + paso * (t + 0.5);
    final cx = along ? p.cx + c : p.cx, cz = along ? p.cz : p.cz + c;
    final rr = math.min(paso, ancho) * 0.5 * s;
    out.add(
      Solid(
        i,
        prismFaces(
          Plaza.ring(cx, cz, rr),
          ya,
          ya + h * 0.82,
          Surface.own,
          ao: 0.98,
          tint: arpillera,
        ),
      ),
    );
    out.add(
      Solid(
        i,
        prismFaces(
          Plaza.ring(cx, cz, rr * 0.4),
          ya + h * 0.82,
          ya + h,
          Surface.own,
          ao: 0.9,
          tint: atado,
        ),
      ),
    );
  }

  for (var t = 0; t < 3; t++) {
    saco(t.toDouble(), y0, 1);
  }
  saco(0.5, y0 + h * 0.8, 0.95);
  saco(1.5, y0 + h * 0.8, 0.9);
  return out;
}

/// La mesa de la taberna, en la calle: el tablero sobre sus patas, un banco a
/// cada lado y tres jarras encima.
List<Solid> _mesaTaberna(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const madera = 0xFF7A5634, clara = 0xFF9A7448, jarra = 0xFFB8865A;
  final h = y1 - y0, w = x1 - x0, d = z1 - z0;
  final mz0 = z0 + d * 0.3, mz1 = z1 - d * 0.3;
  final tapa = y0 + h * 0.7;
  Solid caja(
    double a,
    double ya,
    double c,
    double b,
    double yb,
    double e,
    int t,
    double ao,
  ) => Solid(i, boxFaces(a, ya, c, b, yb, e, Surface.own, ao: ao, tint: t));
  final out = <Solid>[
    caja(x0, tapa - h * 0.08, mz0, x1, tapa, mz1, clara, 1.04),
    for (final x in [x0 + w * 0.08, x1 - w * 0.08 - w * 0.06])
      caja(
        x,
        y0,
        mz0 + d * 0.06,
        x + w * 0.06,
        tapa - h * 0.08,
        mz1 - d * 0.06,
        madera,
        0.88,
      ),
    // Los bancos.
    for (final (a, b) in [(z0, z0 + d * 0.18), (z1 - d * 0.18, z1)])
      caja(x0 + w * 0.05, y0, a, x1 - w * 0.05, y0 + h * 0.42, b, madera, 0.94),
  ];
  for (var k = 0; k < 3; k++) {
    final cx = x0 + w * (0.25 + 0.25 * k);
    final cz = (mz0 + mz1) / 2 + (k.isOdd ? d * 0.06 : -d * 0.06);
    final r = math.min(w, d) * 0.045;
    out.add(
      Solid(
        i,
        prismFaces(
          Plaza.ring(cx, cz, r),
          tapa,
          tapa + h * 0.22,
          Surface.own,
          ao: 1.04,
          tint: jarra,
        ),
      ),
    );
    out.add(
      Solid(
        i,
        prismFaces(
          Plaza.ring(cx, cz, r * 0.85),
          tapa + h * 0.22,
          tapa + h * 0.27,
          Surface.own,
          ao: 1.1,
          tint: 0xFFF2EAD8,
        ),
      ),
    );
  }
  return out;
}

const _maderaPozo = 0xFF6E5236;

/// El brocal: redondo, de piedra, con su borde más claro y el agua oscura
/// adentro. Si es más largo que ancho, un pilón: la piedra y el agua a ras.
List<Solid> _pozo(
  int i,
  TownPiece p,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const piedra = 0xFFAFA38A, borde = 0xFFBDB197, agua = 0xFF2F4E5E;
  if ((p.w - p.d).abs() > 0.15) {
    final g = math.min(p.w, p.d) * 0.16;
    return [
      Solid(
        i,
        boxFaces(x0, y0, z0, x1, y1, z1, Surface.own, ao: 0.95, tint: piedra),
      ),
      Solid(
        i,
        boxFaces(
          x0 + g,
          y1,
          z0 + g,
          x1 - g,
          y1 + 0.006,
          z1 - g,
          Surface.own,
          ao: 1.0,
          tint: agua,
        ),
      ),
    ];
  }
  final cx = p.cx, cz = p.cz, r = math.min(p.w, p.d) / 2, h = y1 - y0;
  Solid aro(double rr, double ya, double yb, int c, double ao) => Solid(
    i,
    prismFaces(Plaza.ring(cx, cz, rr), ya, yb, Surface.own, ao: ao, tint: c),
  );
  return [
    aro(r * 0.94, y0, y1 - h * 0.14, piedra, 0.94),
    aro(r, y1 - h * 0.14, y1, borde, 1.04),
    aro(r * 0.72, y1, y1 + 0.006, agua, 1.0),
  ];
}

/// El torno, de punta a punta a lo ancho entre los dos postes: arriba el
/// rodillo con la soga enrollada y la manivela en una punta, y la soga que
/// baja hasta el balde, colgado sobre la boca del pozo.
List<Solid> _torno(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const soga = 0xFFC9B07A, hierro = 0xFF3E3A36, balde = 0xFF8A6238;
  final cz = (z0 + z1) / 2, cx = (x0 + x1) / 2;
  final rr = math.min(0.07, (z1 - z0) / 2);
  Solid caja(
    double a,
    double ya,
    double c,
    double b,
    double yb,
    double d,
    int t,
    double ao,
  ) => Solid(i, boxFaces(a, ya, c, b, yb, d, Surface.own, ao: ao, tint: t));
  final top = y1 - rr * 2;
  // El balde, grande: que se vea de lejos colgando sobre la boca.
  const br = 0.27;
  final bBot = y0 + 0.16, bTop = math.min(y0 + 0.64, top - 0.2);
  return [
    // El rodillo.
    caja(x0, top, cz - rr, x1, y1, cz + rr, _maderaPozo, 0.95),
    // La soga enrollada, en el medio del rodillo.
    caja(
      cx - 0.12,
      top - 0.01,
      cz - rr - 0.01,
      cx + 0.12,
      y1 + 0.01,
      cz + rr + 0.01,
      soga,
      1.0,
    ),
    // La manivela: el brazo que baja y el mango que sale.
    caja(x1, top - 0.16, cz - 0.02, x1 + 0.04, y1 - rr, cz + 0.02, hierro, 0.9),
    caja(x1, top - 0.16, cz, x1 + 0.04, top - 0.12, cz + 0.12, hierro, 0.9),
    // La soga que baja.
    caja(cx - 0.012, bTop, cz - 0.012, cx + 0.012, top, cz + 0.012, soga, 1.0),
    // El balde, con su aro.
    Solid(
      i,
      prismFaces(
        Plaza.ring(cx, cz, br * 0.85),
        bBot,
        bTop,
        Surface.own,
        ao: 0.95,
        tint: balde,
      ),
    ),
    Solid(
      i,
      prismFaces(
        Plaza.ring(cx, cz, br * 0.9),
        bTop - (bTop - bBot) * 0.22,
        bTop - (bTop - bBot) * 0.1,
        Surface.own,
        ao: 0.9,
        tint: hierro,
      ),
    ),
  ];
}

/// Girasoles en su cajón de madera: el cajón con el césped a la vista, y en
/// fila el tallo, dos hojas y la flor grande, amarilla con el centro marrón,
/// cada una mirando para su lado. Se leen como flores al instante.
List<Solid> _flores(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const tallo = 0xFF4E7A34, petalo = 0xFFF0C53A, centro = 0xFF6B4524;
  const madera = 0xFF7A5A3A, cesped = 0xFF5E8A3C;
  // El cajón, y el césped un poco más abajo que el borde.
  final caja = math.min(0.2, (y1 - y0) * 0.26);
  final g = math.min(0.05, (z1 - z0) * 0.14);
  final suelo = y0 + caja - 0.03;
  final h = y1 - suelo, cz = (z0 + z1) / 2;
  final n = math.max(1, ((x1 - x0) / 0.5).round());
  final paso = (x1 - x0) / n;
  final out = <Solid>[
    Solid(
      i,
      boxFaces(
        x0,
        y0,
        z0,
        x1,
        y0 + caja,
        z1,
        Surface.own,
        ao: 0.92,
        tint: madera,
      ),
    ),
    Solid(
      i,
      boxFaces(
        x0 + g,
        y0 + caja,
        z0 + g,
        x1 - g,
        y0 + caja + 0.006,
        z1 - g,
        Surface.own,
        ao: 0.9,
        tint: cesped,
      ),
    ),
  ];
  // Un disco de ocho lados que mira hacia [ang] (cero, a la calle), con la
  // cara de atrás a [da] y la de adelante a [db] de su centro.
  List<Facet> disco(
    double cx,
    double cy,
    double cz,
    double r,
    double ang,
    double da,
    double db,
    int c,
  ) {
    final fx = math.sin(ang), fz = math.cos(ang);
    final rx = fz, rz = -fx;
    V3 en(double u, double v, double d) =>
        V3(cx + rx * u + fx * d, cy + v, cz + rz * u + fz * d);
    final pts = [
      for (var k = 0; k < 8; k++)
        (
          r * math.cos(math.pi / 8 + k * math.pi / 4),
          r * math.sin(math.pi / 8 + k * math.pi / 4),
        ),
    ];
    final mid = en(0, 0, (da + db) / 2);
    final f = <Facet>[
      Facet(
        [for (final (u, v) in pts) en(u, v, db)],
        V3(fx, 0, fz),
        Surface.own,
        tint: c,
      ),
      Facet(
        [for (final (u, v) in pts.reversed) en(u, v, da)],
        V3(-fx, 0, -fz),
        Surface.own,
        ao: 0.8,
        tint: c,
      ),
    ];
    for (var k = 0; k < 8; k++) {
      final (ua, va) = pts[k];
      final (ub, vb) = pts[(k + 1) % 8];
      final v = [
        en(ua, va, da),
        en(ub, vb, da),
        en(ub, vb, db),
        en(ua, va, db),
      ];
      f.add(
        Facet(v, Facet.normalOf(v, away: mid), Surface.own, ao: 0.9, tint: c),
      );
    }
    return f;
  }

  // Para dónde mira cada una: casi todas hacia la calle, pero ninguna igual.
  const giros = [-0.55, 0.35, -0.15, 0.7, -0.8, 0.2, 0.5, -0.35];
  for (var k = 0; k < n; k++) {
    final cx = x0 + paso * (k + 0.5);
    // Desparejos de alto, como de verdad.
    final alto = h * (k.isEven ? 1.0 : 0.84);
    final r = math.min(paso * 0.42, alto * 0.24);
    final cabeza = suelo + alto - r;
    const t = 0.028;
    out.add(
      Solid(
        i,
        boxFaces(
          cx - t,
          y0,
          cz - t,
          cx + t,
          cabeza,
          cz + t,
          Surface.own,
          ao: 0.9,
          tint: tallo,
        ),
      ),
    );
    // Las hojas, una a cada lado a distinta altura.
    for (final (lado, at) in [(-1.0, 0.35), (1.0, 0.55)]) {
      final hy = suelo + (cabeza - suelo) * at;
      out.add(
        Solid(
          i,
          boxFaces(
            lado < 0 ? cx - r * 0.75 : cx + t,
            hy,
            cz - 0.04,
            lado < 0 ? cx - t : cx + r * 0.75,
            hy + 0.05,
            cz + 0.04,
            Surface.own,
            ao: 0.92,
            tint: tallo,
          ),
        ),
      );
    }
    final giro = giros[k % giros.length];
    out.add(Solid(i, disco(cx, cabeza, cz, r, giro, t, t + 0.04, petalo)));
    out.add(
      Solid(
        i,
        disco(cx, cabeza, cz, r * 0.45, giro, t + 0.04, t + 0.07, centro),
      ),
    );
  }
  return out;
}

/// Un bancal de huerta: el cajón de madera, la tierra a ras del borde, y dos
/// filas de hortalizas grandes y contadas, de una sola clase por bancal:
/// repollos verdes o zapallos naranjas, en damero entre los bancales, para
/// que se lea como huerta de un vistazo y sin ruido.
List<Solid> _bancal(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const madera = 0xFF7A5A3A, tierra = 0xFF5A4030;
  const repollo = 0xFF6E9A44, repolloClaro = 0xFF9CC266;
  const zapallo = 0xFFDD8A2E, cabito = 0xFF4E6A2C;
  final caja = math.min(0.2, (y1 - y0) * 0.45);
  final g = math.min(0.05, (z1 - z0) * 0.08);
  final suelo = y0 + caja;
  final out = <Solid>[
    Solid(
      i,
      boxFaces(
        x0,
        y0,
        z0,
        x1,
        suelo - 0.02,
        z1,
        Surface.own,
        ao: 0.92,
        tint: madera,
      ),
    ),
    Solid(
      i,
      boxFaces(
        x0 + g,
        suelo - 0.02,
        z0 + g,
        x1 - g,
        suelo,
        z1 - g,
        Surface.own,
        ao: 0.9,
        tint: tierra,
      ),
    ),
  ];
  Solid aro(
    double cx,
    double cz,
    double r,
    double ya,
    double yb,
    int c,
    double ao,
  ) => Solid(
    i,
    prismFaces(Plaza.ring(cx, cz, r), ya, yb, Surface.own, ao: ao, tint: c),
  );
  final alto = y1 - suelo;
  final n = math.max(1, ((x1 - x0 - 2 * g) / 0.42).floor());
  final paso = (x1 - x0 - 2 * g) / n;
  final r = math.min(paso * 0.36, (z1 - z0) * 0.21);
  // De qué es este bancal: en damero según dónde queda.
  final repollos = ((x0 + x1) > 0) == ((z0 + z1) > 0);
  for (var fila = 0; fila < 2; fila++) {
    final cz = z0 + (z1 - z0) * (fila == 0 ? 0.3 : 0.7);
    for (var k = 0; k < n; k++) {
      final cx = x0 + g + paso * (k + 0.5);
      if (repollos) {
        // El repollo: la mata ancha y el cogollo claro encima.
        out.add(aro(cx, cz, r, suelo, suelo + alto * 0.6, repollo, 0.95));
        out.add(
          aro(
            cx,
            cz,
            r * 0.6,
            suelo + alto * 0.6,
            suelo + alto,
            repolloClaro,
            1.02,
          ),
        );
      } else {
        // El zapallo: bajo y redondo, con su cabito.
        out.add(aro(cx, cz, r * 1.05, suelo, suelo + alto * 0.7, zapallo, 1.0));
        out.add(
          aro(
            cx,
            cz,
            r * 0.2,
            suelo + alto * 0.7,
            suelo + alto * 0.95,
            cabito,
            0.95,
          ),
        );
      }
    }
  }
  return out;
}

/// El espantapájaros: el palo clavado, el travesaño de los brazos con las
/// mangas de paja, la camisa, la cabeza de paja y el sombrero de ala ancha.
List<Solid> _espantapajaros(int i, TownPiece p, double y0, double y1) {
  const palo = 0xFF6E5236, camisa = 0xFFA4523A, paja = 0xFFE0C068;
  const sombrero = 0xFF4A3A2A;
  final cx = p.cx, cz = p.cz, h = y1 - y0;
  final brazos = math.max(p.w, p.d) / 2;
  Solid caja(
    double ax,
    double ay,
    double az,
    double bx,
    double by,
    double bz,
    int c,
    double ao,
  ) => Solid(i, boxFaces(ax, ay, az, bx, by, bz, Surface.own, ao: ao, tint: c));
  const t = 0.035;
  final hombro = y0 + h * 0.66;
  final cuello = y0 + h * 0.74;
  final cabeza = y0 + h * 0.86;
  return [
    caja(cx - t, y0, cz - t, cx + t, cuello, cz + t, palo, 0.9),
    // Los brazos: el travesaño y la paja que asoma en las puntas.
    caja(
      cx - brazos,
      hombro - 0.035,
      cz - 0.035,
      cx + brazos,
      hombro + 0.035,
      cz + 0.035,
      camisa,
      0.95,
    ),
    caja(
      cx - brazos - 0.06,
      hombro - 0.03,
      cz - 0.03,
      cx - brazos,
      hombro + 0.03,
      cz + 0.03,
      paja,
      1.0,
    ),
    caja(
      cx + brazos,
      hombro - 0.03,
      cz - 0.03,
      cx + brazos + 0.06,
      hombro + 0.03,
      cz + 0.03,
      paja,
      1.0,
    ),
    // La camisa.
    caja(
      cx - 0.13,
      y0 + h * 0.42,
      cz - 0.07,
      cx + 0.13,
      hombro + 0.04,
      cz + 0.07,
      camisa,
      0.96,
    ),
    // La cabeza de paja.
    Solid(
      i,
      prismFaces(
        Plaza.ring(cx, cz, 0.1),
        cuello,
        cabeza,
        Surface.own,
        ao: 1.0,
        tint: paja,
      ),
    ),
    // El sombrero: el ala y la copa.
    caja(
      cx - 0.18,
      cabeza,
      cz - 0.18,
      cx + 0.18,
      cabeza + 0.03,
      cz + 0.18,
      sombrero,
      0.95,
    ),
    caja(
      cx - 0.09,
      cabeza + 0.03,
      cz - 0.09,
      cx + 0.09,
      y1,
      cz + 0.09,
      sombrero,
      0.95,
    ),
  ];
}

/// Fardos de paja apilados en capas, cada capa trabada sobre la de abajo y
/// la de arriba un fardo más corta. Cada fardo es un bloque grande de color
/// liso de paja, en dos tonos alternados, con una junta entre fardo y fardo:
/// sin ataduras ni rayas, que de lejos ensuciaban.
List<Solid> _fardos(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const paja = 0xFFD8BC6C, pajaSombra = 0xFFC7AA5C;
  const largo = 0.72;
  final capas = math.max(1, ((y1 - y0) / 0.34).round());
  final out = <Solid>[];
  final alto = (y1 - y0) / capas;
  for (var capa = 0; capa < capas; capa++) {
    final ya = y0 + alto * capa;
    final a = x0 + largo / 2 * capa;
    final b = x1 - largo / 2 * capa;
    if (b - a < largo * 0.8) break;
    final n = math.max(1, ((b - a) / largo).round());
    final paso = (b - a) / n;
    for (var k = 0; k < n; k++) {
      const g = 0.015;
      out.add(
        Solid(
          i,
          boxFaces(
            a + paso * k + g,
            ya,
            z0 + g,
            a + paso * (k + 1) - g,
            ya + alto - g,
            z1 - g,
            Surface.own,
            ao: 0.97,
            tint: (k + capa).isEven ? paja : pajaSombra,
          ),
        ),
      );
    }
  }
  return out;
}

/// El tejado de paja: la misma forma a dos aguas, pero del color de la paja,
/// más oscura en los hastiales, que es donde se ve el corte del haz.
List<Solid> _techoPaja(
  int i,
  TownPiece p,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const paja = 0xFFB3914C, corte = 0xFF957638;
  return [
    Solid(i, [
      for (final f in gableFaces(x0, y0, z0, x1, y1, z1, p.alongX))
        Facet(
          f.v,
          f.n,
          Surface.own,
          ao: f.n.y.abs() < 0.01 ? 0.92 : 1.0,
          tint: f.n.y.abs() < 0.01 ? corte : paja,
        ),
    ]),
  ];
}

/// Una cerca baja de palos: postes cada poco más de medio metro y dos
/// travesaños corridos, todo de madera lisa.
List<Solid> _cerca(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const madera = 0xFF7A5A3A, palo = 0xFF6A4C30;
  final largoX = (x1 - x0) >= (z1 - z0);
  final largo = largoX ? x1 - x0 : z1 - z0;
  final cx = (x0 + x1) / 2, cz = (z0 + z1) / 2;
  final h = y1 - y0;
  const t = 0.05, r = 0.035;
  final n = math.max(1, (largo / 0.6).ceil());
  final out = <Solid>[];
  for (var k = 0; k <= n; k++) {
    final u = (largoX ? x0 : z0) + largo * k / n;
    final (ax, az) = largoX ? (u, cz) : (cx, u);
    out.add(
      Solid(
        i,
        boxFaces(
          ax - t,
          y0,
          az - t,
          ax + t,
          y1,
          az + t,
          Surface.own,
          ao: 0.9,
          tint: palo,
        ),
      ),
    );
  }
  for (final at in [0.45, 0.85]) {
    final y = y0 + h * at;
    out.add(
      Solid(
        i,
        largoX
            ? boxFaces(
                x0,
                y - r,
                cz - r,
                x1,
                y + r,
                cz + r,
                Surface.own,
                ao: 0.95,
                tint: madera,
              )
            : boxFaces(
                cx - r,
                y - r,
                z0,
                cx + r,
                y + r,
                z1,
                Surface.own,
                ao: 0.95,
                tint: madera,
              ),
      ),
    );
  }
  return out;
}

/// Las ovejas no se archivan con lo quieto: andan por el corral, así que se
/// dibujan cada fotograma (ver `ovejaFacets` y el pintor). La pieza sólo
/// marca el rectángulo por donde pastan.
List<Solid> _ovejas(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) => const [];

/// Una oveja parada en ([cx], [y0], [cz]) mirando hacia [rumbo] (radianes,
/// cero hacia +x), de tamaño [t] (uno, una grande; menos, un cordero).
/// Gordita: el cuerpo de lana con el lomo redondeado, la cara oscura con las
/// orejas para los costados y el copete de lana encima, las patas oscuras y
/// la colita.
List<Facet> ovejaFacets(
  double cx,
  double y0,
  double cz,
  double rumbo,
  double t,
) {
  const lana = 0xFFE4DED0, lanaSombra = 0xFFD2CBBB, cara = 0xFF38302B;
  final fx = math.cos(rumbo), fz = math.sin(rumbo);
  final sx = -fz, sz = fx;
  V3 en(double l, double y, double c) =>
      V3(cx + fx * l + sx * c, y, cz + fz * l + sz * c);
  final out = <Facet>[];
  // Una caja en coordenadas de la oveja: l hacia adelante, c al costado.
  void caja(
    double la,
    double ya,
    double ca,
    double lb,
    double yb,
    double cb,
    int col,
    double ao,
  ) {
    final v = [
      en(la, ya, ca),
      en(lb, ya, ca),
      en(lb, ya, cb),
      en(la, ya, cb),
      en(la, yb, ca),
      en(lb, yb, ca),
      en(lb, yb, cb),
      en(la, yb, cb),
    ];
    final mid = en((la + lb) / 2, (ya + yb) / 2, (ca + cb) / 2);
    for (final q in const [
      [0, 1, 2, 3],
      [4, 7, 6, 5],
      [0, 4, 5, 1],
      [1, 5, 6, 2],
      [2, 6, 7, 3],
      [3, 7, 4, 0],
    ]) {
      final f = [for (final k in q) v[k]];
      out.add(
        Facet(
          f,
          Facet.normalOf(f, away: mid),
          Surface.own,
          ao: ao,
          tint: col,
        ),
      );
    }
  }

  final largo = 0.5 * t, ancho = 0.34 * t, pata = 0.12 * t;
  final cuerpo = 0.27 * t;
  final hl = largo / 2, hc = ancho / 2;
  final p = 0.028 * t;
  for (final (pl, pc) in [(-1, -1), (1, -1), (-1, 1), (1, 1)]) {
    final l = pl * (hl - 0.07 * t), c = pc * (hc - 0.07 * t);
    caja(l - p, y0, c - p, l + p, y0 + pata + 0.02, c + p, cara, 0.9);
  }
  final y1c = y0 + pata + cuerpo * 0.68;
  caja(-hl, y0 + pata, -hc, hl, y1c, hc, lana, 1.0);
  final i2 = 0.045 * t;
  caja(
    -hl + i2,
    y1c,
    -hc + i2,
    hl - i2,
    y0 + pata + cuerpo,
    hc - i2,
    lana,
    1.04,
  );
  final c0 = 0.045 * t, lc = -(hl + 0.03 * t);
  caja(
    lc - c0,
    y1c - 0.06 * t,
    -c0,
    lc + c0,
    y1c + 0.02 * t,
    c0,
    lanaSombra,
    0.98,
  );
  final lf = hl + 0.05 * t, c = 0.075 * t;
  final ya = y0 + pata + cuerpo * 0.38, yb = y0 + pata + cuerpo + 0.04 * t;
  caja(lf - c, ya, -c, lf + c, yb, c, cara, 0.95);
  for (final lado in [-1.0, 1.0]) {
    final oc = lado * (c + 0.04 * t);
    final e = 0.035 * t, f = 0.022 * t;
    caja(
      lf - f,
      yb - 0.07 * t,
      oc - e,
      lf + f,
      yb - 0.035 * t,
      oc + e,
      cara,
      0.9,
    );
  }
  final k = c * 0.8;
  caja(lf - k, yb, -k, lf + k, yb + 0.05 * t, k, lana, 1.04);
  return out;
}

/// El cobertizo de tablas: una caja de madera de color liso, con los cuatro
/// postes de las esquinas más oscuros y un ventanuco oscuro en el frente.
/// Sin vetas ni tablas dibujadas: el color de la madera alcanza.
List<Solid> _cobertizo(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const tabla = 0xFF9A7650, poste = 0xFF5E4430, hueco = 0xFF3A3028;
  final h = y1 - y0;
  final caja = boxFaces(
    x0,
    y0,
    z0,
    x1,
    y1,
    z1,
    Surface.own,
    ao: 0.95,
    tint: tabla,
  );
  // El ventanuco, en la cara de adelante (z1).
  for (var k = 0; k < caja.length; k++) {
    final f = caja[k];
    if (f.n.z < 0.5) continue;
    final cx = (x0 + x1) / 2, ya = y0 + h * 0.5, yb = y0 + h * 0.75;
    const a = 0.12;
    caja[k] = Facet(
      f.v,
      f.n,
      f.surface,
      ao: f.ao,
      tint: f.tint,
      decals: [
        Facet(
          [
            V3(cx - a, ya, z1),
            V3(cx + a, ya, z1),
            V3(cx + a, yb, z1),
            V3(cx - a, yb, z1),
          ],
          f.n,
          Surface.own,
          tint: hueco,
        ),
      ],
    );
  }
  const t = 0.055;
  return [
    Solid(i, caja),
    for (final (x, z) in [(x0, z0), (x1, z0), (x0, z1), (x1, z1)])
      Solid(
        i,
        boxFaces(
          x - t,
          y0,
          z - t,
          x + t,
          y1 + 0.01,
          z + t,
          Surface.own,
          ao: 0.9,
          tint: poste,
        ),
      ),
  ];
}

/// Un tejado de una sola caída: alto atrás (z0) y bajo adelante (z1), con
/// sus dos costados en triángulo. Del color de las tejas del pueblo.
List<Facet> _faldon(
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  final grueso = math.min(0.06, (y1 - y0) * 0.2);
  final mid = V3((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2);
  Facet cara(List<V3> v) =>
      Facet(v, Facet.normalOf(v, away: mid), Surface.tile);
  // Abajo atrás, arriba atrás, abajo adelante (más el grueso del alero).
  final a0 = V3(x0, y0, z0), a1 = V3(x1, y0, z0);
  final b0 = V3(x0, y1, z0), b1 = V3(x1, y1, z0);
  final c0 = V3(x0, y0, z1), c1 = V3(x1, y0, z1);
  final d0 = V3(x0, y0 + grueso, z1), d1 = V3(x1, y0 + grueso, z1);
  return [
    cara([b0, b1, d1, d0]), // la caída
    cara([a0, c0, c1, a1]), // abajo
    cara([a0, a1, b1, b0]), // atrás
    cara([c0, d0, d1, c1]), // el canto del alero
    cara([a0, b0, d0, c0]), // costado
    cara([a1, c1, d1, b1]), // costado
  ];
}

/// Una vara de [a] a [b], de [t] de ancho (a lo largo de [ancho]) y
/// [grueso] de grueso (lo mismo que [t] si no se dice): para lo que está
/// inclinado, que una caja derecha no puede.
List<Facet> _vara(
  V3 a,
  V3 b,
  double t,
  int c, {
  V3 ancho = const V3(1, 0, 0),
  double? grueso,
}) {
  final d = b - a;
  final l = math.sqrt(d.x * d.x + d.y * d.y + d.z * d.z);
  final u = V3(d.x / l, d.y / l, d.z / l);
  // Un eje de lado, perpendicular a la vara, y el otro perpendicular a los
  // dos.
  var s = V3(
    ancho.x - u.x * (ancho.x * u.x + ancho.y * u.y + ancho.z * u.z),
    ancho.y - u.y * (ancho.x * u.x + ancho.y * u.y + ancho.z * u.z),
    ancho.z - u.z * (ancho.x * u.x + ancho.y * u.y + ancho.z * u.z),
  );
  final sl = math.sqrt(s.x * s.x + s.y * s.y + s.z * s.z);
  s = V3(s.x / sl * t / 2, s.y / sl * t / 2, s.z / sl * t / 2);
  var w = V3(
    u.y * s.z - u.z * s.y,
    u.z * s.x - u.x * s.z,
    u.x * s.y - u.y * s.x,
  );
  final wl = math.sqrt(w.x * w.x + w.y * w.y + w.z * w.z);
  final g = grueso ?? t;
  w = V3(w.x / wl * g / 2, w.y / wl * g / 2, w.z / wl * g / 2);
  V3 q(V3 o, double i, double j) => V3(
    o.x + s.x * i + w.x * j,
    o.y + s.y * i + w.y * j,
    o.z + s.z * i + w.z * j,
  );
  final mid = V3((a.x + b.x) / 2, (a.y + b.y) / 2, (a.z + b.z) / 2);
  Facet cara(List<V3> v) =>
      Facet(v, Facet.normalOf(v, away: mid), Surface.own, ao: 0.92, tint: c);
  const esq = [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)];
  final out = <Facet>[
    cara([for (final (i, j) in esq) q(a, i, j)]),
    cara([for (final (i, j) in esq.reversed) q(b, i, j)]),
  ];
  for (var k = 0; k < 4; k++) {
    final (i0, j0) = esq[k];
    final (i1, j1) = esq[(k + 1) % 4];
    out.add(cara([q(a, i0, j0), q(a, i1, j1), q(b, i1, j1), q(b, i0, j0)]));
  }
  return out;
}

/// La horca y la pala apoyadas contra la pared que queda detrás (en z0):
/// el pie adelante, en el suelo, y la punta arriba contra la pared.
List<Solid> _herramientas(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const mango = 0xFF8A6A44, hierro = 0xFF5A5652;
  final h = y1 - y0, w = x1 - x0;
  final out = <Solid>[];
  // La horca, a la izquierda, con los dientes para arriba.
  final hx = x0 + w * 0.3;
  // Los dientes acaban contra la pared, no más allá: el mango llega hasta
  // el 72 % de esa misma línea.
  final pieH = V3(hx, y0, z1);
  final puntaH = V3(hx, y0 + h * 0.72, z1 + (z0 + 0.03 - z1) * 0.72);
  out.add(Solid(i, _vara(pieH, puntaH, 0.035, mango)));
  // El travesaño y los tres dientes, en el mismo plano inclinado.
  final dz = (puntaH.z - pieH.z) / (puntaH.y - pieH.y);
  double zA(double y) => pieH.z + (y - pieH.y) * dz;
  final yT = puntaH.y;
  out.add(
    Solid(
      i,
      _vara(
        V3(hx - 0.1, yT, zA(yT)),
        V3(hx + 0.1, yT, zA(yT)),
        0.03,
        hierro,
        ancho: const V3(0, 1, 0),
      ),
    ),
  );
  for (final dx in [-0.085, 0.0, 0.085]) {
    out.add(
      Solid(
        i,
        _vara(V3(hx + dx, yT, zA(yT)), V3(hx + dx, y1, zA(y1)), 0.022, hierro),
      ),
    );
  }
  // La pala, a la derecha, con la hoja abajo.
  final px = x0 + w * 0.72;
  final pieP = V3(px, y0 + h * 0.26, z1 - 0.06), puntaP = V3(px, y1, z0 + 0.02);
  out.add(Solid(i, _vara(pieP, puntaP, 0.035, mango)));
  final dzP = (puntaP.z - pieP.z) / (puntaP.y - pieP.y);
  final hoja0 = V3(px, y0 + 0.01, pieP.z - (pieP.y - y0) * dzP);
  out.add(Solid(i, _vara(hoja0, pieP, 0.16, hierro, grueso: 0.025)));
  return out;
}

/// El horno de cocer: un bloque cuadrado de ladrillo, un poco más angosto
/// arriba, y en el frente (z1) la boca oscura con el fuego adentro. La boca
/// de un horno es la única abertura que las obras pueden tener.
List<Solid> _hornoAlfar(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const ladrillo = 0xFFA4583A, ladrilloClaro = 0xFFA9603F;
  const boca = 0xFF2E1E18, fuego = 0xFFE88A2E;
  final h = y1 - y0, cx = (x0 + x1) / 2;
  final cuerpo = y0 + h * 0.72;
  final m = math.min(x1 - x0, z1 - z0) * 0.12;
  final abajo = boxFaces(
    x0,
    y0,
    z0,
    x1,
    cuerpo,
    z1,
    Surface.own,
    ao: 0.95,
    tint: ladrillo,
  );
  final w = (x1 - x0) * 0.2, alto = h * 0.36;
  for (var k = 0; k < abajo.length; k++) {
    final f = abajo[k];
    if (f.n.z < 0.5) continue;
    abajo[k] = Facet(
      f.v,
      f.n,
      f.surface,
      ao: f.ao,
      tint: f.tint,
      decals: [
        Facet(
          [
            V3(cx - w, y0, z1),
            V3(cx + w, y0, z1),
            V3(cx + w, y0 + alto, z1),
            V3(cx - w, y0 + alto, z1),
          ],
          f.n,
          Surface.own,
          tint: boca,
        ),
        Facet(
          [
            V3(cx - w * 0.7, y0, z1),
            V3(cx + w * 0.7, y0, z1),
            V3(cx + w * 0.7, y0 + alto * 0.45, z1),
            V3(cx - w * 0.7, y0 + alto * 0.45, z1),
          ],
          f.n,
          Surface.own,
          tint: fuego,
        ),
      ],
    );
  }
  return [
    Solid(i, abajo),
    Solid(
      i,
      boxFaces(
        x0 + m,
        cuerpo,
        z0 + m,
        x1 - m,
        y1,
        z1 - m,
        Surface.own,
        ao: 1.0,
        tint: ladrilloClaro,
      ),
    ),
  ];
}

/// Los cacharros a la venta, sobre una tarima baja de tablas, hechos de
/// cajas como todo el pueblo: dos cántaros —la panza, el cuello, la boca y
/// dos asas— de dos tonos de barro.
/// Grandes, pocos y con pocas partes.
List<Solid> _cacharros(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const tabla = 0xFF7A5A3A, barro = 0xFFB4643A, barroClaro = 0xFFC98A5E;
  final tarima = math.min(0.1, (y1 - y0) * 0.14);
  final suelo = y0 + tarima;
  final h = y1 - suelo, cz = (z0 + z1) / 2, w = x1 - x0;
  final r = math.min(w * 0.17, (z1 - z0) * 0.42);
  final out = <Solid>[
    Solid(
      i,
      boxFaces(x0, y0, z0, x1, suelo, z1, Surface.own, ao: 0.92, tint: tabla),
    ),
  ];
  // Una caja cuadrada centrada en (cx, cz), de medio lado [m].
  void caja(double cx, double m, double ya, double yb, int c, double ao) =>
      out.add(
        Solid(
          i,
          boxFaces(
            cx - m,
            ya,
            cz - m,
            cx + m,
            yb,
            cz + m,
            Surface.own,
            ao: ao,
            tint: c,
          ),
        ),
      );
  // Un cántaro hecho de cajas, como todo en el pueblo: la panza ancha, el
  // cuello angosto, la boca y las dos asas.
  void cantaro(double cx, double alto, int c) {
    // Tres cajas, sin escalonar: la panza alta, el cuello fino y la boca,
    // que se abre. Más alto que ancho, que es lo que lo hace cántaro.
    caja(cx, r * 0.5, suelo, suelo + alto * 0.64, c, 1.0);
    caja(cx, r * 0.22, suelo + alto * 0.64, suelo + alto * 0.88, c, 1.02);
    caja(cx, r * 0.34, suelo + alto * 0.88, suelo + alto, c, 1.04);
    // Las asas: un lazo a cada lado del cuello, de la panza hasta arriba.
    for (final lado in [-1.0, 1.0]) {
      // Una barra que va de [a] a [b] hacia este lado del cuello.
      void barra(double a, double b, double ya, double yb) {
        final p0 = cx + lado * a, p1 = cx + lado * b;
        out.add(
          Solid(
            i,
            boxFaces(
              math.min(p0, p1),
              ya,
              cz - 0.03,
              math.max(p0, p1),
              yb,
              cz + 0.03,
              Surface.own,
              ao: 0.95,
              tint: c,
            ),
          ),
        );
      }

      barra(r * 0.4, r * 0.5, suelo + alto * 0.64, suelo + alto * 0.86);
      barra(r * 0.22, r * 0.5, suelo + alto * 0.82, suelo + alto * 0.86);
    }
  }

  cantaro(x0 + w * 0.28, h, barro);
  cantaro(x0 + w * 0.72, h * 0.82, barroClaro);
  return out;
}

/// El canasto de mimbre: la canasta un poco más ancha arriba, y encima la
/// ropa blanca amontonada, que sobresale.
List<Solid> _canasto(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const mimbre = 0xFFB08A50, ropa = 0xFFE9E4D8;
  final h = y1 - y0, cx = (x0 + x1) / 2, cz = (z0 + z1) / 2;
  final r = math.min(x1 - x0, z1 - z0) / 2;
  final borde = y0 + h * 0.7;
  return [
    Solid(
      i,
      boxFaces(
        cx - r * 0.85,
        y0,
        cz - r * 0.85,
        cx + r * 0.85,
        borde,
        cz + r * 0.85,
        Surface.own,
        ao: 0.95,
        tint: mimbre,
      ),
    ),
    Solid(
      i,
      boxFaces(
        cx - r * 0.7,
        borde,
        cz - r * 0.7,
        cx + r * 0.7,
        y1,
        cz + r * 0.7,
        Surface.own,
        ao: 1.02,
        tint: ropa,
      ),
    ),
  ];
}

/// La madera de los travesaños del potro de herrar: un poco más clara que la
/// de sus postes, para que el armazón se lea como hecho de maderos y no como
/// un bloque.
const _maderaPotro = 0xFF7A5A3A;

Solid _caja(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
  int c, {
  double ao = 0.95,
}) => Solid(i, boxFaces(x0, y0, z0, x1, y1, z1, Surface.own, ao: ao, tint: c));

/// El yugo del potro: dos maderos de poste a poste y, entre ellos, las dos
/// clavijas que dejan el hueco por donde pasa el cuello.
List<Solid> _yugo(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  final h = y1 - y0, d = z1 - z0, cz = (z0 + z1) / 2;
  final g = h * 0.24;
  final cx = (x0 + x1) / 2, t = (x1 - x0) * 0.3;
  return [
    _caja(i, x0, y0, z0, x1, y0 + g, z1, _maderaPotro, ao: 0.96),
    _caja(i, x0, y1 - g, z0, x1, y1, z1, _maderaPotro, ao: 0.96),
    for (final s in [-1.0, 1.0])
      _caja(
        i,
        cx - t,
        y0 + g,
        cz + s * d * 0.2 - t,
        cx + t,
        y1 - g,
        cz + s * d * 0.2 + t,
        _maderaPozo,
        ao: 0.92,
      ),
  ];
}

/// Las cinchas: dos fajas de cuero que bajan de una viga, pasan por debajo
/// de donde iría la panza del animal y suben a la otra.
List<Solid> _cinchas(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const cuero = 0xFF6E4428;
  final w = x1 - x0;
  final ancho = w * 0.2;
  const g = 0.05;
  final out = <Solid>[];
  for (final u in [0.0, 1.0]) {
    final xa = x0 + (w - ancho) * u, xb = xa + ancho;
    out.add(_caja(i, xa, y0, z0, xb, y0 + g, z1, cuero, ao: 0.93));
    out.add(_caja(i, xa, y0 + g, z0, xb, y1, z0 + g, cuero, ao: 0.93));
    out.add(_caja(i, xa, y0 + g, z1 - g, xb, y1, z1, cuero, ao: 0.93));
  }
  return out;
}

/// El yunque sobre su tocón: el tronco cortado, el pie del yunque, la
/// cintura angosta, la mesa con su cuerno hacia un lado, y el martillo
/// apoyado encima.
List<Solid> _yunque(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const tronco = 0xFF8A6A48, corte = 0xFFC4A274, mango = 0xFF9A7650;
  const hierro = 0xFF4A4A50, cabeza = 0xFF6A6A70;
  final w = x1 - x0, d = z1 - z0, h = y1 - y0;
  final cx = (x0 + x1) / 2, cz = (z0 + z1) / 2;
  final yT = y0 + h * 0.5; // arriba del tocón
  final r = d * 0.5;
  final yP = yT + h * 0.1, yC = yT + h * 0.26, yM = yT + h * 0.44;
  return [
    Solid(
      i,
      prismFaces(
        Plaza.ring(cx, cz, r),
        y0,
        yT - 0.02,
        Surface.own,
        ao: 0.93,
        tint: tronco,
      ),
    ),
    Solid(
      i,
      prismFaces(
        Plaza.ring(cx, cz, r),
        yT - 0.02,
        yT,
        Surface.own,
        ao: 1.0,
        tint: corte,
      ),
    ),
    // El pie, la cintura y la mesa.
    _caja(
      i,
      cx - w * 0.26,
      yT,
      cz - d * 0.3,
      cx + w * 0.26,
      yP,
      cz + d * 0.3,
      hierro,
    ),
    _caja(
      i,
      cx - w * 0.15,
      yP,
      cz - d * 0.18,
      cx + w * 0.15,
      yC,
      cz + d * 0.18,
      hierro,
      ao: 0.9,
    ),
    _caja(
      i,
      cx - w * 0.32,
      yC,
      cz - d * 0.26,
      cx + w * 0.3,
      yM,
      cz + d * 0.26,
      hierro,
      ao: 1.0,
    ),
    // El cuerno, más fino, hacia un lado.
    _caja(
      i,
      cx + w * 0.3,
      yC + (yM - yC) * 0.3,
      cz - d * 0.13,
      cx + w * 0.5,
      yM,
      cz + d * 0.13,
      hierro,
      ao: 1.0,
    ),
    // El martillo, cruzado sobre la mesa.
    _caja(
      i,
      cx - w * 0.2,
      yM,
      cz - d * 0.34,
      cx - w * 0.13,
      yM + h * 0.045,
      cz + d * 0.4,
      mango,
      ao: 1.0,
    ),
    _caja(
      i,
      cx - w * 0.27,
      yM,
      cz - d * 0.4,
      cx - w * 0.06,
      y1,
      cz - d * 0.2,
      cabeza,
      ao: 1.0,
    ),
  ];
}

/// La tabla con la herradura: una tabla de pie sobre la viga y, clavada por
/// los dos lados, una herradura de hierro con la boca hacia abajo.
List<Solid> _tablaHerradura(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const tabla = 0xFFC9A678, marco = 0xFF6E5236, hierro = 0xFF34343A;
  final w = x1 - x0, h = y1 - y0;
  final cx = (x0 + x1) / 2;
  const r = 0.03; // lo que sobresale el hierro
  // La tabla clara, con un listón oscuro arriba y otro abajo que la enmarcan.
  final liston = h * 0.07;
  final out = <Solid>[
    _caja(i, x0, y0 + liston, z0, x1, y1 - liston, z1, tabla, ao: 1.0),
    _caja(
      i,
      x0 - 0.02,
      y0,
      z0 - 0.01,
      x1 + 0.02,
      y0 + liston,
      z1 + 0.01,
      marco,
    ),
    _caja(
      i,
      x0 - 0.02,
      y1 - liston,
      z0 - 0.01,
      x1 + 0.02,
      y1,
      z1 + 0.01,
      marco,
    ),
  ];
  // La herradura, en redondo: un arco de tramos cortos arriba y las dos
  // ramas que bajan cerrándose un poco hacia los talones.
  final cy = y0 + h * 0.57, rad = w * 0.25, g = w * 0.1;
  final pts = <(double, double)>[
    (cx + rad * 0.78, y0 + h * 0.2),
    for (var k = 0; k <= 12; k++)
      (
        cx + rad * math.cos(math.pi * k / 12),
        cy + rad * math.sin(math.pi * k / 12),
      ),
    (cx - rad * 0.78, y0 + h * 0.2),
  ];
  for (final zc in [z1 + r / 2, z0 - r / 2]) {
    for (var k = 0; k + 1 < pts.length; k++) {
      final (ax, ay) = pts[k];
      final (bx, by) = pts[k + 1];
      // Cada tramo se alarga un pelo para que no queden rendijas en los
      // codos.
      final dx = bx - ax, dy = by - ay;
      final len = math.sqrt(dx * dx + dy * dy);
      final ex = dx / len * g * 0.22, ey = dy / len * g * 0.22;
      out.add(
        Solid(
          i,
          _vara(
            V3(ax - ex, ay - ey, zc),
            V3(bx + ex, by + ey, zc),
            r,
            hierro,
            ancho: const V3(0, 0, 1),
            grueso: g,
          ),
        ),
      );
    }
  }
  return out;
}

/// Un caballo de cajas, mirando hacia −x: cuatro patas, el cuerpo, el cuello
/// derecho, la cabeza hacia adelante con sus dos orejas, la crin y la cola.
List<Solid> _caballo(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const pelo = 0xFFDCD6C8, crin = 0xFF4A4038, casco = 0xFF5A5048;
  final l = x1 - x0, h = y1 - y0, w = z1 - z0, cz = (z0 + z1) / 2;
  double x(double u) => x0 + l * u;
  double y(double v) => y0 + h * v;
  final pata = w * 0.17;
  return [
    for (final u in [0.29, 0.875])
      for (final s in [-1.0, 1.0]) ...[
        _caja(
          i,
          x(u),
          y0,
          cz + s * w * 0.33 - pata,
          x(u + 0.075),
          y(0.05),
          cz + s * w * 0.33 + pata,
          casco,
          ao: 0.95,
        ),
        _caja(
          i,
          x(u),
          y(0.05),
          cz + s * w * 0.33 - pata,
          x(u + 0.075),
          y(0.36),
          cz + s * w * 0.33 + pata,
          pelo,
          ao: 0.95,
        ),
      ],
    _caja(i, x(0.282), y(0.36), z0, x(0.959), y(0.7), z1, pelo, ao: 1.0),
    // El cuello, que sube inclinado hacia adelante desde la cruz, y la
    // cabeza, que baja desde la nuca hasta el hocico.
    Solid(
      i,
      _vara(
        V3(x(0.35), y(0.56), cz),
        V3(x(0.215), y(0.92), cz),
        w * 0.62,
        pelo,
        ancho: const V3(0, 0, 1),
        grueso: l * 0.13,
      ),
    ),
    Solid(
      i,
      _vara(
        V3(x(0.25), y(0.94), cz),
        V3(x(0.03), y(0.775), cz),
        w * 0.54,
        pelo,
        ancho: const V3(0, 0, 1),
        grueso: l * 0.095,
      ),
    ),
    // La crin, una tira fina a lo largo del cuello, y la cola.
    Solid(
      i,
      _vara(
        V3(x(0.41), y(0.62), cz),
        V3(x(0.29), y(0.955), cz),
        w * 0.16,
        crin,
        ancho: const V3(0, 0, 1),
        grueso: l * 0.02,
      ),
    ),
    _caja(
      i,
      x(0.959),
      y(0.33),
      cz - w * 0.14,
      x1,
      y(0.67),
      cz + w * 0.14,
      crin,
    ),
  ];
}

/// El armazón del potro, de una pieza: las dos vigas de los lados arriba,
/// de punta a punta; el yugo en la punta de −x y la tranca en la de +x, los
/// dos metidos un poco hacia adentro para entrar en los postes.
List<Solid> _armazonPotro(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const viga = 0.12, alto = 0.14, yugo = 0.13, entra = 0.06;
  return [
    _caja(i, x0, y1 - alto, z0, x1, y1, z0 + viga, _maderaPotro, ao: 0.96),
    _caja(i, x0, y1 - alto, z1 - viga, x1, y1, z1, _maderaPotro, ao: 0.96),
    ..._yugo(i, x0, y0, z0 + entra, x0 + yugo, y1 - alto - 0.04, z1 - entra),
    _caja(
      i,
      x1 - yugo,
      y0,
      z0 + entra,
      x1,
      y0 + alto,
      z1 - entra,
      _maderaPotro,
      ao: 0.96,
    ),
  ];
}

/// La caseta del gallinero: una caja baja de tablas —las del cobertizo del
/// corral— sobre cuatro patitas de madera asentadas en sus piedras, con la
/// boca oscura abajo a la izquierda del frente y la escalerita que baja de
/// ella al suelo. Sin ventanas ni postes: el tejado hace el resto.
List<Solid> _caseta(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const tabla = 0xFF9A7650, piedra = 0xFFAFA38A;
  final w = x1 - x0;
  final piso = y0 + 0.17;
  final caja = boxFaces(
    x0,
    piso,
    z0,
    x1,
    y1,
    z1,
    Surface.own,
    ao: 0.97,
    tint: tabla,
  );
  // La boca de las gallinas: a ras del piso, oscura como la de un horno.
  final bx = x0 + w * 0.24;
  const ba = 0.11, bh = 0.3;
  for (var k = 0; k < caja.length; k++) {
    final f = caja[k];
    if (f.n.z <= 0.5) continue;
    caja[k] = Facet(
      f.v,
      f.n,
      f.surface,
      ao: f.ao,
      tint: f.tint,
      decals: [
        Facet(
          [
            V3(bx - ba, piso, z1),
            V3(bx + ba, piso, z1),
            V3(bx + ba, piso + bh, z1),
            V3(bx - ba, piso + bh, z1),
          ],
          f.n,
          Surface.hollow,
        ),
      ],
    );
  }
  return [
    for (final (x, z) in [
      (x0 + 0.12, z0 + 0.12),
      (x1 - 0.12, z0 + 0.12),
      (x0 + 0.12, z1 - 0.12),
      (x1 - 0.12, z1 - 0.12),
    ]) ...[
      Solid(
        i,
        prismFaces(
          Plaza.ring(x, z, 0.11),
          y0,
          y0 + 0.07,
          Surface.own,
          ao: 0.94,
          tint: piedra,
        ),
      ),
      _caja(
        i,
        x - 0.06,
        y0 + 0.07,
        z - 0.06,
        x + 0.06,
        piso,
        z + 0.06,
        _maderaPozo,
        ao: 0.92,
      ),
    ],
    Solid(i, caja),
    // La escalerita, de la boca al suelo.
    ..._rampa(i, bx - ba, y0, z1, bx + ba, piso + 0.02, z1 + (piso - y0) * 2.4),
  ];
}

/// Lo que ata los postes de un piso de la atalaya: marcos de travesaños
/// gruesos, como las vigas del potro, arriba (y a media altura si el tramo
/// es alto), y las cruces sólo en los dos costados.
List<Solid> _riostras(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const madera = _maderaPotro;
  const g = 0.14;
  final h = y1 - y0;
  final out = <Solid>[];
  final niveles = h < 3 ? [y1 - g] : [y0 + h * 0.5, y1 - g];
  for (final y in niveles) {
    out
      ..add(_caja(i, x0, y, z0, x1, y + g, z0 + g, madera))
      ..add(_caja(i, x0, y, z1 - g, x1, y + g, z1, madera))
      ..add(_caja(i, x0, y, z0, x0 + g, y + g, z1, madera))
      ..add(_caja(i, x1 - g, y, z0, x1, y + g, z1, madera));
  }
  const t = 0.12;
  var abajo = y0 < 0.05 ? y0 + 0.25 : y0;
  for (final y in niveles) {
    final a = abajo, b = y;
    for (final x in [x0 + g / 2, x1 - g / 2]) {
      out
        ..add(Solid(i, _vara(V3(x, a, z0 + g), V3(x, b, z1 - g), t, madera)))
        ..add(Solid(i, _vara(V3(x, a, z1 - g), V3(x, b, z0 + g), t, madera)));
    }
    abajo = y + g;
  }
  return out;
}

/// La campana de aviso: el madero de poste a poste y, colgada de él, la
/// campana de bronce con su badajo.
List<Solid> _campanaAviso(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const madera = 0xFF6E5236, bronce = 0xFFB08A3E, hierro = 0xFF4A4642;
  final cx = (x0 + x1) / 2, cz = (z0 + z1) / 2;
  const viga = 0.09;
  final h = y1 - y0 - viga;
  Solid aro(double r, double a, double b, int c) => Solid(
    i,
    prismFaces(Plaza.ring(cx, cz, r), a, b, Surface.own, ao: 0.97, tint: c),
  );
  return [
    _caja(i, x0, y1 - viga, cz - viga / 2, x1, y1, cz + viga / 2, madera),
    _caja(
      i,
      cx - 0.02,
      y0 + h * 0.8,
      cz - 0.02,
      cx + 0.02,
      y1 - viga,
      cz + 0.02,
      hierro,
    ),
    aro(0.1, y0 + h * 0.55, y0 + h * 0.8, bronce),
    aro(0.15, y0 + h * 0.22, y0 + h * 0.55, bronce),
    aro(0.19, y0 + h * 0.12, y0 + h * 0.22, bronce),
    _caja(
      i,
      cx - 0.03,
      y0,
      cz - 0.03,
      cx + 0.03,
      y0 + h * 0.12,
      cz + 0.03,
      hierro,
    ),
  ];
}

/// Una escalera de mano: dos largueros apoyados, del suelo en +z a lo alto
/// en −z, y sus peldaños.
List<Solid> _escalera(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const madera = 0xFF6E5236;
  V3 en(double x, double u) => V3(x, y0 + (y1 - y0) * u, z1 + (z0 - z1) * u);
  final n = math.max(3, ((y1 - y0) / 0.32).round());
  return [
    for (final x in [x0 + 0.03, x1 - 0.03])
      Solid(i, _vara(en(x, 0), en(x, 1), 0.06, madera)),
    for (var k = 1; k < n; k++)
      _caja(
        i,
        x0 + 0.03,
        en(0, k / n).y - 0.025,
        en(0, k / n).z - 0.03,
        x1 - 0.03,
        en(0, k / n).y + 0.025,
        en(0, k / n).z + 0.03,
        madera,
      ),
  ];
}

/// Un tejado a cuatro aguas: el alero bajo, de canto, y las cuatro caídas
/// que suben al caballete corto que corre por el lado largo (o a la punta,
/// si es cuadrado).
List<Facet> _cuatroAguas(
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  final w = x1 - x0, d = z1 - z0;
  final g = math.min(0.06, (y1 - y0) * 0.2);
  final medio = math.min(w, d) / 2;
  final cx = (x0 + x1) / 2, cz = (z0 + z1) / 2;
  final mid = V3(cx, (y0 + y1) / 2, cz);
  Facet cara(List<V3> v) =>
      Facet(v, Facet.normalOf(v, away: mid), Surface.tile);
  final a = V3(x0, y0, z0), b = V3(x1, y0, z0);
  final c = V3(x1, y0, z1), e = V3(x0, y0, z1);
  final a1 = V3(x0, y0 + g, z0), b1 = V3(x1, y0 + g, z0);
  final c1 = V3(x1, y0 + g, z1), e1 = V3(x0, y0 + g, z1);
  // El caballete.
  final r0 = w >= d ? V3(x0 + medio, y1, cz) : V3(cx, y1, z0 + medio);
  final r1 = w >= d ? V3(x1 - medio, y1, cz) : V3(cx, y1, z1 - medio);
  return [
    cara([a, b, c, e]),
    cara([a, a1, b1, b]),
    cara([b, b1, c1, c]),
    cara([c, c1, e1, e]),
    cara([e, e1, a1, a]),
    // Cuadrado: el caballete es una punta, y las cuatro caídas, triángulos.
    if ((w - d).abs() < 1e-6) ...[
      cara([a1, b1, r0]),
      cara([b1, c1, r0]),
      cara([c1, e1, r0]),
      cara([e1, a1, r0]),
    ] else if (w >= d) ...[
      cara([a1, b1, r1, r0]),
      cara([c1, e1, r0, r1]),
      cara([b1, c1, r1]),
      cara([e1, a1, r0]),
    ] else ...[
      cara([b1, c1, r1, r0]),
      cara([e1, a1, r0, r1]),
      cara([a1, b1, r0]),
      cara([c1, e1, r1]),
    ],
  ];
}

/// A qué altura de la caja del palomar va la tablita de posar, y cuánto
/// vuela: lo saben también las palomas, que se posan en ella.
const double palomarTablita = 0.26, palomarVuelo = 0.17;

/// El palomar: una caja de tablas —las del cobertizo del corral— con dos
/// bocas oscuras en cada cara, del tamaño de las ventanas del pueblo, y
/// debajo la tablita donde se posan las palomas.
List<Solid> _palomar(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const tabla = 0xFF9A7650, liston = 0xFF5E4430;
  final w = x1 - x0, h = y1 - y0, d = z1 - z0;
  final caja = boxFaces(
    x0,
    y0,
    z0,
    x1,
    y1,
    z1,
    Surface.own,
    ao: 0.97,
    tint: tabla,
  );
  const bw = 0.13;
  final y = y0 + h * palomarTablita, bh = h * 0.42;
  final out = <Solid>[];
  for (var k = 0; k < caja.length; k++) {
    final f = caja[k];
    if (f.n.y.abs() > 0.01) continue;
    final onZ = f.n.z.abs() > 0.5;
    final lo = onZ ? x0 : z0, largo = onZ ? w : d;
    final fuera = onZ ? (f.n.z > 0 ? z1 : z0) : (f.n.x > 0 ? x1 : x0);
    final decals = <Facet>[];
    for (final u in const [0.27, 0.73]) {
      final c = lo + largo * u;
      decals.add(
        Facet(
          onZ
              ? [
                  V3(c - bw, y, fuera),
                  V3(c + bw, y, fuera),
                  V3(c + bw, y + bh, fuera),
                  V3(c - bw, y + bh, fuera),
                ]
              : [
                  V3(fuera, y, c - bw),
                  V3(fuera, y, c + bw),
                  V3(fuera, y + bh, c + bw),
                  V3(fuera, y + bh, c - bw),
                ],
          f.n,
          Surface.hollow,
        ),
      );
    }
    caja[k] = Facet(
      f.v,
      f.n,
      f.surface,
      ao: f.ao,
      tint: f.tint,
      decals: decals,
    );
  }
  // La tablita de posar: un marco que da la vuelta a la caja.
  const g = 0.04, v = palomarVuelo;
  out.add(_caja(i, x0 - v, y - g, z0 - v, x1 + v, y, z1 + v, liston));
  return [...out, Solid(i, caja)];
}

/// Las palomas no se archivan con lo quieto: andan al pie del palomar y se
/// posan en él, así que se dibujan cada fotograma (ver `palomarBirds`).
List<Solid> _palomas(
  int i,
  int seed,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) => const [];

/// La rampa: una tabla que baja de −z, arriba, a +z, en el suelo, con sus
/// listones atravesados.
List<Solid> _rampa(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const tabla = 0xFF8A6A48, liston = 0xFF5E4430;
  final cx = (x0 + x1) / 2, w = x1 - x0;
  V3 en(double u) => V3(cx, y1 + (y0 - y1) * u, z0 + (z1 - z0) * u);
  return [
    Solid(i, _vara(en(0), en(1), w, tabla, grueso: 0.05)),
    for (final u in [0.2, 0.45, 0.7, 0.93])
      Solid(
        i,
        _vara(
          en(u - 0.03) + const V3(0, 0.035, 0),
          en(u + 0.03) + const V3(0, 0.035, 0),
          w * 1.08,
          liston,
          grueso: 0.035,
        ),
      ),
  ];
}

/// El comedero: el cajón de madera y el grano adentro.
List<Solid> _comedero(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const madera = 0xFF7A5A3A, grano = 0xFFCDB070;
  const b = 0.04;
  final h = y1 - y0;
  return [
    _caja(i, x0, y0, z0, x1, y0 + h * 0.8, z1, madera),
    _caja(i, x0 + b, y0 + h * 0.8, z0 + b, x1 - b, y1, z1 - b, grano, ao: 1.02),
  ];
}

/// Un tablado con el hueco en el centro por donde pasa la escalera: cuatro
/// tablones alrededor del hueco.
List<Solid> _tablaConHueco(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const hx = 0.31, hz = 0.22, c = 0xFF9A7650;
  final cx = (x0 + x1) / 2, cz = (z0 + z1) / 2;
  return [
    _caja(i, x0, y0, z0, x1, y1, cz - hz, c, ao: 1.0),
    _caja(i, x0, y0, cz + hz, x1, y1, z1, c, ao: 1.0),
    _caja(i, x0, y0, cz - hz, cx - hx, y1, cz + hz, c, ao: 1.0),
    _caja(i, cx + hx, y0, cz - hz, x1, y1, cz + hz, c, ao: 1.0),
  ];
}

/// Un poste de madera asentado en su piedra redonda, como el `woodpost`.
List<Solid> _posteMadera(
  int i,
  double cx,
  double cz,
  double g,
  double y0,
  double y1,
) {
  final pie = math.min(0.16, (y1 - y0) * 0.12);
  return [
    Solid(
      i,
      prismFaces(
        Plaza.ring(cx, cz, g * 0.95),
        y0,
        y0 + pie,
        Surface.own,
        ao: 0.94,
        tint: 0xFFAFA38A,
      ),
    ),
    Solid(
      i,
      boxFaces(
        cx - g / 2,
        y0 + pie,
        cz - g / 2,
        cx + g / 2,
        y1,
        cz + g / 2,
        Surface.own,
        ao: 0.92,
        tint: _maderaPozo,
      ),
    ),
  ];
}

const List<int> _tintes = [0xFF3E5E8E, 0xFFA8382E, 0xFFD8A83A, 0xFF7A4A8A];

/// El telar de pie: dos montantes sobre sus pies, el travesaño de arriba, los
/// hilos de la urdimbre bajando y, de la mitad para abajo, la tela ya tejida
/// a franjas de color.
List<Solid> _telar(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const madera = 0xFF7A5634, hilo = 0xFFEDE6D4;
  const g = 0.1;
  final cz = (z0 + z1) / 2, h = y1 - y0;
  final medio = y0 + h * 0.52, bajo = y0 + h * 0.14;
  final ax = x0 + g, bx = x1 - g;
  const hilos = 7;
  final paso = (bx - ax) / hilos;
  final franja = (medio - bajo) / 4;
  return [
    for (final px in [x0, x1 - g]) ...[
      _caja(i, px, y0, z0, px + g, y0 + 0.09, z1, madera, ao: 0.85),
      _caja(i, px, y0 + 0.09, cz - g / 2, px + g, y1, cz + g / 2, madera),
    ],
    _caja(i, x0, y1 - g, cz - g * 0.7, x1, y1, cz + g * 0.7, madera, ao: 1.03),
    _caja(i, ax, bajo - 0.09, cz - g * 0.6, bx, bajo, cz + g * 0.6, madera),
    _caja(i, ax, medio, cz - g * 0.45, bx, medio + 0.06, cz + g * 0.45, madera),
    for (var k = 0; k < hilos; k++)
      _caja(
        i,
        ax + paso * (k + 0.3),
        medio + 0.06,
        cz - 0.012,
        ax + paso * (k + 0.7),
        y1 - g,
        cz + 0.012,
        hilo,
      ),
    for (var k = 0; k < 4; k++)
      _caja(
        i,
        ax + 0.03,
        bajo + franja * k,
        cz - 0.02,
        bx - 0.03,
        bajo + franja * (k + 1),
        cz + 0.02,
        _tintes[k],
      ),
  ];
}

/// Una pila de telas dobladas, cada una de su color, un poco corridas.
List<Solid> _telas(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const n = 4;
  final alto = (y1 - y0) / n;
  const corre = [0.0, 0.05, 0.02, 0.06];
  return [
    for (var k = 0; k < n; k++)
      _caja(
        i,
        x0 + corre[k],
        y0 + alto * k,
        z0 + corre[(k + 1) % n],
        x1 - 0.06 + corre[k],
        y0 + alto * (k + 1),
        z1 - 0.06 + corre[(k + 1) % n],
        _tintes[k],
        ao: k.isEven ? 1.0 : 0.94,
      ),
  ];
}

/// La rueca de hilar: el banco bajo, la rueda grande de canto —el aro
/// hueco, con sus rayos en cruz— entre dos montantes y, en la otra punta, la
/// vara con el copo de lana.
List<Solid> _rueca(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const madera = 0xFF7A5634, oscura = 0xFF5E4127, lana = 0xFFEDE6D4;
  final cz = (z0 + z1) / 2, h = y1 - y0;
  final banco = y0 + h * 0.22;
  final r = (y1 - banco - 0.05) / 2;
  final rx = x1 - r - 0.04, ry = banco + 0.05 + r;
  const p = 0.07, canto = 0.08;
  // El aro: ocho tramos, cada uno un taco entre el borde de fuera y el de
  // dentro, para que por el medio se vea a través.
  (double, double) punto(double rr, int k) => (
    rx + rr * math.cos(math.pi / 8 + k * math.pi / 4),
    ry + rr * math.sin(math.pi / 8 + k * math.pi / 4),
  );
  Solid tramo(int k) {
    final a = punto(r, k), b = punto(r, k + 1);
    final c = punto(r * 0.8, k + 1), d = punto(r * 0.8, k);
    final za = cz - canto / 2, zb = cz + canto / 2;
    final mid = V3((a.$1 + c.$1) / 2, (a.$2 + c.$2) / 2, cz);
    Facet cara(List<V3> v) => Facet(
      v,
      Facet.normalOf(v, away: mid),
      Surface.own,
      ao: 0.97,
      tint: madera,
    );
    final q = [a, b, c, d];
    return Solid(i, [
      cara([for (final (x, y) in q) V3(x, y, zb)]),
      cara([for (final (x, y) in q.reversed) V3(x, y, za)]),
      for (var n = 0; n < 4; n++)
        cara([
          V3(q[n].$1, q[n].$2, za),
          V3(q[(n + 1) % 4].$1, q[(n + 1) % 4].$2, za),
          V3(q[(n + 1) % 4].$1, q[(n + 1) % 4].$2, zb),
          V3(q[n].$1, q[n].$2, zb),
        ]),
    ]);
  }

  final rayo = r * 0.84;
  return [
    _caja(i, x0, banco - 0.08, z0 + 0.04, x1, banco, z1 - 0.04, madera),
    for (final px in [x0 + 0.04, x1 - 0.04 - p])
      for (final pz in [z0 + 0.05, z1 - 0.05 - p])
        _caja(i, px, y0, pz, px + p, banco - 0.08, pz + p, oscura),
    // Los montantes de la rueda, uno por delante y otro por detrás, hasta
    // el eje.
    for (final pz in [z0 + 0.03, z1 - 0.03 - p])
      _caja(i, rx - p / 2, banco, pz, rx + p / 2, ry + 0.04, pz + p, oscura),
    // El eje, de montante a montante.
    _caja(
      i,
      rx - 0.03,
      ry - 0.03,
      z0 + 0.03,
      rx + 0.03,
      ry + 0.03,
      z1 - 0.03,
      oscura,
    ),
    for (var k = 0; k < 8; k++) tramo(k),
    // Los rayos, en cruz.
    _caja(
      i,
      rx - rayo,
      ry - 0.025,
      cz - 0.03,
      rx + rayo,
      ry + 0.025,
      cz + 0.03,
      madera,
    ),
    _caja(
      i,
      rx - 0.025,
      ry - rayo,
      cz - 0.03,
      rx + 0.025,
      ry + rayo,
      cz + 0.03,
      madera,
    ),
    // La vara y el copo de lana: más ancho abajo, más fino arriba.
    _caja(
      i,
      x0 + 0.1,
      banco,
      cz - 0.03,
      x0 + 0.16,
      y0 + h * 0.62,
      cz + 0.03,
      oscura,
    ),
    _caja(
      i,
      x0 + 0.03,
      y0 + h * 0.56,
      cz - 0.1,
      x0 + 0.23,
      y0 + h * 0.86,
      cz + 0.1,
      lana,
      ao: 1.0,
    ),
  ];
}

/// Un catre, con la cabecera atrás y los pies hacia el frente: las patas y el
/// bastidor de madera, la cabecera alta, el colchón claro, la almohada y la
/// manta de color.
List<Solid> _catre(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const madera = 0xFF7A5634, oscura = 0xFF5E4127;
  const colchon = 0xFFF1ECDF, almohada = 0xFFFFFFFF, manta = 0xFFA8382E;
  final h = y1 - y0;
  final somier = y0 + h * 0.42, cama = y0 + h * 0.62;
  const p = 0.07;
  return [
    for (final px in [x0, x1 - p])
      _caja(i, px, y0, z1 - p, px + p, somier, z1, oscura),
    _caja(i, x0, y0, z0, x1, y1, z0 + 0.07, oscura),
    _caja(i, x0, somier - 0.08, z0 + 0.07, x1, somier, z1, madera),
    _caja(
      i,
      x0 + 0.03,
      somier,
      z0 + 0.07,
      x1 - 0.03,
      cama,
      z1 - 0.02,
      colchon,
      ao: 1.0,
    ),
    _caja(
      i,
      x0 + 0.1,
      cama,
      z0 + 0.12,
      x1 - 0.1,
      cama + h * 0.12,
      z0 + 0.4,
      almohada,
      ao: 1.03,
    ),
    _caja(
      i,
      x0 + 0.01,
      somier + 0.03,
      z0 + (z1 - z0) * 0.6,
      x1 - 0.01,
      cama + 0.03,
      z0 + (z1 - z0) * 0.88,
      manta,
      ao: 1.0,
    ),
  ];
}

/// Una cruz de piedra: la peana, el palo y los brazos.
List<Solid> _cruz(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const piedra = 0xFFD8CDB0;
  final cx = (x0 + x1) / 2, cz = (z0 + z1) / 2, h = y1 - y0;
  const g = 0.07;
  return [
    _caja(
      i,
      cx - 0.16,
      y0,
      cz - 0.16,
      cx + 0.16,
      y0 + h * 0.2,
      cz + 0.16,
      piedra,
      ao: 0.9,
    ),
    _caja(i, cx - g, y0 + h * 0.2, cz - g, cx + g, y1, cz + g, piedra),
    _caja(
      i,
      x0,
      y0 + h * 0.62,
      cz - g,
      x1,
      y0 + h * 0.62 + 2 * g,
      cz + g,
      piedra,
    ),
  ];
}

/// La estantería del boticario, de espaldas a la pared: el fondo, los
/// costados y tres estantes, cada uno con su fila de frascos de colores.
List<Solid> _estanteDeFrascos(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const madera = 0xFF7A5634, oscura = 0xFF5E4127, tapa = 0xFFE6DCC4;
  const frascos = [0xFF5E8A4A, 0xFFC98A2E, 0xFF4E6E96, 0xFFA8382E];
  final h = y1 - y0, w = x1 - x0;
  const g = 0.06;
  final out = <Solid>[
    _caja(i, x0, y0, z0, x1, y1, z0 + 0.04, oscura),
    _caja(i, x0, y0, z0 + 0.04, x0 + g, y1, z1, madera),
    _caja(i, x1 - g, y0, z0 + 0.04, x1, y1, z1, madera),
    _caja(i, x0, y1 - g, z0 + 0.04, x1, y1, z1, madera, ao: 1.03),
  ];
  const filas = 3;
  final n = math.max(2, ((w - 2 * g) / 0.24).round());
  final paso = (w - 2 * g) / n;
  final r = math.min(paso * 0.32, (z1 - z0) * 0.3);
  final cz = z0 + 0.04 + (z1 - z0 - 0.04) * 0.55;
  for (var f = 0; f < filas; f++) {
    final tabla = y0 + h * (0.12 + 0.29 * f);
    out.add(
      _caja(i, x0 + g, tabla - 0.05, z0 + 0.04, x1 - g, tabla, z1, madera),
    );
    for (var k = 0; k < n; k++) {
      final cx = x0 + g + paso * (k + 0.5);
      final alto = h * (0.15 + 0.03 * ((k + f) % 2));
      out
        ..add(
          Solid(
            i,
            prismFaces(
              Plaza.ring(cx, cz, r),
              tabla,
              tabla + alto,
              Surface.own,
              ao: 1.0,
              tint: frascos[(k + f) % frascos.length],
            ),
          ),
        )
        ..add(
          Solid(
            i,
            prismFaces(
              Plaza.ring(cx, cz, r * 0.6),
              tabla + alto,
              tabla + alto + h * 0.03,
              Surface.own,
              ao: 1.0,
              tint: tapa,
            ),
          ),
        );
    }
  }
  return out;
}

/// La mesa del almirez: la mesa chica de madera y, encima, el mortero grande
/// de bronce —el pie, la copa que se abre— con la mano asomando.
List<Solid> _mesaDelAlmirez(
  int i,
  double x0,
  double y0,
  double z0,
  double x1,
  double y1,
  double z1,
) {
  const madera = 0xFF7A5634, oscura = 0xFF5E4127;
  const piedra = 0xFFE6DCC4, sombra = 0xFF8E8468;
  final h = y1 - y0, cx = (x0 + x1) / 2, cz = (z0 + z1) / 2;
  final tapa = y0 + h * 0.5;
  const p = 0.07;
  final r = math.min(x1 - x0, z1 - z0) * 0.34;
  Solid aro(double rr, double ya, double yb, int c, double ao) => Solid(
    i,
    prismFaces(Plaza.ring(cx, cz, rr), ya, yb, Surface.own, ao: ao, tint: c),
  );
  return [
    _caja(i, x0, tapa - 0.07, z0, x1, tapa, z1, madera),
    for (final px in [x0 + 0.02, x1 - 0.02 - p])
      for (final pz in [z0 + 0.02, z1 - 0.02 - p])
        _caja(i, px, y0, pz, px + p, tapa - 0.07, pz + p, oscura),
    // El mortero de piedra clara: el pie, la copa y la boca en sombra.
    aro(r * 0.6, tapa, tapa + h * 0.05, piedra, 0.9),
    aro(r * 0.8, tapa + h * 0.05, tapa + h * 0.17, piedra, 0.97),
    aro(r, tapa + h * 0.17, tapa + h * 0.3, piedra, 1.03),
    aro(r * 0.78, tapa + h * 0.3, tapa + h * 0.315, sombra, 1.0),
    // La mano, de madera oscura, asomando con su pomo.
    _caja(
      i,
      cx - 0.045,
      tapa + h * 0.28,
      cz - 0.045,
      cx + 0.045,
      y1 - h * 0.08,
      cz + 0.045,
      oscura,
      ao: 1.0,
    ),
    _caja(
      i,
      cx - 0.07,
      y1 - h * 0.08,
      cz - 0.07,
      cx + 0.07,
      y1,
      cz + 0.07,
      oscura,
      ao: 1.05,
    ),
  ];
}
