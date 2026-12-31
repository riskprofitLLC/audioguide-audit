import 'package:flutter/material.dart';

import '../../app/theme.dart';

/// Заголовок страницы деталей (POI/маршрут).
///
/// Длинный заголовок (например, «Вход на остров Гемилер») обязан
/// помещаться в ОДНУ строку: FittedBox(scaleDown) уменьшает шрифт
/// до вписывания в доступную ширину вместо переноса на вторую
/// строку. Без ellipsis — владелец хочет видеть полный текст.
/// Semantics-label сохраняется: Text внутри FittedBox его отдаёт.
class DetailTitle extends StatelessWidget {
  const DetailTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        text,
        style: AppText.headline.copyWith(
          height: 1.16,
        ),
      ),
    );
  }
}
