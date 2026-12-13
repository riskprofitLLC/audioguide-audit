/// web и прочие платформы без dart:io: тестовый режим не определяем —
/// на web боевые адреса по умолчанию и не используются (same-origin резолв).
bool get runningUnderFlutterTest => false;