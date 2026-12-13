/// Панель аудио админки: предложения точки и прослушивание каждого файла
/// озвучки отдельно — админ читает текст и слушает его на той же странице.
///
/// Пары «предложение ↔ файл» ищутся в два прохода: сначала по номеру
/// (`004.mp3` ↔ предложение №4), затем по краевым словам манифеста —
/// вставка текста сдвигает номера, но не меняет содержимое файлов.
///
/// Строка без своего файла показывает «Нет озвучки» и молчит; файл, чьи
/// слова подтверждённо не совпадают с текстом, показывает расхождение.
/// Без манифеста строки не глушатся массово: пометка «соответствие не
/// проверено» не блокирует прослушивание.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:just_audio/just_audio.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme.dart';
import '../../../../l10n/app_localizations.dart';
import '../admin_ru_locale.dart';
import '../../../audio/services/audio_gateway.dart';
import '../../services/sentence_numbering.dart';
import '../../../../core/utils/logger.dart';

/// Шлюз плеера панели аудио: по умолчанию just_audio, в widget-тестах
/// подменяется фейком (платформенные каналы там недоступны).
AudioGateway Function() adminAudioGatewayFactory = JustAudioGateway.new;

/// Загрузчик манифеста предложений по пути к файлу озвучки (`…/001.mp3`)
/// → словарь «имя файла → метаданные». По умолчанию читает манифест из
/// бандла приложения; тесты подменяют своим загрузчиком.
Future<Map<String, SentenceAudioMeta>> Function(String audioDir)
adminSentenceManifestLoader = loadSentenceManifest;

/// Канал сверки «текст ↔ аудио» через тот же источник, что и текст
/// точки в редакторе (ветка правок → main): сырой manifest.json по
/// пути ассета или null.

/// Редактор админки передаёт свой канал в [AdminAudioPanel]; панель
/// разбирает ответ сама, а при мусоре или ошибке падает на бандл.
typedef AdminSentenceManifestSource =
    Future<String?> Function(String manifestPath);

class AdminAudioPanel extends StatefulWidget {
  const AdminAudioPanel({
    super.key,
    required this.sentences,
    required this.paths,
    this.gatewayFactory,
    this.onError,
    this.manifestSource,
  });

  /// Предложения текста по порядку — номера как в поле редактора.
  final List<SentenceRef> sentences;

  /// Пути файлов озвучки по номерам (`…/001.mp3`, `…/002.mp3`, …).
  final List<String> paths;

  /// Свой шлюз плеера (тесты): по умолчанию just_audio.
  final AudioGateway Function()? gatewayFactory;

  /// Сообщение об ошибке прослушивания (показывает вызывающая страница).
  final void Function(String message)? onError;

  /// Канал сверки через источник правок контента (см.
  /// [AdminSentenceManifestSource]); null — только бандл приложения.
  final AdminSentenceManifestSource? manifestSource;

  @override
  State<AdminAudioPanel> createState() => _AdminAudioPanelState();
}

class _AdminAudioPanelState extends State<AdminAudioPanel> {
  late final AudioGateway _gateway;

  StreamSubscription<PlayerState>? _stateSub;

  /// Номер играющего предложения (null — ничего не играет).
  int? _playing;

  /// Метаданные файлов по каталогу предложений:
  /// `…/poi-01` → `001.mp3` → первое/последнее слово.
  ///
  /// Пустая карта на время загрузки — строка ведёт себя как без
  /// манифеста (прежнее поведение), пока данные не пришли.
  final Map<String, Map<String, SentenceAudioMeta>> _manifests =
      <String, Map<String, SentenceAudioMeta>>{};

  @override
  void initState() {
    super.initState();

    _gateway = (widget.gatewayFactory ?? adminAudioGatewayFactory)();

    // Подписка снимается в dispose — иначе поток плеера переживёт
    // закрытую панель и setState уйдёт в мёртвый State.
    _stateSub = _gateway.playerStateStream.listen(_onPlayerState);

    _loadManifests();
  }

  @override
  void didUpdateWidget(covariant AdminAudioPanel oldWidget) {
    super.didUpdateWidget(oldWidget);

    // Правка текста или смена точки: манифесты могли поменяться.
    _loadManifests();

    // Игравшая строка могла перестать соответствовать своему файлу —
    // молча гасим воспроизведение, чужую озвучку не доводим до ушей.
    _stopIfStale();
  }

  @override
  void dispose() {
    _stateSub?.cancel();

    unawaited(_gateway.dispose());

    super.dispose();
  }

  /// Файл доигран — снимаем подсветку играющей строки.
  void _onPlayerState(PlayerState state) {
    if (state.processingState != ProcessingState.completed) {
      return;
    }

    if (_playing == null || !mounted) {
      return;
    }

    setState(() {
      _playing = null;
    });
  }

  /// Грузим манифесты каталогов файлов панели (по одному на каталог).
  void _loadManifests() {
    for (var path in widget.paths.toSet()) {
      if (!path.endsWith('.mp3')) continue;

      final dir = path.substring(0, path.lastIndexOf('/'));

      if (_manifests.containsKey(dir)) continue;

      // Резервируем каталог пустой картой: повторный прогон правок не
      // будет грузить манифест заново.
      _manifests[dir] = const {};

      unawaited(_fetchManifest(dir));
    }
  }

  Future<void> _fetchManifest(String audioDir) async {
    try {
      final meta = await _loadDir(audioDir);

      if (!mounted) return;

      setState(() {
        _manifests[audioDir] = meta;
      });

      // Манифест припоздал на играющую строку — сверяем ещё раз.
      _stopIfStale();
    } catch (error) {
      // Битый или недоступный манифест: соответствие слов не подтверждено
      // (состояние «не проверено»), см. audioRowKind.
      AppLogger.warning('[AdminAudio] манифест $audioDir не загружен: $error');
    }
  }

  /// Манифест каталога: сперва канал правок контента (если передан),
  /// затем бандл приложения. Мусор в ответе (HTML-фолбэк прокси)
  /// разбором отвергается и сверкой не считается.
  Future<Map<String, SentenceAudioMeta>> _loadDir(String audioDir) async {
    final source = widget.manifestSource;

    if (source != null) {
      try {
        final raw = await source('$audioDir/manifest.json');

        if (raw != null) return parseSentencesManifest(raw);
      } catch (error) {
        // Канал правок молчит или отдал мусор — пробуем бандл.
        AppLogger.warning('[AdminAudio] канал правок не отдал манифест: $error');
      }
    }

    return adminSentenceManifestLoader(audioDir);
  }

  /// Метаданные файлов панели: полный путь → слова из манифеста.
  Map<String, SentenceAudioMeta> get _metaByPath {
    final out = <String, SentenceAudioMeta>{};

    for (final path in widget.paths) {
      final slash = path.lastIndexOf('/');

      if (slash < 0) continue;

      final dir = path.substring(0, slash);
      final name = path.substring(slash + 1);
      final meta = _manifests[dir]?[name];

      if (meta != null) out[path] = meta;
    }

    return out;
  }

  /// Состояние строки панели по текущим данным.
  AudioRowKind _kindFor(AudioPanelRow row) {
    return audioRowKind(
      sentenceText: row.text,
      audioPath: row.path,
      meta: row.path == null ? null : _metaByPath[row.path],
    );
  }

  /// Строка панели по номеру предложения (null — такого номера нет).
  AudioPanelRow? _rowByNumber(int number) {
    for (final row in _rows) {
      if (row.number == number) return row;
    }

    return null;
  }

  /// Игравшая строка перестала быть прослушиваемой — гасим звук.
  void _stopIfStale() {
    final playing = _playing;

    if (playing == null) return;

    final row = _rowByNumber(playing);

    if (row != null && audiosPlayable(_kindFor(row))) return;

    unawaited(_gateway.stop());

    setState(() {
      _playing = null;
    });
  }

  /// Слушать / поставить на паузу предложение с номером [number].
  Future<void> _toggle(int number) async {
    final row = _rowByNumber(number);

    // Заглушка или непроверенное соответствие: тап harmless — звук не
    // запускаем вовсе, чужую озвучку не подставляем.
    if (row?.path == null || !audiosPlayable(_kindFor(row!))) {
      return;
    }

    if (_playing == number) {
      await _gateway.pause();

      if (!mounted) {
        return;
      }

      setState(() {
        _playing = null;
      });

      return;
    }

    try {
      // Прежний файл гасим явно: без stop() just_audio на web
      // продолжает звучать предыдущим источником.
      await _gateway.stop();

      await _gateway.setAsset(row.path!);

      await _gateway.play();

      if (!mounted) {
        return;
      }

      setState(() {
        _playing = number;
      });
    } catch (e) {
      if (!mounted) {
        return;
      }

      setState(() {
        _playing = null;
      });

      widget.onError?.call(
        adminUiL10n().adminAudioError(numberLabel(number)),
      );
    }
  }

  /// Строка панели: номер, текст предложения и файл (если есть).
  ///
  /// Число строк — максимум из текста и аудио: если после правки
  /// предложений стало меньше, чем файлов, «лишние» файлы остаются
  /// видны (и наоборот) — расхождение админ должен видеть.
  List<AudioPanelRow> get _rows => buildAudiosRows(
    widget.sentences,
    widget.paths,
    metaByPath: _metaByPath,
  );

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    final hasAudio = widget.paths.isNotEmpty;

    return Container(
      key: const Key('admin-audio-panel'),
      decoration: BoxDecoration(
        color: palette.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.tile),
        border: Border.all(color: palette.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: Text(
              hasAudio
                  ? adminUiL10n().adminAudioHeaderCount(
                      widget.paths.length,
                      adminUiL10n().adminAudioFiles(widget.paths.length),
                    )
                  : adminUiL10n().adminAudioHeader,
              style: AppText.eyebrowMuted.copyWith(
                color: palette.onSurfaceMuted,
              ),
            ),
          ),
          Expanded(
            child: hasAudio ? _buildList(palette) : _buildEmpty(palette),
          ),
        ],
      ),
    );
  }

  Widget _buildEmpty(AppPalette palette) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      child: Text(
        adminUiL10n().adminAudioEmpty,
        style: AppText.caption.copyWith(color: palette.onSurfaceMuted),
      ),
    );
  }

  Widget _buildList(AppPalette palette) {
    final rows = _rows;

    return ListView.builder(
      padding: const EdgeInsets.only(bottom: 8),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final row = rows[i];

        final playing = _playing == row.number;

        final kind = _kindFor(row);

        final playable = audiosPlayable(kind);

        // Пометка строки: заглушка либо «соответствие не проверено» —
        // молчаливая ошибка невозможна. Подпись — в локали админки,
        // ключ резолвится в ARB (V4 audit-code2: без хардкода строк).
        final label = _stubLabelLocalized(kind, adminUiL10n());

        return InkWell(
          key: ValueKey('admin-audio-row-${row.number}'),
          onTap: playable ? () => _toggle(row.number) : null,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              // Играющая строка подсвечена общей ролью выбора.
              color: playing ? palette.info.withValues(alpha: 0.15) : null,
              border: Border(top: BorderSide(color: palette.outlineVariant)),
            ),
            child: Row(
              children: [
                _AudioNumberBadge(number: row.number),
                const SizedBox(width: AppSpace.xs),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        row.text.isEmpty
                            ? adminUiL10n().adminAudioRowDeleted
                            : row.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.caption.copyWith(
                          color: palette.onSurface,
                        ),
                      ),
                      // Заглушка или пометка «не проверено».
                      if (label.isNotEmpty)
                        Padding(
                          key: ValueKey('admin-audio-stub-${row.number}'),
                          padding: const EdgeInsets.only(top: 2),
                          child: Row(
                            children: [
                              Icon(
                                LucideIcons.volumeX,
                                size: 14,
                                color: palette.onSurfaceMuted,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: AppText.caption.copyWith(
                                    color: palette.onSurfaceMuted,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                _AudioPlayButton(
                  number: row.number,
                  playing: playing,
                  hasFile: playable,
                  stubLabelText: label.isEmpty ? null : label,
                  onTap: playable ? () => _toggle(row.number) : null,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Бейдж номера файла озвучки (001.mp3) — тот же вид, что в панели
/// выделенных слов, чтобы номера читались одинаково.
class _AudioNumberBadge extends StatelessWidget {
  const _AudioNumberBadge({required this.number});

  final int number;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: palette.sandLight,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        numberLabel(number),
        style: AppText.eyebrowMuted.copyWith(color: palette.onSurfaceMuted),
      ),
    );
  }
}

/// Кнопка прослушивания предложения: тап-цель 44, состояние «пауза»
/// на играющей строке, неактивная — если файла под номером нет или он
/// не про это предложение (заглушка).
class _AudioPlayButton extends StatelessWidget {
  const _AudioPlayButton({
    required this.number,
    required this.playing,
    required this.hasFile,
    required this.onTap,
    this.stubLabelText,
  });

  final int number;

  final bool playing;

  final bool hasFile;

  final VoidCallback? onTap;

  /// Подпись заглушки — уходит в tooltip неактивной кнопки.
  final String? stubLabelText;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);

    final stub = !hasFile && !playing;

    return IconButton(
      key: ValueKey('admin-audio-play-$number'),
      tooltip: playing
          ? adminUiL10n().adminAudioPause
          : (stub
                ? adminUiL10n().adminAudioStubRow(
                    stubLabelText ?? adminUiL10n().adminAudioStubNone,
                    numberLabel(number),
                  )
                : adminUiL10n().adminAudioListen(numberLabel(number))),
      onPressed: onTap,
      icon: Icon(
        playing
            ? LucideIcons.pause
            : (hasFile ? LucideIcons.play : LucideIcons.fileX2),
        size: 18,
        color: hasFile
            ? (playing ? palette.accent : palette.onSurface)
            : palette.onSurfaceMuted,
      ),
    );
  }
}

/// Строка панели аудио: номер предложения, его текст и путь к файлу.
class AudioPanelRow {
  const AudioPanelRow({required this.number, required this.text, this.path});

  final int number;

  final String text;

  /// null — файла озвучки под этот номер нет.
  final String? path;
}

/// Номер файла озвучки из имени (`004.mp3` → 4); null — имя не по
/// соглашению (`intro.mp3`, `manifest.json`) и сопоставить такой файл с
/// предложением нельзя.
int? audioFileNameNumber(String path) {
  final match = RegExp(r'(\d+)\.mp3$').firstMatch(path);

  if (match == null) return null;

  final number = int.tryParse(match.group(1)!);

  // Номер предложения начинается с единицы: «00.mp30» и «0.mp30»
  // соглашению не соответствуют.
  if (number == null || number < 1) return null;

  return number;
}

/// Пары «предложение ↔ файл озвучки»: номер, затем слова манифеста.
///
/// Позиция в списке не используется. Отклонённый по словам файл остаётся
/// кандидатом на спасение другого предложения; если спасти некого, он
/// остаётся в своей строке как проверенное расхождение. Без манифеста
/// работает чисто нумерное сопоставление без массовых заглушек.
List<AudioPanelRow> buildAudiosRows(
  List<SentenceRef> sentences,
  List<String> paths, {
  Map<String, SentenceAudioMeta> metaByPath = const {},
}) {
  final free = <String>[...paths];
  final assigned = <int, String>{};
  final rejected = <int, String>{};

  bool matches(String text, SentenceAudioMeta meta) =>
      audioSentenceMatchesMeta(text, meta);

  // Проход A: файл с тем же номером, если слова не опровергают пару.
  for (var i = 0; i < sentences.length; i++) {
    final number = i + 1;
    final index = free.indexWhere((p) => audioFileNameNumber(p) == number);

    if (index < 0) continue;

    final path = free[index];
    final meta = metaByPath[path];

    if (meta == null || matches(sentences[i].text, meta)) {
      assigned[number] = path;
      free.removeAt(index);
    } else {
      rejected[number] = path;
    }
  }

  // Проход B: сдвинутые предложения спасаем по краевым словам.
  for (var i = 0; i < sentences.length; i++) {
    final number = i + 1;

    if (assigned.containsKey(number)) continue;

    final words = sentenceEdgeWords(sentences[i].text);

    if (words.$1 == null && words.$2 == null) continue;

    for (var j = 0; j < free.length; j++) {
      final meta = metaByPath[free[j]];

      if (meta == null) continue;

      final first = comparableAudioWord(meta.firstWord);
      final last = comparableAudioWord(meta.lastWord);
      final known = (words.$1 != null && first.isNotEmpty) ||
          (words.$2 != null && last.isNotEmpty);

      if (!known || !matches(sentences[i].text, meta)) continue;

      assigned[number] = free[j];
      free.removeAt(j);

      break;
    }
  }

  // Отклонённый файл возвращаем в свою строку: это проверенная разница.
  for (final entry in rejected.entries) {
    if (!free.contains(entry.value)) continue;

    assigned[entry.key] = entry.value;
    free.remove(entry.value);
  }

  // Неразобранные файлы остаются отдельными строками, как и раньше.
  final usedNumbers = assigned.keys.toSet();
  final extraPaths = free;
  final extraNumbers = <int>[];
  var nextExtra = sentences.length + 1;

  for (final path in extraPaths) {
    final own = audioFileNameNumber(path);
    var number = nextExtra;

    if (own != null && own > sentences.length && !usedNumbers.contains(own)) {
      number = own;
    } else {
      while (usedNumbers.contains(nextExtra)) {
        nextExtra++;
      }

      number = nextExtra;
      nextExtra++;
    }

    usedNumbers.add(number);
    extraNumbers.add(number);
  }

  return <AudioPanelRow>[
    for (var ordinal = 1; ordinal <= sentences.length; ordinal++)
      AudioPanelRow(
        number: ordinal,
        text: sentences[ordinal - 1].text,
        path: assigned[ordinal],
      ),
    for (var i = 0; i < extraPaths.length; i++)
      AudioPanelRow(
        number: extraNumbers[i],
        text: '',
        path: extraPaths[i],
      ),
  ];
}
/// Метаданные одного файла озвучки из манифеста предложений
/// (`manifest.json` рядом с `NNN.mp3`): первое и последнее слово
/// произнесённого предложения.
class SentenceAudioMeta {
  const SentenceAudioMeta({required this.firstWord, required this.lastWord});

  final String firstWord;

  final String lastWord;
}

/// Разбор манифеста предложений (`manifest.json` рядом с `NNN.mp3`).
///
/// Бросает [FormatException] на мусоре — HTML-фолбэк прокси или битый
/// JSON сверкой считаться не должны.
Map<String, SentenceAudioMeta> parseSentencesManifest(String raw) {
  final data = jsonDecode(raw);

  if (data is! Map) {
    throw const FormatException('манифест предложений — не объект');
  }

  final sentences = data['sentences'];

  if (sentences is! List) {
    throw const FormatException('в манифесте предложений нет списка sentences');
  }

  return <String, SentenceAudioMeta>{
    for (var entry in sentences)
      if (entry is Map && entry['file'] is String)
        entry['file'] as String: SentenceAudioMeta(
          firstWord: '${entry['first_word'] ?? ''}',
          lastWord: '${entry['last_word'] ?? ''}',
        ),
  };
}

/// Манифест предложений из бандла: каталог файлов озвучки →
/// «имя файла → метаданные».
///
/// В приложении ключи ассетов с префиксом `assets/`, в тестах — без
/// него, поэтому пробуем оба варианта.
Future<Map<String, SentenceAudioMeta>> loadSentenceManifest(
  String audioDir,
) async {
  final manifestPath = '$audioDir/manifest.json';

  for (var candidate in <String>[
    manifestPath,
    manifestPath.startsWith('assets/')
        ? manifestPath.substring('assets/'.length)
        : manifestPath,
  ]) {
    try {
      return parseSentencesManifest(await rootBundle.loadString(candidate));
    } catch (error) {
      // Нет манифеста в бандле — сверка по словам невозможна.
      AppLogger.warning('[AdminAudio] манифест $candidate не найден: $error');
    }
  }

  return const {};
}

/// Слово манифеста для сверки по правилу конвейера озвучки
/// (voicy norm_words): регистр, пунктуация и знак ударения не важны,
/// ё→е — как у слов предложения.
String normalizeAudioWord(String value) => value
    .toLowerCase()
    .replaceAll('\u0308', '')
    .replaceAll('\u0301', '')
    .replaceAll('ё', 'е')
    .replaceAll(RegExp(r'[^0-9a-zа-яе]'), '');

/// Значимое слово манифеста для сравнения со словами предложения.
///
/// Конвейер озвучки отбрасывает слова короче трёх букв (`len(word) > 2`),
/// поэтому короткое значение в манифесте («на», «в», «хи») не может
/// совпасть ни с одним словом предложения и несёт нуль информации:
/// сравнение с ним давало ложное «Озвучка не соответствует тексту».
String comparableAudioWord(String value) {
  final normalized = normalizeAudioWord(value);

  return normalized.length > 2 ? normalized : '';
}

/// Слова предложения по правилу конвейера озвучки (voicy norm_words):
/// NFC, нижний регистр, ё→е, знак ударения снимается ДО токенизации,
/// только слова длиной > 2.
List<String> audioSentenceWords(String text) {
  // NFC и знак ударения заранее: «тесселла́тум» с оставшимся U+0301
  // режется на «тесселла» + «тум», и крайние слова перестают совпадать
  // с манифестом, собранным по чистому тексту.
  final normalized = text
      .replaceAll('е\u0308', 'ё')
      .replaceAll('Е\u0308', 'Ё')
      .replaceAll('\u0301', '')
      .toLowerCase()
      .replaceAll('ё', 'е');
  // [^\w\s] из voicy: буквы, цифры, _ и пробелы оставляем.
  final cleaned = normalized.replaceAll(
    RegExp(r'[^\p{L}\p{N}_\s]', unicode: true),
    ' ',
  );

  return <String>[
    for (final word in cleaned.split(RegExp(r'\s+')))
      if (word.length > 2) word,
  ];
}

/// Первое и последнее слово предложения по словам конвейера (null — нет слов).
(String?, String?) sentenceEdgeWords(String text) {
  final words = audioSentenceWords(text);

  if (words.isEmpty) return (null, null);

  return (words.first, words.last);
}

/// Расстояние Левенштейна: разница длин больше 2 — заведомо далеко (как lev).
int audioEditDistance(String a, String b) {
  if ((a.length - b.length).abs() > 2) return 99;

  final row = List<int>.generate(b.length + 1, (i) => i);

  for (var i = 1; i <= a.length; i++) {
    var diagonal = row[0];
    row[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final above = row[j];
      row[j] = math.min(
        math.min(row[j] + 1, row[j - 1] + 1),
        diagonal + (a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1),
      );
      diagonal = above;
    }
  }

  return row[b.length];
}

/// Слова совпадают по правилу конвейера (_fuzzy_hit): порог растёт с длиной
/// слова предложения (lev <= 1 + len(sentenceWord) ~/ 3).
bool audioWordsClose(String sentenceWord, String manifestWord) {
  if (sentenceWord.isEmpty || manifestWord.isEmpty) return false;

  if (sentenceWord == manifestWord) return true;

  return audioEditDistance(sentenceWord, manifestWord) <=
      1 + sentenceWord.length ~/ 3;
}

/// Сверка краевых слов предложения с манифестом — единая для обоих проходов
/// сопоставления и для поиска расхождений в панели.
bool audioSentenceMatchesMeta(String text, SentenceAudioMeta meta) {
  final words = sentenceEdgeWords(text);
  // Короткие значения манифеста («на», «в») сравнивать нечем: слова
  // предложения всегда длиннее двух букв (voicy norm_words).
  final first = comparableAudioWord(meta.firstWord);
  final last = comparableAudioWord(meta.lastWord);

  if (words.$1 != null &&
      first.isNotEmpty &&
      !audioWordsClose(words.$1!, first)) {
    return false;
  }

  if (words.$2 != null &&
      last.isNotEmpty &&
      !audioWordsClose(words.$2!, last)) {
    return false;
  }

  return true;
}

/// Состояние строки панели аудио.
enum AudioRowKind {
  /// Файл есть и соответствует предложению — можно слушать.
  playable,

  /// Соответствие не подтверждено (манифеста нет), но структура
  /// нумерации чистая — слушать можно, строка помечена «соответствие
  /// не проверено».
  unverified,

  /// Файла под номером нет — заглушка «Нет озвучки».
  noFile,

  /// Файл есть, но после правок текста речь не об этом предложении.
  stale,

  /// Сверка слов невозможна И нумерация файлов структурно расходится
  /// с текстом — молча играть нельзя, строка показывает почему.
  unverifiable,
}

/// Строку можно прослушивать? Заглушки и непроверенное расхождение — нет.
bool audiosPlayable(AudioRowKind kind) =>
    kind == AudioRowKind.playable || kind == AudioRowKind.unverified;

/// Структурная классификация нумерации файлов: диагностика, а не причина
/// глушить строки — массовые заглушки по счётчику убраны из панели.
enum AudioNumberOfIssues {
  none,
  duplicates,
  gaps,
  notFromOne,
  countMismatch,
}

AudioNumberOfIssues audioNumberOfIssues({
  required int sentenceCount,
  required List<int> fileNumbers,
}) {
  if (fileNumbers.isEmpty) return AudioNumberOfIssues.none;

  final positive = fileNumbers.where((n) => n > 0).toList();

  if (positive.length != fileNumbers.length) {
    return AudioNumberOfIssues.notFromOne;
  }

  final unique = positive.toSet();

  if (unique.length != positive.length) return AudioNumberOfIssues.duplicates;

  final sorted = unique.toList()..sort();

  if (sorted.first != 1) return AudioNumberOfIssues.notFromOne;

  for (var i = 0; i < sorted.length; i++) {
    if (sorted[i] != i + 1) return AudioNumberOfIssues.gaps;
  }

  if (sorted.last != sentenceCount) return AudioNumberOfIssues.countMismatch;

  return AudioNumberOfIssues.none;
}

/// Что делать со строкой панели после правок текста.
///
/// Сверка по словам манифеста решает всё. Манифеста нет — строка
/// прослушивается с пометкой «не проверено»: массовые заглушки по счётчику
/// убраны. Аргумент [numbering] оставлен для совместимости вызовов и на
/// состояние строки не влияет.
AudioRowKind audioRowKind({
  required String sentenceText,
  required String? audioPath,
  required SentenceAudioMeta? meta,
  AudioNumberOfIssues numbering = AudioNumberOfIssues.none,
}) {
  if (audioPath == null) return AudioRowKind.noFile;

  // Файл осиротел после удаления предложения — заглушка без манифеста.
  if (sentenceText.trim().isEmpty) return AudioRowKind.stale;

  final words = sentenceEdgeWords(sentenceText);

  if (meta != null) {
    if (words.$1 == null && words.$2 == null) return AudioRowKind.stale;

    return audioSentenceMatchesMeta(sentenceText, meta)
        ? AudioRowKind.playable
        : AudioRowKind.stale;
  }

  return AudioRowKind.unverified;
}

/// ARB-ключ подписи заглушки/пометки строки (для playable — null).
///
/// V4 audit-code2: подписи админки живут в ARB и резолвятся через
/// adminUiL10n() — хардкод русских строк в коде запрещён (TASK
/// ADMIN-UI-RU-ONLY). Единственный источник соответствия «kind → ключ»
/// — эта функция; локализованный текст берётся из ARB по ключу.
String? stubLabelArbKey(AudioRowKind kind) => switch (kind) {
      AudioRowKind.noFile => 'adminAudioStubNone',
      AudioRowKind.stale => 'adminAudioStubMismatch',
      AudioRowKind.unverifiable => 'adminAudioStubNumbersMismatch',
      AudioRowKind.unverified => 'adminAudioStubUnchecked',
      AudioRowKind.playable => null,
    };

/// Локализованная подпись заглушки/пометки строки по её kind.
String _stubLabelLocalized(AudioRowKind kind, AppLocalizations l10n) =>
    switch (stubLabelArbKey(kind)) {
      'adminAudioStubNone' => l10n.adminAudioStubNone,
      'adminAudioStubMismatch' => l10n.adminAudioStubMismatch,
      'adminAudioStubNumbersMismatch' => l10n.adminAudioStubNumbersMismatch,
      'adminAudioStubUnchecked' => l10n.adminAudioStubUnchecked,
      _ => '',
    };
