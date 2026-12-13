// Доступ к файлам репозитория из тестов: тесты обычно запускаются
// из корня пакета (clients/web), но при запуске из другого cwd
// (IDE, другой раннер) путь резолвится от расположения этого файла.

import 'dart:io';

/// Корень пакета (clients/web): родитель каталога test/support.
Directory get repoRoot {
  final fromScript = File(Platform.script.toFilePath()).parent.parent.parent;
  if (Directory('${fromScript.path}/lib').existsSync()) {
    return fromScript;
  }
  return Directory.current;
}

/// Читает файл относительно корня пакета.
String readRepoFile(String relativePath) {
  final fromCwd = File(relativePath);
  if (fromCwd.existsSync()) {
    return fromCwd.readAsStringSync();
  }
  return File('${repoRoot.path}/$relativePath').readAsStringSync();
}

/// Каталог относительно корня пакета.
Directory repoDir(String relativePath) {
  final fromCwd = Directory(relativePath);
  if (fromCwd.existsSync()) {
    return fromCwd;
  }
  return Directory('${repoRoot.path}/$relativePath');
}
