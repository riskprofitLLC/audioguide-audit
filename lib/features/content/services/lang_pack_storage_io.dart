import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'lang_pack_storage_base.dart';


/// Фабрика хранилища языковых паков (платформенная): native — файлы в
/// documents dir.
LangPackStorage createLangPackStorage() => LangPackStorageIo();


/// Хранилище языковых паков на native: файлы в documents dir.
final class LangPackStorageIo implements LangPackStorage, PackStorageCommitter {

  Future<Directory> _dir(String locale) async {
    final root = await getApplicationDocumentsDirectory();
    return Directory('${root.path}/lang_packs/$locale');
  }


  @override
  Future<Uint8List?> read(String locale, String relPath) async {
    final file = File('${(await _dir(locale)).path}/$relPath');
    if (!file.existsSync()) return null;
    return file.readAsBytes();
  }


  @override
  Future<void> write(String locale, String relPath, Uint8List bytes) async {
    final dir = await _dir(locale);
    final file = File('${dir.path}/$relPath');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
  }


  @override
  Future<void> clear(String locale) async {
    final dir = await _dir(locale);
    if (dir.existsSync()) {
      await dir.delete(recursive: true);
    }
  }


  /// Атомарный своп каталогами: staging → основной, прежний пак уходит
  /// в корзину и удаляется после успешного rename.
  @override
  Future<void> commit(
    String stagingLocale,
    String locale,
    List<String> relPaths,
  ) async {
    final root = await getApplicationDocumentsDirectory();
    final base = '${root.path}/lang_packs';
    final stagingDir = Directory('$base/$stagingLocale');
    if (!stagingDir.existsSync()) return;
    final mainDir = Directory('$base/$locale');
    final trashDir = Directory('$base/$locale.trash');
    if (trashDir.existsSync()) {
      await trashDir.delete(recursive: true);
    }
    if (mainDir.existsSync()) {
      await mainDir.rename(trashDir.path);
    }
    await stagingDir.rename(mainDir.path);
    if (trashDir.existsSync()) {
      await trashDir.delete(recursive: true);
    }
  }
}
