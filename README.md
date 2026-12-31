# audioguide-audit — аудиторский срез проекта «Island Guide»

Этот репозиторий — **зеркало-срез основного проекта**
[riskprofitLLC/audioguide](https://github.com/riskprofitLLC/audioguide),
предназначенное для внешнего аудита кода. Обновляется автоматически
скриптом `tool/push_audit.sh` **после каждого пуша в `main`**
основного репозитория; вручную сюда ничего не коммитится.

**История не ведётся**: репозиторий всегда состоит из ОДНОГО коммита
«Аудит-срез: \<sha\> \<сообщение\>» — истории изменений здесь не нужно,
она живёт в основном репозитории (sha источника указан в сообщении).
**Ограничение размера**: совокупный размер всех файлов среза — не более
4200 КБ (лимит проверяется скриптом перед пушем; текущий размер ~1,9 МБ).
Из среза исключены `promts/`, `android/`, `test/`, `tool/`, админка, GPS,
`core/services`, `core/utils` и переводы `lib/l10n/*.arb` (не дизайн-код).

## Состав среза (только то, что нужно для проверки кода)

| Путь | Что это |
|---|---|
| `lib/` | Dart-код приложения (offline-first Flutter-гид), без админки, GPS, `core/services`, `core/utils`, `l10n/*.arb` и сгенерированных `app_localizations*.dart` |
| `pubspec.yaml`, `analysis_options.yaml` | Зависимости и линт-правила |

## Чего здесь НЕТ (сознательно)

- `content/` — офлайн-контент (POI, аудио, фото, pmtiles-карты, сотни МБ).
- `assets/` — медиа-иконки.
- `promts/` — устаревшая спецификация и история замечаний.
- `web/`, `android/` — платформенные конфиги и хуки (не код приложения).
- `AGENTS.md` — правила для агентов-разработчиков, не описание кода;
  полные инварианты проекта — в основном репозитории.
- Контент-генераторы `tool/` (`generate_audio.py`, `sync_texts.py`,
  `build_region_map.py` и пр.) — без `content/` не запускаемы;
  это производство данных, не код приложения.
- `test/` и `tool/` — тесты и служебные скрипты, не код приложения.
- `lib/features/admin/`, `lib/features/gps/`, `lib/core/services/`,
  `lib/core/utils/` — админка, геолокация и служебная логика, не дизайн.
- Сторонние библиотеки — в срезе только наш код, зависимости перечислены
  в `pubspec.yaml`.
- A/B-реликты `tool/*.wav|*.mp3` и разовые скрипты-заготовки.
- `web/vendor/` — вендорные сборки MapLibre GL JS / pmtiles.
- `build/`, `.dart_tool/`, платформенные песочницы (ios/linux/macos/windows).

## Как читать код

- Архитектура: Clean Architecture, feature-first
  (`lib/features/<feature>/{domain,data,presentation,services}`).
- Карта — одна библиотека `_MapWidgetState` в `part`-файлах
  (`map_widget.dart` + `map_camera/layers/overlays/tracking/taps/…`).
- Дизайн-система «Маркировка»: `lib/app/theme.dart`,
  `lib/app/design_tokens.dart`, `lib/app/app_palette.dart`
  (Unbounded/Onest/JetBrains Mono, известняк `#F1F2ED`, чернила
  `#10292A`, blaze `#D63A2A`; тёмная — «ночная стоянка» `#0C1E1F`).
- Правила и инварианты каждого «прохода» разработки — в `AGENTS.md`
  основного репозитория.

## Обновление

Срез обновляется только скриптом из основного репозитория:

```bash
bash tool/push_audit.sh
```
