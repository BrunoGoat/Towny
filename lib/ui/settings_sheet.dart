import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../data/doings.dart';
import '../data/landmarks.dart';
import '../engine/render_debug.dart';
import '../engine/season.dart';
import '../engine/shooting_star.dart';
import '../engine/town.dart';
import '../fx/fiesta.dart';
import '../fx/notifier.dart';
import '../fx/sensory.dart';
import '../l10n/lang.dart';
import '../model/advice_book.dart';
import '../model/appearance.dart';
import '../model/board_seen.dart';
import '../model/board_slots.dart';
import '../model/perf_guard.dart';
import '../model/piece.dart';
import '../model/reel.dart';
import '../model/sage_talk.dart';
import '../model/store.dart';
import '../sync/cloud.dart';
import 'debug_sheet.dart';
import 'first_run.dart';
import 'folk_gallery_screen.dart';
import 'gallery_screen.dart';
import 'overlays.dart';
import 'reel_screen.dart';
import 'sage_screen.dart';
import 'style.dart';

/// Qué pueblos tienen historia bastante como para mirarla crecer.
List<int> _conCronica(Store store) => [
  for (var i = 0; i < store.habits.length; i++)
    if (Reel.worthIt(store.habits, only: i)) i,
];

/// Everything about the app that is a setting rather than a town.
///
/// It used to live at the bottom of the journey, under the stats and the
/// milestones, which meant scrolling past your own history to turn the sound
/// down. Now the gear opens this and the numbers still open the journey: two
/// doors, two different things behind them.
class SettingsSheet extends StatefulWidget {
  const SettingsSheet({
    super.key,
    required this.store,
    required this.theme,
    this.dev = false,
  });

  final Store store;
  final UiTheme theme;

  /// La hoja de desarrollo en vez de la de siempre: lo que sirve para probar
  /// la app y no para usarla. Se abre desde la última fila de la otra.
  ///
  /// Son dos hojas y no una con todo porque quien usa la app no tiene por qué
  /// leer, cada vez que busca el volumen, cómo fingir el día del año.
  final bool dev;

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  /// En la de desarrollo, la sección desplegada: una por vez, para que la
  /// hoja no sea un muro de interruptores.
  String? _abierta;

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    return ListenableBuilder(
      listenable: Appearance.instance,
      builder: (context, _) {
        return _Velo(
          theme: t,
          height: MediaQuery.of(context).size.height * 0.88,
          emblem: widget.dev ? Icons.science_outlined : Icons.tune_rounded,
          title: widget.dev
              ? tr('Desarrollo', 'Developer')
              : tr('Ajustes', 'Settings'),
          // Debajo del título, una línea que dice algo de verdad: en qué punto
          // del año está quien mira, o qué es esta hoja.
          //
          // Qué build es ésta va acá también. Existe porque no saberlo costó
          // una tarde: se probaba algo que no salía, y la pregunta «¿está el
          // cambio o es la build de antes?» no tenía manera de contestarse
          // desde el teléfono. Lo pone el flujo al compilar; en local no hay.
          // La estación va en «El año», que es donde se habla de ella; y la
          // build sólo para quien puso el código de desarrollo.
          line: [
            if (widget.dev)
              tr('Para probar, no para usar', 'For testing, not for using'),
            if (_build.isNotEmpty && Appearance.instance.devUnlocked)
              'build $_build',
          ].join('  ·  '),
          child: _body(context, t),
        );
      },
    );
  }

  /// El número de ejecución del flujo que compiló esta APK. Vacío en local.
  static const String _build = String.fromEnvironment('BUILD');

  Widget _body(BuildContext context, UiTheme t) {
    final wants = Appearance.instance;
    final store = widget.store;
    final dbg = RenderDebug.instance;
    Widget efecto(
      String es,
      String en,
      String bajaEs,
      String bajaEn,
      bool on,
      void Function(RenderDebug d, bool v) poner,
    ) => _Switch(
      theme: t,
      title: tr(es, en),
      subtitle: tr(bajaEs, bajaEn),
      on: on,
      onChanged: (v) => setState(() => dbg.set((d) => poner(d, v))),
    );
    final items = widget.dev
        ? <Widget>[
            _Section(
              theme: t,
              title: tr('PIEZAS Y PUEBLOS', 'PIECES AND TOWNS'),
              icon: Icons.grid_view_rounded,
              children: [
                _Switch(
                  theme: t,
                  title: tr('Modo rápido', 'Fast mode'),
                  subtitle: tr(
                    'Mantener pone piezas seguidas. Para probar, no para usar: una '
                        'pieza es un logro.',
                    'Holding places pieces one after another. For testing, not for '
                        'real use: a piece is an achievement.',
                  ),
                  on: wants.rapid,
                  onChanged: wants.setRapid,
                ),
                _Switch(
                  theme: t,
                  title: tr('Sin límite de hábitos', 'No habit limit'),
                  subtitle: tr(
                    'Fundar pueblos nuevos sin tener que desbloquearlos. Para probar: '
                        'cada pueblo se gana sosteniendo los que ya hay.',
                    'Found new towns without unlocking them. For testing: each town '
                        'is meant to be earned by keeping up the ones you have.',
                  ),
                  on: wants.freeHabits,
                  onChanged: wants.setFreeHabits,
                ),
              ],
            ),
            _Section(
              theme: t,
              title: tr('RENDIMIENTO', 'PERFORMANCE'),
              icon: Icons.speed_rounded,
              children: [
                efecto(
                  'Contador de fotogramas',
                  'Frame counter',
                  'Arriba a la izquierda: fotogramas por segundo, lo que tarda '
                      'cada uno y cuánto de eso es el pueblo.',
                  'Top left: frames per second, how long each takes and how '
                      'much of that is the town.',
                  dbg.showFps,
                  (d, v) => d.showFps = v,
                ),
                Text(
                  tr(
                    'Para encontrar lo que pesa: apagá una cosa por vez y mirá '
                        'el contador. Al volver a abrir la app se encienden todas.',
                    'To find what is heavy: turn one thing off at a time and '
                        'watch the counter. Reopening the app turns them all on.',
                  ),
                  style: _nota(t),
                ),
                efecto(
                  'Sombras',
                  'Shadows',
                  'Las que echan las casas y la gente con calidad máxima.',
                  'The ones houses and people cast in maximum quality.',
                  dbg.shadows,
                  (d, v) => d.shadows = v,
                ),
                efecto(
                  'Color de cine',
                  'Cinematic colour',
                  'La corrección de color por hora.',
                  'The colour grading by hour.',
                  dbg.grade,
                  (d, v) => d.grade = v,
                ),
                efecto(
                  'Resplandor',
                  'Glow',
                  'Lo claro sangrando luz: ventanas, sol, nieve.',
                  'Bright things bleeding light: windows, sun, snow.',
                  dbg.bloom,
                  (d, v) => d.bloom = v,
                ),
                efecto(
                  'Resplandor liviano (a prueba)',
                  'Light glow (trial)',
                  'El resplandor sale de lo que ya está en pantalla, en vez de '
                      'pintar el pueblo dos veces más. Tiene que verse casi '
                      'igual y andar más suelto: prendelo y apagalo mirando el '
                      'contador.',
                  'The glow comes from what is already on screen instead of '
                      'painting the town twice more. It should look almost the '
                      'same and run smoother: flip it while watching the '
                      'counter.',
                  dbg.lightGlow,
                  (d, v) => d.lightGlow = v,
                ),
                efecto(
                  'Rayos de sol',
                  'Sun rays',
                  'La luz entre los montes y los tejados.',
                  'Light between hills and roofs.',
                  dbg.rays,
                  (d, v) => d.rays = v,
                ),
                efecto(
                  'Gente',
                  'People',
                  'Los vecinos y el consejero.',
                  'Townsfolk and the sage.',
                  dbg.folk,
                  (d, v) => d.folk = v,
                ),
                efecto(
                  'Agua de la fuente',
                  'Fountain water',
                  'Los chorros, el velo y las ondas.',
                  'The jets, the veil and the ripples.',
                  dbg.water,
                  (d, v) => d.water = v,
                ),
              ],
            ),
            _Section(
              theme: t,
              title: tr('EL DEFENSOR', 'THE GUARD'),
              icon: Icons.shield_outlined,
              children: [_Defensor(theme: t)],
            ),
            _Section(
              theme: t,
              title: tr('LA HORA', 'THE TIME'),
              icon: Icons.schedule,
              children: [
                _Switch(
                  theme: t,
                  title: tr('Fingir la hora', 'Pretend the time'),
                  subtitle: tr(
                    'Para mirar el pueblo a cualquier hora sin esperarla. Cambia el '
                        'cielo, la música, las ventanas y las fugaces, porque las '
                        'cuatro salen de la misma hora.',
                    'To look at the town at any hour without waiting for it. It '
                        'changes the sky, the music, the windows and the shooting '
                        'stars, because all four come from the same clock.',
                  ),
                  on: wants.fakeHour,
                  onChanged: wants.setFakeHour,
                ),
                if (wants.fakeHour)
                  _Slider(
                    theme: t,
                    title: tr(
                      'Son las ${wants.fakeHourAt.floor().toString().padLeft(2, '0')}'
                          ':${((wants.fakeHourAt % 1) * 60).floor().toString().padLeft(2, '0')}',
                      "It's ${wants.fakeHourAt.floor().toString().padLeft(2, '0')}"
                          ':${((wants.fakeHourAt % 1) * 60).floor().toString().padLeft(2, '0')}',
                    ),
                    value: wants.fakeHourAt / 24,
                    onChanged: (v) => wants.setFakeHourAt(v * 24),
                  ),
                _Row(
                  theme: t,
                  icon: Icons.auto_awesome,
                  title: tr('Tirar una estrella fugaz', 'Send a shooting star'),
                  subtitle: tr(
                    'Sale ya mismo, sin esperar. Dura cinco segundos, cruza por donde '
                        'estés mirando y de noche pasa una cada unos dieciocho minutos '
                        'de media.',
                    'It goes right now, no waiting. It lasts five seconds, crosses '
                        "wherever you're looking, and at night one passes about every "
                        'eighteen minutes on average.',
                  ),
                  // Cierra los ajustes primero. Sin eso la fugaz cruzaba por detrás de
                  // esta misma hoja durante los cinco segundos que dura, que es la
                  // manera más tonta de que un botón de probar algo no pruebe nada. El
                  // sonido no lo toca esto: lo toca el valle al verla, y así suena una
                  // vez y no dos.
                  act: (nav) {
                    nav.pop();
                    Future<void>.delayed(
                      const Duration(milliseconds: 260),
                      ShootingStar.force,
                    );
                  },
                ),
              ],
            ),
            _Section(
              theme: t,
              title: tr('LA FIESTA DEL VALLE', 'THE VALLEY FAIR'),
              icon: Icons.celebration_outlined,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                  child: Text(
                    tr(
                      'Lo que pasa el día que todos los pueblos tienen su pieza '
                          'a la vez. Tocá una para verla: no pone ninguna pieza, '
                          'y la última que mirás queda elegida.',
                      'What happens the day every town has its piece at once. '
                          "Tap one to see it: it doesn't place a piece, and the "
                          'last one you watch is the one chosen.',
                    ),
                    style: TextStyle(
                      color: t.fg.withValues(alpha: 0.6),
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ),
                for (final (i, k) in FiestaKind.values.indexed)
                  _Row(
                    theme: t,
                    icon: k == Fiesta.instance.chosen
                        ? Icons.check_circle
                        : switch (fiestaInfo[k]!.size) {
                            FiestaSize.minimal => Icons.circle_outlined,
                            FiestaSize.medium => Icons.auto_awesome_outlined,
                            FiestaSize.grand => Icons.celebration_outlined,
                          },
                    title:
                        '${i + 1}. ${fiestaInfo[k]!.name}'
                        '${k == Fiesta.instance.chosen ? tr(' · elegida', ' · chosen') : ''}',
                    subtitle: fiestaInfo[k]!.about,
                    // Cierra los ajustes primero, como la fugaz: la fiesta es
                    // en el valle, no detrás de esta hoja.
                    act: (nav) {
                      nav.pop();
                      Fiesta.instance.choose(k);
                      Future<void>.delayed(
                        const Duration(milliseconds: 260),
                        () => Fiesta.instance.rehearse(k),
                      );
                    },
                  ),
              ],
            ),
            _Section(
              theme: t,
              title: tr('EL CONSEJERO', 'THE ADVISOR'),
              icon: Icons.history_edu_outlined,
              children: [
                _Row(
                  theme: t,
                  icon: Icons.history_edu_outlined,
                  title: tr(
                    'Abrir un consejo nuevo',
                    'Open a new piece of advice',
                  ),
                  subtitle: tr(
                    'Uno al azar, sellado, como llega cuando el viejo lo da: '
                        'para probar abrirlo tirando. No cuenta como leído.',
                    'A random one, sealed, the way it arrives when the old man '
                        "gives it: to try pulling it open. It doesn't count as read.",
                  ),
                  // Cierra los ajustes primero, como la fugaz: el rollo se
                  // abre sobre el pueblo y no detrás de esta hoja.
                  act: (nav) {
                    nav.pop();
                    Future<void>.delayed(
                      const Duration(milliseconds: 260),
                      () => nav.push(SageScreen.trial()),
                    );
                  },
                ),
                for (final (kind, titulo, sub) in [
                  (
                    TalkKind.stumble,
                    tr('Charla de un tropiezo', 'A stumble talk'),
                    tr(
                      'Como si ayer este pueblo se hubiera quedado sin '
                          'piedra. De prueba: no toca tus datos.',
                      'As if this town had got no stone yesterday. Just a '
                          'test: your data stays untouched.',
                    ),
                  ),
                  (
                    TalkKind.rests,
                    tr('Charla de los descansos', 'The rests talk'),
                    tr(
                      'Como si este pueblo se hubiera pausado varias veces y '
                          'despertado a los pocos días. De prueba: no toca tus '
                          'datos.',
                      'As if this town had been put to sleep several times and '
                          'woken a few days later. Just a test: your data stays '
                          'untouched.',
                    ),
                  ),
                  (
                    TalkKind.identity,
                    tr('Repasar la identidad', 'Review the identity'),
                    tr(
                      'La pregunta de si todavía es quien querés ser, con sus '
                          'votos. De prueba: no toca tus datos.',
                      'The question of whether it is still who you want to be, '
                          'with its votes. Just a test: your data stays '
                          'untouched.',
                    ),
                  ),
                  (
                    TalkKind.week,
                    tr('Charla de la semana', 'The weekly talk'),
                    tr(
                      'Cómo fue el camino, qué costó y qué ajustamos. De '
                          'prueba: no toca tus datos.',
                      'How the road went, what was hard and what to adjust. '
                          'Just a test: your data stays untouched.',
                    ),
                  ),
                ])
                  _Row(
                    theme: t,
                    icon: Icons.forum_outlined,
                    title: titulo,
                    subtitle: sub,
                    act: (nav) {
                      nav.pop();
                      Future<void>.delayed(
                        const Duration(milliseconds: 260),
                        () => nav.push(
                          SageScreen.route(
                            store: store,
                            theme: t,
                            talk: trialTalk(kind, store, AdviceBook.instance),
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
            _Section(
              theme: t,
              title: tr('EL AÑO', 'THE YEAR'),
              icon: Icons.eco_outlined,
              children: [
                if (!wants.seasons)
                  Text(
                    tr(
                      'Las estaciones están apagadas en los ajustes.',
                      'The seasons are switched off in settings.',
                    ),
                    style: _nota(t),
                  ),
                if (wants.seasons) ...[
                  _Switch(
                    theme: t,
                    title: tr(
                      'Fingir el día del año',
                      'Pretend the day of the year',
                    ),
                    subtitle: tr(
                      'Para ver el invierno en marzo sin esperarlo, igual que se '
                          'finge la hora.',
                      'To see winter in March without waiting for it, the same way '
                          'you pretend the time.',
                    ),
                    on: wants.fakeSeason,
                    onChanged: wants.setFakeSeason,
                  ),
                  if (wants.fakeSeason) ...[
                    // Las cuatro de un toque, y el deslizador debajo para lo de en
                    // medio. Estaba sólo el deslizador y no servía para lo que la
                    // gente quiere hacer con esto, que es ver las cuatro estaciones
                    // seguidas: buscar el invierno a tientas en una barra no es verlo,
                    // es cazarlo.
                    _Pick(
                      theme: t,
                      // En el **pico** de cada una y no en su primer día: el suelo
                      // va un mes por detrás del sol, así que en el solsticio todavía
                      // se ve la estación que se va. Quien toca «Invierno» quiere ver
                      // el invierno, no el 21 de diciembre.
                      options: [
                        (tr('Invierno', 'Winter'), 0.09),
                        (tr('Primavera', 'Spring'), 0.34),
                        (tr('Verano', 'Summer'), 0.59),
                        (tr('Otoño', 'Autumn'), 0.84),
                      ],
                      value: wants.fakeSeasonAt,
                      onPick: wants.setFakeSeasonAt,
                    ),
                    _Slider(
                      theme: t,
                      title:
                          '${Season(wants.fakeSeasonAt).name}, '
                          '${Season(wants.fakeSeasonAt).daylightHours.toStringAsFixed(1)}'
                          '${tr(' horas de luz', ' hours of daylight')}',
                      value: wants.fakeSeasonAt,
                      onChanged: wants.setFakeSeasonAt,
                    ),
                  ],
                ],
              ],
            ),
            _Section(
              theme: t,
              title: tr('PARA MIRAR', 'TO LOOK AT'),
              icon: Icons.visibility_outlined,
              children: [
                _Row(
                  theme: t,
                  icon: Icons.tune,
                  title: tr(
                    'Ver el pueblo a futuro',
                    'See the town in the future',
                  ),
                  subtitle: tr(
                    'Cómo se vería con 100, 500 o 5000 piezas.',
                    'How it would look with 100, 500 or 5000 pieces.',
                  ),
                  open: () => DebugSheet(store: store, theme: t),
                ),
                _Row(
                  theme: t,
                  icon: Icons.construction,
                  title: tr(
                    'Ver la llegada del constructor',
                    'See the builder arrive',
                  ),
                  subtitle: tr(
                    'La cámara va a la plaza, cae el taller con el constructor, y '
                        'se presenta y pregunta qué construir, como en la '
                        'primera obra. Es sólo para mirar: no toca tu pueblo.',
                    'The camera goes to the square, the workshop falls with '
                        'the builder, and he introduces himself and asks '
                        "what to build, as with the first work. It's only for "
                        "looking: it doesn't touch your town.",
                  ),
                  act: (nav) {
                    nav.pop();
                    Appearance.instance.rehearseWorkshop();
                  },
                ),
                _Row(
                  theme: t,
                  icon: Icons.price_change_outlined,
                  title: tr(
                    'Ver el aviso de cambio de costo',
                    'See the cost change notice',
                  ),
                  subtitle: tr(
                    'El aviso que aparece al abrir la app cuando una obra '
                        'empezada pasó a costar otra cantidad de piezas, con '
                        'dos cambios de ejemplo. Es sólo para mirar: no toca '
                        'tu pueblo.',
                    'The notice shown on opening the app when a work already '
                        'started now costs a different number of pieces, with '
                        "two sample changes. It's only for looking: it "
                        "doesn't touch your town.",
                  ),
                  act: (nav) {
                    nav.pop();
                    Appearance.instance.rehearseCostNotice();
                  },
                ),
                _Row(
                  theme: t,
                  icon: Icons.fork_right,
                  title: tr(
                    'Ver al constructor preguntando',
                    'See the builder ask',
                  ),
                  subtitle: tr(
                    'Su pantalla como sale en cada obra nueva: cuenta que juntó '
                        'materiales y pregunta, con dos obras al azar del '
                        'catálogo. Mirar y ya: no elige nada ni toca tu pueblo.',
                    'His screen as it comes up with each new work: he says he '
                        'gathered materials and asks, with two random works '
                        "from the catalogue. Just to look: it doesn't choose "
                        'anything or touch your town.',
                  ),
                  act: (nav) {
                    nav.pop();
                    Future<void>.delayed(
                      const Duration(milliseconds: 260),
                      () => nav.push(
                        BuilderScreen.route(
                          store: store,
                          theme: t,
                          trialOptions: twoWorksForTrial(),
                        ),
                      ),
                    );
                  },
                ),
                _Row(
                  theme: t,
                  icon: Icons.restart_alt,
                  title: tr(
                    'Ver la primera vez otra vez',
                    'See the first time again',
                  ),
                  subtitle: tr(
                    'Abre la entrada como si acabaras de instalar la app, con la '
                        'presentación del viejo, sus dos consejos y el salto. Es sólo '
                        'para mirar: no toca tus datos ni el libro del consejero, y al '
                        'terminar vuelve tu valle tal cual.',
                    "Opens the welcome as if you'd just installed the app, with the "
                        "advisor's introduction, his two sayings and the jump. It's "
                        "only for looking: it doesn't touch your data or the advisor's "
                        'book, and when you finish your valley comes back as it was.',
                  ),
                  act: (nav) {
                    Appearance.instance.rehearseOnboarding();
                    nav.pop();
                  },
                ),
                _Row(
                  theme: t,
                  icon: Icons.view_in_ar,
                  title: tr('El expositor', 'The showcase'),
                  subtitle: tr(
                    'Las ${landmarks.length + BuildingKind.values.length} estructuras '
                        'que el pueblo sabe construir.',
                    'The ${landmarks.length + BuildingKind.values.length} structures '
                        'the town knows how to build.',
                  ),
                  page: () => GalleryScreen(theme: t),
                ),
                _Row(
                  theme: t,
                  icon: Icons.directions_walk,
                  title: tr('El expositor de la gente', 'The people showcase'),
                  subtitle: tr(
                    'Las ${Doing.all.length} cosas que hacen los vecinos cuando no '
                        'están andando, una a una y de cerca.',
                    "The ${Doing.all.length} things the neighbours do when they're "
                        'not walking, one by one and up close.',
                  ),
                  page: () => FolkGalleryScreen(theme: t),
                ),
              ],
            ),
          ]
        : <Widget>[
            // Arriba, para no tener que bajar hasta el fondo cada vez; y sólo
            // en el teléfono donde se puso el código.
            if (wants.devUnlocked)
              _Section(
                theme: t,
                children: [
                  _Row(
                    theme: t,
                    icon: Icons.science_outlined,
                    title: tr('Desarrollo', 'Developer'),
                    subtitle: tr(
                      'Lo que sirve para probar la app.',
                      'What helps to test the app.',
                    ),
                    act: (nav) {
                      nav.pop();
                      showModalBottomSheet<void>(
                        context: nav.context,
                        backgroundColor: Colors.transparent,
                        barrierColor: sheetScrim(t.dark),
                        isScrollControlled: true,
                        builder: (_) =>
                            SettingsSheet(store: store, theme: t, dev: true),
                      );
                    },
                  ),
                ],
              ),
            _Section(
              theme: t,
              title: tr('IMAGEN', 'GRAPHICS'),
              icon: Icons.auto_awesome,
              children: [
                _Switch(
                  theme: t,
                  title: tr('Calidad máxima', 'Maximum quality'),
                  subtitle: tr(
                    'Sombras de verdad que giran con el sol, ventanas que resplandecen, '
                        'rayos de luz al amanecer y al atardecer, y color de cine. '
                        'Pide bastante más al aparato.',
                    'Real shadows that turn with the sun, glowing windows, light rays '
                        'at sunrise and sunset, and cinematic colour. It asks a lot '
                        'more of your device.',
                  ),
                  on: wants.cinematic,
                  onChanged: wants.setCinematic,
                ),
              ],
            ),
            _Section(
              theme: t,
              title: tr('SONIDO', 'SOUND'),
              icon: Icons.music_note,
              children: [
                _Switch(
                  theme: t,
                  title: tr('Sonido', 'Sound'),
                  subtitle: tr(
                    'El interruptor de todo, música incluida.',
                    'The switch for everything, music included.',
                  ),
                  on: !wants.soundOff,
                  onChanged: (v) => wants.setSoundOff(!v),
                ),
                _Switch(
                  theme: t,
                  title: tr('Efectos', 'Effects'),
                  subtitle: tr(
                    'Lo que suena al poner una pieza.',
                    'What you hear when you place a piece.',
                  ),
                  on: !wants.effectsOff,
                  enabled: !wants.soundOff,
                  onChanged: (v) => wants.setEffectsOff(!v),
                ),
                _Switch(
                  theme: t,
                  title: tr('Música', 'Music'),
                  subtitle: tr(
                    'De fondo, y distinta según la hora del día.',
                    'In the background, and different depending on the time of day.',
                  ),
                  on: !wants.musicOff,
                  enabled: !wants.soundOff,
                  onChanged: (v) => wants.setMusicOff(!v),
                ),
                const SizedBox(height: 8),
                _Slider(
                  theme: t,
                  title: tr('Volumen de la música', 'Music volume'),
                  value: wants.musicVolume,
                  onChanged: wants.setMusicVolume,
                ),
                _Slider(
                  theme: t,
                  title: tr('Volumen de los efectos', 'Effects volume'),
                  value: wants.effectsVolume,
                  onChanged: (v) {
                    wants.setEffectsVolume(v);
                  },
                  onSettled: () => Sensory.instance.preview('place'),
                ),
              ],
            ),
            _Section(
              theme: t,
              title: tr('EL AÑO', 'THE YEAR'),
              icon: Icons.eco_outlined,
              children: [
                _Switch(
                  theme: t,
                  title: tr('Las estaciones', 'The seasons'),
                  subtitle: tr(
                    'El valle cambia con el año: verde nuevo en primavera, dorado en '
                        'otoño, nieve en los tejados en invierno, y los días más '
                        'cortos o más largos según toque.',
                    'The valley changes with the year: fresh green in spring, gold in '
                        'autumn, snow on the roofs in winter, and shorter or longer '
                        'days as the year turns.',
                  ),
                  on: wants.seasons,
                  onChanged: wants.setSeasons,
                ),
                if (wants.seasons) ...[
                  Text(
                    tr(
                      'Hoy es '
                          '${Season.on(DateTime.now(), wants.hemisphere).name.toLowerCase()}.',
                      'Today it is '
                          '${Season.on(DateTime.now(), wants.hemisphere).name.toLowerCase()}.',
                    ),
                    style: _nota(t),
                  ),
                  // Y qué estación cree que es hoy, dicho en voz alta.
                  //
                  // Es la única manera de que quien lo mire sepa si esto está bien
                  // puesto sin esperar tres meses: si está en Montevideo en agosto y
                  // acá pone «otoño», el interruptor de abajo está del revés. Sale de
                  // la fecha de verdad aunque el año esté apagado o fingido, porque lo
                  // que contesta es dónde estás y no qué estás mirando.
                  _Switch(
                    theme: t,
                    title: tr(
                      'Estoy en el hemisferio sur',
                      "I'm in the southern hemisphere",
                    ),
                    subtitle: tr(
                      'Para que diciembre sea verano y julio invierno. '
                          '${wants.hemisphereChosen ? 'Lo pusiste vos' : 'Sale del idioma del teléfono'}, '
                          'y con eso hoy es '
                          '${Season.on(DateTime.now(), wants.hemisphere).name.toLowerCase()}.',
                      'So that December is summer and July is winter. '
                          '${wants.hemisphereChosen ? 'You set it' : "It follows your phone's language"}, '
                          'and with that today is '
                          '${Season.on(DateTime.now(), wants.hemisphere).name.toLowerCase()}.',
                    ),
                    on: wants.hemisphere == Hemisphere.south,
                    onChanged: (v) => wants.setHemisphere(
                      v ? Hemisphere.south : Hemisphere.north,
                    ),
                  ),
                ],
              ],
            ),
            _Section(
              theme: t,
              title: tr('LO DEMÁS', 'EVERYTHING ELSE'),
              icon: Icons.more_horiz,
              children: [
                // Encima de la vibración porque es el único de los tres que sale de la
                // app: los otros dos sólo suenan cuando ya la tenés abierta.
                _Switch(
                  theme: t,
                  title: tr(
                    'Que el pueblo te avise',
                    'Let the town remind you',
                  ),
                  subtitle: tr(
                    'Sólo cuando llevás más de lo tuyo sin poner una pieza, a tu '
                        'hora y con tus palabras. Como mucho dos por ausencia.',
                    "Only when you've gone longer than usual without placing a piece, "
                        'at your time and in your words. Two per absence at most.',
                  ),
                  on: !wants.nudgesOff,
                  onChanged: (v) async {
                    if (v && !await Notifier.instance.ask()) return;
                    await wants.setNudgesOff(!v);
                    await Notifier.instance.reschedule(
                      store.habits,
                      DateTime.now(),
                      on: v,
                    );
                  },
                ),
                _Switch(
                  theme: t,
                  title: tr('Vibración', 'Vibration'),
                  subtitle: tr(
                    'El peso de la pieza al caer.',
                    'The weight of the piece as it lands.',
                  ),
                  on: !wants.hapticsOff,
                  onChanged: (v) => wants.setHapticsOff(!v),
                ),
                _Undo(theme: t, store: store),
                // La cuenta: es lo que hace que el valle no viva sólo en este
                // teléfono. Sin nube en esta build, no está.
                if (Cloud.configured)
                  ListenableBuilder(
                    listenable: Cloud.instance,
                    builder: (context, _) => Cloud.instance.signedIn
                        ? _Row(
                            theme: t,
                            icon: Icons.cloud_done_outlined,
                            title: tr('Tu cuenta', 'Your account'),
                            subtitle: Cloud.instance.offline
                                ? tr(
                                    '${Cloud.instance.email} · Sin conexión: '
                                        'lo nuevo sube en cuanto vuelva.',
                                    '${Cloud.instance.email} · Offline: '
                                        'anything new goes up once it is back.',
                                  )
                                : tr(
                                    '${Cloud.instance.email} · Tu valle está '
                                        'guardado en la nube.',
                                    '${Cloud.instance.email} · Your valley is '
                                        'kept in the cloud.',
                                  ),
                            act: (nav) => _salirDeLaCuenta(nav, t),
                          )
                        : _Row(
                            theme: t,
                            icon: Icons.cloud_outlined,
                            title: tr(
                              'Guardar tu valle en la nube',
                              'Keep your valley in the cloud',
                            ),
                            subtitle: tr(
                              'Entrá con tu correo y tus pueblos no se pierden '
                                  'aunque cambies de teléfono.',
                              'Sign in with your email and your towns are never '
                                  'lost, even if you change phones.',
                            ),
                            act: (nav) {
                              nav.pop();
                              nav.push(
                                MaterialPageRoute<void>(
                                  builder: (page) => FirstRun(
                                    account: Cloud.instance.account,
                                    accountOnly: true,
                                    onSignedIn: () =>
                                        Cloud.instance.start(store),
                                    onCancel: () => Navigator.of(page).pop(),
                                    onDone:
                                        (
                                          _,
                                          _, {
                                          required character,
                                          why,
                                          identity,
                                        }) {},
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                // Al lado de «a futuro» a propósito: son la misma clase de cosa mirada
                // en las dos direcciones, y la de atrás es la única de las dos que
                // habla de vos. Va primero porque es la que existe de verdad — la otra
                // enseña un pueblo que todavía no es tuyo.
                if (Reel.worthIt(store.habits))
                  if (_conCronica(store).length > 1)
                    _Row(
                      theme: t,
                      icon: Icons.play_circle_outline,
                      title: tr('Ver cómo se hizo', 'Watch how it was made'),
                      subtitle: tr(
                        'El valle entero, o uno de tus pueblos desde el primer día.',
                        'The whole valley, or one of your towns from the first day.',
                      ),
                      open: () => _WhichReel(store: store, theme: t),
                    )
                  else
                    _Row(
                      theme: t,
                      icon: Icons.play_circle_outline,
                      title: tr('Ver cómo se hizo', 'Watch how it was made'),
                      subtitle: tr(
                        'Tu pueblo entero desde el primer día, en un minuto.',
                        'Your whole town from the first day, in a minute.',
                      ),
                      page: () => ReelScreen.town(
                        store: store,
                        habit: _conCronica(store).firstOrNull ?? 0,
                      ),
                    ),
              ],
            ),
            // Abajo de todo, sólo el selector: el título ya lo dice en los dos
            // idiomas para quien no entiende el que está puesto.
            _Section(
              theme: t,
              title: tr('IDIOMA · LANGUAGE', 'LANGUAGE · IDIOMA'),
              icon: Icons.translate,
              children: [
                _Pick(
                  theme: t,
                  options: [
                    for (final l in Lang.values) (l.name, l.index * 1.0),
                  ],
                  value: wants.language.index * 1.0,
                  onPick: (at) => wants.setLanguage(Lang.values[at.round()]),
                ),
              ],
            ),
            // Las dos salidas, como en la hoja del hábito: en letra y no en
            // filas, y la que no se deshace en rojo.
            _Salidas(theme: t, onReset: (nav) => _empezarDeCero(nav, t, store)),
            if (!wants.devUnlocked) _DevCode(theme: t),
          ];
    return ListView(
      padding: EdgeInsets.only(
        bottom: 24 + MediaQuery.of(context).padding.bottom,
      ),
      children: [
        for (final i in items)
          if (widget.dev && i is _Section)
            i.folded(
              open: _abierta == i.title,
              onToggle: () => setState(
                () => _abierta = _abierta == i.title ? null : i.title,
              ),
            )
          else
            i,
      ],
    );
  }
}

/// Salir de la cuenta. Pregunta antes, y dice lo que importa: que el valle se
/// queda en el teléfono, sólo que deja de subir.
void _salirDeLaCuenta(NavigatorState nav, UiTheme t) {
  showDialog<void>(
    context: nav.context,
    builder: (dialog) => AlertDialog(
      backgroundColor: t.panelStrong,
      elevation: 0,
      title: Text(tr('¿Salir de tu cuenta?', 'Sign out?'), style: t.body),
      content: Text(
        tr(
          'Tus pueblos se quedan en este teléfono, pero lo que hagas desde ahora '
              'no se guarda en la nube hasta que vuelvas a entrar.',
          'Your towns stay on this phone, but what you do from now on is not '
              'kept in the cloud until you sign in again.',
        ),
        style: t.bodySoft,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(),
          child: Text(tr('No', 'No')),
        ),
        TextButton(
          onPressed: () {
            Navigator.of(dialog).pop();
            Cloud.instance.signOut();
          },
          child: Text(tr('Salir', 'Sign out')),
        ),
      ],
    ),
  );
}

/// Borrar el valle entero y volver a la primera vez.
///
/// Pregunta antes, y dice dónde está la copia: es lo único de la app que no
/// tiene vuelta atrás. Los ajustes —el sonido, la vibración— se quedan como
/// estaban, porque son de quien usa el teléfono y no del valle.
void _empezarDeCero(NavigatorState nav, UiTheme t, Store store) {
  Sensory.instance.tick();
  showDialog<void>(
    context: nav.context,
    builder: (dialog) => AlertDialog(
      backgroundColor: t.panelStrong,
      elevation: 0,
      title: Text(
        tr(
          '¿Borrar todo y empezar de cero?',
          'Delete everything and start from scratch?',
        ),
        style: t.body,
      ),
      content: Text(
        tr(
          'Se borran todos tus pueblos, sus piezas y lo que clavaste en el '
              'tablón. No se puede deshacer.\n\n'
              'Si querés guardar una copia, sacala antes desde «Tus datos».',
          'All your towns, their pieces and what you pinned on the board are '
              "deleted. It can't be undone.\n\n"
              'If you want to keep a copy, take it first from "Your data".',
        ),
        style: t.bodySoft,
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialog).pop(),
          child: Text(tr('No', 'No')),
        ),
        TextButton(
          onPressed: () async {
            Navigator.of(dialog).pop();
            await store.wipe();
            BoardSeen.instance.forget();
            await BoardSeen.instance.flush();
            BoardSlots.instance.forget();
            await BoardSlots.instance.flush();
            // Y la libreta del consejero: un valle en blanco es también un
            // viejo que no te conoce. Sin esto, los consejos que ya habías
            // leído seguían en su lista al fundar el primer pueblo otra vez.
            AdviceBook.instance.forget();
            await AdviceBook.instance.flush();
            await Appearance.instance.forgetOnboarded();
            if (nav.mounted) nav.pop();
          },
          child: Text(
            tr('Borrar todo', 'Delete everything'),
            style: TextStyle(
              color: t.dark ? const Color(0xFFCC5B48) : const Color(0xFF9E3124),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

/// Deshacer la última pieza.
///
/// Vive aquí abajo, entre lo demás, y no al lado del botón de poner. Poner una
/// pieza es el gesto de la app y quitarla no puede estar a un dedo de él: lo
/// que se busca es que quien se equivocó pueda arreglarlo, no que quitar sea
/// tan fácil como poner.
class _Undo extends StatelessWidget {
  const _Undo({required this.theme, required this.store});

  final UiTheme theme;
  final Store store;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    final last = store.habit.pieces.isEmpty ? null : store.habit.pieces.last;
    return Opacity(
      opacity: last == null ? 0.42 : 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: last == null ? null : () => _ask(context, last),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              _Tile(theme: t, icon: Icons.undo),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Quitar la última pieza', 'Remove the last piece'),
                      style: _titulo(t),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      last == null
                          ? tr(
                              'Este pueblo todavía no tiene ninguna.',
                              "This town doesn't have any yet.",
                            )
                          : tr(
                              'La ${store.habit.total} de '
                                  '${store.habit.name}, puesta el '
                                  '${StoneCard.formatDate(last.placedAt)}.',
                              'Number ${store.habit.total} of '
                                  '${store.habit.name}, placed on '
                                  '${StoneCard.formatDate(last.placedAt)}.',
                            ),
                      style: _bajada(t),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _ask(BuildContext context, Piece last) {
    final t = theme;
    Sensory.instance.tick();
    showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: t.panelStrong,
        elevation: 0,
        title: Text(
          tr(
            '¿Quitar la pieza ${store.habit.total}?',
            'Remove piece ${store.habit.total}?',
          ),
          style: t.body,
        ),
        content: Text(
          tr(
            'Vuelve a quedar en ${store.habit.total - 1}.',
            "It's back to ${store.habit.total - 1}.",
          ),
          style: t.bodySoft,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(tr('No', 'No')),
          ),
          TextButton(
            onPressed: () {
              store.removeLastPiece();
              Navigator.of(dialog).pop();
            },
            child: Text(
              tr('Quitarla', 'Remove it'),
              style: TextStyle(
                color: t.dark
                    ? const Color(0xFFCC5B48)
                    : const Color(0xFF9E3124),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// La hoja entera: la marca flotando sobre el pueblo, y debajo el velo que
/// cuaja desde la nada, como el de la hoja del hábito.
///
/// Tuvo la superficie clara y opaca de las primeras hojas, y después un vidrio
/// con bloques redondeados: las dos se leían como la pantalla de ajustes de
/// cualquier app. Ésta no tiene canto: arriba el velo es transparente y se ve
/// el pueblo, y espesa hacia abajo hasta que la letra se lee.
class _Velo extends StatelessWidget {
  const _Velo({
    required this.theme,
    required this.height,
    required this.emblem,
    required this.title,
    required this.line,
    required this.child,
  });

  final UiTheme theme;
  final double height;
  final IconData emblem;
  final String title;
  final String line;
  final Widget child;

  static const double _marca = 46;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    final velo = SheetInk.of(t);
    return SizedBox(
      height: height,
      child: Column(
        children: [
          // A los lados de la marca no hay hoja: tocar ahí es tocar fuera.
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.of(context).maybePop(),
            child: SizedBox(
              width: double.infinity,
              child: Center(
                child: _Marca(theme: t, icon: emblem),
              ),
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, caja) {
                // El velo cuaja en los primeros treinta y pico píxeles, sean
                // cuantos sean los de la hoja: medido en proporción, en una
                // pantalla alta el título quedaba a medio fundir con el prado.
                final cuaja = (34 / math.max(caja.maxHeight, 1)).clamp(
                  0.0,
                  0.5,
                );
                return _blurred(
                  velo.bruma,
                  cuaja,
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          velo.tinte.withValues(alpha: 0),
                          velo.tinte.withValues(alpha: velo.tapa * 0.92),
                          velo.tinte.withValues(alpha: velo.tapa),
                        ],
                        stops: [0.0, cuaja, 1.0],
                      ),
                    ),
                    child: Column(
                      children: [
                        const SizedBox(height: 30),
                        Text(
                          title,
                          style: t.body.copyWith(
                            fontSize: 24,
                            height: 1.2,
                            fontWeight: FontWeight.w600,
                            color: velo.cuerpo,
                            shadows: velo.aliento,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24),
                          child: Text(
                            line,
                            textAlign: TextAlign.center,
                            style: t.bodySoft.copyWith(
                              fontSize: 12,
                              color: velo.suave,
                              shadows: velo.aliento,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Expanded(
                          child: ShaderMask(
                            // La lista se desvanece arriba al subir, en vez de
                            // cortarse en seco debajo del título.
                            shaderCallback: (r) => const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0x00FFFFFF), Color(0xFFFFFFFF)],
                              stops: [0.0, 0.04],
                            ).createShader(r),
                            blendMode: BlendMode.dstIn,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              child: child,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// La marca de la hoja, flotando con su aliento, como la del hábito.
class _Marca extends StatelessWidget {
  const _Marca({required this.theme, required this.icon});
  final UiTheme theme;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final velo = SheetInk.of(theme);
    const size = _Velo._marca;
    return Container(
      width: size * 2.4,
      height: size * 1.5,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [
            velo.tinte.withValues(alpha: 0.66),
            velo.tinte.withValues(alpha: 0.32),
            velo.tinte.withValues(alpha: 0),
          ],
          stops: const [0.26, 0.52, 1.0],
        ),
      ),
      child: Icon(
        icon,
        size: size,
        color: theme.accent,
        shadows: [
          Shadow(color: theme.accent.withValues(alpha: 0.45), blurRadius: 18),
        ],
      ),
    );
  }
}

/// Envuelve algo en un desenfoque de lo que tenga detrás, recortado y con
/// máscara para que no se vea la raya donde el pueblo pasa de nítido a
/// borroso. La receta es la de la hoja del hábito.
Widget _blurred(double sigma, double cuaja, Widget child) {
  if (sigma <= 0.5) return child;
  return ClipRect(
    child: ShaderMask(
      shaderCallback: (r) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [Color(0x00FFFFFF), Color(0xFFFFFFFF)],
        stops: [0.0, cuaja],
      ).createShader(r),
      blendMode: BlendMode.dstIn,
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: child,
      ),
    ),
  );
}

/// Un filete de pelo: la única raya que dibujan estas hojas.
Widget _hair(UiTheme t, [double? ancho]) => Container(
  width: ancho,
  height: 1,
  color: SheetInk.of(t).cuerpo.withValues(alpha: 0.14),
);

TextStyle _titulo(UiTheme t) => t.body.copyWith(
  color: SheetInk.of(t).cuerpo,
  fontSize: 15,
  height: 1.3,
  fontWeight: FontWeight.w500,
  shadows: SheetInk.of(t).aliento,
);

TextStyle _bajada(UiTheme t) => t.bodySoft.copyWith(
  color: SheetInk.of(t).suave,
  fontSize: 12.5,
  height: 1.4,
  shadows: SheetInk.of(t).aliento,
);

/// La letra de lo que explica sin ser una opción.
TextStyle _nota(UiTheme t) => t.bodySoft.copyWith(
  color: SheetInk.of(t).tenue,
  fontSize: 12,
  height: 1.45,
  fontStyle: FontStyle.italic,
  shadows: SheetInk.of(t).aliento,
);

/// Una sección: su nombre entre dos filetes con su dibujito, como la comarca
/// en la hoja del hábito, y sus filas debajo separadas por un filete.
///
/// Sin caja. Fueron bloques redondeados y se leían como la pantalla de
/// ajustes de cualquier teléfono; acá la hoja es un velo, y lo que separa una
/// cosa de otra es aire y una raya de pelo.
class _Section extends StatelessWidget {
  const _Section({
    required this.theme,
    this.title,
    this.icon,
    required this.children,
    this.open = true,
    this.onToggle,
  });

  final UiTheme theme;
  final String? title;
  final IconData? icon;
  final List<Widget> children;

  /// Con [onToggle], el rótulo se toca para abrirla o cerrarla, y las filas
  /// sólo se ven si [open].
  final bool open;
  final VoidCallback? onToggle;

  _Section folded({required bool open, required VoidCallback onToggle}) =>
      _Section(
        theme: theme,
        title: title,
        icon: icon,
        open: open,
        onToggle: onToggle,
        children: children,
      );

  @override
  Widget build(BuildContext context) {
    final t = theme;
    final velo = SheetInk.of(t);
    final filas = <Widget>[];
    for (final c in children) {
      if (filas.isNotEmpty) filas.add(_hair(t));
      // Las notas sueltas —lo que explica sin ser una opción— con aire.
      filas.add(
        c is Text
            ? Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: c,
              )
            : c,
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 26),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: _rotulo(t, velo),
            ),
          if (open) ...filas,
        ],
      ),
    );
  }

  Widget _rotulo(UiTheme t, SheetInk velo) {
    final fila = Row(
      children: [
        Expanded(child: _hair(t)),
        const SizedBox(width: 12),
        if (icon != null) ...[
          Icon(
            icon,
            size: 15,
            color: t.accent.withValues(alpha: 0.9),
            shadows: velo.aliento,
          ),
          const SizedBox(width: 8),
        ],
        Text(
          title!,
          style: t.label.copyWith(
            fontSize: 11,
            color: t.accent,
            letterSpacing: 2.4,
            shadows: velo.aliento,
          ),
        ),
        if (onToggle != null) ...[
          const SizedBox(width: 6),
          AnimatedRotation(
            turns: open ? 0.5 : 0,
            duration: const Duration(milliseconds: 180),
            child: Icon(
              Icons.expand_more_rounded,
              size: 18,
              color: t.accent,
              shadows: velo.aliento,
            ),
          ),
        ],
        const SizedBox(width: 12),
        Expanded(child: _hair(t)),
      ],
    );
    final toggle = onToggle;
    if (toggle == null) return fila;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        Sensory.instance.tick();
        toggle();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: fila,
      ),
    );
  }
}

/// El dibujito de una fila: suelto, del color del acento, con su aliento.
class _Tile extends StatelessWidget {
  const _Tile({required this.theme, required this.icon});
  final UiTheme theme;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final c = theme.accent;
    return SizedBox(
      width: 28,
      child: Icon(
        icon,
        size: 21,
        color: c.withValues(alpha: 0.92),
        shadows: SheetInk.of(theme).aliento,
      ),
    );
  }
}

/// Las salidas del pie de la hoja, como las de la hoja del hábito: en letra,
/// una al lado de la otra, y la que no se deshace en rojo.
class _Salidas extends StatelessWidget {
  const _Salidas({required this.theme, required this.onReset});

  final UiTheme theme;
  final void Function(NavigatorState nav) onReset;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    final velo = SheetInk.of(t);
    Widget boton(
      String texto,
      IconData icono,
      Color color,
      void Function(NavigatorState) hacer,
    ) => Flexible(
      child: TextButton.icon(
        onPressed: () {
          Sensory.instance.tick();
          hacer(Navigator.of(context));
        },
        style: TextButton.styleFrom(foregroundColor: color),
        icon: Icon(icono, size: 16, color: color),
        label: Text(
          texto,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.bodySoft.copyWith(
            fontSize: 12.5,
            color: color,
            shadows: velo.aliento,
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 30),
      child: Column(
        children: [
          _hair(t),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              boton(
                tr('Empezar de cero', 'Start from scratch'),
                Icons.delete_outline,
                _rojo(t),
                onReset,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Al pie de todo, chiquito: el código que abre la hoja de desarrollo en este
/// teléfono. Se pone una vez; con el bueno desaparece y aparece la fila de
/// arriba, y con uno malo se borra y ya.
class _DevCode extends StatefulWidget {
  const _DevCode({required this.theme});
  final UiTheme theme;

  @override
  State<_DevCode> createState() => _DevCodeState();
}

class _DevCodeState extends State<_DevCode> {
  final _campo = TextEditingController();

  @override
  void dispose() {
    _campo.dispose();
    super.dispose();
  }

  Future<void> _probar(String v) async {
    if (v.length < Appearance.devCode.length) return;
    if (await Appearance.instance.unlockDev(v)) {
      Sensory.instance.tick();
    } else {
      _campo.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.theme;
    final velo = SheetInk.of(t);
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Center(
        child: SizedBox(
          width: 96,
          child: TextField(
            controller: _campo,
            onChanged: _probar,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: Appearance.devCode.length,
            textAlign: TextAlign.center,
            cursorColor: t.accent,
            style: t.bodySoft.copyWith(
              fontSize: 13,
              letterSpacing: 4,
              color: velo.suave,
            ),
            decoration: InputDecoration(
              isDense: true,
              counterText: '',
              hintText: tr('código', 'code'),
              hintStyle: t.bodySoft.copyWith(fontSize: 11.5, color: velo.tenue),
              border: InputBorder.none,
            ),
          ),
        ),
      ),
    );
  }
}

/// El rojo de lo que no se deshace, legible sobre el vidrio.
Color _rojo(UiTheme t) => const Color(0xFFE0705C);

class _Switch extends StatelessWidget {
  const _Switch({
    required this.theme,
    required this.title,
    required this.subtitle,
    required this.on,
    required this.onChanged,
    this.enabled = true,
  });

  final UiTheme theme;
  final String title;
  final String subtitle;
  final bool on;
  final bool enabled;
  final void Function(bool v) onChanged;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    final velo = SheetInk.of(t);
    return Opacity(
      opacity: enabled ? 1 : 0.42,
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        visualDensity: const VisualDensity(vertical: 1),
        value: on,
        activeThumbColor: const Color(0xFFFFF8EC),
        activeTrackColor: t.accent,
        inactiveThumbColor: velo.cuerpo.withValues(alpha: 0.80),
        inactiveTrackColor: velo.cuerpo.withValues(alpha: 0.14),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        title: Text(title, style: _titulo(t)),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text(subtitle, style: _bajada(t)),
        ),
        onChanged: enabled
            ? (v) {
                Sensory.instance.tick();
                onChanged(v);
              }
            : null,
      ),
    );
  }
}

/// Unas cuantas opciones en fila, para elegir una de un toque: palabras, y
/// debajo de la elegida una raya del color del acento.
class _Pick extends StatelessWidget {
  const _Pick({
    required this.theme,
    required this.options,
    required this.value,
    required this.onPick,
  });

  final UiTheme theme;
  final List<(String, double)> options;
  final double value;
  final void Function(double) onPick;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    final velo = SheetInk.of(t);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          for (final (name, at) in options)
            Expanded(
              child: GestureDetector(
                onTap: () {
                  Sensory.instance.tick();
                  onPick(at);
                },
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      Text(
                        name,
                        style: t.body.copyWith(
                          fontSize: 14,
                          color: (value - at).abs() < 0.01
                              ? velo.cuerpo
                              : velo.tenue,
                          fontWeight: (value - at).abs() < 0.01
                              ? FontWeight.w600
                              : FontWeight.w400,
                          shadows: velo.aliento,
                        ),
                      ),
                      const SizedBox(height: 6),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        width: (value - at).abs() < 0.01 ? 26 : 0,
                        height: 2,
                        decoration: BoxDecoration(
                          color: t.accent,
                          borderRadius: BorderRadius.circular(1),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Slider extends StatelessWidget {
  const _Slider({
    required this.theme,
    required this.title,
    required this.value,
    required this.onChanged,
    this.onSettled,
  });

  final UiTheme theme;
  final String title;
  final double value;
  final void Function(double v) onChanged;

  /// Something to hear once the finger comes off, so a volume can be judged
  /// rather than guessed.
  final VoidCallback? onSettled;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    final velo = SheetInk.of(t);
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: _titulo(t))),
              Text(
                '${(value * 100).round()}%',
                style: _bajada(
                  t,
                ).copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: t.accent,
              inactiveTrackColor: velo.cuerpo.withValues(alpha: 0.14),
              thumbColor: const Color(0xFFFFF8EC),
              overlayColor: t.accent.withValues(alpha: 0.14),
              trackHeight: 4,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: Slider(
              value: value,
              onChanged: onChanged,
              onChangeEnd: (_) => onSettled?.call(),
            ),
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.theme,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.open,
    this.page,
    this.act,
  });

  final UiTheme theme;
  final IconData icon;
  final String title;
  final String subtitle;

  /// A sheet that rises over this one.
  final Widget Function()? open;

  /// A whole screen that replaces it.
  final Widget Function()? page;

  /// O nada de eso: algo que pasa y ya, sin salir de aquí.
  final void Function(NavigatorState nav)? act;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    final velo = SheetInk.of(t);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        Sensory.instance.tick();
        final nav = Navigator.of(context);
        final hacer = act;
        if (hacer != null) {
          hacer(nav);
          return;
        }
        nav.pop();
        if (page != null) {
          nav.push(MaterialPageRoute<void>(builder: (_) => page!()));
          return;
        }
        showModalBottomSheet<void>(
          context: nav.context,
          backgroundColor: Colors.transparent,
          barrierColor: sheetScrim(t.dark),
          isScrollControlled: true,
          builder: (_) => open!(),
        );
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            _Tile(theme: t, icon: icon),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: _titulo(t)),
                  const SizedBox(height: 2),
                  Text(subtitle, style: _bajada(t)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(Icons.chevron_right, size: 20, color: velo.tenue),
          ],
        ),
      ),
    );
  }
}

/// Cuál de las dos maneras de mirar atrás.
///
/// **Son dos cosas distintas, no dos tamaños de la misma.** El valle entero se
/// mira saltando: hay piezas cayendo en tres pueblos a la vez y lo que cuenta
/// es cuándo apareció cada uno y cómo se repartieron los meses. Un pueblo se
/// mira girando alrededor de su plaza, que es lo que se puede hacer cuando no
/// hay nada a lo que saltar, y ahí lo que cuenta es cómo creció ése.
///
/// Sólo sale cuando hay más de un pueblo con historia. Con uno solo no hay
/// nada que elegir, y una pregunta con una sola respuesta es un paso de más.
class _WhichReel extends StatelessWidget {
  const _WhichReel({required this.store, required this.theme});

  final Store store;
  final UiTheme theme;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    final cuales = _conCronica(store);
    return _Velo(
      theme: t,
      height: math.min(
        MediaQuery.of(context).size.height * 0.7,
        300.0 + cuales.length * 76,
      ),
      emblem: Icons.play_circle_outline,
      title: tr('Ver cómo se hizo', 'Watch how it was made'),
      line: tr(
        'El valle entero, o uno de tus pueblos',
        'The whole valley, or one of your towns',
      ),
      child: ListView(
        padding: EdgeInsets.only(
          bottom: 24 + MediaQuery.of(context).padding.bottom,
        ),
        children: [
          _Section(
            theme: t,
            children: [
              _Row(
                theme: t,
                icon: Icons.grass,
                title: tr('El valle entero', 'The whole valley'),
                subtitle: tr(
                  'Salta de pieza en pieza y de pueblo en pueblo, en el orden '
                      'en que pasaron.',
                  'It jumps from piece to piece and town to town, in the order '
                      'they happened.',
                ),
                page: () => ReelScreen(store: store),
              ),
              for (final i in cuales)
                _Row(
                  theme: t,
                  icon: Icons.location_city,
                  title: store.habits[i].name,
                  subtitle: tr(
                    'Sólo este pueblo, con la cámara dando la vuelta a su plaza.',
                    'Just this town, with the camera circling its square.',
                  ),
                  page: () => ReelScreen.town(store: store, habit: i),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Lo que hizo el defensor de rendimiento (ver [PerfGuard]): qué apagó, en
/// el orden en que lo apagó, y qué sigue encendido. Y un botón para volver
/// a encender todo.
class _Defensor extends StatelessWidget {
  const _Defensor({required this.theme});
  final UiTheme theme;

  @override
  Widget build(BuildContext context) {
    final t = theme;
    final velo = SheetInk.of(t);
    return ListenableBuilder(
      listenable: PerfGuard.instance,
      builder: (context, _) {
        final g = PerfGuard.instance;
        final apagadas = [
          for (final id in g.apagadas)
            PerfGuard.steps.firstWhere((s) => s.id == id),
        ];
        final siguen = [
          for (final s in PerfGuard.steps)
            if (!g.off(s.id)) s,
        ];
        Widget fila(PerfStep s, bool apagada, [int? orden]) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 2, right: 10),
                child: Icon(
                  apagada
                      ? Icons.remove_circle_outline
                      : Icons.check_circle_outline,
                  size: 17,
                  color: apagada ? _rojo(t) : t.accent,
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      orden == null ? s.nombre : '$orden. ${s.nombre}',
                      style: _titulo(t).copyWith(fontSize: 14),
                    ),
                    Text(s.queHace, style: _nota(t)),
                  ],
                ),
              ),
            ],
          ),
        );
        Widget rotulo(String texto) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 2),
          child: Text(
            texto,
            style: t.bodySoft.copyWith(
              fontSize: 11.5,
              letterSpacing: 1.6,
              fontWeight: FontWeight.w700,
              color: t.accent,
              shadows: velo.aliento,
            ),
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Switch(
              theme: t,
              title: 'Encendido',
              subtitle:
                  'Apagado de fábrica. Al apagarlo vuelve a encender todo lo '
                  'que hubiera apagado.',
              on: g.enabled,
              onChanged: g.setEnabled,
            ),
            Text(
              'Si la app va lenta, apaga cosas de a una, de la más cara a la '
              'más barata, empezando por lo que pesa en la pantalla donde '
              'estás. Cuando ya va bien deja de apagar, y lo apagado queda '
              'apagado también al volver a abrir la app.'
              '${g.ultimaMedida > 0 ? ' Última medida: ${g.ultimaMedida.toStringAsFixed(1)} ms por cuadro.' : ''}',
              style: _nota(t),
            ),
            rotulo('APAGADAS POR EL DEFENSOR'),
            if (apagadas.isEmpty)
              Text('Ninguna: hasta ahora todo anda bien.', style: _nota(t))
            else
              for (var i = 0; i < apagadas.length; i++)
                fila(apagadas[i], true, i + 1),
            rotulo('SIGUEN ENCENDIDAS'),
            if (siguen.isEmpty)
              Text('Ninguna.', style: _nota(t))
            else
              for (final s in siguen) fila(s, false),
            if (apagadas.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () {
                    Sensory.instance.tick();
                    g.reset();
                  },
                  style: TextButton.styleFrom(foregroundColor: t.accent),
                  icon: Icon(Icons.refresh, size: 16, color: t.accent),
                  label: Text(
                    'Volver a encender todo',
                    style: t.bodySoft.copyWith(
                      fontSize: 12.5,
                      color: t.accent,
                      shadows: velo.aliento,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
