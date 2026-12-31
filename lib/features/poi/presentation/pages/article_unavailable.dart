import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../core/widgets.dart';
import '../../../../l10n/l10n.dart';

/// Статья недоступна: честное состояние вместо молча пустой страницы
/// (V2 audit3-ui). Единый каркас [StatePlaceholder] с действием
/// «Повторить» — инвалидация провайдера перечитывает БД.
class ArticleUnavailable extends StatelessWidget {
  const ArticleUnavailable({
    super.key,
    required this.dbUnavailable,
    required this.onRetry,
  });

  /// true — БД недоступна вовсе (ошибка/загрузка), false — ответ пришёл,
  /// но статьи для этой точки в нём нет.
  final bool dbUnavailable;

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = appL10n(context);

    return StatePlaceholder(
      icon: LucideIcons.fileText,
      title: l10n.poiArticleUnavailable,
      description: l10n.poiArticleUnavailableHint,
      actions: [
        FilledButton(
          onPressed: onRetry,
          child: Text(l10n.retry),
        ),
      ],
    );
  }
}
