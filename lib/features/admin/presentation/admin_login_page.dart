/// Экран входа в админ-панель: одно поле пароля, без логина.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/theme.dart';
import 'admin_ru_locale.dart';
import '../providers/admin_providers.dart';
import 'widgets/admin_language_switcher.dart';

class AdminLoginPage extends ConsumerStatefulWidget {

  const AdminLoginPage({super.key});

  @override
  ConsumerState<AdminLoginPage> createState() => _AdminLoginPageState();
}

class _AdminLoginPageState extends ConsumerState<AdminLoginPage> {

  final _controller = TextEditingController();

  String? _error;

  @override
  void dispose() {

    _controller.dispose();

    super.dispose();
  }

  bool _submitting = false;

  Future<void> _submit() async {

    final password = _controller.text.trim();

    if (password.isEmpty || _submitting) {
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    final result = await ref.read(adminLoginVerifierProvider)(password);

    if (!mounted) {
      return;
    }

    switch (result) {
      case AdminLoginResult.ok:
        ref.read(adminPasswordProvider.notifier).state = password;
        ref.read(adminAuthedProvider.notifier).signIn();
        context.go('/admin');
      case AdminLoginResult.wrongPassword:
        setState(() {
          _submitting = false;
          _error = adminUiL10n().adminLoginWrongPassword;
        });
      case AdminLoginResult.unavailable:
        setState(() {
          _submitting = false;
          _error = adminUiL10n().adminLoginUnavailable;
        });
    }
  }

  @override
  Widget build(BuildContext context) {

    final palette = AppPalette.of(context);

    final l10n = adminUiL10n();

    return Scaffold(
      backgroundColor: palette.surface,
      body: Stack(
        children: [
          // Переключатель языка админ-панели — сверху, виден сразу.
          const Positioned(
            top: 8,
            right: 12,
            child: AdminLanguageSwitcher(),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Padding(
                padding: const EdgeInsets.all(AppSpace.l),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [

                    Text(
                      l10n.adminLoginTitle,
                      style: AppText.h2,
                      textAlign: TextAlign.center,
                    ),

                    const SizedBox(height: AppSpace.xs),

                    Text(
                      l10n.adminLoginHint,
                      style: AppText.body.copyWith(
                        color: palette.onSurfaceMuted,
                      ),
                      textAlign: TextAlign.center,
                    ),

                    const SizedBox(height: AppSpace.l),

                    TextField(
                      controller: _controller,
                      obscureText: true,
                      autofillHints: const [AutofillHints.password],
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: l10n.adminLoginPasswordLabel,
                        errorText: _error,
                      ),
                    ),

                    const SizedBox(height: AppSpace.m),

                    FilledButton(
                      onPressed: _submitting ? null : _submit,
                      child: _submitting
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(l10n.adminLoginSubmit),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
