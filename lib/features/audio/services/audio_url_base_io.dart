import '../../../core/constants/app_constants.dart';
import '../../../core/services/test_run_env.dart';

/// Продакшен-база резолва URL аудио пака: origin приложения плюс
/// базовый путь приложения (AppConstants.audioBasePath, N22) —
/// audio-store живёт на том же сервере, что и веб-версия гида, под тем
/// же префиксом. Чистая — прод-семантика проверяется с явным origin.
Uri audioBaseForOrigin(String origin) =>
    Uri.parse('$origin${AppConstants.audioBasePath}');

Uri defaultAudioBase() {
  // V1 audit-code2: под flutter test база пустая — прогон не уходит в
  // боевой audio-store за файлами предложений.
  if (runningUnderFlutterTest) return Uri();
  return audioBaseForOrigin(Uri.parse(AppConstants.webAppUrl).origin); // coverage:ignore-line
}