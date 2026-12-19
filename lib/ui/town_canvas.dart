import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../engine/renderer.dart';

/// **El lienzo del pueblo con el resplandor liviano.**
///
/// Hace lo que un `CustomPaint` con un [TownPainter], pero pinta el
/// fotograma en dos mitades y pone el resplandor en medio: abajo el mundo,
/// encima dos capas que filtran lo que tienen detrás —una dentro de la otra,
/// ver [Cinema.lightGlow]—, las dos cosas dentro de la capa que corrige el
/// color, y arriba la lente y los rótulos, que no tienen que brillar.
///
/// Hace falta un lienzo propio porque eso no se le puede pedir a un pincel:
/// filtrar lo que ya está pintado es cosa de las capas con las que se arma
/// la pantalla, no del lienzo en el que pinta un `CustomPainter`.
class TownCanvas extends LeafRenderObjectWidget {
  const TownCanvas({super.key, required this.painter});

  final TownPainter painter;

  @override
  RenderTownCanvas createRenderObject(BuildContext context) =>
      RenderTownCanvas(painter);

  @override
  void updateRenderObject(BuildContext context, RenderTownCanvas renderObject) {
    renderObject.painter = painter;
  }
}

class RenderTownCanvas extends RenderBox {
  RenderTownCanvas(this._painter);

  TownPainter _painter;
  set painter(TownPainter v) {
    _painter = v;
    // Cada fotograma trae su escena: se pinta siempre.
    markNeedsPaint();
  }

  // Las capas, guardadas de un fotograma al siguiente.
  final LayerHandle<ColorFilterLayer> _color = LayerHandle();
  final LayerHandle<ClipRectLayer> _recorte = LayerHandle();
  final LayerHandle<BackdropFilterLayer> _cerca = LayerHandle();
  final LayerHandle<BackdropFilterLayer> _lejos = LayerHandle();

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTestSelf(Offset position) => true;

  // Pone capas: lo que lo recorte desde fuera tiene que recortarlas también.
  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    // El mundo y, encima, su resplandor: lo que lleva la corrección de
    // color.
    void mundo(PaintingContext context, Offset offset) {
      final canvas = context.canvas;
      canvas
        ..save()
        ..translate(offset.dx, offset.dy);
      final luz = _painter.paintUnder(canvas, size);
      canvas.restore();
      if (luz == null) {
        _recorte.layer = null;
        return;
      }
      // Recortado a este lienzo: una capa de éstas filtra todo lo que tenga
      // detrás, hasta donde la dejen.
      _recorte.layer = context.pushClipRect(true, offset, Offset.zero & size, (
        dentro,
        en,
      ) {
        final cerca = _cerca.layer ??= BackdropFilterLayer();
        cerca
          ..filter = luz.cerca
          ..blendMode = BlendMode.plus;
        dentro.pushLayer(cerca, (masDentro, ahi) {
          final lejos = _lejos.layer ??= BackdropFilterLayer();
          lejos
            ..filter = luz.lejos
            ..blendMode = BlendMode.plus;
          masDentro.pushLayer(lejos, (_, _) {}, ahi);
        }, en);
      }, oldLayer: _recorte.layer);
    }

    final color = _painter.colour;
    if (color == null) {
      _color.layer = null;
      mundo(context, offset);
    } else {
      _color.layer = context.pushColorFilter(
        offset,
        ColorFilter.matrix(color),
        mundo,
        oldLayer: _color.layer,
      );
    }

    // El lienzo se pide ahora y no antes: después de las capas ya es otro.
    final canvas = context.canvas;
    canvas
      ..save()
      ..translate(offset.dx, offset.dy);
    _painter.paintOver(canvas, size);
    canvas.restore();
  }

  @override
  void dispose() {
    _color.layer = null;
    _recorte.layer = null;
    _cerca.layer = null;
    _lejos.layer = null;
    super.dispose();
  }
}
