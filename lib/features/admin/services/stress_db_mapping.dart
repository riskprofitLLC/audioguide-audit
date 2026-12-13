/// Маппинг БД ударений ↔ rich-спаны редактора (ЭТАП 5 брифа
/// tmp/brief-stress-db.md) — чистые функции без Flutter и сети.
///
/// БД хранит place как (слово, номер предложения, цвет, буква); редактор
/// хранит спаны по позициям чистого текста. Здесь — обе стороны перевода:
/// - [stripStressMarkers] снимает инлайн-маркеры `==**…**==`/`++**…**++`
///   (и старый `==…==`) из загруженного markdown — БД, не маркеры,
///   источник правды;
/// - [stressSpansFromPlaces] строит спаны по (слово, номер предложения);
/// - [stressPlacesFromSpans] — обратно, для upsert/delete при сохранении.
library;

import 'admin_lang.dart' show kAdminFallbackLang;
import 'rich_text_model.dart';
import 'sentence_numbering.dart';
import 'stress_db_service.dart';

/// Имя цвета в API БД ('red'/'blue').
String stressColorName(StressColor color) =>
    color == StressColor.blue ? 'blue' : 'red';

bool _isWordChar(int c) {
  if (c >= 0x30 && c <= 0x39) return true; // 0-9
  if (c >= 0x41 && c <= 0x5A || c >= 0x61 && c <= 0x7A) return true; // A-Z a-z
  if (c >= 0x410 && c <= 0x44F) return true; // А-Я а-я
  return c == 0x401 || c == 0x451; // Ё ё
}

/// Слово целиком на границах [start, start+len) — не часть большего слова.
bool _hasWordBoundaries(String text, int start, int len) {
  final before = start > 0 ? text.codeUnitAt(start - 1) : null;
  final after =
      start + len < text.length ? text.codeUnitAt(start + len) : null;
  return (before == null || !_isWordChar(before)) &&
      (after == null || !_isWordChar(after));
}

/// Убирает инлайн-маркеры ударений из markdown, не трогая жирный/курсив:
/// `==**x**==` → `x`, `++**x**++` → `x`, старый формат `==x==` → `x`.
///
/// Незакрытые маркеры восстанавливаются буквально (как в [parseRich]) —
/// текст не теряется. Построчно: разметка не живёт через абзацы.
String stripStressMarkers(String raw) {
  final buffer = StringBuffer();

  for (final line in raw.split('\n')) {
    final out = StringBuffer();

    // Стек открытых маркеров ударений (close берём по верхушке стека).
    final stack = <String>[];

    var i = 0;

    while (i < line.length) {
      final rest = line.substring(i);

      final top = stack.isNotEmpty ? stack.last : null;

      // Close красного канонического (`**==`).
      if (top == 'red-bold' && rest.startsWith('**==')) {
        stack.removeLast();
        i += 4;
        continue;
      }

      // Close старого красного (`==`, но не open `==**`).
      if (top == 'red-plain' &&
          rest.startsWith('==') &&
          !rest.startsWith('==**')) {
        stack.removeLast();
        i += 2;
        continue;
      }

      // Close синего (`**++`).
      if (top == 'blue' && rest.startsWith(kBlueClose)) {
        stack.removeLast();
        i += kBlueClose.length;
        continue;
      }

      // Open'ы (длинные раньше).
      if (rest.startsWith('==**')) {
        stack.add('red-bold');
        i += 4;
        continue;
      }

      if (rest.startsWith(kBlueOpen)) {
        stack.add('blue');
        i += kBlueOpen.length;
        continue;
      }

      if (rest.startsWith('==')) {
        stack.add('red-plain');
        i += 2;
        continue;
      }

      out.write(line[i]);
      i++;
    }

    // Незакрытые маркеры — их символы не попали в текст, дописываем
    // буквально, чтобы roundtrip не терял символы.
    for (final type in stack) {
      out.write(switch (type) {
        'red-bold' => '==**',
        'blue' => kBlueOpen,
        _ => '==',
      });
    }

    buffer.write(out);
    buffer.write('\n');
  }

  var result = buffer.toString();

  if (!raw.endsWith('\n') && result.endsWith('\n')) {
    result = result.substring(0, result.length - 1);
  }

  return result;
}

/// Индекс слова места в чистом тексте или null, если слово не нашлось в
/// своём предложении (правка текста, дрейф «ё», дефис, перенос).
int? locatePlaceWord(String plain, StressPlace place) {
  if (plain.isEmpty || place.word.isEmpty) return null;

  final sentences = parseSentences(plain);

  final sentence =
      sentences.where((s) => s.number == place.sentence).firstOrNull;

  if (sentence == null) return null;

  final sentenceText = plain.substring(sentence.start, sentence.end);

  // Слово в предложении — по границам, без учёта регистра.
  final lowerText = sentenceText.toLowerCase();

  final lowerWord = place.word.toLowerCase();

  var idx = lowerText.indexOf(lowerWord);

  while (idx >= 0 &&
      !_hasWordBoundaries(sentenceText, idx, place.word.length)) {
    idx = lowerText.indexOf(lowerWord, idx + 1);
  }

  return idx < 0 ? null : sentence.start + idx;
}

/// Места, чьё слово не сопоставилось с текстом: спана в поле нет, поэтому
/// «исчезновение» такого места — НЕ согласие владельца на удаление
/// (TASK N2). Удалять их молча нельзя.
List<StressPlace> unmatchedStressPlaces(
  String plain,
  List<StressPlace> places,
) =>
    [
      for (final place in places)
        if (locatePlaceWord(plain, place) == null) place,
    ];

/// Спаны ударений по places из БД: (слово, номер предложения, цвет) →
/// позиция в чистом тексте. Place без буквы покрывает всё слово; place,
/// чьё слово не нашлось в своём предложении, пропускается.
List<RichSpan> stressSpansFromPlaces(
  String plain,
  List<StressPlace> places,
) {
  if (places.isEmpty) return const [];

  final out = <RichSpan>[];

  for (final place in places) {
    final wordStart = locatePlaceWord(plain, place);

    if (wordStart == null) continue;

    final letter = place.letter;

    int start;
    int end;

    if (letter != null && letter.isNotEmpty) {
      final letterIndex = place.word.toLowerCase().indexOf(letter.toLowerCase());

      if (letterIndex >= 0) {
        // Ударная буква внутри слова.
        start = wordStart + letterIndex;
        end = start + letter.length;
      } else {
        start = wordStart;
        end = wordStart + place.word.length;
      }
    } else {
      start = wordStart;
      end = wordStart + place.word.length;
    }

    if (end > plain.length || end <= start) continue;

    out.add(RichSpan(
      start,
      end,
      bold: true,
      italic: false,
      red: place.color == StressColor.red,
      blue: place.color == StressColor.blue,
    ));
  }

  return out;
}

/// Places для сохранения в БД из текущих спанов редактора:
/// слово целиком + номер предложения + цвет + выделенный фрагмент (буква).
/// Дедуп по (слово, предложение, цвет) — как PK таблицы stress_places.
List<StressPlace> stressPlacesFromSpans(
  String plain,
  List<RichSpan> spans, {
  required String island,
  required String poi,
  String lang = kAdminFallbackLang,
}) {
  final seen = <String>{};

  final out = <StressPlace>[];

  for (final span in spans) {
    final color = span.stressColor;

    if (color == StressColor.none || span.isEmpty) continue;

    final start = span.start.clamp(0, plain.length);

    final end = span.end.clamp(0, plain.length);

    if (end <= start) continue;

    final range = wordRangeAt(plain, start, end);

    if (range == null) continue;

    final word = plain.substring(range.$1, range.$2);

    final sentence = sentenceNumberAt(plain, range.$1);

    final key = '$word#$sentence#${stressColorName(color)}';

    if (!seen.add(key)) continue;

    out.add(StressPlace(
      word: word,
      island: island,
      poi: poi,
      sentence: sentence,
      color: color,
      letter: plain.substring(start, end),
      lang: lang,
    ));
  }

  return out;
}

/// План записи мест при сохранении точки (TASK N2).
///
/// Два РАЗНЫХ случая исчезновения места из поля:
/// - владелец явно убрал окраску буквы — слово по-прежнему в тексте,
///   удаление верно ([StressSavePlan.toDelete]);
/// - слово места не сопоставилось с текстом (правка текста, дрейф «ё»,
///   дефис, перенос) — спана в поле нет НЕ по вине владельца, удалять
///   молча нельзя ([StressSavePlan.unmatched]): место сохраняется, а
///   владельцу показывается предупреждение с выбором.
class StressSavePlan {

  const StressSavePlan({
    required this.toUpsert,
    required this.toDelete,
    required this.unmatched,
  });

  final List<StressPlace> toUpsert;

  final List<StressPlace> toDelete;

  final List<StressPlace> unmatched;

  /// Есть ли места, требующие явного решения владельца.
  bool get needsConfirmation => unmatched.isNotEmpty;
}

/// Собирает план записи: что записать, что удалить, что не трогать без
/// подтверждения. Чистая функция — тестируется без сети и UI.
StressSavePlan planStressSave({
  required String plain,
  required List<RichSpan> spans,
  required List<StressPlace> savedPlaces,
  required String island,
  required String poi,
  required String lang,
}) {
  final current = stressPlacesFromSpans(
    plain,
    spans,
    island: island,
    poi: poi,
    lang: lang,
  );

  final currentKeys = {for (final place in current) place.key};

  final toDelete = <StressPlace>[];

  final unmatched = <StressPlace>[];

  for (final place in savedPlaces) {
    if (currentKeys.contains(place.key)) continue;

    // Слово ещё есть в своём предложении — окраску убрали руками.
    if (locatePlaceWord(plain, place) != null) {
      toDelete.add(place);
    } else {
      unmatched.add(place);
    }
  }

  return StressSavePlan(
    toUpsert: current,
    toDelete: toDelete,
    unmatched: unmatched,
  );
}
