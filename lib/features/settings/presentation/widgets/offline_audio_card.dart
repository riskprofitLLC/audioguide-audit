// Карточка «Офлайн-аудио» в настройках (TASK E1): кнопка «Скачать всё»
// с прогрессом и отменой, отдельная кнопка проверки кеша.
// Сбор URL и подсчёт кеша — только по тапу пользователя: автозагрузка
// при открытии шторки тянула бы все 12 локаций (и вешала бы тесты
// на rootBundle под FakeAsync).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../../app/theme.dart';
import '../../../../core/widgets.dart';
import '../../../../l10n/l10n.dart';
import '../../../audio/services/pack_audio_fetcher.dart';
import '../../../content/providers/content_providers.dart';
import '../../services/offline_audio.dart';

class OfflineAudioCard extends ConsumerStatefulWidget {
  const OfflineAudioCard({super.key, this.fetcher});

  /// Подмена загрузчика (тесты); в проде — глобальный packAudioFetcher.
  final PackAudioFetcher? fetcher;

  @override
  ConsumerState<OfflineAudioCard> createState() => _OfflineAudioCardState();
}

class _OfflineAudioCardState extends ConsumerState<OfflineAudioCard> {
  bool _busy = false;
  bool _checking = false;
  int _done = 0;
  int _total = 0;
  int? _cached;
  int? _totalUrls;
  int? _failed;
  bool _doneAll = false;
  OfflineAudioDownloader? _downloader;

  Future<void> _check() async {
    if (_busy || _checking) return;
    setState(() {
      _checking = true;
      _failed = null;
      _doneAll = false;
    });
    try {
      final urls = await collectAllAudioUrls(
        (id) => ref.read(poisFamily(id).future),
      );
      final cached = await countCached(urls, fetcher: widget.fetcher);
      if (!mounted) return;
      setState(() {
        _cached = cached;
        _totalUrls = urls.length;
      });
    } catch (_) {
      // Сбой проверки не должен оставлять кнопку навсегда занятой.
    } finally {
      if (mounted) {
        setState(() => _checking = false);
      }
    }
  }

  Future<void> _download() async {
    if (_busy || _checking) return;
    // Загрузчик создаём ДО сбора URL: отмена во время сбора тоже работает.
    final downloader = OfflineAudioDownloader();
    setState(() {
      _busy = true;
      _failed = null;
      _doneAll = false;
      _done = 0;
    });
    _downloader = downloader;
    try {
      final urls = await collectAllAudioUrls(
        (id) => ref.read(poisFamily(id).future),
      );
      if (!mounted) return;
      // Отмена во время сбора URL — выходим без скачивания.
      if (downloader.isCancelled) {
        setState(() {
          _busy = false;
          _downloader = null;
        });
        return;
      }
      setState(() => _total = urls.length);
      final result = await downloader.run(
        urls,
        fetcher: widget.fetcher,
        onProgress: (done, total, failed) {
          if (!mounted) return;
          setState(() {
            _done = done;
            _total = total;
            _failed = failed > 0 ? failed : null;
          });
        },
      );
      if (!mounted) return;
      // Счётчик кеша пересчитываем честно: повторное скачивание уже
      // закешированных файлов не должно раздувать счётчик.
      final cachedNow = await countCached(urls, fetcher: widget.fetcher);
      if (!mounted) return;
      setState(() {
        _failed = result.failed > 0 ? result.failed : null;
        _doneAll = !result.cancelled && result.failed == 0;
        _cached = cachedNow;
        _totalUrls = urls.length;
      });
    } catch (_) {
      // Сбой сбора/подсчёта не должен оставлять загрузку навсегда занятой.
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _downloader = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = appL10n(context);
    final palette = AppPalette.of(context);
    final theme = Theme.of(context);

    return AppCard(
      padding: const EdgeInsets.all(AppSpace.m),
      child: Semantics(
        container: true,
        label: l10n.offlineAudioTitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: palette.sandLight,
                      borderRadius: BorderRadius.circular(AppRadius.block),
                    ),
                    child: Icon(
                      LucideIcons.download,
                      size: 16,
                      color: palette.info,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpace.s),
                Expanded(
                  child: Text(
                    l10n.offlineAudioTitle,
                    style: AppText.chip.copyWith(color: palette.onSurface),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpace.xs / 2),
            Text(
              l10n.offlineAudioDesc,
              style: theme.textTheme.bodySmall?.copyWith(
                height: 1.4,
                color: palette.onSurfaceMuted,
              ),
            ),
            const SizedBox(height: AppSpace.xs),
            if (_cached != null && _totalUrls != null && !_busy)
              Padding(
                padding: const EdgeInsets.only(bottom: AppSpace.xs),
                child: Text(
                  l10n.offlineAudioCached(_cached!, _totalUrls!),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: palette.onSurfaceMuted),
                ),
              ),
            if (_busy) ...[
              LinearProgressIndicator(
                value: _total == 0 ? null : _done / _total,
              ),
              const SizedBox(height: AppSpace.xs),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.offlineAudioDownloading(_done, _total),
                      style: theme.textTheme.bodySmall
                          ?.copyWith(color: palette.onSurfaceMuted),
                    ),
                  ),
                  TextButton(
                    onPressed: () => _downloader?.cancel(),
                    child: Text(l10n.offlineAudioCancel),
                  ),
                ],
              ),
            ] else ...[
              if (_doneAll)
                Text(
                  l10n.offlineAudioDone(_total),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: palette.onSurfaceMuted),
                ),
              if (_failed != null)
                Text(
                  l10n.offlineAudioFailed(_failed!),
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: palette.error),
                ),
              const SizedBox(height: AppSpace.xs),
              Wrap(
                spacing: AppSpace.s,
                runSpacing: AppSpace.xs,
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _download,
                    icon: const Icon(LucideIcons.download, size: 16),
                    label: Text(l10n.offlineAudioDownload),
                  ),
                  TextButton(
                    onPressed: _checking ? null : _check,
                    child: Text(
                      _checking
                          ? l10n.offlineAudioChecking
                          : l10n.offlineAudioCheck,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
