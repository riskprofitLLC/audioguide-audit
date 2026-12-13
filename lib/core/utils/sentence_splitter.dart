/// Единый алгоритм разбиения текста на предложения.
///
/// Находка audit3-code №5: копия этого алгоритма жила в четырёх местах —
/// читательская сторона (`stress_marks.dart`), админка
/// (`sentence_numbering.dart`) и два python-конвейера
/// (`tool/voicy_voice.py`, `tool/sync_stress_places.py`). Паритет между
/// копиями никем не проверялся, поэтому расхождение было тихим: сдвиг
/// сквозного номера предложения ломает адрес «слово + номер» из
/// `stress_places`, то есть имя файла озвучки `NNN.mp3`.
///
/// Обе dart-стороны теперь зовут этот модуль; паритет с python держит
/// общая таблица случаев `tool/fixtures/sentence_cases.json`
/// (её читают и dart-тест, и сельфтест `tool/stress_marks.py`).
///
/// Правила (те же у озвучки): абзац = физическая строка, предложения
/// разделяются `.` `!` `?` `…` С ПОСЛЕДУЮЩИМ пробелом, точка после
/// одиночной буквы («г. Москва») концом предложения не считается,
/// предложение триммуется как `.strip()`, заголовки и блок квиза не
/// нумеруются.
library;

// . ! ? …
const Set<int> kSentenceTerminators = {0x2E, 0x21, 0x3F, 0x2026};

bool _isSpace(int c) =>
    c == 0x20 || c == 0x09 || c == 0x0B || c == 0x0C || c == 0x0D || c == 0x0A;

bool _isLetter(int c) {
  if (c >= 0x41 && c <= 0x5A) return true; // A-Z
  if (c >= 0x61 && c <= 0x7A) return true; // a-z
  if (c >= 0x410 && c <= 0x44F) return true; // А-Я а-я
  return c == 0x401 || c == 0x451; // Ё ё
}

bool isSentenceWordChar(int c) => _isLetter(c) || (c >= 0x30 && c <= 0x39);

/// Точка после одиночной буквы («г. Москва») — не конец предложения.
bool isInitialDot(String s, int i) {
  if (s.codeUnitAt(i) != 0x2E) return false;
  if (i == 0 || !_isLetter(s.codeUnitAt(i - 1))) return false;
  if (i - 1 == 0) return true;
  return !isSentenceWordChar(s.codeUnitAt(i - 2));
}

class _Range {
  const _Range(this.start, this.end);

  final int start;

  final int end;
}

List<_Range> _splitLine(String line) {
  final ranges = <_Range>[];

  var start = 0;

  var i = 0;

  while (i < line.length) {
    final c = line.codeUnitAt(i);

    if (kSentenceTerminators.contains(c) && !isInitialDot(line, i)) {
      var j = i + 1;

      while (j < line.length && _isSpace(line.codeUnitAt(j))) {
        j++;
      }

      // Разделитель — пробелы ПОСЛЕ терминатора.
      if (j > i + 1) {
        ranges.add(_Range(start, i + 1));

        start = j;

        i = j;

        continue;
      }
    }

    i++;
  }

  if (start < line.length) {
    ranges.add(_Range(start, line.length));
  }

  // Предложение триммуется, как `.strip()` в озвучке.
  final out = <_Range>[];

  for (final r in ranges) {
    var a = r.start;

    var b = r.end;

    while (a < b && _isSpace(line.codeUnitAt(a))) {
      a++;
    }

    while (b > a && _isSpace(line.codeUnitAt(b - 1))) {
      b--;
    }

    if (b > a) {
      out.add(_Range(a, b));
    }
  }

  return out;
}
/// Границы предложений внутри строки (абзаца) — обрезанные, как у озвучки.
List<(int, int)> splitLineSentences(String line) =>
    [for (final r in _splitLine(line)) (r.start, r.end)];

/// Признак строки вне нумерации: заголовки и блок квиза озвучка не
/// читает (`strip_markdown`), поэтому номер им не выдаётся.
///
/// [inQuiz] — состояние ДО строки; в ответе — состояние ПОСЛЕ неё
/// (закрывающее `:::` снимает режим квиза).
({bool skip, bool inQuiz}) sentenceLineKind(String trimmed, bool inQuiz) {
  if (inQuiz) {
    return (
      skip: true,
      inQuiz: !trimmed.startsWith(':::'),
    );
  }

  final isHeading = trimmed.startsWith('#');
  final opensQuiz = trimmed.startsWith(':::quiz');

  return (
    skip: isHeading || opensQuiz,
    inQuiz: opensQuiz,
  );
}

/// Предложение текста со сквозной нумерацией.
class SentenceSpan {
  const SentenceSpan({
    required this.start,
    required this.end,
    required this.paragraph,
  });

  /// Начало в исходном тексте (включительно).
  final int start;

  /// Конец в исходном тексте (исключительно).
  final int end;

  /// Индекс строки (абзаца) в тексте, считая и пропущенные.
  final int paragraph;
}

/// Все предложения текста по порядку со сквозной нумерацией:
/// абзац = физическая строка, терминаторы `.` `!` `?` `…` с пробелом.
List<SentenceSpan> sentenceSpans(String text) {
  final out = <SentenceSpan>[];

  var offset = 0;

  var paragraph = 0;

  var inQuiz = false;

  for (final line in text.split('\n')) {
    final kind = sentenceLineKind(line.trim(), inQuiz);

    inQuiz = kind.inQuiz;

    if (!kind.skip) {
      for (final r in _splitLine(line)) {
        out.add(SentenceSpan(
          start: offset + r.start,
          end: offset + r.end,
          paragraph: paragraph,
        ));
      }
    }

    offset += line.length + 1;

    paragraph++;
  }

  return out;
}
/// Удаляет предложения с номерами из [excluded] (1-based, как в озвучке)
/// из текста статьи. Используется читателем: предложения, исключённые
/// владельцем из языка (например, tr-TR), не показываются.
///
/// Заголовки и блок квиза нумерацией не участвуют и не трогаются.
/// После удаления схлопываются пустые строки и двойные пробелы.
String removeExcludedSentences(String text, Set<int> excluded) {
  if (excluded.isEmpty) return text;

  final spans = sentenceSpans(text);

  if (spans.isEmpty) return text;

  final buf = StringBuffer();
  var cursor = 0;

  for (var i = 0; i < spans.length; i++) {
    final n = i + 1;
    final span = spans[i];

    if (!excluded.contains(n)) continue;

    buf.write(text.substring(cursor, span.start));

    // Съедаем пробелы/табы ПОСЛЕ предложения (не переводы строк):
    // иначе остаются двойные пробелы и висячие отступы.
    var end = span.end;
    while (end < text.length) {
      final c = text.codeUnitAt(end);
      if (c == 0x20 || c == 0x09) {
        end++;
      } else {
        break;
      }
    }
    cursor = end;
  }

  buf.write(text.substring(cursor));

  // Пустые строки после вырезания схлопываем, края подрезаем.
  return buf
      .toString()
      .replaceAll(RegExp(r'[ \t]+\n'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .trim();
}
