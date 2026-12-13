#!/usr/bin/env bash
# Полная автономная проверка веб-клиента: analyze → test → сборка web.
# Выход с ненулевым кодом при любой ошибке (для CI / автономного запуска).
#
# Использование:
#   tool/verify.sh                # всё
#   tool/verify.sh --no-build     # только analyze + test
#   tool/verify.sh --skip-e2e        # без web-smoke и e2e языкового пака (нужен Chrome + playwright)
#   tool/verify.sh --skip-image-backup # без гейта снимка фото content/_copy (нет снимка локально)
#   tool/verify.sh --deploy-web      # web-шаг = деплой-сборка (release + define'ы),
#                                    # после неё гейт define'ов проверяет сам бандл

set -uo pipefail

# Flutter SDK: по умолчанию машина-специфичный путь, переопределяется
# переменной окружения (переносимость на другие хосты/CI).
FLUTTER_ROOT="${FLUTTER_ROOT:-/home/pi/flutter}"

if [ ! -x "$FLUTTER_ROOT/bin/flutter" ]; then
  echo "✗ Flutter не найден: $FLUTTER_ROOT/bin/flutter"
  echo "  Задай FLUTTER_ROOT=<путь к SDK> и повтори."
  exit 1
fi

export PATH="$FLUTTER_ROOT/bin:$PATH"

cd "$(dirname "$0")/.."

NO_BUILD=0
SKIP_E2E=0
DEPLOY_WEB=0
SKIP_IMAGE_BACKUP="${SKIP_IMAGE_BACKUP:-0}"
for arg in "$@"; do
  case "$arg" in
    --no-build) NO_BUILD=1 ;;
    --skip-e2e) SKIP_E2E=1 ;;
    --deploy-web) DEPLOY_WEB=1 ;;
    --skip-image-backup) SKIP_IMAGE_BACKUP=1 ;;
    *) echo "Неизвестный аргумент: $arg" >&2; exit 2 ;;
  esac
done

failures=0

step() {
  echo ""
  echo "=== $1 ==="
}

run() {
  local name="$1"; shift
  echo ">>> $*"
  if ! "$@"; then
    echo "!!! СТУПЕНЬ '$name' ПРОВАЛЕНА" >&2
    failures=$((failures + 1))
  fi
}

step "flutter analyze"
# Только реальные ошибки считаем блокирующими; известные info/warning-линты
# (dangling doc comments, depend_on_referenced_packages и т.п.) игнорируем.
# FIX-ALL(ANALYZE-PATH): flutter analyze поднимает analysis server в LSP-режиме,
# и на не-ASCII пути воркспейса тот умирает на разборе initialize («Unterminated
# string», код 255) — гейт молча ломался на любом кириллическом worktree'е.
# dart analyze даёт тот же разбор (инфы по умолчанию не фатальны) и работает на
# любом пути, поэтому отказ flutter перезапускается им.
if flutter analyze --no-pub --no-fatal-warnings --no-fatal-infos; then
  echo ">>> гейт анализа пройден (flutter analyze)"
else
  echo "!!! ВНИМАНИЕ: flutter analyze НЕ отработал (на не-ASCII пути analysis server" >&2
  echo "!!! умирает на разборе initialize, код 255) — гейт анализа выполняет dart analyze" >&2
  run "analyze" dart analyze --no-fatal-warnings lib test
fi

step "flutter test"
run "test" flutter test --no-pub

step "проверка регистрации ассетов контента"
run "assets" python3 tool/check_assets.py

# OR-48: снимок фотографий content/_copy — точка отката при замене кадров.
# Каталог gitignored и в assets не зарегистрирован, поэтому потеряться мог
# молча (снимок пропал один раз — восстановлен заново). Гейт требует
# манифеста и сверяет хеши всех фото снимка плюс состав медиа живых локаций;
# сельфтест на стабах покрывает каждую ветку check и restore.
step "снимок фотографий — точка отката (OR-48)"
run "image backup selftest" python3 tool/image_backup.py --selftest
if [ "$SKIP_IMAGE_BACKUP" = "1" ]; then
  echo ">>> гейт пропущен (--skip-image-backup / SKIP_IMAGE_BACKUP=1)"
else
  run "image backup check" python3 tool/image_backup.py check
fi
# FIX-ALL(GAPS): сельфтесты инструментов контента и БД раньше не бегали в
# прогоне вовсе — гейты существовали, но полный verify их не проверял.
# Все ступени на стабах и без сети (дешёвые и детерминированные), поэтому
# стоят до сборки бандла.
step "свежесть поисковых индексов и фикстуры названий"
run "search index fresh" python3 tool/build_search_index.py --check
run "db titles fixture" python3 tool/dump_db_titles_fixture.py --check

# ADD-TURKISH: паритет трёх языков контента — число предложений, наличие
# аудио у каждой строки и полнота метаданных каталога по каждому языку.
step "паритет UI-локалей (ru/en/tr): ключи, плейсхолдеры, эндонимы"
run "l10n arb parity selftest" python3 tool/check_l10n_parity.py --selftest
run "l10n arb parity" python3 tool/check_l10n_parity.py

# AU-N2 audit-ui: у каждого ключа каждой локали есть @-описание — gen-l10n
# переносит его в doc-комментарий геттера, поэтому потерянная подсказка
# переводчику сборку не роняет. Гейт требует и паритета покрытия (не «добили»
# только одну локаль), и отсутствия заглушек вместо описаний.
step "@-описания ключей ARB: полнота и паритет по локалям"
run "arb descriptions selftest" python3 tool/check_arb_descriptions.py --selftest
run "arb descriptions" python3 tool/check_arb_descriptions.py

# C2 audit-ui: app_tr.arb — сгенерированный артефакт. Источник переводов лежит
# в репозитории (tool/l10n_src/tr) и обязан собирать файл байт-в-байт, иначе
# турецкий UI нерегенерируем и правки ARB руками затираются следующим прогоном.
step "турецкий ARB собирается из репозиторного источника"
run "tr arb rebuild check" python3 tool/build_tr_arb.py --check

# SPLIT: аудит-срез собирается из клиента (clients/web), клон — clients/web/audit.
# Сельфтест на стабах без сети и без пуша: prepare-only доходит до подготовки,
# ломаный DST и грязный SRC роняют прогон ДО пуша (push только по просьбе).
step "аудит-срез: пути из клиента + prepare-only (сельфтест)"
run "push audit selftest" bash tool/push_audit.sh --selftest
# serve_web: двойное декодирование %-имён ассетов и Range-запросы —
# то, на чём ломался прод (SPA-фолбэк вместо файла). Стабы, без сети.
step "serve_web: двойное декодирование и Range (сельфтест)"
run "serve web selftest" python3 tool/serve_web.py --selftest

step "flutter gen-l10n (no diff)"
if [ -n "$(git status --porcelain lib/l10n)" ]; then
  echo "!!! ГЕЙТ gen-l10n ПРОВАЛЕН: lib/l10n изменён в рабочей копии до запуска гейта." >&2
  echo "!!! Закоммитьте или откатите изменения lib/l10n и повторите verify." >&2
  failures=$((failures + 1))
else
  echo ">>> flutter gen-l10n"
  if flutter gen-l10n; then
    if [ -n "$(git status --porcelain lib/l10n)" ]; then
      echo "!!! ГЕЙТ gen-l10n ПРОВАЛЕН: flutter gen-l10n даёт diff в lib/l10n — запусти gen-l10n и закоммить результат" >&2
      git checkout -- lib/l10n
      failures=$((failures + 1))
    else
      echo ">>> ok: gen-l10n без diff"
    fi
  else
    echo "!!! flutter gen-l10n упал" >&2
    failures=$((failures + 1))
  fi
fi

# SPLIT: отказы и гейты чистоты бандла остаются в клиентском контуре —
# их инструменты живут в clients/web/tool.
step "отказы и гейты чистоты бандла"
run "parse ekskursiya refusal selftest" python3 tool/parse_ekskursiya.py --selftest
run "verify db texts selftest" python3 tool/verify_db_texts.py --selftest
run "strip manifest texts selftest" python3 tool/strip_manifest_texts.py --selftest
run "audio manifest no texts" python3 tool/strip_manifest_texts.py

# Гейт секретов (контур tool/): работает и без собранного бандла, ловит
# хардкод до сборки. Безусловный — не отключается никакими флагами.
step "гейт секретов (tool/)"
run "secrets gate selftest" bash tool/check_bundle_secrets.sh --selftest
run "secrets gate (tool)" bash tool/check_bundle_secrets.sh

if [ "$NO_BUILD" = "0" ]; then
  # --no-pub обязателен: сетевой pub get на этой машине падает (403) и
  # стирает вручную положенные пакеты из ~/.pub-cache (см. AGENTS.md).
  # TASK D: прод ушёл без --dart-define (обёртка nohup теряла аргументы
  # команды) — читатель молча работал по бандлу ru-RU. Дефолтно шаг остаётся
  # локальным debug (без деплой-define'ов: иначе dev/e2e поедут в прод БД),
  # но гейт контракта define'ов работает ВСЕГДА, а флаг --deploy-web собирает
  # web деплой-скриптом и проверяет define'ы в самом бандле.
  if [ "$DEPLOY_WEB" = "1" ]; then
    step "деплой-сборка web (release + define'ы)"
    run "build deploy web" bash tool/build_deploy_web.sh

    # Имена ассетов уже в прод-виде: encode делает сам деплой-скрипт,
    # decode здесь отменил бы его работу.
    echo ">>> имена ассетов уже в прод-виде (encode внутри build_deploy_web.sh)"
  else
    step "flutter build web --debug"
    run "build web" flutter build web --debug --no-pub --no-web-resources-cdn

    # Декодируем %-escape в именах ассетов — как это делает прод-пайплайн
    # (Layero декодирует пути дважды, см. tool/fix_web_asset_names.py).
    run "decode asset names" python3 tool/fix_web_asset_names.py build/web
  fi

  # Секреты не должны попадать ни в дефолтную сборку (пункт 1 замечаний
  # Sonnet), ни в отслеживаемые скрипты tool/ (находка audit3-code №8:
  # хардкод пароля админки проходил мимо гейта). Скрипт сам сканирует
  # tool/ всегда, а бандл — если он собран.
  run "bundle secrets" bash tool/check_bundle_secrets.sh build/web

  # V5 audit-data2: деплой-бандл не несёт текстов вне БД. Реликты
  # text/*.md жили в /srv/audioguide и отдавались публично — git их не
  # видел, поэтому гейт смотрит на САМ бандл после сборки.
  run "bundle no texts" python3 tool/check_assets.py --bundle=build/web/assets

  # A2: гейт размера бандла — ловит незаметный рост build/web
  # (сейчас ~546 МБ, из них ~497 МБ контент). Лимиты: BUNDLE_MAX_MB /
  # CONTENT_MAX_MB (по умолчанию 600 / 520).
  step "размер бандла (A2)"
  run "bundle size selftest" python3 tool/check_bundle_size.py --selftest
  run "bundle size" python3 tool/check_bundle_size.py build/web

  # TASK D: гейт define'ов деплой-сборки. Сельфтест всегда (быстро, без
  # сети): стабы бандла + контракт «define есть в коде и в скрипте».
  step "define'ы деплой-сборки (TASK D)"
  run "deploy defines selftest" bash tool/build_deploy_web.sh --selftest

  if [ "$DEPLOY_WEB" = "1" ]; then
    # Дефолтный debug намеренно без define'ов — проверяем бандл только там,
    # где сборка деплойная (release + явные define'ы).
    run "bundle defines" bash tool/check_bundle_defines.sh build/web
  else
    echo ">>> локальный debug-бандл намеренно без деплой-define'ов"
    echo ">>> полную проверку бандла включи флагом --deploy-web"
  fi

  # N-F15: собственный web-smoke (роуты, ассеты, слои карты, консоль).
  # Свой порт и свой сервер — pm2-сервер на 8092 не трогаем; скрипт гасит
  # свой сервер сам. --no-build: сборка web уже сделана выше.
  if [ "$SKIP_E2E" = "1" ]; then
    echo ">>> e2e пропущен (--skip-e2e)"
  else
    step "web e2e smoke (tool/e2e_web_test.mjs)"
    run "e2e web" node tool/e2e_web_test.mjs --no-build --port=8099

    step "e2e языкового пака (tool/e2e_lang_pack_test.mjs)"
    run "e2e lang pack" node tool/e2e_lang_pack_test.mjs --no-build --port=8095
  fi

else
  echo ">>> Сборки пропущены (--no-build)"
fi

# SPLIT-FINISH: счётчик failures раньше не проверялся в конце — гейт всегда
# выходил с кодом 0, и упавшая ступень не валила прогон. Итог и код возврата
# как у back/verify.sh.
if [ "$failures" -eq 0 ]; then
  echo "ВСЕ ПРОВЕРКИ ПРОЙДЕНЫ"
  exit 0
else
  echo "ПРОВЕРЕНО С ОШИБКАМИ: $failures ступеней не прошло" >&2
  exit 1
fi
