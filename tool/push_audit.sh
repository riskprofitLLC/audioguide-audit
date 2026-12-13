#!/bin/bash
# Аудиторский пуш: срез главного кода проекта в отдельный репозиторий
# riskprofitLLC/audioguide-audit (для внешнего аудита).
#
# Состав среза — только то, что нужно для проверки КОДА:
#   lib/            — весь код приложения (Dart)
#   test/           — тесты, кроме дублирующих layout/admin и
#                     самых объёмных (>10 КБ каждый) — их суммарный
#                     вес давил на лимит без потери ценности аудита
#   tool/           — только базовые инструменты проверки
#                     (verify.sh, check_assets.py, push_audit.sh)
#   pubspec.yaml, analysis_options.yaml
#
# НЕ входят: content/, assets/, build/, web/, android/, promts/,
# web/vendor, песочницы платформ, AGENTS.md (правила для агентов —
# смотреть в основном репо), контент-генераторы tool/.
#
# ОГРАНИЧЕНИЕ РАЗМЕРА (см. AGENTS.md «Аудиторский репозиторий»):
# совокупный размер всех файлов среза не должен превышать
# AUDIT_LIMIT_KB. Скрипт проверяет лимит ПЕРЕД пушем и падает
# при превышении — рост среза требует осознанного решения
# (почистить состав или поднять лимит в AGENTS.md).
# 13.12.2026: лимит поднят 2600 → 4200 КБ — проект вырос (l10n на 4
# языка, админка, Киликия); сгенерированные app_localizations*.dart
# из среза исключены (генерируются из .arb, которые в срезе есть).
#
# ИСТОРИЮ НЕ ВЕДЁМ: каждый запуск перезаписывает репо одним
# коммитом «Аудит-срез: <sha> <сообщение источника>» (force push) —
# история изменений и так живёт в основном репозитории, а блобы
# повторных срезов лишь распухали бы без пользы.
#
# ПОСТ-ПРОВЕРКА ОБЯЗАТЕЛЬНА (правило AGENTS.md): после force push
# сверяем origin/main с локальным коммитом через ls-remote. Вывод
# «✔» самого скрипта доказательством НЕ считается — молчаливый
# отказ push (права, защита ветки, сеть) ронял бы доверие к аудиту.
#
# Запуск: bash tool/push_audit.sh — ОБЯЗАТЕЛЬНО после каждого пуша
# в main основного репозитория (AGENTS.md, «Аудиторский репозиторий»).

set -euo pipefail

# Пути основного репо и клона аудита: по умолчанию — машина-специфичные,
# переопределяются переменными окружения (переносимость).
# SPLIT: клон аудита переехал ВНУТРЬ клиента (`clients/web/audit`) и
# исключён из git через `.gitignore` (`/clients/web/audit/`) — аудит под
# рукой, пуш идёт из этой папки (решение владельца 03.11.2026).
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="${AUDIT_SRC_DIR:-$(cd "$SELF_DIR/.." && pwd)}"
DST="${AUDIT_DST_DIR:-$SRC/audit}"

# Лимит совокупного размера файлов аудита (КБ). Фактический срез
# ужали на ~20% (удалены promts/, android/, часть tool/ и самые
# объёмные дублирующие тесты): было 2530 КБ, стало ~2020 КБ.
AUDIT_LIMIT_KB=4200

# SPLIT: prepare-only готовит срез и коммитит локально, до пуша не доходит;
# --selftest гоняет стабы без сети (tool/push_audit_selftest.sh).
PREPARE_ONLY=0
SELFTEST=0
for arg in "$@"; do
  case "$arg" in
    --prepare-only|--no-push|--dry-run) PREPARE_ONLY=1 ;;
    --selftest) SELFTEST=1 ;;
    *) echo "Неизвестный аргумент: $arg" >&2; exit 2 ;;
  esac
done
if [ "$SELFTEST" = "1" ]; then
  exec bash "$SELF_DIR/push_audit_selftest.sh"
fi

if [ ! -d "$DST/.git" ]; then
  echo "✗ Клона аудиторского репо нет: $DST"
  echo "  git clone ssh://git@ssh.github.com:443/riskprofitLLC/audioguide-audit.git $DST"
  exit 1
fi

# Каталог аудита внутри основного репо обязан быть исключён из git,
# иначе вложенный репозиторий попадёт в индекс/архив основного.
if [ "$DST" = "$SRC/audit" ] && ! git -C "$SRC" check-ignore -q audit; then
  echo "✗ $DST не исключён из git (нужна строка '/clients/web/audit/' в .gitignore)."
  exit 1
fi

if [ -n "$(cd "$SRC" && git status --porcelain --untracked-files=no)" ]; then
  echo "✗ В основном репо есть незакоммиченные изменения — сначала коммит."
  exit 1
fi

MAIN_SHA="$(cd "$SRC" && git rev-parse --short HEAD)"
MAIN_MSG="$(cd "$SRC" && git log -1 --pretty=%s)"

echo ">>> Синхронизация среза аудита ($MAIN_SHA)…"

rsync -a --delete --exclude '__pycache__' --exclude '*.pyc' \
  --exclude 'l10n/app_localizations*.dart' \
  "$SRC/lib/"            "$DST/lib/"
rsync -a --delete --exclude '__pycache__' --exclude '*.pyc' \
  "$SRC/test/"           "$DST/test/"

# Ужимаем test/: удаляем дублирующие layout/admin-тесты и самые
# объёмные файлы (>7 КБ) — для аудита кода они избыточны.
find "$DST/test" -type f \( -name '*layout*' -o -name 'admin_*' \) -delete
find "$DST/test" -type f -name '*_test.dart' -size +7k -delete

# tool/: только базовые инструменты проверки.
rm -rf "$DST/tool"
mkdir -p "$DST/tool/audit"
for f in verify.sh check_assets.py push_audit.sh; do
  [ -f "$SRC/tool/$f" ] && cp "$SRC/tool/$f" "$DST/tool/$f"
done
cp "$SRC/tool/audit/README.md" "$DST/tool/audit/README.md"

# promts/, web/, android/ в срез больше не входят (ужали на ~20%).
rm -rf "$DST/prompts" "$DST/web" "$DST/android"

# AGENTS.md в срез НЕ входит: это правила для агентов-разработчиков,
# не описание кода; полные инварианты — в основном репозитории.
# Заодно вычищаем хвосты прошлых срезов (файл мог остаться от
# прежнего состава — rsync корня его не удаляет).
rm -f "$DST/AGENTS.md"
rm -rf "$DST/promts"

for f in pubspec.yaml analysis_options.yaml; do
  [ -f "$SRC/$f" ] && cp "$SRC/$f" "$DST/$f"
done

# README аудиторского репо — из главного (описание среза живёт в главном)
cp "$SRC/tool/audit/README.md" "$DST/README.md"

# ---- Контроль размера (AGENTS.md «Аудиторский репозиторий») ----
# -print0/xargs -0: имена файлов с пробелами (test/*, tool/*.mjs)
# не рвали конвейер (баг 16, замечания Sonnet).
TREE_KB=$(find "$DST" -path "$DST/.git" -prune -o -type f -print0 \
  | xargs -0 stat -c%s | awk '{s+=$1} END{printf "%d", (s+1023)/1024}')

echo "Совокупный размер файлов аудита: ${TREE_KB} КБ (лимит ${AUDIT_LIMIT_KB} КБ)"

if [ "$TREE_KB" -gt "$AUDIT_LIMIT_KB" ]; then
  echo "✗ Срез превышает лимит: ${TREE_KB} КБ > ${AUDIT_LIMIT_KB} КБ."
  echo "  Ужать состав (см. AGENTS.md «Аудиторский репозиторий»)"
  echo "  или осознанно поднять лимит с записью в AGENTS.md."
  exit 1
fi

cd "$DST"

# Фактическая сверка origin/main с локальным срезом: без неё вывод
# «✔» скрипта сам по себе НЕ является доказательством обновления.
verify_remote() {
  local remote_sha local_sha
  remote_sha="$(git ls-remote origin refs/heads/main | cut -f1)"
  local_sha="$(git rev-parse HEAD)"
  if [ -z "$remote_sha" ] || [ "$remote_sha" != "$local_sha" ]; then
    echo "✗ Аудит НЕ подтверждён: origin/main=${remote_sha:-<нет>}, срез=$local_sha"
    echo "  Файлы на GitHub могли НЕ обновиться — проверь права/защиту ветки"
    echo "  репо riskprofitLLC/audioguide-audit и повтори."
    exit 1
  fi
  echo "✔ origin/main подтверждён ls-remote: ${remote_sha:0:7}"
}

if [ -z "$(git status --porcelain)" ]; then
  if [ "$PREPARE_ONLY" = "1" ]; then
    echo ">>> prepare-only: срез не изменился, пуш пропущен"
    exit 0
  fi
  # Содержательно пушить нечего, но совпадение с GitHub всё равно
  # проверяем: расхождение = прошлый пуш не доехал.
  echo "Срез не изменился — сверяем с origin…"
  verify_remote
  exit 0
fi

# История не нужна: репо перезаписывается одним коммитом-срезом
# (orphan-ветка → старую main удалить → переименовать → force push).
FRESH="audit-fresh-$(date +%s)"
git checkout -q --orphan "$FRESH"
git add -A
git commit -q -m "Аудит-срез: $MAIN_SHA $MAIN_MSG"
git branch -q -D main 2>/dev/null || true
git branch -q -m main
if [ "$PREPARE_ONLY" = "1" ]; then
  echo ">>> prepare-only: срез подготовлен и закоммичен локально, пуш пропущен"
  exit 0
fi
if ! git push -q -f origin main; then
  # Пуш не прошёл: локальная main — orphan-срез, расходится с origin/main.
  # Возвращаем локальную main на последний известный origin/main, чтобы
  # следующий запуск не работал от оторванного коммита.
  echo "✗ Пуш не удался — возвращаю локальную main на origin/main" >&2
  git branch -f main origin/main \
    || echo "⚠ не удалось вернуть main на origin/main — проверьте вручную: git -C $DST branch -f main origin/main" >&2
  exit 1
fi

# ---- Пост-верификация пуша (AGENTS.md «Аудиторский репозиторий») ----
verify_remote

# Локальный .git не должен копить блобы прошлых срезов
git reflog expire --expire=now --all >/dev/null 2>&1
git gc --prune=now --quiet >/dev/null 2>&1

echo "✔ Аудиторский репо обновлён (один коммит, без истории): $(git log --oneline -1)"
