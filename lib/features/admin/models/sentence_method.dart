/// Одна строка таблицы `sentence_methods` на сервере: предложение
/// (island/poi/sentence) и способ его озвучки из пяти
/// (edge, edge_marked, qwen, qwen_marked, ruaccent).
class SentenceMethod {

  const SentenceMethod({
    required this.island,
    required this.poi,
    required this.sentence,
    required this.voice,
  });

  final String island;

  final String poi;

  final int sentence;

  final String? voice;

  factory SentenceMethod.fromJson(Map<String, dynamic> json) {
    return SentenceMethod(
      island: json['island'] as String? ?? '',
      poi: json['poi'] as String? ?? '',
      sentence: (json['sentence'] as num?)?.toInt() ?? 0,
      voice: json['voice'] as String?,
    );
  }

  /// Адрес аудио: `audio/<way>/<poi>/<NNN>.mp3` — way неизвестен из БД,
  /// но номер предложения совпадает с именем файла.
  String get fileName => '${sentence.toString().padLeft(3, '0')}.mp3';
}
