/// Диалоги CRUD админ-панели: создание/удаление локаций и точек,
/// правка метаданных POI. Структура пакета уходит коммитом через
/// [AdminContentOps], тексты — строками в БД Frankfurt.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/widgets/app_snack_bar.dart';
import 'admin_ru_locale.dart';
import '../../../core/widgets/single_modal_dialog.dart';
import '../../poi/utils/poi_category.dart';
import '../../settings/providers/locale_provider.dart';
import '../providers/admin_providers.dart';
import '../services/admin_content_crud.dart';
import '../services/admin_content_ops.dart';
import '../services/admin_lang.dart' show adminLangForUiLocale;
import 'admin_error_text.dart';

/// Операции CRUD на языке, выбранном в админке: строки БД (название и
/// стартовая статья) создаются для той же локали, что и редактор.
AdminContentOps _ops(WidgetRef ref) => AdminContentOps(
      ref.read(githubContentServiceProvider),
      contentDb: ref.read(contentDbServiceProvider),
      stressDb: ref.read(stressDbServiceProvider),
      exclusionsDb: ref.read(exclusionsDbServiceProvider),
      lang: adminLangForUiLocale(ref.read(localeProvider)),
    );

/// Ждёт завершения анимации закрытия маршрута диалога и только потом
/// освобождает контроллеры: пока маршрут уходит, TextField внутри него
/// ещё обращается к контроллеру («used after being disposed»).
Future<void> _disposeAfterRouteClosed(
  VoidCallback dispose,
  Future<void>? routeClosed,
) async {
  if (routeClosed != null) {
    await routeClosed;
  }

  dispose();
}

/// Служебный диалог с busy-состоянием: [action] выполняется по «ОК»,
/// при ошибке — снекбар, при успехе — закрытие + снекбар результата.
Future<void> _runCrudAction(
  BuildContext context,
  WidgetRef ref, {
  required String busyText,
  required Future<String> Function() action,
}) async {

  // TASK V/R2c: busy-диалог — единственная модальная поверхность.
  showSingleModalDialog<void>(
    context,
    barrierDismissible: false,
    builder: (_) => AdminRuLocale(
      child: AlertDialog(
        content: Row(
          children: [
            const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: AppSpace.m),
            Flexible(child: Text(busyText)),
          ],
        ),
      ),
    ),
  ).ignore();

  try {
    final result = await action();

    if (context.mounted) {
      Navigator.of(context).pop();

      showAppSnackBar(context, result);
    }
  } catch (e) {
    if (context.mounted) {
      Navigator.of(context).pop();

      showAppSnackBar(context, adminUiL10n().adminCrudError(adminErrorText(adminUiL10n(), e)));
    }
  }
}

// --- локации ---

/// Диалог новой локации: id (slug) + название.
Future<void> showNewLocationDialog(
  BuildContext context,
  WidgetRef ref,
  String regionId,
  String regionName,
) async {
  final l10n = adminUiL10n();

  final idController = TextEditingController();
  final nameController = TextEditingController();

  // Маршрут диалога запоминаем, чтобы освободить контроллеры только
  // после его закрытия.
  Future<void>? routeClosed;

  final ok = await showSingleModalDialog<bool>(
    context,
    builder: (dialogContext) =>
        AdminRuLocale(child: AlertDialog(
      title: Text(adminUiL10n().adminCrudNewLocationTitle(regionName)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: idController,
            autofocus: true,
            decoration: InputDecoration(
              labelText: adminUiL10n().adminCrudIdLabel,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: AppSpace.s),
          TextField(
            controller: nameController,
            decoration: InputDecoration(
              labelText: adminUiL10n().adminCrudNameLabel,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () {
            routeClosed ??= ModalRoute.of(dialogContext)?.completed;

            Navigator.of(dialogContext).pop(false);
          },
          child: Text(adminUiL10n().adminCrudCancel),
        ),
        FilledButton(
          onPressed: () {
            routeClosed ??= ModalRoute.of(dialogContext)?.completed;

            Navigator.of(dialogContext).pop(true);
          },
          child: Text(adminUiL10n().adminCrudCreate),
        ),
      ],
    ),
    ),
  );

  if (ok != true || !context.mounted) {
    await _disposeAfterRouteClosed(
      () {
        idController.dispose();
        nameController.dispose();
      },
      routeClosed,
    );

    return;
  }

  final locationId = idController.text.trim();

  final name = nameController.text.trim();

  await _disposeAfterRouteClosed(
    () {
      idController.dispose();
      nameController.dispose();
    },
    routeClosed,
  );

  if (!context.mounted) {
    return;
  }

  if (!isValidLocationId(locationId)) {
    showAppSnackBar(
      context,
      adminUiL10n().adminCrudIdHint,
    );
    return;
  }

  if (name.isEmpty) {
    showAppSnackBar(context, adminUiL10n().adminCrudNameRequired);
    return;
  }

  await _runCrudAction(
    context,
    ref,
    busyText: adminUiL10n().adminCrudCreatingLocation,
    action: () async {
      await _ops(ref).createLocation(
        regionId: regionId,
        locationId: locationId,
        name: name,
      );

      return l10n.adminCrudLocationCreated(locationId);
    },
  );
}

/// Подтверждение удаления локации со всеми файлами.
Future<void> showDeleteLocationDialog(
  BuildContext context,
  WidgetRef ref,
  String regionId,
  String locationId,
  String locationName,
) async {
  final l10n = adminUiL10n();

  final ok = await showSingleModalDialog<bool>(
    context,
    builder: (dialogContext) =>
        AdminRuLocale(child: AlertDialog(
      title: Text(
        adminUiL10n().adminCrudDeleteLocationTitle(locationName),
      ),
      content: Text(
        adminUiL10n()
            .adminCrudDeleteLocationBody(regionId, locationId),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(adminUiL10n().adminCrudCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: AppPalette.of(context).accent,
          ),
          child: Text(adminUiL10n().adminCrudDelete),
        ),
      ],
    ),
    ),
  );

  if (ok != true || !context.mounted) {
    return;
  }

  await _runCrudAction(
    context,
    ref,
    busyText: adminUiL10n().adminCrudDeletingLocation,
    action: () async {
      await _ops(ref).deleteLocation(
        regionId: regionId,
        locationId: locationId,
      );

      return l10n.adminCrudLocationDeleted(locationId);
    },
  );
}

// --- точки (POI) ---

/// Общие поля формы точки: название, категория, координаты, радиус, номер.
class _PoiFormFields {

  _PoiFormFields() {
    category = kPoiCategories.keys.first;
  }

  final titleController = TextEditingController();

  final latController = TextEditingController();

  final lngController = TextEditingController();

  final radiusController = TextEditingController();

  final numberController = TextEditingController();

  String? category;

  void dispose() {
    titleController.dispose();
    latController.dispose();
    lngController.dispose();
    radiusController.dispose();
    numberController.dispose();
  }
}

Widget _poiFormBody(BuildContext context, _PoiFormFields fields) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: fields.titleController,
          autofocus: true,
          decoration: InputDecoration(
            labelText: adminUiL10n().adminCrudNameLabel,
            border: const OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: AppSpace.xs),
        DropdownButtonFormField<String>(
          initialValue: fields.category,
          isDense: true,
          decoration: InputDecoration(
            labelText: adminUiL10n().adminCrudCategoryLabel,
            border: const OutlineInputBorder(),
          ),
          items: [
            for (final entry in kPoiCategories.entries)
              DropdownMenuItem(
                value: entry.key,
                child: Text(entry.value.label),
              ),
          ],
          onChanged: (value) {
            fields.category = value;
          },
        ),
        const SizedBox(height: AppSpace.xs),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: fields.latController,
                decoration: InputDecoration(
                  labelText: adminUiL10n().adminCrudLatLabel,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(
                    RegExp(r'[0-9.,-]'),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpace.xs),
            Expanded(
              child: TextField(
                controller: fields.lngController,
                decoration: InputDecoration(
                  labelText: adminUiL10n().adminCrudLngLabel,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(
                    RegExp(r'[0-9.,-]'),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpace.xs),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: fields.radiusController,
                decoration: InputDecoration(
                  labelText: adminUiL10n().adminCrudRadiusLabel,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                ],
              ),
            ),
            const SizedBox(width: AppSpace.xs),
            Expanded(
              child: TextField(
                controller: fields.numberController,
                decoration: InputDecoration(
                  labelText: adminUiL10n().adminCrudNumberLabel,
                  border: const OutlineInputBorder(),
                  isDense: true,
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                ],
              ),
            ),
          ],
        ),
      ],
    );

/// Парсит поля формы; null + снекбар при ошибке ввода.
NewPoiInput? _parsePoiForm(
  BuildContext context,
  _PoiFormFields fields,
) {
  final title = fields.titleController.text.trim();

  if (title.isEmpty) {
    showAppSnackBar(context, adminUiL10n().adminCrudNameRequired);
    return null;
  }

  double parseCoord(String raw, String label) {
    final value = double.tryParse(raw.trim().replaceAll(',', '.'));

    if (value == null) {
      throw FormatException(
        adminUiL10n().adminCrudCoordNotNumber(label, raw),
      );
    }

    return value;
  }

  try {
    final lat = parseCoord(
      fields.latController.text,
      adminUiL10n().adminCrudLatLabel,
    );
    final lng = parseCoord(
      fields.lngController.text,
      adminUiL10n().adminCrudLngLabel,
    );

    final radiusRaw = fields.radiusController.text.trim();
    final numberRaw = fields.numberController.text.trim();

    return NewPoiInput(
      title: title,
      latitude: lat,
      longitude: lng,
      radius: radiusRaw.isEmpty ? null : double.tryParse(radiusRaw),
      category: fields.category,
      number: numberRaw.isEmpty ? null : int.tryParse(numberRaw),
    );
  } on FormatException catch (e) {
    showAppSnackBar(context, e.message);
    return null;
  }
}

/// Диалог новой точки в локации.
Future<void> showNewPoiDialog(
  BuildContext context,
  WidgetRef ref,
  String locationId,
  String locationName,
) async {
  final l10n = adminUiL10n();

  final fields = _PoiFormFields();

  // Маршрут диалога запоминаем, чтобы освободить контроллеры только
  // после его закрытия.
  Future<void>? routeClosed;

  final ok = await showSingleModalDialog<bool>(
    context,
    builder: (dialogContext) =>
        AdminRuLocale(child: AlertDialog(
      title: Text(adminUiL10n().adminCrudNewPoiTitle(locationName)),
      content: SingleChildScrollView(child: _poiFormBody(context, fields)),
      actions: [
        TextButton(
          onPressed: () {
            routeClosed ??= ModalRoute.of(dialogContext)?.completed;

            Navigator.of(dialogContext).pop(false);
          },
          child: Text(adminUiL10n().adminCrudCancel),
        ),
        FilledButton(
          onPressed: () {
            routeClosed ??= ModalRoute.of(dialogContext)?.completed;

            Navigator.of(dialogContext).pop(true);
          },
          child: Text(adminUiL10n().adminCrudCreate),
        ),
      ],
    ),
    ),
  );

  if (ok != true || !context.mounted) {
    await _disposeAfterRouteClosed(fields.dispose, routeClosed);

    return;
  }

  final input = _parsePoiForm(context, fields);

  await _disposeAfterRouteClosed(fields.dispose, routeClosed);

  if (!context.mounted) {
    return;
  }

  if (input == null) {
    return;
  }

  await _runCrudAction(
    context,
    ref,
    busyText: adminUiL10n().adminCrudCreatingPoi,
    action: () async {
      final id = await _ops(ref).createPoi(
        locationId: locationId,
        input: input,
      );

      return l10n.adminCrudPoiCreated(id);
    },
  );
}

/// Диалог правки метаданных точки (из оглавления или шапки редактора).
Future<void> showEditPoiMetaDialog(
  BuildContext context,
  WidgetRef ref,
  String locationId,
  String poiId,
) async {
  final l10n = adminUiL10n();

  final ops = _ops(ref);

  PoiMetaInput meta;

  try {
    meta = await ops.loadPoiMeta(locationId: locationId, poiId: poiId);
  } catch (e) {
    if (context.mounted) {
      showAppSnackBar(
        context,
        adminUiL10n().adminCrudMetaLoadError(adminErrorText(adminUiL10n(), e)),
      );
    }
    return;
  }

  if (!context.mounted) {
    return;
  }

  final fields = _PoiFormFields();

  fields.titleController.text = meta.title;
  fields.latController.text = meta.latitude.toString();
  fields.lngController.text = meta.longitude.toString();
  fields.radiusController.text = meta.radius?.toString() ?? '';
  fields.numberController.text = meta.number?.toString() ?? '';
  fields.category = meta.category != null && kPoiCategories.containsKey(meta.category)
      ? meta.category
      : kPoiCategories.keys.first;

  // Маршрут диалога запоминаем, чтобы освободить контроллеры только
  // после его закрытия.
  Future<void>? routeClosed;

  final ok = await showSingleModalDialog<bool>(
    context,
    builder: (dialogContext) =>
        AdminRuLocale(child: AlertDialog(
      title: Text(adminUiL10n().adminCrudPoiMetaTitle(poiId)),
      content: SingleChildScrollView(child: _poiFormBody(context, fields)),
      actions: [
        TextButton(
          onPressed: () {
            routeClosed ??= ModalRoute.of(dialogContext)?.completed;

            Navigator.of(dialogContext).pop(false);
          },
          child: Text(adminUiL10n().adminCrudCancel),
        ),
        FilledButton(
          onPressed: () {
            routeClosed ??= ModalRoute.of(dialogContext)?.completed;

            Navigator.of(dialogContext).pop(true);
          },
          child: Text(adminUiL10n().adminSaveButton),
        ),
      ],
    ),
    ),
  );

  if (ok != true || !context.mounted) {
    await _disposeAfterRouteClosed(fields.dispose, routeClosed);

    return;
  }

  final parsed = _parsePoiForm(context, fields);

  await _disposeAfterRouteClosed(fields.dispose, routeClosed);

  if (!context.mounted) {
    return;
  }

  if (parsed == null) {
    return;
  }

  await _runCrudAction(
    context,
    ref,
    busyText: adminUiL10n().adminCrudSaving,
    action: () async {
      await ops.updatePoiMeta(
        locationId: locationId,
        poiId: poiId,
        input: PoiMetaInput(
          title: parsed.title,
          latitude: parsed.latitude,
          longitude: parsed.longitude,
          radius: parsed.radius,
          category: parsed.category,
          number: parsed.number,
        ),
      );

      return l10n.adminCrudMetaSaved(poiId);
    },
  );
}

/// Подтверждение удаления точки (текст, аудио, фото тоже удаляются).
Future<void> showDeletePoiDialog(
  BuildContext context,
  WidgetRef ref,
  String locationId,
  String poiId,
  String title,
) async {
  final l10n = adminUiL10n();

  final ok = await showSingleModalDialog<bool>(
    context,
    builder: (dialogContext) =>
        AdminRuLocale(child: AlertDialog(
      title: Text(adminUiL10n().adminCrudDeletePoiTitle(title)),
      content: Text(adminUiL10n().adminCrudDeletePoiBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(adminUiL10n().adminCrudCancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(dialogContext).pop(true),
          style: FilledButton.styleFrom(
            backgroundColor: AppPalette.of(context).accent,
          ),
          child: Text(adminUiL10n().adminCrudDelete),
        ),
      ],
    ),
    ),
  );

  if (ok != true || !context.mounted) {
    return;
  }

  await _runCrudAction(
    context,
    ref,
    busyText: adminUiL10n().adminCrudDeletingPoi,
    action: () async {
      await _ops(ref).deletePoi(locationId: locationId, poiId: poiId);

      return l10n.adminCrudPoiDeleted(poiId);
    },
  );
}
