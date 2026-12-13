/// Панель выделенных слов админки: слова с ударной меткой появляются
/// здесь СРАЗУ после нажатия «Красный»/«Синий» (список строится из
/// диапазонов rich-модели, не из маркеров markdown) и при сохранении
/// уезжают в поле `highlightedWords` poi.json со своим цветом.
///
/// ДВЕ СТРОКИ (решение владельца 16.11.2026): верхняя — слова с
/// КРАСНОЙ буквой (`==**…**==`), нижняя — с СИНЕЙ (`++**…**++`).
/// Перед каждым словом стоит номер предложения, в котором оно
/// выделено: он совпадает с именем файла озвучки (`012.mp3`).
library;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme.dart';
import '../admin_ru_locale.dart';
import '../../services/sentence_numbering.dart';

class HighlightedWordsPanel extends StatelessWidget {

  const HighlightedWordsPanel({
    super.key,
    required this.redWords,
    required this.blueWords,
  });

  /// Слова с красной ударной буквой (верхняя строка).
  final List<HighlightedWordRef> redWords;

  /// Слова с синей ударной буквой (нижняя строка).
  final List<HighlightedWordRef> blueWords;

  @override
  Widget build(BuildContext context) {

    final palette = AppPalette.of(context);

    return Container(
      key: const Key('highlighted-words-panel'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: palette.surfaceRaised,
        borderRadius: BorderRadius.circular(AppRadius.tile),
        border: Border.all(color: palette.outline),
      ),
      child: (redWords.isEmpty && blueWords.isEmpty)
          ? _buildHint(context, palette)
          : _buildRows(
            context,
            palette,
            AppColors.redTextOf(Theme.of(context).brightness),
            AppColors.blueTextOf(Theme.of(context).brightness),
          ),
    );
  }

  Widget _buildHint(BuildContext context, AppPalette palette) {
    return Row(
      children: [
        Icon(LucideIcons.highlighter, size: 16, color: palette.onSurfaceMuted),
        const SizedBox(width: AppSpace.xs),
        Expanded(
          child: Text(
            adminUiL10n().adminHighlightedHint,
            // Крупный текст (textScale 1.6) растягивал подсказку на весь
            // экран и вытеснял редактор — режем до трёх строк.
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: AppText.caption.copyWith(color: palette.onSurfaceMuted),
          ),
        ),
      ],
    );
  }

  Widget _buildRows(
    BuildContext context,
    AppPalette palette,
    Color redColor,
    Color blueColor,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Пустая строка не рисуется: «КРАСНЫЕ · 0» при одних синих
        // словах выглядело как ошибка (замечание владельца).
        if (redWords.isNotEmpty)
          _buildRow(
            palette,
            adminUiL10n().adminHighlightedRed,
            redColor,
            redWords,
            'red',
          ),
        if (blueWords.isNotEmpty) ...[
          if (redWords.isNotEmpty) const SizedBox(height: AppSpace.xs),
          _buildRow(
            palette,
            adminUiL10n().adminHighlightedBlue,
            blueColor,
            blueWords,
            'blue',
          ),
        ],
      ],
    );
  }

  Widget _buildRow(
    AppPalette palette,
    String title,
    Color dotColor,
    List<HighlightedWordRef> words,
    String keyPrefix,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              '$title · ${words.length}',
              style: AppText.eyebrowMuted.copyWith(color: palette.onSurfaceMuted),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.xs),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < words.length; i++)
              Container(
                key: ValueKey('highlighted-word-$keyPrefix-$i'),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: palette.sandLight,
                  borderRadius: BorderRadius.circular(AppRadius.capsule),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Номер предложения = имя файла озвучки (012.mp3):
                    // отдельным бейджем, чтобы не путать со словом.
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: palette.info,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Text(
                        numberLabel(words[i].sentence),
                        style: AppText.eyebrowMuted.copyWith(color: palette.onInfo),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    // Ограничение + ellipsis: «словом» может оказаться
                    // целая фраза из сломанного маркера — без ограничения
                    // чип вылезал за экран (RenderFlex overflow в браузере).
                    // Flexible — чип сжимается под доступную ширину
                    // вместе с бейджем номера.
                    Flexible(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: Text(
                          words[i].word,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppText.caption.copyWith(
                            color: palette.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}
