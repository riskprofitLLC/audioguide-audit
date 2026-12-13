/// Нумерация предложений админки — ВНУТРИ текста поля.
///
/// Порядок и границы предложений — ТЕ ЖЕ, что у озвучки
/// (`tool/voicy_voice.py`): абзацы делятся по `\n`, предложения —
/// по `.` `!` `?` `…` с последующим пробелом, точка после одиночной
/// буквы («г. Москва») концом предложения не считается, счётчик
/// сквозной по всему тексту — как номера файлов 001.mp3 в озвучке.
///
/// Номер НЕ хранится в тексте статьи и не попадает в коммит: перед
/// каждым предложением в значение поля вставляются невидимые
/// заполнители [kNumberPlaceholder] ровно по числу знаков номера,
/// а отрисовка (`RichEditingController.buildTextSpan`) подставляет на
/// их место синий жирный номер. Длины значения и отрисовки совпадают
/// символ в символ — курсор и выделение не съезжают.
library;

import '../../../core/utils/sentence_splitter.dart';
import 'rich_text_model.dart';

/// Невидимый заполнитель номера в значении поля редактора.
const String kNumberPlaceholder = '\u200b';

/// Знаков в номере — как в именах файлов озвучки (`001.mp3`):
/// номер в тексте визуально совпадает с именем файла при сверке.
const int kNumberDigits = 3;

/// Номер предложения в виде имени файла озвучки (`012`): панель
/// выделенных слов и список аудио показывают один и тот же номер.
String numberLabel(int number) => number.toString().padLeft(kNumberDigits, '0');

/// Выделенное слово ВМЕСТЕ с номером предложения, в котором стоит:
/// панель админки показывает «012 · остров» — сразу видно, какой файл
/// озвучки (`012.mp3`) переозвучивать при правке ударения.
class HighlightedWordRef {

  const HighlightedWordRef({
    required this.word,
    required this.sentence,
    this.color = StressColor.red,
  });

  /// Слово целиком (даже если выделена одна буква).
  final String word;

  /// Сквозной номер предложения — как у файлов озвучки `001.mp3`.
  final int sentence;

  /// Цвет ударной метки: красный `==…==` (по умолчанию, обратная
  /// совместимость) или синий `++…++`.
  final StressColor color;

  bool get red => color == StressColor.red;

  bool get blue => color == StressColor.blue;
}

/// Слова с красным выделением и номерами их предложений.
///
/// Дедуп по паре «слово + номер»: две подсветки одной буквы в одном
/// предложении дают один чип, а одно слово в разных предложениях —
/// разные чипы с разными номерами (как `places` в словаре ударений).
List<HighlightedWordRef> highlightedWordsWithSentences(
  String plain,
  List<RichSpan> spans, {
  StressColor color = StressColor.red,
}) {
  final sentences = parseSentences(plain);

  final seen = <String>{};

  final out = <({int start, HighlightedWordRef ref})>[];

  for (final span in spans) {
    if (span.stressColor != color || span.isEmpty) {
      continue;
    }

    final start = span.start.clamp(0, plain.length);

    final end = span.end.clamp(0, plain.length);

    if (end <= start) {
      continue;
    }

    final range = wordRangeAt(plain, start, end);

    if (range == null) {
      continue;
    }

    final word = plain.substring(range.$1, range.$2);

    // Номер берём по границам СЛОВА: частичная подсветка одной буквы
    // относится к тому же предложению.
    final sentence = _sentenceNumberAt(sentences, range.$1);

    if (!seen.add('$word#$sentence#${color.name}')) {
      continue;
    }

    out.add((
      start: start,
      ref: HighlightedWordRef(word: word, sentence: sentence, color: color),
    ));
  }

  // По порядку появления в тексте: список диапазонов от движка
  // редактора позиционным не гарантируется.
  out.sort((a, b) => a.start.compareTo(b.start));

  return [for (final e in out) e.ref];
}

/// Номер предложения (1-based), накрывающего смещение [offset] чистого
/// текста, — публичная обёртка для маппинга БД ударений.
int sentenceNumberAt(String plain, int offset) =>
    _sentenceNumberAt(parseSentences(plain), offset);

/// Номер предложения, накрывающего смещение [offset] чистого текста.
int _sentenceNumberAt(List<SentenceRef> sentences, int offset) {
  for (final s in sentences) {
    if (offset >= s.start && offset < s.end) {
      return s.number;
    }
  }

  for (final s in sentences) {
    if (s.start > offset) {
      return s.number;
    }
  }

  return sentences.isEmpty ? 1 : sentences.last.number;
}

/// Предложение текста с границами в сыром тексте редактора.
class SentenceRef {
  const SentenceRef({
    required this.number,
    required this.paragraph,
    required this.text,
    required this.start,
    required this.end,
  });

  /// Сквозной номер (1-based) — как у файлов озвучки 001.mp3, …
  final int number;

  /// Индекс абзаца (строки текста) — для группировки списка.
  final int paragraph;

  /// Текст предложения (без разделительных пробелов).
  final String text;

  /// Границы в сыром тексте (end — исключительно).
  final int start;

  final int end;
}

/// Все предложения текста по порядку со сквозной нумерацией.
///
/// Сам алгоритм — единственный на проект, `sentence_splitter.dart`
/// (находка audit3-code №5): он же считает номера в читательской части
/// (`stress_marks.dart`) и в озвучке.
List<SentenceRef> parseSentences(String text) {
  final spans = sentenceSpans(text);

  return [
    for (var i = 0; i < spans.length; i++)
      SentenceRef(
        number: i + 1,
        paragraph: spans[i].paragraph,
        text: text.substring(spans[i].start, spans[i].end),
        start: spans[i].start,
        end: spans[i].end,
      ),
  ];
}

/// Вставляет заполнители номеров перед каждым предложением ЧИСТОГО
/// текста и возвращает значение поля редактора.
///
/// Идемпотентна по смыслу: применяется к чистому тексту без
/// заполнителей ([stripSentenceNumbers] их убирает).
String injectSentenceNumbers(String clean) {
  final sb = StringBuffer();

  var inQuiz = false;

  for (final line in clean.split('\n')) {
    final trimmed = line.trim();

    var skip = false;

    if (inQuiz) {
      skip = true;

      if (trimmed.startsWith(':::')) {
        inQuiz = false;
      }
    } else {
      final kind = sentenceLineKind(trimmed, false);

      skip = kind.skip;

      inQuiz = kind.inQuiz;
    }

    var cursor = 0;

    if (!skip) {
      for (final r in splitLineSentences(line)) {
        sb.write(line.substring(cursor, r.$1));

        // Ровно [kNumberDigits] символов на номер любого размера —
        // длина значения и отрисовки совпадают всегда.
        sb.write(kNumberPlaceholder * kNumberDigits);

        sb.write(line.substring(r.$1, r.$2));

        cursor = r.$2;
      }
    }

    sb.write(line.substring(cursor));

    if (line != clean.split('\n').last) {
      sb.write('\n');
    }
  }

  return sb.toString();
}

/// Убирает все заполнители номеров: чистый текст статьи для
/// сохранения, диффа и сверки с озвучкой.
String stripSentenceNumbers(String value) =>
    value.replaceAll(kNumberPlaceholder, '');

/// Число заполнителей перед каждой позицией значения поля.
List<int> zwspPrefixCounts(String value) {
  final out = List<int>.filled(value.length + 1, 0);

  var count = 0;

  for (var i = 0; i < value.length; i++) {
    out[i] = count;

    if (value.codeUnitAt(i) == kNumberPlaceholder.codeUnitAt(0)) {
      count++;
    }
  }

  out[value.length] = count;

  return out;
}

/// Переводит диапазоны стилей из координат значения поля (с
/// заполнителями) в координаты чистого текста.
List<RichSpan> remapSpansToClean(String value, List<RichSpan> spans) {
  final counts = zwspPrefixCounts(value);

  final out = <RichSpan>[];

  for (final span in spans) {
    final start = (span.start - counts[span.start.clamp(0, value.length)])
        .clamp(0, value.length);

    final end = (span.end - counts[span.end.clamp(0, value.length)])
        .clamp(0, value.length);

    if (end <= start) {
      continue;
    }

    out.add(
      RichSpan(
        start,
        end,
        bold: span.bold,
        italic: span.italic,
        red: span.red,
        blue: span.blue,
      ),
    );
  }

  return out;
}

/// Смещение значения поля (с заполнителями) → координата чистого
/// текста: вычитаем заполнители, стоящие раньше него.
int valueOffsetToClean(String value, int offset) {
  final o = offset.clamp(0, value.length);

  var placeholders = 0;

  for (var i = 0; i < o; i++) {
    if (value.codeUnitAt(i) == kNumberPlaceholder.codeUnitAt(0)) {
      placeholders++;
    }
  }

  return o - placeholders;
}

/// Координата чистого текста → смещение значения поля: индекс символа
/// чистого текста с таким номером (конец значения, если текст кончился).
int cleanOffsetToValue(String value, int cleanOffset) {
  final index = cleanIndexMap(value);

  return index[cleanOffset.clamp(0, index.length - 1)];
}

/// Индексы символов чистого текста в значении поля: элемент [i] —
/// смещение i-го символа чистого текста, последний — конец значения.
/// Строится один раз за перестройку (не на каждый диапазон).
List<int> cleanIndexMap(String value) {
  final out = <int>[];

  for (var i = 0; i < value.length; i++) {
    if (value.codeUnitAt(i) != kNumberPlaceholder.codeUnitAt(0)) {
      out.add(i);
    }
  }

  out.add(value.length);

  return out;
}

/// Переводит диапазоны стилей из координат чистого текста в координаты
/// значения поля — точное обратное к [remapSpansToClean].
///
/// Нужно при расстановке номеров: заполнитель вставляется перед
/// КАЖДЫМ предложением, а сдвиг по общему префиксу/суффиксу
/// ([adjustSpans]) умеет одну правку — при множестве вставок
/// диапазоны между ними оставались на старых координатах и выделение
/// уезжало на чужие буквы.
List<RichSpan> remapSpansToNumbered(String value, List<RichSpan> cleanSpans) {
  final index = cleanIndexMap(value);

  final out = <RichSpan>[];

  for (final span in cleanSpans) {
    final start = index[span.start.clamp(0, index.length - 1)];

    final end = index[span.end.clamp(0, index.length - 1)];

    if (end <= start) {
      continue;
    }

    out.add(
      RichSpan(
        start,
        end,
        bold: span.bold,
        italic: span.italic,
        red: span.red,
        blue: span.blue,
      ),
    );
  }

  return out;
}
