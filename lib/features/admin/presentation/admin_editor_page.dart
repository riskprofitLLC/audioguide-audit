/// Экран редактирования текста точки: rich-редактор «как в Word»
/// (замечание владельца 28.10): в поле ЧИСТЫЙ текст без маркеров,
/// жирный/курсив и ДВА цвета ударения (красный `==**…**==`, синий
/// `++**…**++`) — отдельные диапазоны стилей (rich_text_model),
/// кнопки «Красный»/«Синий» и Ctrl+I/Ctrl+B переключают ударение на
/// выделении, в markdown разметка собирается только при
/// сохранении/просмотре. Слева — оглавление всех текстов с поиском,
/// справа — предпросмотр и отправка правки на GitHub.
///
/// Режимы разделены по смыслу: «Текст» — правка ТОЛЬКО статьи
/// (блок :::quiz вырезан из поля и хранится отдельно в _quizRaw),
/// «Квиз» — правка ТОЛЬКО квиза, «Просмотр» — итоговая страница
/// читателя: статья И квиз вместе.
///
/// Верхняя часть экрана — ОДНА строка (требование владельца):
/// заголовок точки, источник, режимы и статус одним блоком без
/// пустых полей; на узком экране элементы переносит Wrap.
library;


import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/theme.dart';
import '../../../core/widgets.dart';
import '../../../core/utils/logger.dart';
import '../../../core/widgets/single_modal_dialog.dart';
import '../../../l10n/app_localizations.dart';
import 'admin_ru_locale.dart';
import '../../content/presentation/widgets/quiz_card.dart';
import '../../content/providers/content_providers.dart';
import '../../content/services/db_content_service.dart' show dbAudioUrl;
import '../../content/services/markdown_blocks.dart';
import '../../settings/providers/locale_provider.dart';
import '../../settings/services/app_settings.dart';
import '../providers/admin_providers.dart';
import '../services/admin_blocks.dart';
import '../services/admin_edit_payload.dart';
import '../services/admin_audio_paths.dart' show repoSentenceManifestPath;
import '../services/admin_lang.dart'
    show adminLangForUiLocale, kAdminFallbackLang, kAdminRepoManifestLang;
import '../services/exclusions_db_service.dart' show kExclusionsLang;
import '../../../core/utils/sentence_splitter.dart' show sentenceSpans;
import '../services/content_db_service.dart';
import '../services/admin_user_exception.dart';
import 'admin_error_text.dart';
import '../services/github_content_service.dart';
import '../services/rich_text_model.dart';
import '../services/sentence_numbering.dart';
import '../services/stress_db_mapping.dart';
import '../services/stress_db_service.dart';
import 'admin_crud_dialogs.dart';
import 'admin_outline.dart';
import 'widgets/admin_audio_panel.dart';
import 'widgets/admin_language_switcher.dart';
import 'widgets/highlighted_words_panel.dart';

/// Горячие клавиши поля: Ctrl+B / Ctrl+I — разметка, Ctrl+S /
/// Cmd+S — сохранить, Ctrl+Z — отмена, Ctrl+Shift+Z / Ctrl+Y — возврат.
final Map<ShortcutActivator, Intent> _formatShortcuts = {
  const SingleActivator(LogicalKeyboardKey.keyB, control: true):
      const _StyleIntent(blue: true),
  const SingleActivator(LogicalKeyboardKey.keyB, meta: true):
      const _StyleIntent(blue: true),
  const SingleActivator(LogicalKeyboardKey.keyI, control: true):
      const _StyleIntent(red: true),
  const SingleActivator(LogicalKeyboardKey.keyI, meta: true):
      const _StyleIntent(red: true),
  const SingleActivator(LogicalKeyboardKey.keyS, control: true):
      const _SaveIntent(),
  const SingleActivator(LogicalKeyboardKey.keyS, meta: true):
      const _SaveIntent(),
  const SingleActivator(LogicalKeyboardKey.keyZ, control: true):
      const _UndoIntent(),
  const SingleActivator(LogicalKeyboardKey.keyZ, meta: true):
      const _UndoIntent(),
  const SingleActivator(LogicalKeyboardKey.keyZ, control: true, shift: true):
      const _RedoIntent(),
  const SingleActivator(LogicalKeyboardKey.keyZ, meta: true, shift: true):
      const _RedoIntent(),
  const SingleActivator(LogicalKeyboardKey.keyY, control: true):
      const _RedoIntent(),
};

/// Intent отмены правки (Ctrl+Z / Cmd+Z).
class _UndoIntent extends Intent {
  const _UndoIntent();
}

/// Intent возврата правки (Ctrl+Shift+Z / Ctrl+Y / Cmd+Shift+Z).
class _RedoIntent extends Intent {
  const _RedoIntent();
}

/// Intent сохранения правки (Ctrl+S / Cmd+S).
class _SaveIntent extends Intent {
  const _SaveIntent();
}

/// Intent переключения ударного выделения (Ctrl+B — синее,
/// Ctrl+I — красное; rich-редактор, маркеров в поле нет).
class _StyleIntent extends Intent {

  const _StyleIntent({this.red = false, this.blue = false});

  final bool red;

  final bool blue;
}

/// Решения владельца по несопоставленным местам (TASK N2).
const String _kStressUnmatchedKeep = 'keep';

const String _kStressUnmatchedDelete = 'delete';

enum _EditorMode { text, quiz, preview, diff }

class AdminEditorPage extends ConsumerStatefulWidget {

  const AdminEditorPage({
    super.key,
    required this.islandId,
    required this.poiId,
  });

  final String islandId;

  final String poiId;

  @override
  ConsumerState<AdminEditorPage> createState() => _AdminEditorPageState();
}

class _AdminEditorPageState extends ConsumerState<AdminEditorPage> {

  final _controller = RichEditingController();

  final _titleController = TextEditingController();

  _EditorMode _mode = _EditorMode.text;

  // --- поля квиза (режим «Квиз») ---
  // Единственный источник правды — сырой текст в _controller;
  // контроллеры квиза пересобираются из него при входе в режим.

  final _quizQuestion = TextEditingController();

  final _quizNote = TextEditingController();

  final _quizOptions = <TextEditingController>[];

  int _correctIndex = 0;

  // Защита от рекурсии: изменение квиза перезаписывает
  // _controller, но не должно снова перестраивать контроллеры.
  bool _quizSyncing = false;

  /// Сырой блок квиза (`:::quiz … :::`), ВЫРЕЗАННЫЙ из поля текста:
  /// «Текст» правит статью, «Квиз» — квиз; в файл они едут вместе.
  String? _quizRaw;





  bool _loading = true;

  /// Идёт ли загрузка прямо сейчас (реентерабельность _load).
  bool _loadInFlight = false;

  /// Идёт перезагрузка текста с сервера (кнопка «Обновить с сервера»).
  bool _reloading = false;

  /// Ошибка загрузки/сохранения как объект: локализованный текст
  /// резолвится в build (в initState Localizations ещё недоступны).
  Object? _error;

  /// Ошибка загрузки в сыром виде: локализованный текст резолвится в
  /// build() — из initState (синхронный отказ БД) контекст ещё недоступен.
  Object? _loadError;

  bool _saving = false;

  /// Выбранный источник текста: черновик правок или версия деплоя.
  ///
  /// Переключатель живёт в шапке редактора: «Деплой» показывает
  /// опубликованную ветку main и запрещает правки/сохранение.
  AdminEditorSource _source = AdminEditorSource.draft;

  /// Снимок после загрузки: грязный ли редактор (пункт 3, А2).
  String? _savedText;

  String? _savedTitle;

  /// Снимок квиза после загрузки (для dirty-флага).
  String? _savedQuiz;

  /// Сохранённые стили статьи (жирный/курсив по чистому тексту).
  List<RichSpan> _savedSpans = const [];

  /// Выделения ударений, загруженные из БД (ЭТАП 5): по ним при
  /// сохранении diff'ятся upsert/delete — БД единый источник правды.
  List<StressPlace> _savedPlaces = const [];

  /// Правки текста/квиза перезаписывают _controller — тоже грязь.
  bool _dirty = false;

  /// Из загруженной версии восстановлен черновик (баннер об этом).
  bool _draftRestored = false;

  /// Явное «Обновить с сервера» отбросило локальный черновик точки
  /// (TASK FIX-RELOAD): показывать надо версию сервера, а не браузера.
  bool _draftDiscarded = false;

  /// Защита от рекурсии: перестройка значения поля зовёт слушателей,
  /// а они снова зовут перестройку.
  bool _syncingNumbers = false;

  /// Последний текст полей — чтобы отличать правку от смены выделения.
  String? _lastControllerText;
  String? _lastTitleText;

  /// Текст пришёл из базы данных Frankfurt (источник правды), а не из
  /// ветки GitHub или бандла. V4 audit-code2: признак — булев флаг, не
  /// русский литерал: подпись плашки читается из ARB (`adminSourceDb`).
  bool _fromDb = false;

  /// Предложения точки из БД выбранного языка: панель аудио играет
  /// файлы того же языка (`audio-store/<lang>/…`), а не русский бандл.
  List<SentenceContentRow> _dbSentences = const [];

  /// Выделения ударений для панели слов — ИЗ БД (`stress_places`)
  /// выбранного языка; правка в поле меняет набор сразу, сохранение
  /// сверяет его с БД (часть 4 задачи «БД — источник правды»).
  List<StressPlace> _panelPlaces = const [];

  /// Номера предложений, исключённых из tr-TR (БД sentence_exclusions).
  Set<int> _excludedSentences = const {};

  /// Идёт переключение исключений (защита от двойного нажатия).
  bool _exclusionsBusy = false;

  /// Исключения не загрузились: номера не подсвечиваем, кнопка «неизвестно».
  bool _exclusionsLoadFailed = false;

  /// SnackBar об ошибке загрузки исключений показан (не спамим).
  bool _exclusionsLoadErrorShown = false;

  /// Язык загруженного текста (`ru-RU`/`en-US`) — от локаль интерфейса
  /// (единый источник — [adminLangForUiLocale]).
  String _lang = kAdminFallbackLang;

  /// Исключения из tr-TR показываем только при редактировании ru-RU и tr-TR.
  bool get _exclusionsEnabled =>
      _lang == kAdminFallbackLang || _lang == kExclusionsLang;

  /// Локальный черновик браузера поверх серверного текста — суффикс
  /// плашки источника (отдельным флагом, чтобы подпись локализовалась).
  bool _hasLocalDraft = false;

  /// В БД ещё нет статьи точки (новая точка): редактор открывается
  /// пустым, статья создастся при сохранении. Фолбэков на git/бандл
  /// нет — вместо тихого показа чужого текста показываем плашку.
  bool _missingInDb = false;

  @override
  void initState() {

    super.initState();

    _controller.addListener(_markDirty);

    // Номера предложений пересчитываются автоматически: правка,
    // удаление, вырезание и вставка текста меняют их сами.
    _controller.addListener(_syncSentenceNumbers);

    // Запоминаем последнее НЕсхлопнутое выделение: при тапе по кнопке
    // стиля фокус уходит из поля и selection схлопывается — тогда кнопка
    // должна применяться к запомненному выделению, а не к курсору.
    _controller.addListener(_rememberSelection);

    _titleController.addListener(_markDirty);

    // Язык контента — от общей локали ДО первой загрузки: панель аудио,
    // выделенные слова и статья берут его одним источником.
    _lang = adminLangForUiLocale(ref.read(localeProvider));

    // Смена языка в приложении перезагружает текст точки ИМЕННО того
    // языка, который выбран (баг: при EN показывался русский текст).
    ref.listenManual(localeProvider, (_, _) => _load());

    // Первая загрузка может упасть СИНХРОННО (БД недоступна), а текст
    // ошибки строится через Localizations — обращение к InheritedWidget
    // внутри initState роняет фреймворк. Стартуем с микротаска.
    Future.microtask(() => _load());
  }

  @override
  void didUpdateWidget(covariant AdminEditorPage oldWidget) {

    super.didUpdateWidget(oldWidget);

    // Страховка поверх ValueKey в AdminGate (пункт 2 замечаний
    // Sonnet): смена точки без пересоздания State всё равно
    // перезагружает данные и снимает черновик прежней точки.
    if (oldWidget.islandId != widget.islandId ||
        oldWidget.poiId != widget.poiId) {
      _load();
    }
  }

  /// Ключ черновика точки в AppSettings.
  String get _draftKey => 'admin_draft:${widget.islandId}/${widget.poiId}';

  /// Таймер отложенной записи черновика: на каждое нажатие клавиши
  /// писать в настройки нельзя — запись дебаунсится (400 мс).
  Timer? _draftTimer;

  /// Черновик несохранённых правок: пишется с задержкой после правки,
  /// снимается при успешном сохранении и при «Отбросить».
  void _saveDraft({bool force = false}) {

    if (_loading && !force) {
      return;
    }

    AppSettings().write(_draftKey, _combinedText());
  }

  /// Планирует запись черновика (дебаунс 400 мс).
  void _scheduleDraftSave() {
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 400), _saveDraft);
  }

  /// Приводит номера предложений в значении поля к актуальным.
  ///
  /// Номер не хранится в статье и не попадает в коммит: перед каждым
  /// предложением стоят невидимые заполнители, которые отрисовка
  /// показывает синим жирным номером. Поэтому после ЛЮБОЙ правки
  /// (набор, удаление, вырезание, вставка, перенос предложения)
  /// значение пересобирается заново — номера всегда по порядку.
  ///
  /// Диапазоны стилей и выделение переводятся через ЧИСТЫЙ текст
  /// ([remapSpansToClean] → [remapSpansToNumbered]): заполнителей
  /// вставляется много (перед каждым предложением), а сдвиг по общему
  /// префиксу/суффиксу умеет одну правку — при множестве вставок
  /// выделение и стили съезжали на чужие буквы.
  void _syncSentenceNumbers({bool force = false}) {
    if (_syncingNumbers || _controller.syncingNumbers || (_loading && !force)) {
      return;
    }

    final expected =
        injectSentenceNumbers(_controller.plainText);

    if (_controller.text == expected) {
      return;
    }

    final oldValue = _controller.value;

    final cleanSpans = remapSpansToClean(oldValue.text, _controller.spans);

    int remapOffset(int offset) => cleanOffsetToValue(
          expected,
          valueOffsetToClean(oldValue.text, offset),
        );

    _syncingNumbers = true;
    _controller.syncingNumbers = true;

    try {
      final selection = TextSelection(
        baseOffset: remapOffset(oldValue.selection.baseOffset),
        extentOffset: remapOffset(oldValue.selection.extentOffset),
      );

      _controller.value = TextEditingValue(
        text: expected,
        selection: selection,
      );

      _controller.spans = remapSpansToNumbered(expected, cleanSpans);
    } finally {
      _syncingNumbers = false;
      _controller.syncingNumbers = false;
    }
  }

  /// Последнее выделение пользователя (не схлопнутое).
  TextSelection? _lastSelection;

  void _rememberSelection() {
    final sel = _controller.selection;

    if (!sel.isValid) {
      return;
    }

    if (sel.end > sel.start) {
      // Новое выделение — запоминаем.
      _lastSelection = sel;
    }
  }

  void _markDirty() {

    if (_loading) {
      return;
    }

    // Программная перенумерация предложений — не правка пользователя:
    // черновик и флаг dirty по ней не трогаем.
    if (_syncingNumbers) {
      return;
    }

    // Смена выделения/курсора тоже дёргает слушателей — реагируем
    // только на реальное изменение текста.
    if (_controller.text == _lastControllerText &&
        _titleController.text == _lastTitleText) {
      return;
    }
    _lastControllerText = _controller.text;
    _lastTitleText = _titleController.text;

    // Черновик пишется с дебаунсом: на каждое нажатие клавиши
    // синхронная запись в настройки не нужна.
    _scheduleDraftSave();

    if (_dirty) {
      return;
    }

    setState(() {
      _dirty = true;
    });
  }

  /// Режим «Деплой»: показана опубликованная версия, редактор
  /// только читает — правки и сохранение заблокированы.
  bool get _isDeploy => adminSaveBlocked(_source);

  /// Есть ли несохранённые правки против загруженной версии.
  ///
  /// Диапазоны сверяем в ЧИСТЫХ координатах ([RichEditingController.cleanSpans]):
  /// _savedSpans взяты из parseRich загруженного файла — там заполнителей
  /// номеров ещё нет, а в поле они уже расставлены. Сверка координат
  /// значения поля с чистыми объявляла точку с выделениями «правленой»,
  /// хотя пользователь ничего не менял.
  bool get _isDirty =>
      _savedText != null &&
      (_controller.plainText != _savedText ||
          _titleController.text != _savedTitle ||
          _quizRaw != _savedQuiz ||
          !_spansEqual(_controller.cleanSpans, _savedSpans));

  /// Полный текст файла СОВМЕСТНО с квизом: так файл лежит в
  /// репо и так его видит читатель (просмотр/дифф/сохранение).
  String _combinedText() => applyQuizToText(
        _controller.markdown,
        _quizRaw != null ? parseQuizBlock(_quizRaw!) : null,
      );

  /// Диалог ухода с несохранёнными правками (пункт 3, А2):
  /// «Сохранить / Отбросить / Остаться».
  Future<void> _confirmDiscard() async {

    // TASK V/R2c: диалог ухода — единственная модальная поверхность.
    final choice = await showSingleModalDialog<String>(
      context,
      builder: (context) {
        final l10n = adminUiL10n();

        return AdminRuLocale(
          child: AlertDialog(
            title: Text(l10n.adminDiscardTitle),
          content: Text(l10n.adminDiscardBody),
          actions: [
            TextButton(
              key: const Key('admin-discard'),
              onPressed: () => Navigator.of(context).pop('discard'),
              child: Text(l10n.adminDiscardButton),
            ),
            TextButton(
              key: const Key('admin-stay'),
              onPressed: () => Navigator.of(context).pop('stay'),
              child: Text(l10n.adminStayButton),
            ),
            FilledButton(
              key: const Key('admin-save-and-pop'),
              onPressed: () => Navigator.of(context).pop('save'),
              child: Text(l10n.adminSaveButton),
            ),
          ],
        ),
        );
      },
    );

    if (!mounted || choice == 'stay' || choice == null) {
      return;
    }

    if (choice == 'save') {
      // Поп только при УСПЕШНОМ сохранении: неудачный коммит не
      // должен молча терять правки (аудит прохода).
      final saved = await _save();

      if (!saved || !mounted) {
        return;
      }
    } else {
      // «Отбросить» — черновик тоже уходит.
      AppSettings().remove(_draftKey);
    }

    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  /// TASK N2: предупреждение о несопоставленных местах выделений.
  ///
  /// Место есть в БД, но его слово не найдено в своём предложении
  /// (правка текста, дрейф «ё», дефис, перенос) — спана в поле нет,
  /// поэтому молча удалять нельзя. Возвращает решение владельца:
  /// [_kStressUnmatchedDelete] — удалить, [_kStressUnmatchedKeep] —
  /// оставить, null — отмена сохранения.
  Future<String?> _confirmUnmatchedStress(List<StressPlace> places) async {
    return showSingleModalDialog<String>(
      context,
      builder: (context) {
        final dialogL10n = adminUiL10n();

        return AdminRuLocale(
          child: AlertDialog(
            key: const Key('admin-stress-unmatched'),
          title: Text(dialogL10n.adminStressUnmatchedTitle),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(dialogL10n.adminStressUnmatchedBody(places.length)),
                  const SizedBox(height: AppSpace.m),
                  for (final place in places)
                    Padding(
                      key: ValueKey('admin-stress-unmatched-${place.key}'),
                      padding: const EdgeInsets.only(bottom: AppSpace.xs),
                      child: Text(
                        dialogL10n.adminStressUnmatchedItem(
                          place.word,
                          place.sentence,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              key: const Key('admin-stress-unmatched-cancel'),
              onPressed: () => Navigator.of(context).pop(),
              child: Text(dialogL10n.adminStressUnmatchedCancel),
            ),
            OutlinedButton(
              key: const Key('admin-stress-unmatched-delete'),
              onPressed: () =>
                  Navigator.of(context).pop(_kStressUnmatchedDelete),
              child: Text(dialogL10n.adminStressUnmatchedDelete),
            ),
            FilledButton(
              key: const Key('admin-stress-unmatched-keep'),
              onPressed: () =>
                  Navigator.of(context).pop(_kStressUnmatchedKeep),
              child: Text(dialogL10n.adminStressUnmatchedKeep),
            ),
          ],
        ),
        );
      },
    );
  }

  @override
  void dispose() {

    _draftTimer?.cancel();

    // Несохранённый черновик не теряем при уходе с экрана.
    // Даже во время загрузки: иначе правки молча теряются.
    if (_dirty) {
      _saveDraft(force: true);
    }

    _controller.dispose();

    _titleController.dispose();

    _quizQuestion.dispose();

    _quizNote.dispose();

    for (final c in _quizOptions) {
      c.dispose();
    }

    super.dispose();
  }

  void _setMode(_EditorMode mode) {

    if (mode == _EditorMode.quiz) {
      _enterQuizMode();
    }

    setState(() {
      _mode = mode;
    });
  }

  /// Пересобирает контроллеры квиза из сырого блока квиза
  /// (поле «Текст» его не содержит — квиз правится отдельно).
  void _enterQuizMode() {

    for (final c in _quizOptions) {
      c.dispose();
    }

    _quizOptions.clear();

    final quiz = _quizRaw != null ? parseQuizBlock(_quizRaw!) : null;

    _quizQuestion.text = quiz?.question ?? '';

    _quizNote.text = quiz?.note ?? '';

    _correctIndex = -1;

    if (quiz == null) {
      _quizOptions.add(TextEditingController());
      _quizOptions.add(TextEditingController());
      _correctIndex = 0;
      return;
    }

    for (var i = 0; i < quiz.options.length; i++) {
      _quizOptions.add(TextEditingController(text: quiz.options[i].text));
      if (quiz.options[i].correct) {
        _correctIndex = i;
      }
    }

    // Минимум два поля вариантов — пустые добавляются под новый ввод.
    while (_quizOptions.length < 2) {
      _quizOptions.add(TextEditingController());
    }

    if (_correctIndex < 0) {
      _correctIndex = 0;
    }
  }

  /// Строит AdminQuiz из полей и обновляет ОТДЕЛЬНЫЙ блок квиза:
  /// поле «Текст» квизом не занимается (замечание владельца).
  void _applyQuiz() {

    if (_quizSyncing) {
      return;
    }

    _quizSyncing = true;

    try {
      final quiz = AdminQuiz(
        question: _quizQuestion.text.trim(),
        options: [
          for (var i = 0; i < _quizOptions.length; i++)
            AdminQuizOption(
              text: _quizOptions[i].text.trim(),
              correct: i == _correctIndex,
            ),
        ],
        note: _quizNote.text.trim().isEmpty ? null : _quizNote.text.trim(),
      );

      // Незаполненный квиз — квиза нет (удаляется при сохранении).
      _quizRaw = isQuizFilled(quiz) ? serializeQuiz(quiz) : null;

      if (!_loading) {
        setState(() {});

        _scheduleDraftSave();
      }
    } finally {
      _quizSyncing = false;
    }
  }

  /// Загружает текст точки из выбранного источника.
  ///
  /// [quiet] — тихий режим (обновление с сервера): ошибка не
  /// вытесняет редактор плашкой, а пробрасывается вызывающему коду.
  /// [discardLocalDraft] — явный запрос СЕРВЕРНОЙ версии: черновик
  /// этого браузера не восстанавливается и удаляется (TASK FIX-RELOAD).
  Future<void> _load({bool quiet = false, bool discardLocalDraft = false}) async {

    // Повторный вход во время загрузки игнорируем — иначе гонка двух
    // загрузок. Отдельный флаг: _loading стартует true (первый кадр —
    // спиннер), поэтому по нему вход не отличить от «уже грузится».
    if (_loadInFlight) {
      return;
    }
    _loadInFlight = true;

    setState(() {
      _loading = true;
      if (!quiet) {
        _loadError = null;
      }
    });

    try {

      final contentDb = ref.read(contentDbServiceProvider);

      // Язык контента — от локали интерфейса: при EN редактор показывает
      // английскую статью и играет английские файлы озвучки.
      _lang = adminLangForUiLocale(ref.read(localeProvider));

      // БД Frankfurt — ЕДИНСТВЕННЫЙ источник статьи и предложений
      // (решение владельца): фолбэков на git и бандл нет. Пустая БД —
      // явная ошибка, а не тихий покач чужого текста.
      if (!contentDb.isAvailable) {
        throw const AdminUserException(AdminErrorCode.contentDbUnavailable);
      }

final dbArticle =
await contentDb.fetchArticle(
widget.islandId ,
widget.poiId ,
_lang ,
);

_dbSentences =
await contentDb.fetchSentences(
widget.islandId ,
widget.poiId ,
_lang ,
);

// Исключения из tr-TR: подсветка номеров в поле. Ошибка БД не
// роняет загрузку — просто без подсветки, но с сообщением.
try {
  final exclusionsService = ref.read(exclusionsDbServiceProvider);
  _excludedSentences = exclusionsService.isAvailable
      ? await exclusionsService.fetchExclusions(widget.islandId, widget.poiId)
      : <int>{};
  _exclusionsLoadFailed = false;
} catch (_) {
  _excludedSentences = <int>{};
  _exclusionsLoadFailed = true;
  if (!_exclusionsLoadErrorShown && mounted) {
    _exclusionsLoadErrorShown = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        showAppSnackBar(context, 'Не удалось загрузить исключения из БД');
      }
    });
  }
}
_controller.excludedSentences =
    _exclusionsEnabled ? _excludedSentences : const <int>{};

final dbText =
(dbArticle.text ?? '').trim();

// Новая точка: строки в content_meta ещё нет. Фолбэков на git/бандл
// нет (решение владельца), но и блокировать редактор нельзя — иначе
// текст только что созданной CRUD точки не написать вообще.
// Открываем пустой редактор, статья создастся при сохранении.
_missingInDb = dbText.isEmpty;

final textRaw = dbText;

      // Регрессия: в текст попадал JSON (манифест аудио) — редактор
      // показывал массив вместо статьи. Бракованный файл не грузим.
      if (looksLikeJsonPayload(textRaw)) {
        throw const AdminUserException(AdminErrorCode.textCorrupted);
      }

      // Откуда пришёл текст: БД Frankfurt — единственный источник
      // (решение владельца). Фолбэков на git/бандл нет.
      _fromDb = true;

      // Перезагрузка сбрасывает суффикс локального черновика — он
      // восстанавливается ниже, только если черновик ещё актуален.
      _hasLocalDraft = false;

      // Черновик: несохранённые правки этой точки восстанавливаются
      // поверх загруженной версии; редактор сразу помечается грязным.
      final storedDraft = AppSettings().read(_draftKey);

      // Явное «Обновить с сервера» — запрос именно серверной версии:
      // черновик браузера удаляем, иначе он снова перекрыл бы её.
      if (discardLocalDraft && storedDraft != null) {
        AppSettings().remove(_draftKey);

        _draftDiscarded = storedDraft != textRaw;
      } else {
        _draftDiscarded = false;
      }

      // Битый черновик (JSON вместо текста) не восстанавливаем.
      final draft =
          (discardLocalDraft || storedDraft == null || looksLikeJsonPayload(storedDraft))
              ? null
              : storedDraft;

      // В деплое черновик браузера не показываем: экран должен быть
      // именно опубликованной версией. Правки не теряются — они
      // восстановятся при возврате в «Черновик».
      _draftRestored =
          draft != null && draft != textRaw && !_isDeploy;

      if (_draftRestored) {
        _hasLocalDraft = true;
      }

      // ЭТАП 5: БД ударений на сервере — единый источник выделений.
      // Инлайн-маркеры из загруженного текста снимаем, спаны ударений
      // перестраиваем по (слово, номер предложения) из /stress/words.
      final stressService = ref.read(stressDbServiceProvider);

      final stressFromDb = stressService.isAvailable;

      final dbPlaces = stressFromDb
          ? await stressService.fetchPlaces(
              widget.islandId,
              widget.poiId,
              _lang,
            )
          : const <StressPlace>[];

      _savedPlaces = dbPlaces;

      // Маркеры `==**…**==`/`++**…**++` больше НЕ источник выделений
      // (решение владельца): текст хранится чистым, метки строятся из
      // stress_places на лету. Поэтому снимаем их всегда — и когда БД
      // доступна, и когда нет.
      String withoutInlineMarks(String raw) => stripStressMarkers(raw);

      final effectiveText = _draftRestored ? draft! : textRaw;

      // Разделение режимов (замечание владельца): в поле «Текст» —
      // ТОЛЬКО статья; блок квиза живёт отдельно в _quizRaw.
      final blocks = splitAdminBlocks(withoutInlineMarks(effectiveText));

      final quizBlock = blocks
          .where((b) => b.type == AdminBlockType.quiz)
          .firstOrNull;

      _quizRaw = quizBlock?.text;

      // Rich-редактор: разметка уходит в диапазоны, в поле —
      // чистый текст (звёздочек не видно, правка как в Word).
      // Новый документ — сбрасываем запомненное выделение: его позиции
      // относятся к прежнему тексту и при тапе по кнопке стиля без
      // свежего выделения стиль «улетал» в конец нового текста.
      _lastSelection = null;

      _controller.setMarkdown(
        joinAdminBlocks(
          blocks.where((b) => b.type != AdminBlockType.quiz).toList(),
        ),
      );

      // Спаны ударений — из БД, поверх распарсенных bold/italic.
      if (stressFromDb) {
        _controller.spans = [
          ..._controller.spans,
          ...stressSpansFromPlaces(_controller.plainText, dbPlaces),
        ];
      }

      // Панель слов показывает места из БД этого языка: количество
      // чипов == количество строк stress_places точки (сверка задачи).
      _panelPlaces = dbPlaces;

      // Номера предложений — сразу при загрузке, в тексте поля.
      _syncSentenceNumbers(force: true);

      // Название — из БД выбранного языка (content_meta): другого
      // источника текстов у редактора нет.
      _titleController.text = dbArticle.title ?? '';

      // Снимок для dirty-флага — из ЗАГРУЖЕННОЙ версии (без
      // черновика): восстановленный черновик должен считаться
      // несохранённой правкой. До этого — загрузка, не правка.
      final loadedBlocks = splitAdminBlocks(withoutInlineMarks(textRaw));

      final loadedDoc = parseRich(
        joinAdminBlocks(
          loadedBlocks.where((b) => b.type != AdminBlockType.quiz).toList(),
        ),
      );

      _savedText = loadedDoc.plain;

      _savedSpans = stressFromDb
          ? [
              ...loadedDoc.spans,
              ...stressSpansFromPlaces(loadedDoc.plain, dbPlaces),
            ]
          : loadedDoc.spans;

      _savedTitle = _titleController.text;

      _savedQuiz = loadedBlocks
          .where((b) => b.type == AdminBlockType.quiz)
          .firstOrNull
          ?.text;

      _dirty = false;
      _lastControllerText = _controller.text;
      _lastTitleText = _titleController.text;

      // Память «с чего продолжить»: /admin без параметров
      // откроет эту точку в следующий раз (успешная загрузка —
      // осознанное условие: битая точка не запоминается).
      ref
          .read(adminLastPoiProvider.notifier)
          .remember(widget.islandId, widget.poiId);

      if (mounted) {
        setState(() {
          _loading = false;
        });

        if (_draftRestored) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              showAppSnackBar(
                context,
                adminUiL10n().adminDraftRestored,
              );
            }
          });
        }
      }
    } catch (e) {
      if (!mounted) {
        return;
      }

      setState(() {
        _loading = false;
        if (!quiet) {
          // Понятная ошибка владельцу: «статьи нет в БД» вместо
          // технической строки исключения.
          // Текст ошибки резолвится в build через appL10n: _load может
          // упасть синхронно из initState, где Localizations ещё нет.
          _error = e;
          _loadError = e;
        }
      });

      // Тихий режим (обновление с сервера): ошибку показывает
      // вызывающий код SnackBar'ом, редактор не вытесняется плашкой.
      if (quiet) {
        rethrow;
      }
    } finally {
      _loadInFlight = false;
    }
  }

  /// Предложения после правки текста: нумерация — та же, что у озвучки
  /// ([parseSentences]), аудио и длительность переносим с прежней строки
  /// только для НЕИЗМЕНИВШИХСЯ предложений (переозвучка — отдельно).
  List<SentenceContentRow> _mergeSentenceRows(String? article) {
    final sentences = parseSentences(article ?? '');
    final previous = {
      for (final row in _dbSentences) row.sentence: row,
    };
    return [
      for (var i = 0; i < sentences.length; i++)
        () {
          final number = i + 1;
          final old = previous[number];
          final same = old != null && (old.text ?? '') == sentences[i].text;
          return SentenceContentRow(
            island: widget.islandId,
            poi: widget.poiId,
            sentence: number,
            lang: _lang,
            text: sentences[i].text,
            audioPath: same ? old.audioPath : null,
            voice: same ? old.voice : null,
            durationMs: same ? old.durationMs : null,
          );
        }(),
    ];
  }

  /// Чипы панели выделенных слов из мест БД (дедуп по слову и
  /// предложению — как `places` в словаре ударений).
  List<HighlightedWordRef> panelWordRefs(StressColor color) {
    final seen = <String>{};
    final out = <HighlightedWordRef>[];
    for (final place in _panelPlaces) {
      if (place.color != color) continue;
      if (!seen.add('${place.word}#${place.sentence}')) continue;
      out.add(HighlightedWordRef(
        word: place.word,
        sentence: place.sentence,
        color: place.color,
      ));
    }
    return out;
  }

  /// Переключатель источника: «Деплой» / «Черновик».
  ///
  /// Смена источника сразу перезагружает текст точки из выбранной
  /// ветки. Несохранённые правки черновика не теряются: они живут в
  /// AppSettings и восстановятся при возврате в «Черновик».
  Future<void> _switchSource(AdminEditorSource source) async {
    if (source == _source || _loading || _reloading) {
      return;
    }

    setState(() {
      _source = source;
    });

    await _reloadFromServer();
  }

  /// «Обновить с сервера»: повторная загрузка текста текущей точки из
  /// выбранного источника (мимо кеша браузера).
  ///
  /// [discardLocalDraft] — только для явного нажатия кнопки: показана
  /// чисто серверная версия, локальный черновик отброшен. Переключение
  /// источника черновик сохраняет (TASK FIX-RELOAD).
  Future<void> _reloadFromServer({bool discardLocalDraft = false}) async {
    if (_reloading || _loading) {
      return;
    }

    setState(() {
      _reloading = true;
    });

    try {
      // Тихий режим: ошибка сети показывается SnackBar'ом, редактор
      // с уже загруженным текстом остаётся на экране.
      await _load(quiet: true, discardLocalDraft: discardLocalDraft);

      if (mounted) {
        showAppSnackBar(
          context,
          _draftDiscarded
              ? adminUiL10n().adminReloadDiscarded
              : adminUiL10n().adminReloadSuccess,
        );
      }
    } catch (e) {
      if (mounted) {
        showAppSnackBar(
          context,
          adminUiL10n().adminReloadError(adminErrorText(adminUiL10n(), e)),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _reloading = false;
        });
      }
    }
  }

  /// Переключает стиль на выделении (кнопки и Ctrl+B/I).
  /// Берём текущее непустое выделение; если при тапе по кнопке оно уже
  /// схлопнулось — последнее запомненное (_lastSelection).
  void _applyStyle({bool red = false, bool blue = false}) {

    // Деплой — только просмотр: оформление не меняем.
    if (_isDeploy) {
      return;
    }

    final current = _controller.selection;

    final raw = (current.isValid && current.end > current.start)
        ? current
        : (_lastSelection ?? current);

    // Кламп к длине ТЕКУЩЕГО текста: _lastSelection мог пережить смену
    // документа (другая точка/режим), и тогда стиль применился бы к
    // чужим позициям (в конец текста) либо падал с RangeError.
    final len = _controller.text.length;

    final sel = TextSelection(
      baseOffset: raw.start.clamp(0, len),
      extentOffset: raw.end.clamp(0, len),
    );

    if (sel.end <= sel.start) {
      return;
    }

    // Ударная метка — РОВНО одна русская гласная (TASK R, жалоба
    // владельца: «выделенные красным согласные буквы — ошибка»):
    // прежнее правило «не больше одной буквы в слове» пропускало
    // согласную, пробел и цифру. Правило одинаково для «Красного» и
    // «Синего». Снятие УЖЕ оформленной метки ограничением не
    // блокируем: в текстах Гемилера (poi-02/poi-03) маркеры стоят на
    // целом слове (`==**острова**==`) — выделив слово, админ обязан
    // суметь снять ударение, а не только «Сбросить» всё разом.
    final turningOn = !selectionCoveredByStyle(
      _controller.spans,
      _controller.text,
      sel.start,
      sel.end,
      bold: false,
      red: red,
      blue: blue,
    );

    if (turningOn &&
        !stressMarkSelectionIsValid(_controller.text, sel.start, sel.end)) {
      showAppSnackBar(
        context,
        red
            ? adminUiL10n().adminStressRedError
            : adminUiL10n().adminStressBlueError,
      );
      return;
    }

    // Стиль меняет только spans — снимок в историю вручную.
    _controller.pushHistory();

    setState(() {
      _controller.spans = toggleStyle(
        _controller.spans,
        _controller.text,
        sel.start,
        sel.end,
        bold: false,
        red: red,
        blue: blue,
      );
      // Возвращаем выделение в поле — иначе следующий тап по кнопке
      // применится к схлопнутому курсору.
      _controller.selection = sel;

      // Панель слов — тот же набор, что уйдёт в БД при сохранении.
      _panelPlaces = stressPlacesFromSpans(
        _controller.plainText,
        _controller.cleanSpans,
        island: widget.islandId,
        poi: widget.poiId,
        lang: _lang,
      );
    });
  }

  /// Переключает исключение из tr-TR для предложений, пересекающихся
  /// с текущим выделением (в чистых координатах). Если все выделенные
  /// уже исключены — снимает исключение, иначе добавляет. Сохраняется
  /// сразу, без ожидания «Сохранить».
  Future<void> _toggleExclusions() async {
    if (!_exclusionsEnabled) {
      return;
    }

    if (_isDeploy) {
      return;
    }

    if (_exclusionsBusy) {
      return;
    }

    // Несохранённые правки сдвигают нумерацию предложений — номера
    // исключений писались бы по чужому тексту.
    if (_dirty) {
      showAppSnackBar(
        context,
        'Сначала сохраните текст — нумерация предложений изменится',
      );
      return;
    }

    final service = ref.read(exclusionsDbServiceProvider);

    if (!service.isAvailable) {
      showAppSnackBar(context, adminUiL10n().adminExclusionsUnavailable);
      return;
    }

    final value = _controller.text;
    final sel = _controller.selection;

    if (!sel.isValid || sel.end <= sel.start) {
      showAppSnackBar(context, adminUiL10n().adminExclusionsSelectFirst);
      return;
    }

    final cleanStart = valueOffsetToClean(value, sel.start);
    final cleanEnd = valueOffsetToClean(value, sel.end);
    final spans = sentenceSpans(_controller.plainText);

    final hit = <int>{};

    for (var i = 0; i < spans.length; i++) {
      final span = spans[i];

      if (span.end > cleanStart && span.start < cleanEnd) {
        hit.add(i + 1);
      }
    }

    if (hit.isEmpty) {
      showAppSnackBar(context, adminUiL10n().adminExclusionsSelectFirst);
      return;
    }

    final allExcluded = hit.every(_excludedSentences.contains);

    setState(() => _exclusionsBusy = true);

    var applied = 0;
    var failed = 0;

    try {
      // Поштучно: частичный отказ не отменяет уже применённые.
      for (final n in hit) {
        try {
          if (allExcluded) {
            await service.removeExclusion(widget.islandId, widget.poiId, n);
          } else {
            await service.addExclusion(widget.islandId, widget.poiId, n);
          }
          applied++;
        } catch (_) {
          failed++;
        }
      }

      // Источник истины — сервер: перечитываем фактическое состояние.
      try {
        _excludedSentences = await service.fetchExclusions(
          widget.islandId,
          widget.poiId,
        );
        _exclusionsLoadFailed = false;
      } catch (_) {
        // Перечитать не вышло — оставляем локальное приближение.
        final next = {..._excludedSentences};
        if (allExcluded) {
          next.removeAll(hit);
        } else {
          next.addAll(hit);
        }
        _excludedSentences = next;
      }
      _controller.excludedSentences =
          _exclusionsEnabled ? _excludedSentences : const <int>{};
    } finally {
      if (mounted) {
        setState(() => _exclusionsBusy = false);
      } else {
        _exclusionsBusy = false;
      }
    }

    if (!mounted) {
      return;
    }

    if (applied == 0 && failed > 0) {
      showAppSnackBar(context, adminUiL10n().adminExclusionsFailed);
      return;
    }

    if (failed > 0) {
      showAppSnackBar(
        context,
        'Применено $applied из ${hit.length}: часть исключений не сохранена',
      );
      return;
    }

    showAppSnackBar(
      context,
      allExcluded
          ? adminUiL10n().adminExclusionsRemoved(applied)
          : adminUiL10n().adminExclusionsAdded(applied),
    );
  }

  /// Сброс всего оформления: текст остаётся, все диапазоны
  /// (жирный/красный/курсив) снимаются — «чистый» текст.
  void _clearStyles() {
    if (_controller.spans.isEmpty) {
      return;
    }

    _controller.pushHistory();

    setState(() {
      _controller.spans = const [];
      _lastSelection = null;
    });
  }

  /// Отмена последней правки (кнопка / Ctrl+Z).
  void _undo() {
    if (!_controller.canUndo) {
      return;
    }

    setState(() {
      _controller.undo();
      // Undo меняет текст и selection программно: запомненное
      // выделение (_lastSelection) могло относиться к прежней длине
      // текста — без сброса стиль при следующем тапе улетал бы на
      // чужие позиции.
      _lastSelection = null;
    });
  }

  /// Возврат отменённой правки (кнопка / Ctrl+Shift+Z, Ctrl+Y).
  void _redo() {
    if (!_controller.canRedo) {
      return;
    }

    setState(() {
      _controller.redo();

      _lastSelection = null;
    });
  }

  bool _spansEqual(List<RichSpan> a, List<RichSpan> b) {
    if (a.length != b.length) {
      return false;
    }

    for (var i = 0; i < a.length; i++) {
      if (a[i].start != b[i].start ||
          a[i].end != b[i].end ||
          a[i].bold != b[i].bold ||
          a[i].italic != b[i].italic ||
          a[i].red != b[i].red ||
          a[i].blue != b[i].blue) {
        return false;
      }
    }

    return true;
  }

  Future<bool> _save() async {

    // Режим «Деплой» — только просмотр: правки уходят в ветку
    // content-edits, поверх опубликованной версии не сохраняем.
    if (_isDeploy) {
      showAppSnackBar(
        context,
        adminUiL10n().adminDeploySaveBlockedSnack,
      );

      return false;
    }

    // Полный текст статьи = rich-текст с собранной разметкой + квиз
    // (из формы «Квиз»). Единственный источник правды — БД Frankfurt:
    // статья и название уходят в content_meta выбранного языка.
    final newText = _combinedText();

    final newTitle = _titleController.text.trim();

    final stressService = ref.read(stressDbServiceProvider);

    // TASK N2: план записи ударений и вопрос владельцу — ДО спиннера:
    // диалог поверх «Сохранение…» выглядит как зависший интерфейс.
    StressSavePlan? stressPlan;

    var deleteUnmatched = false;

    if (stressService.isAvailable) {
      // Пропажу места в поле разделяем на ДВА случая. Явно убранную
      // окраску удаляем, а место, чьё слово не сопоставилось с текстом
      // (правка текста, дрейф «ё», дефис, перенос), не удаляем молча —
      // спрашиваем владельца.
      stressPlan = planStressSave(
        plain: _controller.plainText,
        spans: _controller.cleanSpans,
        savedPlaces: _savedPlaces,
        island: widget.islandId,
        poi: widget.poiId,
        lang: _lang,
      );

      if (stressPlan.needsConfirmation) {
        final decision = await _confirmUnmatchedStress(stressPlan.unmatched);

        // Отмена — ничего не пишем: частичное сохранение хуже отсутствия.
        if (decision == null) {
          return false;
        }

        deleteUnmatched = decision == _kStressUnmatchedDelete;
      }
    }

    setState(() {
      _saving = true;
    });

    try {

// ЭТАП 5 + «БД — источник правды»: сначала синхронизируем БД
// (ударения выбранного языка, предложения, статья), коммит в git —
// только для очереди переименований манифестов.
final contentDb = ref.read(contentDbServiceProvider);

final plan = stressPlan;

if (plan != null) {
  for (final place in plan.toUpsert) {
    await stressService.upsertPlace(place);
  }

  for (final place in plan.toDelete) {
    await stressService.deletePlace(place);
  }

  if (deleteUnmatched) {
    for (final place in plan.unmatched) {
      await stressService.deletePlace(place);
    }
  }

  // Несопоставленные места остаются в БД и в панели: владелец не просил
  // их удалять, просто слово сейчас не находится в тексте.
  _savedPlaces = [
    ...plan.toUpsert,
    if (!deleteUnmatched) ...plan.unmatched,
  ];

  _panelPlaces = _savedPlaces;
}

// БД — единственный канал записи: без него сохранение невозможно,
// молча «успешно» ничего не делаем (решение владельца).
if (!contentDb.isAvailable) {
throw const AdminUserException(AdminErrorCode.contentDbUnavailable);
}

// Статья и название точки — в content_meta выбранного языка.
// Текст статьи хранится ЧИСТЫМ: маркеры ударений не дублируются в
// тексте, метки генерируются из stress_places при отображении.
await contentDb.putArticle(
widget.islandId ,
widget.poiId ,
_lang ,
title:
newTitle.isNotEmpty ? newTitle : null ,
text:
stripStressMarkers(newText) ,
);

// Предложения правки — в sentence_content того же языка: у НОВОЙ
// точки их ещё нет в БД, но сохранить надо (сохраняем аудио и
// длительность тех предложений, чей текст не менялся).
await contentDb.putSentences(_mergeSentenceRows(newText));

// Очередь правок имён (манифесты) — единственное, что ещё уходит
// коммитом: тексты статей и описания в git НЕ пишутся вообще
// (решение владельца: БД — источник текстов).
final pending = ref.read(pendingRenamesProvider);

if (pending.isNotEmpty) {
  final files = [
    for (final entry in pending.entries)
      GhCommitFile(path: entry.key, content: entry.value),
  ];

  await ref.read(githubContentServiceProvider).commitFiles(
    files,
    'Правка манифестов ${widget.poiId} (${widget.islandId}) из админ-панели',
  );
}

      if (mounted) {
        showAppSnackBar(
          context,
          adminUiL10n().adminSaveSuccess,
        );
      }

      ref.read(pendingRenamesProvider.notifier).clear();

      // Сохранено — черновик больше не нужен.
      AppSettings().remove(_draftKey);

      _draftRestored = false;

      // Успех — новая загруженная версия, правок больше нет.
      _savedText = _controller.plainText;

      _savedSpans = _controller.cleanSpans;

      _savedTitle = newTitle;

      _savedQuiz = _quizRaw;

      _dirty = false;
      _lastControllerText = _controller.text;
      _lastTitleText = _titleController.text;

      if (mounted) {
        setState(() {});
      }
    } catch (e) {

      if (mounted) {
        showAppSnackBar(
          context,
          adminUiL10n().adminSaveError(adminErrorText(adminUiL10n(), e)),
        );
      }

      return false;
    } finally {

      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }

    return true;
  }

  @override
  Widget build(BuildContext context) {

    final palette = AppPalette.of(context);

    if (_loading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final loadError = _loadError;

    if (loadError != null) {
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: StatePlaceholder(
            icon: LucideIcons.cloudOff,
            title: adminUiL10n().adminLoadErrorTitle,
            description: adminErrorText(
              adminUiL10n(),
              _error ?? loadError,
            ),
          ),
        ),
      );
    }

    final width = MediaQuery.sizeOf(context).width;

    final wide = width >= 900;

    return PopScope(
      // Несохранённые правки: системный «Назад»/уход со страницы
      // спрашивает, что делать (пункт 3 замечаний Sonnet).
      canPop: !_isDirty,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !_isDirty) {
          return;
        }

        _confirmDiscard();
      },
      child: Scaffold(
      backgroundColor: palette.surface,
      drawer: wide
          ? null
          : Drawer(
              // На очень узких телефонах 340 шире экрана — дефолт (304).
              width: width < 400 ? null : 340,
              child: AdminOutline(
                currentIslandId: widget.islandId,
                currentPoiId: widget.poiId,
              ),
            ),
      // Верхняя строка редактора — ОДНА (требование владельца):
      // заголовок точки, источник, режимы и статус одним блоком,
      // без пустых полей между шапкой и текстом.
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildEditorHeader(),
          Expanded(
            child: wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 320,
                        child: AdminOutline(
                          currentIslandId: widget.islandId,
                          currentPoiId: widget.poiId,
                        ),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(child: _buildBody()),
                    ],
                  )
                : _buildBody(),
          ),
        ],
      ),
      ),
    );
  }

  /// Единая верхняя строка редактора (требование владельца): заголовок
  /// точки, источник, режимы и статус — одной строкой, без пустых полей
  /// между шапкой и текстом. На узком экране строка прокручивается вбок,
  /// кнопки действий остаются на месте; переключатель источника и
  /// «Обновить с сервера» уезжают в отдельный ряд под шапкой (TASK
  /// FIX-BUTTON) — в прокручиваемой строке они были недоступны.
  /// Плашка источника: БД Frankfurt — единственный источник статьи
  /// (решение владельца), суффикс — восстановленный черновик браузера.
  String _sourceChipLabel(AppLocalizations l10n) {
    final base = l10n.adminSourceDb;

    return _hasLocalDraft ? '$base + ${l10n.adminSourceLocalDraft}' : base;
  }

  Widget _buildEditorHeader() {
    final palette = AppPalette.of(context);

    final media = MediaQuery.of(context);

    final wide = media.size.width >= 900;

    final poi = ref
        .watch(poisFamily(widget.islandId))
        .value
        ?.where((p) => p.id == widget.poiId)
        .firstOrNull;

    // Заголовок не должен съедать строку: длинное имя обрезается.
    final titleMaxWidth =
        media.size.width * 0.5 < 240 ? media.size.width * 0.5 : 240.0;

    final header = Container(
      key: const Key('admin-editor-header'),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(bottom: BorderSide(color: palette.outlineVariant)),
      ),
      padding: EdgeInsets.fromLTRB(12, media.padding.top + 4, 12, 4),
      child: Row(
        children: [

          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [

                  // Оглавление на телефоне живёт в Drawer — кнопка
                  // открытия раньше была «гамбургером» от AppBar.
                  if (!wide)
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: IconButton(
                        tooltip: adminUiL10n().adminOpenNavTooltip,
                        onPressed: () => Scaffold.of(context).openDrawer(),
                        icon: const Icon(LucideIcons.menu),
                      ),
                    ),

                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: titleMaxWidth),
                    child: Text(
                      poi?.title ?? widget.poiId,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.h3,
                    ),
                  ),

                  const SizedBox(width: AppSpace.xs),

                  // Откуда пришёл текст — видно всегда.
                  if (_fromDb)
                    _SourceChip(label: _sourceChipLabel(adminUiL10n())),

                  const SizedBox(width: AppSpace.xs),

                  // Источник текста на широком экране живёт в строке;
                  // на узком переехал в ряд под шапкой (_buildSourceActions).
                  if (wide) _buildSourceSwitcher(),

                  const SizedBox(width: AppSpace.xs),
                  _buildModeSwitcher(),

                  if (wide) const SizedBox(width: AppSpace.xs),

                  // «Обновить с сервера» — повторная загрузка текста
                  // текущей точки из выбранного источника. На широком
                  // экране живёт в конце прокручиваемой части; на узком
                  // переехала в ряд под шапкой (_buildSourceActions).
                  // Явное нажатие = запрос СЕРВЕРНОЙ версии: черновик
                  // этого браузера отбрасывается (TASK FIX-RELOAD).
                  if (wide) _reloadButton(),
                ],
              ),
            ),
          ),

          // Очередь переименований видима: бейдж-счётчик, тап —
          // панель «Изменения» (A3 замечаний Sonnet).
          const SizedBox(
            width: 44,
            height: 44,
            child: _PendingQueueButton(),
          ),

          const SizedBox(width: AppSpace.xs),

          // Переключатель языка КОНТЕНТА админки (ru/en/tr). Три чипа
          // держим узкими (AppChip.compact), иначе они отъедают ширину у
          // прокручиваемой части и режимы («Текст/Квиз/Просмотр») вместе
          // с названием точки уезжают под них.
          const AdminLanguageSwitcher(),

          // Метаданные текущей точки (название, координаты, категория).
          SizedBox(
            width: 44,
            height: 44,
            child: IconButton(
              tooltip: adminUiL10n().adminPoiPropertiesTooltip,
              onPressed: () => showEditPoiMetaDialog(
                        context,
                        ref,
                        widget.islandId,
                        widget.poiId,
                      ),
              icon: const Icon(LucideIcons.settings2),
            ),
          ),

        ],
      ),
    );

    if (wide) {
      return header;
    }

    // Узкий экран (<900): переключатель источника и «Обновить с
    // сервере» — отдельный ряд ПОД шапкой с полными подписями
    // (TASK FIX-BUTTON): в прокручиваемой строке они уезжали за край
    // и оставались недоступны без горизонтальной прокрутки.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        _buildSourceActions(),
      ],
    );
  }

  /// Ряд под шапкой на узком экране (<900): переключатель источника
  /// («Черновик / Деплой») и «Обновить с сервера» с полными подписями.
  /// Wrap переносит контролы на вторую строку, когда текст крупный
  /// (textScale 1.6 на 320 px), — обрезки и прокрутки нет.
  Widget _buildSourceActions() {
    final palette = AppPalette.of(context);

    return Container(
      key: const Key('admin-source-actions'),
      decoration: BoxDecoration(
        color: palette.surface,
        border: Border(bottom: BorderSide(color: palette.outlineVariant)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: Wrap(
        spacing: AppSpace.xs,
        runSpacing: AppSpace.xs,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          _buildSourceSwitcher(),
          _reloadButton(),
        ],
      ),
    );
  }

  /// «Обновить с сервера» — повторная загрузка текста текущей точки из
  /// выбранного источника. Явное нажатие = запрос СЕРВЕРНОЙ версии:
  /// черновик этого браузера отбрасывается (TASK FIX-RELOAD).
  Widget _reloadButton() {

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: OutlinedButton.icon(
        key: const Key('admin-reload'),
        onPressed: (_loading || _reloading)
            ? null
            : () => _reloadFromServer(discardLocalDraft: true),
        icon: _reloading
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(LucideIcons.refreshCw),
        label: Text(adminUiL10n().adminReloadButton),
      ),
    );
  }

  /// Переключатель источника текста: «Черновик» (ветка правок) /
  /// «Деплой» (опубликованная ветка main, только просмотр).
  Widget _buildSourceSwitcher() {

    return SegmentedButton<AdminEditorSource>(
      key: const Key('admin-source-switch'),
      segments: <ButtonSegment<AdminEditorSource>>[
        ButtonSegment(
          value: AdminEditorSource.draft,
          label: Text(adminUiL10n().adminSourceDraft),
        ),
        ButtonSegment(
          value: AdminEditorSource.deploy,
          label: Text(adminUiL10n().adminSourceDeploy),
        ),
      ],
      selected: {_source},
      onSelectionChanged: (selection) => _switchSource(selection.first),
    );
  }

  /// Переключатель режимов редактора: подписанные сегменты — часть
  /// единой верхней строки (_buildEditorHeader).
  Widget _buildModeSwitcher() {

    final l10n = adminUiL10n();

    // На широком экране у сегментов только подписи: в единой шапке
    // (требование владельца) вместе с переключателем языка RU|EN
    // иконки не влезают — «Просмотр» уезжал бы за край без прокрутки.
    final wide = MediaQuery.sizeOf(context).width >= 900;

    ButtonSegment<_EditorMode> segment(
      _EditorMode mode,
      IconData? icon,
      String label,
    ) =>
        ButtonSegment(
          value: mode,
          icon: wide ? null : Icon(icon),
          label: Text(label),
        );

    return SegmentedButton<_EditorMode>(
      // На широком экране — плотнее: в единой шапке вместе с
      // переключателем языка RU|EN каждый сэкономленный пиксель
      // держит сегменты видимыми без горизонтальной прокрутки.
      style: wide
          ? SegmentedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 8),
            )
          : null,
      segments: <ButtonSegment<_EditorMode>>[
        segment(_EditorMode.text, LucideIcons.pencil, l10n.adminModeText),
        segment(_EditorMode.quiz, LucideIcons.circleHelp, l10n.adminModeQuiz),
        segment(_EditorMode.preview, LucideIcons.eye, l10n.adminModePreview),
        segment(_EditorMode.diff, LucideIcons.gitCompareArrows, l10n.adminModeDiff),
      ],
      selected: {_mode},
      onSelectionChanged: (selection) {
        _setMode(selection.first);
      },
    );
  }

  Widget _buildBody() {

    final narrow = MediaQuery.sizeOf(context).width < 900;

    return Column(
      children: [

        // Новая точка: статьи в content_meta ещё нет — пишем первую
        // версию, она создастся при сохранении (фолбэков на git/бандл
        // нет, поэтому вместо чужого текста — честная плашка).
        if (_missingInDb)
          Padding(
            key: const Key('admin-missing-in-db'),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: NoticeBanner(
              variant: NoticeBannerVariant.info,
              icon: LucideIcons.filePlus,
              title: adminUiL10n().adminMissingInDbTitle,
              message: adminUiL10n().adminMissingInDbBody,
            ),
          ),

        // Режим «Деплой» — только просмотр: правки и сохранение
        // недоступны, опубликованную версию из админки не менять.
        if (_isDeploy)
          Padding(
            key: const Key('admin-deploy-banner'),
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: NoticeBanner(
              variant: NoticeBannerVariant.warning,
              icon: LucideIcons.eyeOff,
              title: adminUiL10n().adminDeployBannerTitle,
              message: adminUiL10n().adminDeployBannerBody,
            ),
          ),

        // Заголовок точки, источник, режимы и статус живут в единой
        // верхней строке (_buildEditorHeader) — здесь только редактор
        // и нижний ряд кнопок.
        Expanded(
          child: switch (_mode) {
            _EditorMode.text => _buildTextEditor(),
            _EditorMode.quiz => _buildQuizEditor(),
            _EditorMode.preview => _buildPreview(),
            _EditorMode.diff => _buildDiff(),
          },
        ),

        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(AppSpace.s),
            // Телефон: Row с Spacer переполняется — кнопки стилей
            // без подписей (иконки 48), ряд собирается Wrap'ом и
            // переносится на вторую строку, а не наезжает.
            // Деплой: подпись заблокированного сохранения длиннее
            // «Сохранить» — на широком экране Row с Spacer не влезает,
            // поэтому и там собираем Wrap (переносится, а не наезжает).
            child: (!narrow && !_isDeploy)
                // Левая группа — Wrap внутри Expanded: с чипом
                // «Исключено из TR» ряд не влезает в 1280 px и
                // переносится, кнопка «Сохранить» остаётся справа.
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [

                      if (_mode == _EditorMode.text) ...[

                        ExcludeFocus(
                          child: OutlinedButton.icon(
                            onPressed: _isDeploy ? null : () => _applyStyle(red: true),
                            icon: Icon(
                              LucideIcons.highlighter,
                              color: AppColors.redTextOf(Theme.of(context).brightness),
                            ),
                            label: Text(adminUiL10n().adminStyleRed),
                          ),
                        ),

                        const SizedBox(width: AppSpace.xs),

                        ExcludeFocus(
                          child: OutlinedButton.icon(
                            onPressed: _isDeploy ? null : () => _applyStyle(blue: true),
                            icon: Icon(
                              LucideIcons.bold,
                              color: AppColors.blueTextOf(Theme.of(context).brightness),
                            ),
                            label: Text(adminUiL10n().adminStyleBlue),
                          ),
                        ),

                        const SizedBox(width: AppSpace.xs),

                        ExcludeFocus(
                          child: OutlinedButton.icon(
                            onPressed: _controller.spans.isEmpty ? null : _clearStyles,
                            icon: const Icon(LucideIcons.eraser),
                            label: Text(adminUiL10n().adminStyleReset),
                          ),
                        ),

                        const SizedBox(width: AppSpace.xs),

                        ExcludeFocus(
                          child: IconButton(
                            tooltip: adminUiL10n().adminUndoTooltip,
                            onPressed:
                                _controller.canUndo ? () => _undo() : null,
                            icon: const Icon(LucideIcons.undo2),
                          ),
                        ),

                        ExcludeFocus(
                          child: IconButton(
                            tooltip: adminUiL10n().adminRedoTooltip,
                            onPressed:
                                _controller.canRedo ? () => _redo() : null,
                            icon: const Icon(LucideIcons.redo2),
                          ),
                        ),

                        const SizedBox(width: AppSpace.xs),

                        ExcludeFocus(
                          child: IconButton(
                            key: const Key('admin-audio-open'),
                            tooltip: adminUiL10n().adminAudioTooltip,
                            onPressed: _openAudioSheet,
                            icon: const Icon(LucideIcons.headphones),
                          ),
                        ),

                        if (_exclusionsEnabled)
                        ExcludeFocus(
                          child: IconButton(
                            key: const Key('admin-exclusions-toggle'),
                            tooltip: _exclusionsLoadFailed
                                ? 'Исключения не загружены — состояние неизвестно'
                                : adminUiL10n().adminExclusionsTooltip,
                            onPressed: (_isDeploy || _exclusionsBusy)
                                ? null
                                : _toggleExclusions,
                            icon: _exclusionsBusy
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(LucideIcons.eyeOff),
                          ),
                        ),

                        if (_exclusionsEnabled && _excludedSentences.isNotEmpty)
                          Chip(
                            key: const Key('admin-exclusions-count'),
                            label: Text(
                              adminUiL10n()
                                  .adminExclusionsCount(_excludedSentences.length),
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                          ],
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpace.xs),
                      _buildSaveButton(),
                    ],
                  )
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [

                      if (_mode == _EditorMode.text) ...[
                        ExcludeFocus(
                          child: IconButton(
                            tooltip: adminUiL10n().adminStyleRedTooltip,
                            onPressed: _isDeploy ? null : () => _applyStyle(red: true),
                            icon: Icon(
                              LucideIcons.highlighter,
                              color: AppColors.redTextOf(Theme.of(context).brightness),
                            ),
                          ),
                        ),

                        ExcludeFocus(
                          child: IconButton(
                            tooltip: adminUiL10n().adminStyleBlueTooltip,
                            onPressed: _isDeploy ? null : () => _applyStyle(blue: true),
                            icon: Icon(
                              LucideIcons.bold,
                              color: AppColors.blueTextOf(Theme.of(context).brightness),
                            ),
                          ),
                        ),

                        ExcludeFocus(
                          child: IconButton(
                            tooltip: adminUiL10n().adminStyleResetTooltip,
                            onPressed: _controller.spans.isEmpty ? null : _clearStyles,
                            icon: const Icon(LucideIcons.eraser),
                          ),
                        ),

                        ExcludeFocus(
                          child: IconButton(
                            tooltip: adminUiL10n().adminUndoTooltip,
                            onPressed:
                                _controller.canUndo ? () => _undo() : null,
                            icon: const Icon(LucideIcons.undo2),
                          ),
                        ),

                        ExcludeFocus(
                          child: IconButton(
                            tooltip: adminUiL10n().adminRedoTooltip,
                            onPressed:
                                _controller.canRedo ? () => _redo() : null,
                            icon: const Icon(LucideIcons.redo2),
                          ),
                        ),

                        ExcludeFocus(
                          child: IconButton(
                            key: const Key('admin-audio-open'),
                            tooltip: adminUiL10n().adminAudioTooltip,
                            onPressed: _openAudioSheet,
                            icon: const Icon(LucideIcons.headphones),
                          ),
                        ),

                        if (_exclusionsEnabled)
                        ExcludeFocus(
                          child: IconButton(
                            key: const Key('admin-exclusions-toggle'),
                            tooltip: _exclusionsLoadFailed
                                ? 'Исключения не загружены — состояние неизвестно'
                                : adminUiL10n().adminExclusionsTooltip,
                            onPressed: (_isDeploy || _exclusionsBusy)
                                ? null
                                : _toggleExclusions,
                            icon: _exclusionsBusy
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(LucideIcons.eyeOff),
                          ),
                        ),

                        if (_exclusionsEnabled && _excludedSentences.isNotEmpty)
                          Chip(
                            key: const Key('admin-exclusions-count'),
                            label: Text(
                              adminUiL10n()
                                  .adminExclusionsCount(_excludedSentences.length),
                            ),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],

                      _buildSaveButton(),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildSaveButton() {

    // В режиме деплоя кнопка остаётся видимой, но заблокирована:
    // молча исчезающая «Сохранить» выглядела бы поломкой.
    if (_isDeploy) {
      return Tooltip(
        key: const Key('admin-save-blocked'),
        message: adminUiL10n().adminSaveBlockedTooltip,
        child: FilledButton.icon(
          onPressed: null,
          icon: const Icon(LucideIcons.lock),
          label: Text(adminUiL10n().adminSaveBlockedButton),
        ),
      );
    }

    return FilledButton.icon(
      onPressed: _saving ? null : _save,
      icon: _saving
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
              ),
            )
          : const Icon(LucideIcons.upload),
      label: Text(adminUiL10n().adminSaveButton),
    );
  }

  Widget _buildTextEditor() {
    final wide = MediaQuery.sizeOf(context).width >= 900;

    // Аудио предложений -- ОТДЕЛЬНЫМ блоком СПРАВА от текста (широкий
    // экран): админ читает предложение и тут же прослушивает файл с
    // тем же номером. На телефоне блок не влезает -- там он открывается
    // кнопкой «Аудио» шторкой (_openAudioSheet).
    final audioPanel = AdminAudioPanel(
      sentences: parseSentences(_controller.plainText),
      paths: _sentencePaths(),
      onError: (message) => showAppSnackBar(context, message),
      manifestSource: _loadSentenceManifest,
    );

    final editor = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [

        // Название точки — правится вместе с текстом.
        TextField(
          key: const Key('admin-title-field'),
          controller: _titleController,
          style: AppText.h3,
          readOnly: _isDeploy,
          decoration: InputDecoration(
            isDense: true,
            border: const OutlineInputBorder(),
            labelText: adminUiL10n().adminTitleFieldLabel,
          ),
        ),

        const SizedBox(height: AppSpace.xs),

        // Панель выделенных слов: живой список из диапазонов
        // rich-модели — слово появляется сразу после «Красный»/«Синий»,
        // две строки (красные сверху, синие снизу), номер предложения
        // (= имя файла озвучки) — бейджем перед словом.
        HighlightedWordsPanel(
          redWords: panelWordRefs(StressColor.red),
          blueWords: panelWordRefs(StressColor.blue),
        ),

        Expanded(
          child: Shortcuts(
            shortcuts: _formatShortcuts,
            child: Actions(
              actions: {
                _StyleIntent: CallbackAction<_StyleIntent>(
                  onInvoke: (intent) {
                    _applyStyle(red: intent.red, blue: intent.blue);
                    return null;
                  },
                ),
                // Ctrl+S / Cmd+S — сохранить правку (A3).
                _SaveIntent: CallbackAction<_SaveIntent>(
                  onInvoke: (intent) {
                    if (!_saving && !_isDeploy) {
                      _save();
                    }
                    return null;
                  },
                ),
                _UndoIntent: CallbackAction<_UndoIntent>(
                  onInvoke: (intent) {
                    _undo();
                    return null;
                  },
                ),
                _RedoIntent: CallbackAction<_RedoIntent>(
                  onInvoke: (intent) {
                    _redo();
                    return null;
                  },
                ),
              },
              child: TextField(
                key: const Key('admin-text-field'),
                controller: _controller,
                maxLines: null,
                expands: true,
                readOnly: _isDeploy,
                keyboardType: TextInputType.multiline,
                style: AppText.body.copyWith(height: 1.5),
                decoration: InputDecoration(
                  border: const OutlineInputBorder(),
                  hintText: adminUiL10n().adminTextFieldHint,
                ),
              ),
            ),
          ),
        ),
        ],
    );

    if (!wide) {
      // Телефон: аудио -- шторкой по кнопке «Аудио» (фиксированный
      // блок справа/снизу ломал раскладку на textScale 1.6).
      return Padding(
        padding: const EdgeInsets.all(AppSpace.s),
        child: editor,
      );
    }

    return Padding(
      padding: const EdgeInsets.all(AppSpace.s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: editor),
          const SizedBox(width: AppSpace.s),
          SizedBox(width: 380, child: audioPanel),
        ],
      ),
    );
  }

  /// Шторка «Аудио предложений» (телефон): тот же список файлов с
  /// номерами и прослушиванием, что и колонка на широком экране.
  Future<void> _openAudioSheet() async {
    await showAppBottomSheet(
      context,
      title: adminUiL10n().adminAudioSheetTitle,
      maxHeightFactor: 0.8,
      // Список скроллится сам — панель со своей прокруткой.
      expandBody: true,
      builder: (sheetContext) {
        return AdminRuLocale(
          child: AdminAudioPanel(
            sentences: parseSentences(_controller.plainText),
            paths: _sentencePaths(),
            onError: (message) => showAppSnackBar(context, message),
            manifestSource: _loadSentenceManifest,
          ),
        );
      },
    );
  }

  /// Сверка «текст ↔ аудио» через ТОТ ЖЕ источник, что и текст точки:
  /// ветка правок → main, и только если оба молчат — бандл.
  ///
  /// Мусор в ответе (HTML-фолбэк прокси) разбором отвергается, панель
  /// сама уйдёт на бандл; недоступность сверки она покажет как
  /// «соответствие не проверено», а не как разрешение играть молча.
  Future<String?> _loadSentenceManifest(String manifestPath) async {
    // Манифесты предложений в репозитории — только языка бандла: для
    // другого языка сверка сравнила бы русские слова с английским
    // текстом и ложно объявила бы «расхождение», заглушив прослушивание.
    if (_lang != kAdminRepoManifestLang) return null;

    try {
      final service = ref.read(githubContentServiceProvider);

      // В репозитории путь без префикса `assets/`.
      var repoPath = manifestPath.startsWith('assets/')
          ? manifestPath.substring('assets/'.length)
          : manifestPath;

      // Путь аудио из БД — это URL audio-store с локалью в начале
      // (`…/audio-store/<locale>/<регион>/<локация>/…`): манифест
      // предложений лежит в репозитории там же, но без локали и с
      // каталогом `audio/`.
      repoPath = repoSentenceManifestPath(repoPath) ?? repoPath;

      final file = await service.fetchFile(repoPath);

      return file?.content;
    } catch (error) {
      AppLogger.warning(
        '[AdminEditor] манифест предложений не загружен: $error',
      );
      return null;
    }
  }

  /// Пути файлов-предложений точки (посегментная озвучка).
  ///
  /// Берём из sentence_content БД: число файлов и способ озвучки —
  /// актуальные. Пусто — точка озвучена единым файлом или не озвучена.
  List<String> _sentencePaths() {
    // Аудио того же языка, что и текст: пути из sentence_content БД.
    if (_dbSentences.isNotEmpty) {
      return [
        for (final row in _dbSentences)
          if (row.audioPath != null && row.audioPath!.isNotEmpty)
            dbAudioUrl(row.audioPath!),
      ];
    }

    // poi.json в редакторе больше не грузится: пути предложений —
    // только из sentence_content БД (решение владельца).
    return const [];
  }

  /// Строка варианта ответа: радио «верный» + поле текста + удаление.
  ///
  /// Радио живёт внутри [RadioGroup] из редактора квиза
  /// (Flutter 3.32+: groupValue/onChanged у [Radio] устарели).
  Widget _quizOptionRow(int i) {
    return Padding(
      key: Key('quiz-option-row-$i'),
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Tooltip(
            message: adminUiL10n().adminQuizCorrect,
            child: Radio<int>(
              key: Key('quiz-correct-$i'),
              value: i,
            ),
          ),
          Expanded(
            child: TextField(
              key: Key('quiz-option-$i'),
              controller: _quizOptions[i],
              readOnly: _isDeploy,
              onChanged: (_) => _applyQuiz(),
              decoration: InputDecoration(
                isDense: true,
                border: const OutlineInputBorder(),
                labelText: adminUiL10n().adminQuizOptionLabel(i + 1),
              ),
            ),
          ),
          IconButton(
            key: Key('quiz-remove-option-$i'),
            onPressed: _quizOptions.length <= 2
                ? null
                : () {
                    final removed = _quizOptions[i];
                    setState(() {
                      _quizOptions.removeAt(i);
                      if (_correctIndex == i) {
                        _correctIndex = 0;
                      } else if (_correctIndex > i) {
                        _correctIndex--;
                      }
                    });

                    // Контроллер отдаём кадру на размонтирование —
                    // dispose внутри setState роняет ещё живой TextField.
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      removed.dispose();
                    });

                    _applyQuiz();
                  },
            icon: const Icon(LucideIcons.x),
            tooltip: adminUiL10n().adminQuizRemoveOptionTooltip,
          ),
        ],
      ),
    );
  }

  Widget _buildQuizEditor() {

    final palette = AppPalette.of(context);

    return ListView(
      key: const ValueKey('quiz-editor'),
      padding: const EdgeInsets.all(AppSpace.s),
      children: [

        TextField(
          key: const Key('quiz-question'),
          controller: _quizQuestion,
          style: AppText.h3,
          readOnly: _isDeploy,
          onChanged: (_) => _applyQuiz(),
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: adminUiL10n().adminQuizQuestionLabel,
          ),
        ),

        const SizedBox(height: AppSpace.m),

        Text(
          adminUiL10n().adminQuizOptionsHeader,
          style: AppText.eyebrowMuted,
        ),

        const SizedBox(height: AppSpace.xs),

        RadioGroup<int>(
          groupValue: _correctIndex,
          onChanged: (value) {
            // Повторный тап по выбранному Radio шлёт null — выбор не
            // снимаем; деплой — только просмотр.
            if (_isDeploy || value == null) {
              return;
            }

            setState(() {
              _correctIndex = value;
            });

            _applyQuiz();
          },
          child: Column(
            children: [
              for (var i = 0; i < _quizOptions.length; i++) _quizOptionRow(i),
            ],
          ),
        ),

        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const Key('quiz-add-option'),
            onPressed: _isDeploy
                ? null
                : () {
              setState(() {
                _quizOptions.add(TextEditingController());
              });
            },
            icon: const Icon(LucideIcons.plus),
            label: Text(adminUiL10n().adminQuizAddOption),
          ),
        ),

        const SizedBox(height: AppSpace.m),

        TextField(
          key: const Key('quiz-note'),
          controller: _quizNote,
          minLines: 2,
          readOnly: _isDeploy,
          maxLines: 5,
          onChanged: (_) => _applyQuiz(),
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            labelText: adminUiL10n().adminQuizExplanationLabel,
            alignLabelWithHint: true,
          ),
        ),

        const SizedBox(height: AppSpace.xs),

        Text(
          adminUiL10n().adminQuizHint,
          style: AppText.caption.copyWith(color: palette.onSurfaceMuted),
        ),
      ],
    );
  }

  /// Просмотр = итоговая страница читателя (замечание владельца):
  /// статья И квиз вместе — ровно те же виджеты, что на странице
  /// POI (ExpandableText-абзацы + интерактивная QuizCard).
  Widget _buildPreview() {

    final blocks = parseMarkdownBlocks(_combinedText());

    return ListView(
      key: const ValueKey('admin-preview'),
      padding: const EdgeInsets.all(AppSpace.m),
      children: [
        for (final block in blocks)
          if (block is MdQuiz)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: QuizCard(quiz: block),
            )
          else
            SelectableText.rich(
              mdBlockTextSpan(block),
            ),
      ],
    );
  }

  /// Дифф «Было / Стало» (A3 замечаний Sonnet): сравнение с
  /// ЗАГРУЖЕННОЙ версией по абзацам. Изменённый абзац читается
  /// парой «− старый / + новый».
  Widget _buildDiff() {

    final palette = AppPalette.of(context);

    final oldText = _savedText;

    if (oldText == null) {
      return Center(child: Text(adminUiL10n().adminDiffOldNotLoaded));
    }

    if (!_isDirty) {
      return Center(child: Text(adminUiL10n().adminDiffNoChanges));
    }

    // Дифф — по ПОЛНОМУ тексту: статья и квиз вместе.
    final oldFull = applyQuizToText(
      oldText,
      _savedQuiz != null ? parseQuizBlock(_savedQuiz!) : null,
    );

    final rows = diffParagraphs(oldFull, _combinedText());

    return ListView(
      key: const ValueKey('admin-diff'),
      padding: const EdgeInsets.all(AppSpace.m),
      children: [
        for (final row in rows)
          if (row.kind != ParagraphDiffKind.same)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    row.kind == ParagraphDiffKind.added ? '+' : '−',
                    style: AppText.h3.copyWith(
                      color: row.kind == ParagraphDiffKind.added
                          ? palette.success
                          : palette.error,
                    ),
                  ),

                  const SizedBox(width: AppSpace.xs),

                  Expanded(
                    child: Text(
                      row.text,
                      style: AppText.body.copyWith(
                        color: row.kind == ParagraphDiffKind.added
                            ? palette.onSurface
                            : palette.onSurfaceMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

/// Бейдж «правка ещё не опубликована» — текст взят из ветки правок.

/// Плашка «откуда пришёл текст»: ветка правок `content-edits`,
/// опубликованный `main` или бандл приложения (локальная сборка
/// без токена) — плюс пометка восстановленного черновика.
class _SourceChip extends StatelessWidget {

  const _SourceChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {

    final palette = AppPalette.of(context);

    return Container(
      key: const Key('admin-source-chip'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: palette.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.sm),
        border: Border.all(color: palette.outlineVariant),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.gitBranch, size: 14, color: palette.onSurfaceMuted),
          const SizedBox(width: 6),
          // Обрезка одной строкой: плашка не должна растить высоту
          // единой верхней строки редактора.
          Flexible(
            child: Text(
              adminUiL10n().adminSourceLabelPrefix(label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.eyebrowMuted.copyWith(
                color: palette.onSurfaceMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PendingQueueButton extends ConsumerWidget {

  const _PendingQueueButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {

    final pending = ref.watch(pendingRenamesProvider);

    final palette = AppPalette.of(context);

    return IconButton(
      tooltip: adminUiL10n().adminPendingQueueTooltip,
      onPressed: () => _openPendingQueueSheet(context, ref),
      icon: Badge(
        isLabelVisible: pending.isNotEmpty,
        label: Text('${pending.length}'),
        backgroundColor: palette.accent,
        textColor: palette.accentOn,
        child: const Icon(LucideIcons.listTodo),
      ),
    );
  }
}

/// Панель «Изменения»: список поставленных в очередь правок
/// манифестов с кнопкой «Убрать» — публикуются кнопкой
/// «Сохранить» в редакторе единым коммитом.
Future<void> _openPendingQueueSheet(BuildContext context, WidgetRef ref) {
  return showAppBottomSheet(
    context,
    title: adminUiL10n().adminChangesTitle,
    maxHeightFactor: 0.6,
    builder: (sheetContext) {
      return AdminRuLocale(
        child: Consumer(
        builder: (context, ref, _) {
          final palette = AppPalette.of(context);

          final entries = ref.watch(pendingRenamesProvider).entries.toList();

          if (entries.isEmpty) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 24),
              child: Text(
                adminUiL10n().adminQueueEmpty,
                style: AppText.body.copyWith(color: palette.onSurfaceMuted),
              ),
            );
          }

          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final entry in entries)
                Padding(
                  key: ValueKey('pending-queue-${entry.key}'),
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              manifestName(entry.value) ?? entry.key,
                              style: AppText.body,
                            ),
                            Text(
                              entry.key,
                              style: AppText.caption.copyWith(
                                color: palette.onSurfaceMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        key: ValueKey('pending-remove-${entry.key}'),
                        tooltip: adminUiL10n().adminRemoveFromQueueTooltip,
                        onPressed: () {
                          ref
                              .read(pendingRenamesProvider.notifier)
                              .remove(entry.key);
                        },
                        icon: const Icon(LucideIcons.trash2),
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
        ),
      );
    },
  );
}

/// Контроллер rich-редактора: в text — ЧИСТЫЙ текст (без
/// звёздочек разметки), стили — отдельные диапазоны [spans],
/// рендерятся через buildTextSpan (замечание владельца 28.10:
/// «звёздочек вообще не должно быть», правка как в MS Word).
///
/// Правка текста сдвигает диапазоны по дельте вставки/удаления
/// (adjustSpans) — разметка «прилипает» к словам, как в текстовом
/// процессоре. В markdown собирается только [markdown] (сохранение,
/// просмотр, дифф).
/// Контроллер с живой разметкой: **жирный** и *курсив* рисуются
/// стилями, как в обычном редакторе; символы разметки остаются в
/// тексте (приглушены) — правка и сохранение markdown не ломаются.
/// Снимок состояния rich-поля для истории undo/redo:
/// чистый текст + стили + выделение.
typedef RichHistoryEntry = ({
  String text,
  List<RichSpan> spans,
  TextSelection selection,
});

class RichEditingController extends TextEditingController {

  RichEditingController({super.text});

  /// Стили текущего текста; меняются кнопками/Ctrl+B/I.
  List<RichSpan> spans = <RichSpan>[];

  /// Номера предложений, исключённых из tr-TR: рисуются
  /// предупреждающим цветом (длина отрисовки не меняется).
  Set<int> excludedSentences = const {};

  /// true, пока идёт программная перенумерация предложений —
  /// такие изменения не попадают в историю undo.
  bool syncingNumbers = false;

  // --- история правок (undo/redo) ---

  final List<RichHistoryEntry> _undoStack = [];

  final List<RichHistoryEntry> _redoStack = [];

  DateTime? _lastHistoryPush;

  /// Быстрый ввод (пауза < 700 мс между правками) склеивается
  /// в одну точку undo — отменяется «пачкой», а не по букве.
  static const _burstWindow = Duration(milliseconds: 700);

  static const _maxHistory = 200;

  RichHistoryEntry get _snapshot => (
        text: text,
        spans: List<RichSpan>.of(spans),
        selection: selection,
      );

  bool get canUndo => _undoStack.isNotEmpty;

  bool get canRedo => _redoStack.isNotEmpty;

  /// Явный снимок перед дискретной правкой (кнопка стиля,
  /// т.к. она меняет только spans, не текст).
  void pushHistory() {
    _undoStack.add(_snapshot);

    if (_undoStack.length > _maxHistory) {
      _undoStack.removeAt(0);
    }

    _redoStack.clear();

    _lastHistoryPush = DateTime.now();
  }

  void undo() {
    if (_undoStack.isEmpty) {
      return;
    }

    _redoStack.add(_snapshot);

    _restore(_undoStack.removeLast());
  }

  void redo() {
    if (_redoStack.isEmpty) {
      return;
    }

    _undoStack.add(_snapshot);

    _restore(_redoStack.removeLast());
  }

  /// Только для тестов: «состарить» последнюю запись истории,
  /// чтобы следующая правка не склеилась в ту же пачку.
  void debugExpireBurst() {
    _lastHistoryPush = DateTime.now().subtract(const Duration(seconds: 5));
  }

  void _restore(RichHistoryEntry entry) {
    _lastHistoryPush = null;

    // super.value — чтобы не зайти в наш set value и не пушить историю.
    // Перенумерация на время восстановления выключена: спаны из снимка
    // привязаны к его нумерации, повторная перенумерация их сдвинет.
    syncingNumbers = true;
    try {
      super.value = TextEditingValue(
        text: entry.text,
        selection: entry.selection,
      );
    } finally {
      syncingNumbers = false;
    }

    spans = List<RichSpan>.of(entry.spans);
  }

  @override
  set value(TextEditingValue newValue) {
    final old = text;

    final oldSpans = List<RichSpan>.of(spans);

    final oldSelection = selection;

    super.value = newValue;

    if (old != text) {
      // Редактирование текста: диапазоны сдвигаются за правкой.
      spans = adjustSpans(spans, old, text);

      // Перенумерация предложений — не правка пользователя:
      // снимок в историю не кладём.
      if (syncingNumbers) {
        return;
      }

      // Снимок ДО правки — в undo; серию быстрых правок склеиваем.
      final now = DateTime.now();

      final inBurst = _lastHistoryPush != null &&
          now.difference(_lastHistoryPush!) < _burstWindow;

      if (!inBurst) {
        _undoStack.add(
          (text: old, spans: oldSpans, selection: oldSelection),
        );

        if (_undoStack.length > _maxHistory) {
          _undoStack.removeAt(0);
        }

        _redoStack.clear();

        _lastHistoryPush = now;
      }
    }
  }

  /// Markdown-текст файла: чистый текст + звёздочки из стилей.
  /// Заполнители номеров предложений в коммит не идут.
  String get markdown => serializeRich(plainText, cleanSpans);

  /// Чистый текст статьи (без невидимых заполнителей номеров).
  String get plainText => stripSentenceNumbers(text);

  /// Диапазоны стилей в координатах чистого текста.
  List<RichSpan> get cleanSpans => remapSpansToClean(text, spans);

  /// Загружает статью из markdown: снимает разметку в диапазоны.
  void setMarkdown(String raw) {
    final doc = parseRich(raw);

    text = doc.plain;

    spans = doc.spans;

    // Новый документ — новая история.
    _undoStack.clear();

    _redoStack.clear();

    _lastHistoryPush = null;
  }

  /// Границы прогонов заполнителей номеров в значении поля:
  /// [start, end) — ровно [kNumberDigits] символов на номер.
  List<(int, int)> _numberRuns() {
    final runs = <(int, int)>[];

    var i = 0;

    while (i < text.length) {
      if (text.codeUnitAt(i) == kNumberPlaceholder.codeUnitAt(0)) {
        final start = i;

        while (i < text.length &&
            text.codeUnitAt(i) == kNumberPlaceholder.codeUnitAt(0)) {
          i++;
        }

        runs.add((start, i));
      } else {
        i++;
      }
    }

    return runs;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = style ?? const TextStyle();

    // Номера предложений живут ВНУТРИ текста: прогоны заполнителей
    // рисуются синим жирным номером перед первым словом предложения.
    // Длины значения и отрисовки совпадают символ в символ (по
    // [kNumberDigits] знаков на номер) — курсор и выделение не съезжают.
    return _buildSegments(context, base, _numberRuns());
  }

  /// Собирает отрисовку из атомарных отрезков: границы — края
  /// диапазонов стилей и края прогонов номеров. Отрезок прогона
  /// превращается в номер, остальные — в текст со своими стилями.
  TextSpan _buildSegments(
    BuildContext context,
    TextStyle base,
    List<(int, int)> runs,
  ) {
    final numberStyle = base.copyWith(
      color: AppPalette.of(context).info,
      fontWeight: FontWeight.w800,
    );

    // Исключённое из tr-TR предложение: номер — предупреждающим
    // цветом с зачёркиванием (длина отрисовки та же).
    final excludedNumberStyle = base.copyWith(
      color: AppColors.alertInk,
      backgroundColor: AppColors.alertTint,
      fontWeight: FontWeight.w800,
      decoration: TextDecoration.lineThrough,
    );

    // Отступ после номера — letterSpacing'ом у ПОСЛЕДНЕЙ цифры:
    // добавить символ нельзя, длина отрисовки обязана совпадать со
    // значением поля символ в символ (иначе съезжает курсор).
    final numberTailStyle = numberStyle.copyWith(letterSpacing: 6);
    final excludedTailStyle = excludedNumberStyle.copyWith(letterSpacing: 6);

    // Пересекающиеся диапазоны рисуют один и тот же фрагмент дважды —
    // «текст копируется рядом». Раскладываем их на непересекающиеся
    // сегменты; результат уже отсортирован по start.
    final ordered = flattenRichSpans(text, spans);

    final cuts = <int>{0, text.length};

    for (final (start, end) in runs) {
      cuts.add(start);

      cuts.add(end);
    }

    for (final span in ordered) {
      cuts.add(_snapOutOfRuns(runs, span.start.clamp(0, text.length)));

      cuts.add(_snapOutOfRuns(runs, span.end.clamp(0, text.length)));
    }

    final points = cuts.toList()..sort();

    final children = <TextSpan>[];

    var runIndex = 0;

    for (var i = 0; i < points.length - 1; i++) {
      final from = points[i];

      final to = points[i + 1];

      if (to <= from) {
        continue;
      }

      // Отрезок прогона заполнителей — рисуем номер предложения.
      if (runIndex < runs.length &&
          from >= runs[runIndex].$1 &&
          to <= runs[runIndex].$2) {
        final number = '${runIndex + 1}'.padLeft(kNumberDigits, '0');

        final excluded = excludedSentences.contains(runIndex + 1);
        final headStyle = excluded ? excludedNumberStyle : numberStyle;
        final tailStyle = excluded ? excludedTailStyle : numberTailStyle;

        // Цифры номера плотно, отступ перед словом — у последней.
        children.add(
          TextSpan(
            text: number.substring(0, kNumberDigits - 1),
            style: headStyle,
          ),
        );

        children.add(
          TextSpan(
            text: number.substring(kNumberDigits - 1),
            style: tailStyle,
          ),
        );

        if (to == runs[runIndex].$2) {
          runIndex++;
        }

        continue;
      }

      // Обычный текст: стиль берём из диапазона, покрывающего отрезок.
      var segment = base;

      for (final span in ordered) {
        if (span.start <= from && to <= span.end) {
          // Ударная буква: жирный вес + свой цвет, БЕЗ подложки —
          // квадрат того же цвета владелец прочитал как «подсвечено
          // красным квадратом», а не как жирное начертание.
          final stress = span.red || span.blue;

          final stressColor = span.red
              ? AppColors.redTextOf(Theme.of(context).brightness)
              : AppColors.blueTextOf(Theme.of(context).brightness);

          segment = base.copyWith(
            fontWeight:
                stress ? FontWeight.w800 : (span.bold ? FontWeight.w700 : null),
            fontStyle: span.italic ? FontStyle.italic : null,
            color: stress ? stressColor : null,
            shadows: stress ? _stressOutline(stressColor) : null,
          );

          break;
        }
      }

      children.add(TextSpan(text: text.substring(from, to), style: segment));
    }

    return TextSpan(
      style: base,
      children: children.isEmpty ? [TextSpan(text: text)] : children,
    );
  }

  /// Очерк того же цвета утолщает штрих ударной буквы: у Ruda в
  /// бандле один вес (файл 700), поэтому w800 рисуется теми же
  /// глифами — настоящей разницы веса шрифтом не дать, а подложка-
  /// квадрат владельцу неугодна. Смещения ±0.6 px расширяют штрих на
  /// ~1 px и читаются как жирное начертание; метрики не меняют.
  List<Shadow> _stressOutline(Color color) => [
        Shadow(offset: const Offset(-0.6, 0), blurRadius: 0, color: color),
        Shadow(offset: const Offset(0.6, 0), blurRadius: 0, color: color),
        Shadow(offset: const Offset(0, -0.6), blurRadius: 0, color: color),
        Shadow(offset: const Offset(0, 0.6), blurRadius: 0, color: color),
      ];

  /// Толкает границу стиля изнутри прогона номеров наружу: номер не
  /// должен разрезаться пополам (длины отрисовки и значения равны).
  int _snapOutOfRuns(List<(int, int)> runs, int position) {
    for (final (start, end) in runs) {
      if (position > start && position < end) {
        return end;
      }
    }

    return position;
  }
}
