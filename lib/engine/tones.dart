import 'dart:math' as math;
import 'dart:ui';

import '../core/math3.dart';
import '../core/rng.dart';
import 'landscape.dart';
import 'palette.dart';
import 'season.dart';
import 'solid.dart';

/// De qué color va cada cosa que no es una pared.
///
/// El prado, la hoja de un árbol, la nieve de un tejado y el lavado de lo que
/// está lejos. Todo son funciones puras de la paleta, la estación y la
/// distancia — entra un color y una hora, sale un color — y por eso estaban
/// desperdigadas como métodos estáticos dentro de las tres mil cuatrocientas
/// líneas del pintor, donde nadie iba a encontrarlas.
///
/// Que estén juntas no es orden por el orden. Son las cuatro cuentas que
/// deciden de qué color se ve un valle a cada hora de cada mes, se leen unas
/// contra otras —la nieve tiene que casar con el prado que hay debajo, y la
/// hoja con la nieve— y separadas por mil líneas de rasterizador esa lectura no
/// la hacía nadie. También son las únicas del pintor que se pueden probar sin
/// pintar: un test les pasa una paleta y mira el color que sale, que es lo que
/// hacen `ground_test`, `season_test` y `skyline_test`.

/// Three ranges of hills standing all the way round the horizon.
///
/// They are drawn as a ring centred on wherever the camera is looking, but
/// their shape is sampled from world position, so walking along the wall
/// reveals new country instead of dragging the same skyline along.
/// The three mountain ranges on the skyline.
///
/// Three things had to be true at once, and the old version got none of them
/// right once the camera left its usual place:
///
///  * The ring has to be centred on the *camera*, not on the point it is
///    looking at. Zoomed all the way out the eye sits a hundred units from
///    that point, which put it almost on top of the nearest range — half the
///    country ended up behind the viewer, and the half in front reared up
///    across the whole screen.
///  * The shape has to be sampled somewhere that does not move when you
///    merely orbit, or the skyline swims as you turn. So the geometry follows
///    the eye and the height follows the stretch of wall being looked at:
///    walking the wall still reveals new country, turning on the spot does
///    not.
///  * Every strip has to be a closed shape. Whenever a point fell behind the
///    near plane the old loop handed Skia an open path, which closes itself
///    with a straight line back to the start — that is where the huge wedges
///    across the view came from. Now only the arc actually in front of the
///    camera is walked at all, and each strip is closed by construction.
/// El verde del prado a esta hora. Uno solo: ver `_drawGround`.
///
/// The town stands in a meadow, and a meadow is a meadow at midnight too.
///
/// The green used to be applied only in daylight, so after dark the field
/// fell back to the bare ground colour — a neutral blue-black, and the same
/// blue-black the hills behind it are made of. Field and skyline became one
/// dark shape with a line through it. At night it takes a deep blue-green
/// instead: dark enough to be night, green enough to still be grass.
///
/// Blended by how much of a day it is rather than by whether the sun is up,
/// because the second of those changes colour in a single frame.
Color meadowTone(Palette pal) {
  // El verde de siempre, sin año: el año entra una sola vez, dentro.
  // Entrando dos, se aplicaba doble —una con el peso de la mezcla y otra
  // entera— y el otoño salía rojo ladrillo en vez de ocre.
  final prado = meadowUnderSnow(pal);
  // Y encima, la nieve. Va después de todo lo demás porque tapa: un prado
  // nevado no es un prado de otro color, es un prado que no se ve.
  //
  // Sin el factor del día: la nieve de noche se ve, y bastante —es lo único
  // que hay claro en un paisaje oscuro—. El tono ya sigue a la luz de la
  // hora, así que de noche sale azulada sola.
  //
  // Y no la misma nieve que los tejados, sino un punto más apagada: un prado
  // nevado se mira de canto y un tejado de frente, así que el prado devuelve
  // menos luz. Con la misma de los dos, el suelo salía exactamente del gris
  // de la bruma y el horizonte desaparecía — el valle entero era una sola
  // mancha pálida sin línea que separase la tierra del cielo.
  //
  // Era un 22% hacia el suelo, y de ahí salía una nieve gris. Lo que separa
  // la tierra del cielo no hace falta que sea medio tono de gris: con el 10%
  // el horizonte sigue leyéndose —el cielo de un día de nieve es más oscuro
  // que la nieve, no más claro— y lo de abajo por fin parece nieve.
  //
  // Y tapando casi todo. Con tres cuartos de nieve y un cuarto de prado el
  // manto salía gris sucio —un prado verde con un velo encima, no un campo
  // nevado— y lo que hace que el valle parezca invierno es que el blanco sea
  // blanco. Lo que rompe la sábana son las matas y los ventisqueros
  // ([Backdrop.drawTufts]), no un gris parejo.
  final manto = Color.lerp(snowTone(pal), pal.ground, 0.06)!;
  return Color.lerp(prado, manto, snowCover(pal.season) * 0.92)!;
}

/// Cuánto del prado tapa la nieve, de cero a uno.
///
/// Sube más rápido que [Season.snow]: en cuanto la nieve cuaja, el campo es
/// blanco, y lo que dice que todavía es poca son los claros
/// ([Backdrop.drawTufts]), que entonces son más. Con el manto a la par de la
/// nieve, las semanas en que llega y se va el valle entero era de un gris
/// barroso —ni prado ni nieve—, que es justo lo que no hace la nieve: se
/// posa a parches blancos, no en un velo parejo.
double snowCover(Season s) => smoothstep(0.08, 0.20, s.snow);

/// El prado de esta hora **sin la nieve encima**: lo que asoma por los claros.
///
/// Es [meadowTone] parado un paso antes del manto. Lo usan las matas de hierba
/// que se ven entre la nieve, que no son otro verde sino el mismo prado de
/// debajo asomando.
/// [year] es cuánto del año se le aplica: uno es el prado que toca hoy, cero
/// el verde de siempre a esta misma hora. Las matas que asoman entre la nieve
/// piden menos de uno — ver [tuftTone].
Color meadowUnderSnow(Palette pal, {double year = 1}) {
  final day = pal.daylight;
  final green = Color.lerp(
    const Color(0xFF204D53),
    grassOfYear(Season.none),
    day,
  )!;
  final prado = Color.lerp(pal.ground, green, 0.32 + 0.115 * day)!;
  if (year <= 0.001) return prado;
  // El año, sobre la mezcla ya hecha y no sólo sobre el verde: el verde pesa
  // poco menos de la mitad —el resto es el tono del suelo de esa hora, que no
  // sabe nada del año— así que tiñendo sólo el verde, septiembre y junio
  // salían casi del mismo color.
  //
  // Y **multiplicando, no mezclando**. Mezclar con el verde de la estación es
  // mezclar con un color de mediodía: a las dos de la mañana el prado se
  // aclaraba un tercio hacia un verde de mediodía y la noche dejaba de ser
  // noche. Multiplicar por lo que la estación le hizo al verde mueve el tono
  // y deja la luz en paz — y con el año apagado la razón es uno y esto no
  // hace absolutamente nada, que es la otra mitad de por qué así.
  final delAno = tintedLike(
    prado,
    grassOfYear(Season.none),
    grassOfYear(pal.season),
  );
  return year >= 0.999 ? delAno : Color.lerp(prado, delAno, year)!;
}

/// El verde de las matas que asoman por los claros de la nieve.
///
/// Es el prado de debajo, pero tirado hacia el verde de siempre. Lo que hay
/// bajo la nieve es hierba dormida y con el pardo entero del invierno encima
/// los claros se leían como manchas de barro —o peor, como sombras sueltas en
/// la nieve— en vez de como hierba. A un tercio del año se lee lo que es.
Color tuftTone(Palette pal) => meadowUnderSnow(pal, year: 0.3);

/// Mueve [c] lo mismo que [from] se movió hasta [to].
///
/// Por razón y no por mezcla, así que lo oscuro sigue oscuro: lo que cambia
/// es de qué color es, no cuánta luz le está dando. Si [from] y [to] son el
/// mismo color, esto devuelve [c] intacto.
Color tintedLike(Color c, Color from, Color to) {
  double r(double a, double b) => b <= 0.004 ? 1.0 : clampD(a / b, 0.35, 2.2);
  return Color.from(
    alpha: c.a,
    red: clampD(c.r * r(to.r, from.r), 0, 1),
    green: clampD(c.g * r(to.g, from.g), 0, 1),
    blue: clampD(c.b * r(to.b, from.b), 0, 1),
  );
}

/// De qué color está el pasto en esta época del año.
///
/// Cuatro tonos y una mezcla, y el orden es el del año: el verde ácido de
/// la hierba nueva en primavera, el verde cansado y algo seco del final del
/// verano, el pajizo del otoño, y el pardo apagado del invierno bajo el
/// cual asoma la nieve.
///
/// Se parte del verde de siempre —el que tenía la app antes de que hubiera
/// estaciones— y se tira de él hacia cada lado, en vez de escribir cuatro
/// colores nuevos. Así el prado de un día de verano es exactamente el de
/// siempre y no hay ninguna captura vieja que deje de valer.
Color grassOfYear(Season s) {
  const verano = Color(0xFF749445);
  var c = verano;
  //
  // Los tres tonos están cerca del verde de partida a propósito. El prado no
  // se tiñe mezclando sino por razón entre este color y el de verano, y una
  // razón grande en un solo canal es un valle marciano: con un ocre subido
  // para el otoño, el rojo salía multiplicado por uno y medio y el pueblo
  // quedaba plantado en Marte. Lo que se busca es el giro, no el color.
  // La primavera es **más verde**, no sólo más clara. El primer tono que le
  // puse subía el rojo y el verde por igual, así que el prado de marzo salía
  // igual que el de junio con más luz —y a ojo, el mismo prado.
  c = Color.lerp(c, const Color(0xFF6FB83C), s.spring * 0.85)!;
  c = Color.lerp(c, const Color(0xFF95873F), s.autumn * 0.80)!;
  // Por `bare` y no por `winter`, que es la diferencia entre un prado de
  // marzo verde y uno pardo. `winter` vale medio en **los dos** equinoccios
  // —es el eje coseno del año—, así que tirando de él, a la primavera le
  // caía encima medio invierno y se comía justo el verde que la hace
  // primavera. `bare` es cero hasta bien entrado el invierno, que es cuando
  // el pasto se seca de verdad, y además es el mismo número con el que se
  // cae la hoja: la tierra y los árboles se apagan juntos, como pasa.
  c = Color.lerp(c, const Color(0xFF7B7358), s.bare * 0.75)!;
  return c;
}

/// La nieve no es blanca: es del color de la luz que le está dando.
///
/// Blanco puro de mediodía es una mancha de papel pegada al paisaje, y de
/// noche es un agujero. Tirando del blanco hacia el sol y hacia el cielo de
/// la hora, la nieve del amanecer sale rosada y la de la noche azul, que es
/// lo que hace la nieve de verdad y lo que la mete dentro de la escena.
Color snowTone(Palette pal) {
  final luz = Color.lerp(pal.sun, pal.skyLight, 0.55)!;
  // De noche se hunde más en la luz de la hora que de día. Una nieve casi
  // blanca en un paisaje nocturno es un agujero recortado: lo único que se
  // ve, y encima plano.
  //
  // Y de día, fría. Con el sol pesando casi la mitad, al mediodía la nieve
  // salía color hueso: el sol de la paleta es amarillo, que es lo que tiene
  // que ser para las paredes, pero la nieve devuelve sobre todo el cielo.
  return Color.lerp(
    const Color(0xFFF0F4F8),
    luz,
    0.22 + 0.48 * (1 - pal.daylight),
  )!;
}

/// El aire de un día de nieve: lo mismo de [c], tirado hacia el azul.
///
/// En invierno la bruma no es del color del polvo de agosto sino fría y
/// clara, y es la que tiñe todo lo que está lejos. Sin esto las sierras y la
/// franja del horizonte seguían color arena con el valle blanco delante, y
/// el paisaje se leía como un verano con la nieve pegada encima.
///
/// Por razón y no por mezcla, como [tintedLike]: lo que cambia es el tono y
/// no la luz, así que de noche sigue siendo de noche.
Color winterAir(Color c, Palette pal) {
  final frio = snowCover(pal.season);
  if (frio < 0.004) return c;
  return Color.lerp(
    c,
    tintedLike(c, const Color(0xFFC9C3AE), const Color(0xFFBCC8D4)),
    frio * 0.85,
  )!;
}

/// La bruma del horizonte en un día de nieve: fría y, de día, clara.
///
/// Con sólo [winterAir] la franja donde el valle se junta con las sierras
/// quedaba más oscura que la nieve de delante y de detrás, y se leía como un
/// muro o un lago. De día el aire sobre un campo nevado está lleno de la luz
/// que devuelve la nieve.
Color winterHaze(Palette pal) {
  final aire = winterAir(pal.haze, pal);
  final frio = snowCover(pal.season);
  if (frio < 0.004) return aire;
  return Color.lerp(aire, snowTone(pal), frio * 0.55 * pal.daylight)!;
}

// ------------------------------------------------------------------ town

// La última bruma calculada: ver [_hazeOf].
Projector? _hazeP;
double _hazeX = 0, _hazeZ = 0, _hazeT = 0;

/// Haze by real distance rather than by distance along one axis.
///
/// The wall runs east to west, so fading it by how far it is along x is
/// close enough. A town spreads in both directions, and fading it by x alone
/// leaves the north end of a street crisp and the west end of it lost.
Color hazeAt(Color c, Projector p, double x, double z, Palette pal) {
  final t = _hazeOf(p, x, z);
  if (t < 0.004) return c;
  return Color.lerp(c, pal.haze, math.min(t * 0.5, 0.30))!;
}

/// Lo mismo que `hazeAt(…).toARGB32()`, número por número, sin hacer el
/// color por el camino.
///
/// Por aquí pasa cada cara de cada fotograma, y la mezcla de colores de la
/// biblioteca es cómoda pero no barata: en la web, una de cada veinte
/// partes de armar el fotograma se iba en mezclar un color con la bruma
/// para leerle cuatro números y tirarlo. Estas son las mismas cuentas
/// —la mezcla, el tope entre cero y uno, el redondeo a ocho bits— hechas
/// sobre los cuatro canales directamente. Que dan lo mismo lo vigila
/// `test/haze_test.dart`: si la biblioteca cambia su manera de mezclar,
/// se entera ahí y no en la pantalla.
int hazeArgb(Color c, Projector p, double x, double z, Palette pal) {
  final t = _hazeOf(p, x, z);
  if (t < 0.004) return c.toARGB32();
  final k = math.min(t * 0.5, 0.30), u = 1.0 - k;
  final h = pal.haze;
  return _to8(c.a * u + h.a * k) << 24 |
      _to8(c.r * u + h.r * k) << 16 |
      _to8(c.g * u + h.g * k) << 8 |
      _to8(c.b * u + h.b * k);
}

int _to8(double v) {
  if (v < 0) {
    v = 0;
  } else if (v > 1) {
    v = 1;
  }
  return (v * 255.0).round() & 0xff;
}

/// Cuánta bruma hay entre el ojo y un sitio del suelo, de cero a uno.
///
/// Sale del sitio y del ojo, y las caras de una misma pieza preguntan todas
/// por el mismo: la cuenta se guarda de una a la siguiente.
double _hazeOf(Projector p, double x, double z) {
  if (identical(p, _hazeP) && x == _hazeX && z == _hazeZ) return _hazeT;
  final dx = x - p.eye.x, dz = z - p.eye.z;
  final dist = math.sqrt(dx * dx + dz * dz);
  // The town is meant to be looked at, not squinted through: it keeps most
  // of its colour all the way to the far side of the valley.
  // Capped: from across the valley a town must still be a town and not a
  // smudge the colour of the grass. Distance says "further away", never
  // "gone".
  final t = 1 - math.exp(-dist * 0.0040);
  _hazeP = p;
  _hazeX = x;
  _hazeZ = z;
  _hazeT = t;
  return t;
}

/// De qué color está una hoja en esta época del año.
///
/// Cada árbol se dora un poco antes o un poco después que su vecino —el
/// mismo `hash` que ya le daba su verde le da ahora su calendario—, porque
/// un bosque entero que cambia de color el mismo día es un bosque pintado.
///
/// Primero el oro y después la rama, en ese orden y no a la vez: un roble
/// pelado en mitad de su mejor semana es un roble que se saltó la parte
/// bonita. Y no hace falta geometría nueva para el invierno — a esta
/// distancia, un árbol sin hoja es un árbol del color del tronco.
Color leafOfYear(Color base, int seed, Season year) {
  final suyo = 0.78 + hash01(seed, 23) * 0.44;
  final oro = clampD(year.autumn * suyo, 0, 1);
  final pelado = clampD(year.bare * suyo, 0, 1);
  var c = Color.lerp(
    base,
    Color.lerp(
      const Color(0xFFC08A35),
      const Color(0xFF9C4A2C),
      hash01(seed, 29),
    )!,
    oro * 0.82,
  )!;
  return Color.lerp(c, const Color(0xFF5A4635), pelado * 0.88)!;
}

/// La nieve que se le queda encima a una cara.
///
/// No hay geometría nueva y no hace falta ninguna: la nieve se posa en lo
/// que mira hacia arriba y no en lo que mira de lado, así que basta con la
/// normal de la cara. Un faldón de tejado la coge casi entera, un adarve y
/// un basamento entera del todo, un muro nada, y lo que mira al suelo
/// tampoco. Eso es exactamente lo que hace la nieve.
///
/// Va sobre el albedo y no sobre el color ya iluminado, que es la diferencia
/// entre nieve y pintura blanca: así el faldón que da al sol brilla y el de
/// la otra vertiente queda en penumbra azulada, con la misma luz que todo
/// lo demás.
///
/// Y no cuaja del todo: queda algo de tejado asomando, que es lo que hace
/// que se lea «tejado con nieve» y no «bloque blanco».
Color snowed(Color albedo, V3 n, Palette pal, [Surface? on]) {
  if (on == Surface.cloth) return albedo;
  final snow = pal.season.snow;
  if (snow < 0.004) return albedo;
  final up = n.y;
  if (up <= 0.02) return albedo;
  // Lo tumbado que está, con el borde suavizado para que un tejado muy
  // empinado se quede a medias en vez de aparecer nevado de golpe.
  final lies = smoothstep(0.10, 0.72, up);
  return Color.lerp(albedo, snowTone(pal), snow * lies * 0.88)!;
}

bool darkSky(Palette pal) {
  final c = pal.skyHorizon;
  return (c.r * 0.3 + c.g * 0.55 + c.b * 0.15) < 0.45;
}

/// What one range is painted with: the colour of its body, and the colour
/// its foot fades to where it meets the horizon.
///
/// Near ranges are the pale ones and far ranges are dark. That is what makes
/// three of them read as three: the eye takes the darkest band as the one
/// furthest back, and stacks the rest in front of it. It used to be the
/// other way round — the far range got the most haze and came out lightest,
/// which put the back of the world in front of everything else.
(Color body, Color foot) rangeTone(Palette pal, int li, int of) {
  // One for the range at your feet, zero for the one at the edge of the
  // world. Every choice below hangs off this and nothing else, so «which way
  // round are they?» is one line rather than three index sums.
  final near01 = of <= 1 ? 1.0 : (of - 1 - li) / (of - 1);
  // What a hill is made of at this hour, before distance touches it.
  final hill = Color.lerp(pal.groundFar, pal.haze, 0.38)!;
  // And then distance simply darkens it — toward black, not toward another
  // colour out of the palette. Which of two palette colours is the lighter
  // one changes with the hour: at night the far ground is lighter than the
  // near ground and the haze sits between them, so a rule written as a blend
  // of those came out in a different order at four in the morning than at
  // noon. Toward black it holds at every hour by construction.
  // Y de noche, la de más cerca se oscurece aparte.
  //
  // La regla de arriba oscurece con la distancia, que es lo que hace la
  // perspectiva aérea de día: lo lejano se lava contra el cielo. De noche
  // pasa lo contrario —lo cercano es una silueta negra contra un cielo que
  // todavía tiene algo de luz— y como la bruma y el suelo lejano son casi el
  // color del cielo a esa hora, la cordillera de delante se quedaba sin
  // oscurecer nada y desaparecía dentro del cielo. Justo la que más cerca
  // está y más debería recortarse.
  // De noche se oscurecen todas, sin juntarse entre ellas.
  //
  // De día manda la perspectiva aérea: lo lejano se lava contra el cielo y lo
  // cercano se queda con su color, así que la de delante no necesita nada. De
  // noche pasa lo contrario —lo cercano es una silueta contra un cielo que
  // todavía tiene algo de luz— y como a esa hora la bruma y el suelo lejano
  // son casi el color del cielo, la de delante se quedaba sin oscurecer nada
  // y desaparecía dentro de él. Justo la que más cerca está.
  //
  // Oscurecer sólo a la de delante la dejaba pegada a la del fondo, que es
  // otra manera de perder una cordillera. Lo que se hace es correr el tramo
  // entero: de noche va de un cincuenta y dos a un ochenta por ciento en vez
  // de un cero a un cincuenta y cuatro. Así se separan del cielo, siguen
  // separándose entre ellas, y la de delante sigue sin confundirse con el
  // prado —que a esa hora también es oscuro—, que son las tres cosas a la
  // vez y por eso los números salen de barrer las veinticuatro horas y no de
  // elegirlos a ojo. Con el tramo viejo, la de delante quedaba a dos
  // centésimas de luz del cielo: literalmente invisible.
  final noche = 1 - pal.daylight;
  final lejos = 1 - near01;
  var body = Color.lerp(
    hill,
    const Color(0xFF000000),
    lerpD(0.54 * lejos, 0.52 + 0.28 * lejos, noche),
  )!;
  // La nieve de las cumbres no tiñe la sierra entera: va aparte, maciza,
  // encima de la roca ([snowCap]). Antes además se aclaraba toda la sierra, y
  // salía color barro claro.
  body = winterAir(body, pal);
  return (body, Color.lerp(body, winterHaze(pal), 0.30 + 0.15 * near01)!);
}

/// La nieve de las cumbres de una sierra: de qué color es y hasta qué
/// altura baja.
///
/// Devuelve el color —opaco: es nieve, no una luz— y la línea de nieve como
/// una altura en las unidades de la propia sierra ([RidgeLayer]), así que la
/// nieve es la parte de la montaña que pasa de ahí. Nada si no hace frío.
///
/// Va con lo frío que está la tierra y no con el calendario del sol, como la
/// nieve del valle: empieza en lo más alto de las cumbres a fin de otoño,
/// baja poco a poco hasta lo más crudo del invierno y se retira igual de
/// despacio en primavera. Más abajo en las lomas de delante, que son del
/// mismo valle nevado, y sólo las puntas en las del fondo.
(Color, double)? snowCap(Palette pal, int li, int of) {
  // Cuánto invierno hay en las cumbres: nada hasta que el suelo empieza a
  // enfriarse de verdad —fin de octubre—, la mitad en noviembre, todo en
  // diciembre y enero, y de vuelta a nada en abril.
  final frio = smoothstep(0.58, 1.0, pal.season.chill);
  if (frio < 0.01) return null;
  final near01 = of <= 1 ? 1.0 : (of - 1 - li) / (of - 1);
  final layer = Landscape.ridges[li.clamp(0, Landscape.ridges.length - 1)];
  // Lo lejano, con algo del aire encima: la nieve del fondo no es tan blanca
  // como la de delante. Pero sólida: el aire la tiñe, no la transparenta.
  final (body, _) = rangeTone(pal, li, of);
  final nieve = Color.lerp(snowTone(pal), body, 0.12 + 0.22 * (1 - near01))!;
  // La línea de nieve, en fracción del alto nominal de la sierra. Las
  // cumbres de verdad no pasan de poco más de la mitad de ese alto (el ruido
  // rara vez llega arriba), así que 0,56 es «ni las puntas» y en pleno
  // invierno la línea queda por debajo de la mitad de la montaña.
  final hasta = lerpD(0.56, 0.24 + 0.08 * (1 - near01), frio);
  return (nieve, layer.base + layer.height * hasta);
}
