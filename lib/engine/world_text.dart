import 'package:flutter/painting.dart';

import '../core/math3.dart';

/// Todo lo que se escribe sobre la escena en un fotograma.
///
/// Un nombre colgado sobre un edificio, sobre un pueblo o debajo de una
/// constelación es del mundo y no de la pantalla: está clavado en un punto, y
/// donde caiga ese punto cae él. Si el punto se sale de cuadro, el nombre se
/// sale con él y el borde lo corta como cortaría un cartel de verdad.
///
/// Esto existe porque esa regla se rompió tres veces, las tres de la misma
/// manera. El cartel de cada pueblo, el nombre de la constelación y el nombre
/// de cada hito se recortaban contra los bordes para «caber siempre», así que
/// al girar la cámara se quedaban pegados al canto y se arrastraban con ella:
/// se sentía como que el rótulo te seguía. Cada uno hacía su propia cuenta, y
/// por eso arreglar uno no arreglaba el siguiente.
///
/// Ahora la cuenta es una sola y es ésta. Lo que la sostiene no es que esté
/// bien escrita sino lo que no puede hacer: la pantalla entra aquí para
/// **una** cosa, que es decidir si algo se ve o no se ve. No hay ningún camino
/// por el que un borde mueva una letra.
///
/// Y es el único sitio del motor que sabe escribir. Lo vigila
/// `test/pinned_test.dart` y no la buena voluntad: el próximo texto que se
/// cuelgue en el valle nace clavado, porque no tiene otra manera de nacer.
class WorldTexts {
  WorldTexts(this.projector, this.screen);

  final Projector projector;
  final Size screen;

  /// Lo que se llegó a pintar, en el orden en que se pintó.
  final List<WorldText> written = [];

  /// Cuánto se sale de su caja el halo que lleva debajo cada nombre. Un texto
  /// cuya caja ya está fuera pero cuyo halo todavía asoma se sigue pintando.
  static const double halo = 12;

  /// Clava un punto del mundo, [rise] píxeles por encima de donde cae.
  ///
  /// Píxeles y no unidades del mundo, para lo que tiene que despegarse lo
  /// mismo de lo que nombra se mire de cerca o desde el otro lado del valle.
  /// Devuelve null cuando el punto queda detrás del ojo.
  WorldPin? pin(V3 world, {double rise = 0}) {
    final at = projector.project(world);
    if (at == null) return null;
    return WorldPin._(this, world, null, rise, at.x, at.y - rise, at.depth);
  }

  /// Cuelga algo de una figura del cielo que ya está puesta en la pantalla:
  /// bajo su centro, [gap] píxeles por debajo de su borde.
  ///
  /// Para lo que no tiene un punto en el mundo porque está infinitamente
  /// lejos —la constelación—. [figure] es la caja de sus estrellas tal como
  /// cayeron, sin tocar: lo escrito va donde vaya ella, y si ella se sale por
  /// un borde, se sale detrás.
  WorldPin under(Rect figure, {double gap = 0}) => WorldPin._(
    this,
    null,
    figure,
    -gap,
    figure.center.dx,
    figure.bottom + gap,
    double.infinity,
  );

  bool _seen(Rect box) => box.inflate(halo).overlaps(Offset.zero & screen);
}

/// Un punto del mundo visto en pantalla, para colgarle algo escrito.
class WorldPin {
  const WorldPin._(
    this._on,
    this.world,
    this.figure,
    this.rise,
    this.x,
    this.y,
    this.depth,
  );

  final WorldTexts _on;

  /// El punto del mundo, o null si cuelga de una figura del cielo.
  final V3? world;

  /// La figura del cielo de la que cuelga, o null si está clavado en un punto.
  final Rect? figure;

  /// Cuántos píxeles por encima de su punto se escribe. Negativo es por
  /// debajo, que es donde va lo que cuelga de una figura.
  final double rise;

  /// Dónde cae en pantalla, ya subido.
  final double x, y;

  /// A qué distancia del ojo está: de esto sale cuánto se ve un nombre, que
  /// cada cosa lo decide a su manera. Infinita para lo del cielo.
  final double depth;

  /// Si lo escrito cuelga del punto —empieza en él y sigue hacia abajo— en
  /// vez de ir centrado en él. Es lo que hace lo que va debajo de una figura.
  bool get hung => figure != null;

  /// Lo escrito, centrado en el punto.
  ///
  /// [before] y [after] le guardan sitio a los lados a lo que no es letra —la
  /// marca del hábito— para que el conjunto quede centrado y no sólo el
  /// nombre.
  ///
  /// Devuelve null cuando nada de ello cae en pantalla, y sólo entonces: un
  /// nombre a medio salir se pinta a medio salir.
  WorldText? write(
    String text,
    TextStyle style, {
    double before = 0,
    double after = 0,
  }) {
    // Lo barato primero. Maquetar un nombre cuesta, un pueblo grande tiene
    // más de cien y casi todos quedan fuera de cuadro en cuanto uno se acerca.
    // Ninguna letra mide más que esto, así que lo que no toca la pantalla ni
    // con esta caja no la toca con la de verdad.
    final em = style.fontSize ?? 14.0;
    final most =
        before +
        after +
        text.length * (em * 1.5 + (style.letterSpacing ?? 0).abs());
    if (!_on._seen(
      Rect.fromCenter(center: Offset(x, y), width: most, height: em * 6),
    )) {
      return null;
    }
    final tp = _laidOut(text, style);
    final w = before + tp.width + after;
    final top = hung ? y : y - tp.height / 2;
    final box = Rect.fromLTWH(x - w / 2, top, w, tp.height);
    if (!_on._seen(box)) return null;
    return WorldText._(this, text, box, Offset(box.left + before, box.top), tp);
  }
}

/// Lo ya maquetado, por si se vuelve a pedir igual.
///
/// Un nombre se maqueta con sus letras y su estilo y con nada más: dónde
/// cae en la pantalla no entra. Así que mientras no cambie de color —y no
/// cambia salvo cuando se desvanece con la distancia o cambia la luz, una
/// vez por minuto— es el mismo de un fotograma al siguiente, y maquetarlo
/// de nuevo cada vez era, con una docena de hitos a la vista, una de cada
/// veinte partes de armar el fotograma.
///
/// **En dos tandas, la de ahora y la de antes.** Un nombre desvaneciéndose
/// pide un estilo distinto por fotograma, y esos no vuelven: llenan la tanda
/// de ahora, que entonces pasa a ser la de antes y se empieza otra. Lo que
/// se sigue pidiendo se rescata de la de antes a la de ahora; lo que no,
/// se va con ella. Así los nombres firmes no se pierden nunca por culpa de
/// los que se están yendo.
Map<(String, TextStyle), TextPainter> _laid = {}, _laidBefore = {};

TextPainter _laidOut(String text, TextStyle style) {
  final key = (text, style);
  var tp = _laid[key];
  if (tp != null) return tp;
  tp =
      _laidBefore[key] ??
      (TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: TextDirection.ltr,
      )..layout());
  if (_laid.length >= 160) {
    _laidBefore = _laid;
    _laid = {};
  }
  return _laid[key] = tp;
}

/// Un texto ya maquetado y puesto en su sitio, a falta de pintarlo.
///
/// Entre maquetarlo y pintarlo quien lo pidió todavía puede decidir que no:
/// si pisa a otro nombre, no se escribe. Lo que no puede es moverlo — no hay
/// con qué.
class WorldText {
  WorldText._(this.pin, this.text, this.box, this.textAt, this._tp);

  final WorldPin pin;
  final String text;

  /// Lo que ocupa entero, con el sitio guardado a los lados.
  final Rect box;

  /// La esquina de arriba a la izquierda de las letras.
  final Offset textAt;

  final TextPainter _tp;

  Size get textSize => Size(_tp.width, _tp.height);

  void paint(Canvas canvas) {
    _tp.paint(canvas, textAt);
    pin._on.written.add(this);
  }
}
