/// Метки ударений (U+0301) для озвучки по адресу из БД (`stress_places`).
///
/// Решение владельца 30.11.2026: красные/синие буквы видит ТОЛЬКО
/// администратор в админке — клиенту статья отдаётся обычным текстом,
/// поэтому покраски блоков статьи здесь нет и быть не должно. Осталось
/// единственное назначение модуля: метка U+0301 сразу после ударной
/// гласной для конвейера озвучки (та же математика в `tool/stress_marks.py`).
///
/// Нумерация предложений и границы слов — те же, что у озвучки
/// (`tool/voicy_voice.py`) и админки (`sentence_numbering.dart`):
/// абзац = физическая строка, предложения разделяются `.` `!` `?` `…`
/// с последующим пробелом, точка после одиночной буквы («г. Москва»)
/// концом предложения НЕ считается.
library;

import '../../../core/utils/sentence_splitter.dart';

/// Цвет ударной метки в БД.
enum StressMarkColor { red, blue }

/// Одно место ударения из БД: слово + номер предложения + цвет + буква.
class StressMark {
  const StressMark({
    required this.poi,
    required this.word,
    required this.sentence,
    required this.color,
    this.letter,
  });

  /// Точка (`poi-NN`) внутри локации.
  final String poi;

  final String word;

  /// Сквозной номер предложения — как у файлов озвучки `001.mp3`.
  final int sentence;

  final StressMarkColor color;

  /// Ударная гласная внутри слова (null — выделено всё слово).
  final String? letter;

  /// Цвет в имени API БД.
  String get colorName => color == StressMarkColor.blue ? 'blue' : 'red';

  /// Разбор одной записи массива `stress` ответа `/content/location`.
  /// Терпим к мусору: битая строка не должна ронять статью.
  static StressMark? fromJson(Object? raw) {
    if (raw is! Map<String, Object?>) return null;

    final poi = raw['poi'];
    final word = raw['word'];
    final sentence = raw['sentence'];

    if (poi is! String ||
        poi.isEmpty ||
        word is! String ||
        word.isEmpty ||
        sentence is! int) {
      return null;
    }

    final letter = raw['letter'];

    return StressMark(
      poi: poi,
      word: word,
      sentence: sentence,
      color:
          raw['color'] == 'blue' ? StressMarkColor.blue : StressMarkColor.red,
      letter: letter is String && letter.isNotEmpty ? letter : null,
    );
  }
}

/// Диапазон ударной буквы внутри [text] по месту [mark]: слово ищется
/// по границам слова без учёта регистра (первое вхождение), буква —
/// первое вхождение внутри слова (как `stressSpansFromPlaces` админки).
///
/// Возвращает null, если слово или буква не нашлись — место не
/// выражено в этом тексте и покраски не даёт.
(int, int)? _letterRange(String text, StressMark mark) {
  final lowerText = text.toLowerCase();
  final lowerWord = mark.word.toLowerCase();

  var idx = lowerText.indexOf(lowerWord);

  while (idx >= 0) {
    final beforeOk = idx == 0 || !isSentenceWordChar(text.codeUnitAt(idx - 1));
    final afterIdx = idx + mark.word.length;
    final afterOk =
        afterIdx >= text.length || !isSentenceWordChar(text.codeUnitAt(afterIdx));

    if (beforeOk && afterOk) break;

    idx = lowerText.indexOf(lowerWord, idx + 1);
  }

  if (idx < 0) return null;

  final letter = mark.letter;

  if (letter == null || letter.isEmpty) {
    return (idx, idx + mark.word.length);
  }

  final letterIndex = lowerWord.indexOf(letter.toLowerCase());

  if (letterIndex < 0) return (idx, idx + mark.word.length);

  final start = idx + letterIndex;

  return (start, start + letter.length);
}

/// Знак ударения (combining acute) — сразу после ударной гласной.
const String combiningAcute = '\u0301';

/// Диапазоны предложений всего текста со сквозной нумерации
/// (абзац = физическая строка, терминаторы `.` `!` `?` `…` с пробелом).
///
/// Сам алгоритм — единственный на проект, `sentence_splitter.dart`
/// (находка audit3-code №5): он же нумерует предложения в админке.
List<(int, int)> _sentencesOfText(String text) =>
    [for (final s in sentenceSpans(text)) (s.start, s.end)];

/// Текст с метками ударений (U+0301) по местам из БД: знак ставится
/// сразу после выделенной буквы внутри слова своего предложения.
///
/// Единый генератор для озвучки и сверки: раньше метки жили в поле
/// `sentence_content.marked`, теперь они вычисляются из `stress_places`
/// (решение владельца). Место без буквы или чьё слово не нашлось в своём
/// предложении метки не даёт — текст возвращается без изменений по нему.
/// LEGACY: только для тестов и обратной совместимости. В проде метки
/// ударения генерируются из инлайн-`+` в тексте (см. stress_markup.dart),
/// а не из stress_places. Не использовать в новом коде.
String applyStress(String text, List<StressMark> places) {
  if (places.isEmpty || text.isEmpty) return text;

  final sentences = _sentencesOfText(text);

  if (sentences.isEmpty) return text;

  // Вставки собираем и применяем с конца — смещения не плывут.
  final inserts = <int>[];

  for (final place in places) {
    if (place.sentence < 1 || place.sentence > sentences.length) continue;

    // Без буквы места метки нет: неизвестно, куда ставить знак.
    final letter = place.letter;
    if (letter == null || letter.isEmpty) continue;

    final range = sentences[place.sentence - 1];
    final sentenceText = text.substring(range.$1, range.$2);

    final hit = _letterRange(sentenceText, place);

    if (hit == null) continue;

    inserts.add(range.$1 + hit.$2);
  }

  if (inserts.isEmpty) return text;

  inserts.sort((a, b) => b.compareTo(a));

  var result = text;

  for (final at in inserts) {
    result = result.replaceRange(at, at, combiningAcute);
  }

  return result;
}
