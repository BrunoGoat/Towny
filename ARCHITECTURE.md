# Towny por dentro

Lo que hay debajo de [lo que se ve](README.md): el rasterizador, los sonidos,
cómo se compila y dónde está cada cosa.

## Cómo está hecho el render

Un rasterizador propio (`lib/engine/`), sin dependencias nativas, escrito
alrededor de tres reglas:

1. **Todo lo que se construye es un sólido cerrado.** No cáscaras. Un tejado
   tiene sus dos faldones, sus dos hastiales y su suelo.
2. **Dentro de un sólido cerrado no hace falta ordenar nada**: descartar las
   caras que miran para el otro lado es exacto desde cualquier ángulo. Cero
   heurística.
3. **Entre sólidos se ordena por geometría exacta, no por una media.** Un BSP por
   edificio, construido una vez cuando ese edificio gana una pieza y guardado; y
   entre edificios, un árbol de separación por planos. Donde dos sólidos se
   atraviesan de verdad, la geometría se corta **una vez al construir**, no se
   compensa cada cuadro.

No hay z-buffer ni ordenación por profundidad. El mundo es *append-only* y
estático: una pieza colocada no se mueve nunca, así que todo el trabajo caro se
hace cuando cae la pieza y no sesenta veces por segundo.

**La única cosa que se mueve es la pieza que se está colocando**, durante el
segundo largo que tarda en caer y asentarse, y va por la misma regla 3 que todo
lo demás. No puede estar archivada en el árbol de su edificio —cambia de sitio
cada cuadro—, así que sus caras bajan por los mismos árboles que ya se estaban
recorriendo y se cortan al vuelo en cada plano que cruzan (`partAdrift`): lo
que queda detrás del faldón se pinta antes que el faldón, y lo que asoma,
después. Antes se pintaba aparte, después de su edificio, y una chimenea se
veía entera a través del tejado hasta que terminaba de asentarse.

Hay un test (`test/depth_test.dart`) que recorre las estructuras del catálogo
desde un barrido de cámaras y exige que, para todo par de polígonos que se solapan
en pantalla, el que se pinta después no esté más lejos. Es exactamente el fallo
que se ve, comprobado por máquina, porque «se ve mal desde ciertos ángulos» a ojo
se escapa. Lo exige de tres maneras: con la estructura entera, levantándola
pieza a pieza —que es como se levanta de verdad, y reaprovechando lo ya cortado,
que es donde se había colado un árbol de orden equivocado—, y con cada pieza en
el aire en seis momentos de su colocación. `test/laying_test.dart` mira lo mismo
en la pantalla, con el pintor: una chimenea recién puesta y la misma chimenea
asentada tienen que ser el mismo dibujo.

## Sonido

Cinco sonidos —poner una pieza, toque, reparar, obra terminada, hito del pueblo—
y dos temas de música de fondo, *Tarde* y *Sendero*, cada uno con su propio
reparto por hora del día: suena uno de los dos al abrir la app. Todo está
generado por `tool/make_sfx.py` y `tool/make_music.py`, no grabado.

Se escribieron cinco temas y se probaron los cinco durante un tiempo con un
selector en ajustes; quedaron dos. Los otros tres siguen escritos en
`tool/make_music.py` por si alguno vuelve, pero no se generan: un asset que no
suena en ninguna parte son doscientos kilos de APK por nada.

**El volumen de la música no sube en línea recta.** La mitad del deslizador
suena al quince por ciento, que es donde acaba quien la usa de verdad —es música
de fondo—, y de ahí al tope crece rápido para que subirla sirva de algo. La
curva es la potencia que pasa por esos dos puntos y sale de ellos, así que
cambiar cuánto suena la mitad la recalcula sola.

## Correr y compilar

```bash
flutter pub get
flutter test          # 494 tests
flutter analyze
flutter run
flutter build apk --release
```

### APK

Cada push a la rama de desarrollo compila la APK en GitHub Actions
(`.github/workflows/apk.yml`) y la publica como *release*. Va firmada **siempre
con la misma clave**, y el propio flujo lo verifica antes de publicar: es lo
único que permite instalar una build encima de la anterior sin perder los
pueblos. Android 7.0 (API 24) o superior.

> El certificado sigue diciendo `CN=La Muralla`, que es como se llamaba esto
> antes, y tiene que seguir diciéndolo. Renombrarlo sería cambiar de clave. Por
> lo mismo el `applicationId` sigue siendo `com.lamuralla.la_muralla` y el
> paquete de Dart, `la_muralla`.

### Herramientas de desarrollo

`--dart-define` para ver estados que de otro modo tardarían un año:

| define | para qué |
|---|---|
| `SEED=365` | arranca con esa cantidad de piezas |
| `IDLE_DAYS=13` | las coloca hace N días, para ver el deterioro |
| `REGION=2` | funda el pueblo en esa región |
| `VALLEY=300,120:9,40` | un valle entero: piezas y días parado por pueblo |
| `HOUR=19` | fija la hora del día (entero — `1.5` se ignora en silencio) |
| `GALLERY=1` | abre el expositor de estructuras en vez del pueblo |
| `CAM_YAW/CAM_PITCH/CAM_DIST/CAM_X/CAM_Z` | encuadre fijo |
| `BUDGET=340` | fija el presupuesto de detalle |

Y dentro de la app, en *Ajustes*: **el expositor**, con todo lo que el pueblo
sabe construir; **ver el pueblo a futuro**, con atajos a 100, 500 y 5000 piezas,
que es sólo una vista y no escribe nada; **tus datos**, para copiar el valle
entero y volver a meterlo; y **quitar la última pieza**, que dice qué leyenda se
va con ella antes de hacerlo.

```bash
python3 tool/make_sfx.py          # regenera los sonidos
python3 tool/make_music.py        # regenera la música
python3 tool/make_icons.py        # recorta el icono desde tool/icon/towny.png
```

Y cuatro que no prueban nada — son para **mirar y medir**, que es lo que los
tests no saben hacer:

```bash
flutter test tool/shot_test.dart          # la foto del README
flutter test tool/reel_frames_test.dart   # fotogramas de la cinemática a disco
flutter test tool/bench_test.dart         # cuánto cuesta un fotograma, por etapas
flutter test tool/censo_test.dart         # cuánto cuesta poner cien piezas
```

Los dos primeros existen porque los tests dicen que algo no se cae y que los
números salen bien, y ninguna de las dos cosas dice si está bien encuadrado. Los
otros dos son el cronómetro con el que se decide qué vale la pena optimizar,
porque a ojo siempre se acierta en lo que no es — y los fotogramas de la
cinemática sirven además de red: un refactor del render que cambie un solo píxel
se ve comparándolos con los de antes.

## Mapa del código

```
lib/
  core/      hash determinista y matemática 3D
  data/      hitos, regiones, marcas, constelaciones y temas de música
  model/     hábitos, piezas, leyendas, ritmo, hallazgos, persistencia
  engine/    el pueblo y cómo se dibuja
  fx/        partículas, sonido y vibración
  ui/        la pantalla, el botón, las hojas
```

Dentro de `engine/`, que es el más poblado:

| | |
|---|---|
| `town.dart`, `mason.dart`, `solids.dart` | qué se construye y de qué caras está hecho |
| `world.dart`, `bsp.dart` | en qué orden se pinta, resuelto una vez al poner la pieza |
| `scene.dart` | lo que hay que pintar, dicho antes de pintarlo |
| `renderer.dart` | el rasterizador: recortar, sombrear y rellenar caras |
| `world_text.dart` | lo que se escribe sobre la escena, clavado en su punto del mundo |
| `backdrop.dart` | el cielo, el sol, el prado y las cordilleras |
| `tones.dart` | de qué color va el prado, la hoja, la nieve y lo que está lejos |
| `folk.dart`, `folk_body.dart`, `streets.dart` | quién vive ahí, de qué está hecho y por dónde anda |
| `sigils.dart` | las marcas de los hábitos, trazadas a mano |

Hay dos reglas de forma que vigila `test/tree_test.dart` y no la buena voluntad:
a todo fichero de `lib/` se llega desde `main.dart` —un huérfano compila igual y
no se puede abrir desde la app— y **nada por debajo de `ui/` sabe que `ui/`
existe**, que es lo que deja probar el motor sin levantar Flutter.

Y una tercera, que vigila `test/pinned_test.dart`: **un nombre escrito sobre el
valle está clavado en lo que nombra, no en la pantalla.** El cartel de un pueblo
y el nombre de un hito caen donde cae su punto del mundo; si ese punto se sale
de cuadro, el nombre se sale con él y el borde lo corta. Se rompió dos veces de
la misma manera —un recorte contra los bordes «para que quepa», que al girar la
cámara deja el nombre pegado al canto, arrastrándose—, así que ahora el motor
tiene una sola manera de escribir, `WorldTexts`, en la que la pantalla decide
si algo se ve y nunca dónde. El test gira la cámara una vuelta entera desde
cuatro sitios y, además, no deja que haya un `TextPainter` en `engine/` fuera
de ese fichero: un texto nuevo en el valle nace clavado porque no tiene otra
forma de nacer.

Nada de la **forma** del pueblo se guarda en disco: se deriva del identificador
de cada pieza. Una casa levantada hace un año se vuelve a dibujar idéntica en
cada arranque. Lo que sí se guarda son las piezas con su fecha y su leyenda, los
hábitos, la crónica de obra de cada pueblo —lo que ya se decidió construir— y las
constelaciones vistas.
