// Fotogramas **de verdad**, en el navegador: no sólo armarlos, también
// mandarlos a la pantalla.
//
// `cine_web_bench.dart` mide lo que tarda en armarse un fotograma. Esto mide
// lo otro: lo que le cuesta al navegador dibujarlo —el pueblo grabado pasa
// por la cámara de la calidad máxima y cada efecto lo vuelve a pintar—. Los
// dos trabajos corren en el mismo hilo, así que los dos cuentan para los
// fotogramas por segundo.
//
//   flutter build web --profile -O 4 --no-web-resources-cdn \
//       -t tool/cine_web_cuadros.dart -o <carpeta>
//
// y abrir `index.html?caso=600,1,22.5&cuadros=300&apaga=bloom,rays`. Tras
// calentar escribe `EMPIEZA` en la consola, pinta los fotogramas pedidos y
// escribe `FIN`: quien lo corre toma el perfil del procesador entre las dos
// líneas y lo reparte entre armar (Dart) y dibujar (el motor gráfico).
//
// `apaga` son los efectos que se apagan, de los de Ajustes → Desarrollo →
// Rendimiento: `shadows`, `grade`, `bloom`, `rays`. `giro`, `pitch` y `cerca`
// mueven la cámara: con `caso=600,1,7.25&giro=-2.78&pitch=0.12` queda mirando
// al sol de la mañana, que es cuando hay rayos y se ven las cordilleras.
// `estacion` es la del año, de 0 (pleno invierno, con nieve en las cumbres)
// a 0.5 (pleno verano), que es lo que vale si no se dice.
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:towny/engine/render_debug.dart';
import 'package:towny/engine/renderer.dart';
import 'package:towny/engine/scene.dart';

import 'cine_web_bench.dart' show escena;

class _Cuadro extends CustomPainter {
  _Cuadro(this.i, this.n, this.p, this.h, this.cine);

  final int i, n, p;
  final double h;
  final bool cine;

  static final TouchMap _toques = TouchMap();

  /// El pincel del fotograma [i]: la cámara gira despacio, como cuando
  /// alguien la mueve con el dedo, y los instantes son siempre los mismos.
  static TownPainter escenaDe(int i, int n, int p, double h, bool cine) =>
      TownPainter(
        escena(
          n,
          pueblos: p,
          hora: h,
          cine: cine,
          time: 3.1 + (i % 60) / 30,
          yaw: 0.6 + (i % 120) * 0.004 + _giro,
          pitch: _pitch,
          cerca: _cerca,
          estacion: _estacion,
        ),
        _toques,
      );

  /// Para mirar otra cosa que lo de siempre: cuánto más girada y a qué
  /// distancia.
  static double _giro = 0, _cerca = 1.9, _pitch = 0.46, _estacion = 0.5;

  @override
  void paint(Canvas canvas, Size size) =>
      escenaDe(i, n, p, h, cine).paint(canvas, size);

  @override
  bool shouldRepaint(_Cuadro old) => old.i != i;
}

class _Banco extends StatefulWidget {
  const _Banco(this.n, this.p, this.h, this.cine, this.cuadros);

  final int n, p, cuadros;
  final double h;
  final bool cine;

  @override
  State<_Banco> createState() => _BancoState();
}

class _BancoState extends State<_Banco> with SingleTickerProviderStateMixin {
  static const int _calentar = 80;
  late final Ticker _reloj;
  int _i = 0;
  bool _pausa = false;

  @override
  void initState() {
    super.initState();
    _reloj = createTicker(_paso)..start();
  }

  Future<void> _paso(Duration _) async {
    if (_pausa) return;
    if (_i == _calentar) {
      // Un respiro, para que quien mide tenga tiempo de empezar.
      _pausa = true;
      // ignore: avoid_print
      print('EMPIEZA');
      await Future<void>.delayed(const Duration(milliseconds: 600));
      _pausa = false;
    }
    if (_i >= _calentar + widget.cuadros) {
      _reloj.stop();
      // ignore: avoid_print
      print('FIN');
      return;
    }
    setState(() => _i++);
  }

  @override
  void dispose() {
    _reloj.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Cuadro(_i, widget.n, widget.p, widget.h, widget.cine),
    child: const SizedBox.expand(),
  );
}

void main() {
  final q = Uri.base.queryParameters;
  final partes = (q['caso'] ?? '600,1,14.0').split(',');
  final apaga = (q['apaga'] ?? '').split(',');
  RenderDebug.instance.set((d) {
    if (apaga.contains('shadows')) d.shadows = false;
    if (apaga.contains('grade')) d.grade = false;
    if (apaga.contains('bloom')) d.bloom = false;
    if (apaga.contains('rays')) d.rays = false;
  });
  _Cuadro._giro = double.tryParse(q['giro'] ?? '') ?? 0;
  _Cuadro._cerca = double.tryParse(q['cerca'] ?? '') ?? 1.9;
  _Cuadro._pitch = double.tryParse(q['pitch'] ?? '') ?? 0.46;
  _Cuadro._estacion = double.tryParse(q['estacion'] ?? '') ?? 0.5;
  runApp(
    _Banco(
      int.parse(partes[0]),
      int.parse(partes[1]),
      double.parse(partes[2]),
      partes.length < 4 || partes[3] == '1',
      int.tryParse(q['cuadros'] ?? '') ?? 300,
    ),
  );
}
