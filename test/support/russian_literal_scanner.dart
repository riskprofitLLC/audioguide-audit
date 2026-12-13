/// Сканер строковых литералов Dart для стража no_hardcoded_russian_test.
///
/// Грубый regex по кавычкам теряет литералы внутри интерполяций с
/// вложенными кавычками: в `'${narrow ? '' : ' м/с'}'` кавычка перед
/// ` м/с` съедается как закрывающая предыдущего «литерала», и кириллица
/// внутри не видна (слепое пятно, показанное аудитом #3). Поэтому —
/// конечный автомат: строка / интерполяция `${...}` со стеком, вложенные
/// строки внутри интерполяции учитываются рекурсивно.
///
/// Автомат работает по ВСЕМУ исходнику (не построчно) и закрывает
/// оставшиеся слепые пятна аудита UI:
///  - `//` и `/* */` внутри строки — содержимое литерала, а не комментарий
///    (прежний страж резал строку по первому `//` и терял кириллицу после
///    него, напр. в 'https://…');
///  - многострочные литералы `'''…'''` / `"""…"""` (SQL и т.п.) —
///    содержимое на отдельных строках учитывается, у каждого литерала
///    есть номер строки начала;
///  - raw-строки `r'…'` — без экранирования и интерполяций.
library;

/// Строковый литерал: содержимое + 1-based номер строки, где он начинается.
class StringLiteral {
  const StringLiteral(this.text, this.line);

  final String text;
  final int line;
}

/// Извлекает содержимое всех строковых литералов из исходника.
///
/// Комментарии не дают литералов; `//` внутри строки — содержимое.
List<String> extractStringLiterals(String code) =>
    extractStringLiteralsWithLines(code).map((l) => l.text).toList();

/// То же, что [extractStringLiterals], но с номером строки каждого литерала.
List<StringLiteral> extractStringLiteralsWithLines(String source) =>
    _scan(source)
        .where((s) => s.kind == _SegKind.string)
        .map((s) => StringLiteral(s.text, s.line))
        .toList();

/// Возвращает исходник с содержимым комментариев, забеленным пробелами
/// (переводы строк сохраняются — номера строк не плывут). Строковые
/// литералы не трогаются: `//` внутри них — не комментарий.
String stripComments(String source) => _scan(source).map((s) {
      if (s.kind == _SegKind.lineComment || s.kind == _SegKind.blockComment) {
        return s.raw.replaceAll(RegExp(r'[^\n]'), ' ');
      }
      return s.raw;
    }).join();

enum _SegKind { code, string, lineComment, blockComment }

class _Seg {
  _Seg(this.kind, this.line, this.text, this.raw);

  final _SegKind kind;
  final int line;
  final String text; // для строк — содержимое без кавычек, иначе — как raw
  final String raw; // полный текст сегмента (с кавычками/комментарием)
}

sealed class _Frame {}

class _Str implements _Frame {
  _Str(this.quote, this.triple, this.raw, this.startLine);

  final String quote;
  final bool triple;
  final bool raw;
  final int startLine;
}

class _Interp implements _Frame {
  _Interp(this.depth);
  int depth;
}

class _Comment implements _Frame {
  _Comment(this.block);
  final bool block;
}

bool _isIdentChar(String ch) =>
    ch.codeUnitAt(0) >= 0x30 && // цифры и т.п. — грубая проверка
    (ch == '_' ||
        (ch.codeUnitAt(0) >= 0x41 && ch.codeUnitAt(0) <= 0x5A) ||
        (ch.codeUnitAt(0) >= 0x61 && ch.codeUnitAt(0) <= 0x7A) ||
        ch.codeUnitAt(0) > 0x7F);

List<_Seg> _scan(String s) {
  final segs = <_Seg>[];
  final stack = <Object>[];
  final buf = StringBuffer();
  var segKind = _SegKind.code;
  var segLine = 1;

  var i = 0;
  var line = 1;

  void flush() {
    if (buf.isNotEmpty) {
      segs.add(_Seg(segKind, segLine, buf.toString(), buf.toString()));
      buf.clear();
    }
  }

  void switchTo(_SegKind kind) {
    flush();
    segKind = kind;
    segLine = line;
  }

  // Закрывает строковый литерал: в seg.text — содержимое без обрамляющих
  // кавычек, в seg.raw — полный текст с кавычками (для stripComments).
  // bufHasOpenQuote — после интерполяции сегмент продолжается без
  // открывающей кавычки (она осталась в предыдущем сегменте).
  var bufHasOpenQuote = false;

  void closeString(_Str str, int closeLen) {
    final rawText = buf.toString();
    final openLen = bufHasOpenQuote ? (str.triple ? 3 : 1) : 0;
    final inner = rawText.substring(
      openLen,
      rawText.length - (closeLen > 0 ? closeLen : 0),
    );
    buf.clear();
    segs.add(_Seg(_SegKind.string, segLine, inner, rawText));
    stack.removeLast();
    switchTo(_SegKind.code);
  }

  while (i < s.length) {
    final ch = s[i];
    final top = stack.isNotEmpty ? stack.last : null;

    if (top is _Comment) {
      if (ch == '\n') {
        line++;
        buf.write(ch);
        i++;
        if (!top.block) {
          // строчный комментарий закончился переводом строки
          stack.removeLast();
          switchTo(_SegKind.code);
        }
        continue;
      }
      if (top.block && ch == '*' && i + 1 < s.length && s[i + 1] == '/') {
        buf.write('*/'); // маркер конца — тоже забелится в stripComments
        i += 2;
        stack.removeLast();
        switchTo(_SegKind.code);
        continue;
      }
      buf.write(ch);
      i++;
      continue;
    }

    if (top is _Str) {
      if (!top.raw && ch == '\\') {
        // экранированная последовательность — в буфер как есть
        buf.write(ch);
        if (i + 1 < s.length) {
          buf.write(s[i + 1]);
          if (s[i + 1] == '\n') line++;
        }
        i += 2;
        continue;
      }
      if (ch == '\n') {
        line++;
        if (!top.triple) {
          // незакрытый однострочный литерал (битый код) — закрываем,
          // чтобы автомат не убегал до конца файла
          closeString(top, 0);
          i++;
          continue;
        }
        buf.write(ch);
        i++;
        continue;
      }
      if (!top.raw && ch == r'$' && i + 1 < s.length && s[i + 1] == '{') {
        // интерполяция: содержимое — код, учитываем вложенные строки
        flush();
        bufHasOpenQuote = false;
        stack.add(_Interp(1));
        switchTo(_SegKind.code);
        i += 2;
        continue;
      }
      if (ch == top.quote) {
        if (top.triple) {
          if (i + 2 < s.length && s[i + 1] == top.quote && s[i + 2] == top.quote) {
            buf.write(s.substring(i, i + 3));
            i += 3;
            closeString(top, 3);
            continue;
          }
          buf.write(ch);
          i++;
          continue;
        }
        buf.write(ch);
        i++;
        closeString(top, 1);
        continue;
      }
      buf.write(ch);
      i++;
      continue;
    }

    // состояние «код» (вне строки, внутри интерполяции или файла)
    if (ch == '\n') {
      line++;
      buf.write(ch);
      i++;
      continue;
    }
    if (ch == '/' && i + 1 < s.length && s[i + 1] == '/') {
      flush();
      stack.add(_Comment(false));
      switchTo(_SegKind.lineComment);
      i += 2;
      continue;
    }
    if (ch == '/' && i + 1 < s.length && s[i + 1] == '*') {
      flush();
      stack.add(_Comment(true));
      switchTo(_SegKind.blockComment);
      i += 2;
      continue;
    }
    if (ch == "'" || ch == '"') {
      final triple =
          i + 2 < s.length && s[i + 1] == ch && s[i + 2] == ch;
      final raw = i > 0 &&
          s[i - 1] == 'r' &&
          (i - 1 == 0 || !_isIdentChar(s[i - 2]));
      flush();
      stack.add(_Str(ch, triple, raw, line));
      switchTo(_SegKind.string);
      // открывающие кавычки — в raw, но не в содержимое
      buf.write(s.substring(i, i + (triple ? 3 : 1)));
      bufHasOpenQuote = true;
      i += triple ? 3 : 1;
      continue;
    }
    if (top is _Interp) {
      if (ch == '{') {
        top.depth++;
      } else if (ch == '}') {
        top.depth--;
        if (top.depth == 0) {
          stack.removeLast();
          // интерполяция закончилась — возвращаемся в строку, если она есть
          final below = stack.isNotEmpty ? stack.last : null;
          if (below is _Str) {
            switchTo(_SegKind.string);
            bufHasOpenQuote = false;
          }
        }
      }
    }
    buf.write(ch);
    i++;
  }

  flush();
  return segs;
}
