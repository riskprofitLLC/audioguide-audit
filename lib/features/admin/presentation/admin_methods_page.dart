import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../app/theme.dart';
import '../../../core/widgets/error_state.dart';
import 'admin_ru_locale.dart';
import '../models/sentence_method.dart';
import '../providers/admin_providers.dart';
import 'admin_login_page.dart';
import 'widgets/admin_language_switcher.dart';

/// Просмотр всей БД методов озвучки: таблица `sentence_methods` на
/// сервере — все предложения всех текстов проекта (island/poi/sentence)
/// со способом озвучки из пяти (edge, edge_marked, qwen, qwen_marked,
/// ruaccent). Роут /admin/methods, вход — тот же пароль, что у редактора.
class AdminMethodsPage extends ConsumerWidget {

  const AdminMethodsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {

    final authed = ref.watch(adminAuthedProvider);

    if (!authed) {
      return const AdminLoginPage();
    }

    final methodsAsync = ref.watch(sentenceMethodsProvider);

    final l10n = adminUiL10n();

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.adminMethodsTitle),
        leading: IconButton(
          tooltip: l10n.adminMethodsBackTooltip,
          onPressed: () => context.go('/admin'),
          icon: const Icon(LucideIcons.arrowLeft),
        ),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 12),
            child: Center(child: AdminLanguageSwitcher()),
          ),
        ],
      ),
      body: methodsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(
          child: StatePlaceholder(
            icon: LucideIcons.cloudOff,
            title: l10n.adminMethodsDbError,
            description: '$e',
          ),
        ),
        data: (methods) => _MethodsView(methods: methods),
      ),
    );
  }
}

class _MethodsView extends ConsumerStatefulWidget {

  const _MethodsView({required this.methods});

  final List<SentenceMethod> methods;

  @override
  ConsumerState<_MethodsView> createState() => _MethodsViewState();
}

class _MethodsViewState extends ConsumerState<_MethodsView> {

  String? _islandFilter;

  String? _voiceFilter;

  static const _voices = [
    'edge',
    'edge_marked',
    'qwen',
    'qwen_marked',
    'ruaccent',
  ];

  @override
  Widget build(BuildContext context) {

    final palette = AppPalette.of(context);

    final l10n = adminUiL10n();

    final islands = ({
      for (final m in widget.methods) m.island,
    }).toList()
      ..sort();

    final rows = [
      for (final m in widget.methods)
        if (_islandFilter == null || m.island == _islandFilter)
          if (_voiceFilter == null || m.voice == _voiceFilter) m,
    ];

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String?>(
                  key: const Key('methods-island-filter'),
                  initialValue: _islandFilter,
                  decoration: InputDecoration(
                    labelText: l10n.adminMethodsLocationFilter,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    DropdownMenuItem(
                      value: null,
                      child: Text(l10n.adminMethodsAll),
                    ),
                    for (final i in islands)
                      DropdownMenuItem(value: i, child: Text(i)),
                  ],
                  onChanged: (v) => setState(() => _islandFilter = v),
                ),
              ),
              const SizedBox(width: AppSpace.xs),
              Expanded(
                child: DropdownButtonFormField<String?>(
                  key: const Key('methods-voice-filter'),
                  initialValue: _voiceFilter,
                  decoration: InputDecoration(
                    labelText: l10n.adminMethodsMethodFilter,
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    DropdownMenuItem(
                      value: null,
                      child: Text(l10n.adminMethodsAll),
                    ),
                    for (final v in _voices)
                      DropdownMenuItem(value: v, child: Text(v)),
                  ],
                  onChanged: (v) => setState(() => _voiceFilter = v),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(
              l10n.adminMethodsCount(rows.length, widget.methods.length),
              style: AppText.meta.copyWith(color: palette.onSurfaceMuted),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: ListView.builder(
            itemCount: rows.length,
            itemBuilder: (context, index) {
              final m = rows[index];
              return ListTile(
                key: Key('method-${m.island}-${m.poi}-${m.sentence}'),
                dense: true,
                title: Text('${m.island}/${m.poi} · ${m.fileName}'),
                trailing: Text(
                  m.voice ?? '—',
                  style: AppText.label.copyWith(
                    fontWeight: FontWeight.w800,
                    color: palette.info,
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
