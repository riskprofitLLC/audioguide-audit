#!/usr/bin/env python3
"""Проверка регистрации контентных ассетов в pubspec.yaml.

Flutter пакует в asset-бандл только то, что перечислено в секции
`assets:` pubspec.yaml. Каталог (`content/.../images/`) включает
только файлы НЕПОСРЕДСТВЕННО в нём — подпапки требуют своей
строки (flutter_tools читает каталоги через listSync() без
recursive). Новый регион/локацию нужно зарегистрировать вручную,
и легко забыть подпапку `images/no-way/poi-NN/` или нового
маршрута.

Аудио в бандл НЕ входит (TASK A1, 08.12.2026): mp3 отдаёт audio-store
на Frankfurt (`/audioguide/audio-store/<locale>/…`), плеер качает их
по требованию и кеширует на устройстве. Поэтому `audio/` не считается
payload-файлом и не требует записи в `assets:`.

Скрипт проходит по `content/` и для каждого файла проверяет, есть
ли зарегистрированный путь, который его покрывает: точная запись
файла или ЕГО непосредственный родительский каталог. Выход != 0,
если найдены незарегистрированные файлы. Подключён в
`tool/verify.sh`. Самотест логики: `python3 tool/check_assets.py
--selftest`.

Тексты в бандле не живут (30.11.2026): `text/*.md` удалены из репозитория
и из `assets:`, статьи читает приложение из БД Frankfurt. Поэтому скрипт
ЕЩЁ и падает, если под `content/**/text/` снова появился `.md` — дубль
текста в бандле недопустим.

Сводки-черновики `*_texts*.md` под `content/` запрещены тоже (TASK
TEXTS-DRAFTS, 02.12.2026): это «человекочитаемые копии» статей, место им —
вне git (`tmp/`, пишет `tool/build_texts_doc.py`). Гейт ловит файл по маске
на любой глубине, включая корень региона.
"""

from __future__ import annotations

import fnmatch
import json
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
CONTENT = REPO / "content"
PUBSPEC = REPO / "pubspec.yaml"


def read_registered_assets() -> list[str]:
    """Возвращает список путей из секции `assets:` pubspec.yaml."""
    try:
        lines = PUBSPEC.read_text(encoding="utf-8").splitlines()
    except OSError as error:
        # Нечитаемый pubspec — ошибка гейта, а не traceback.
        print(f"pubspec.yaml не читается: {error}", file=sys.stderr)
        raise SystemExit(1)
    in_assets = False
    entries: list[str] = []
    for line in lines:
        stripped = line.strip()
        if stripped == "assets:":
            in_assets = True
            continue
        if not in_assets:
            continue
        if line.startswith("  ") or line.startswith("\t"):
            if stripped.startswith("- "):
                entries.append(stripped[2:].strip())
        else:
            # Секция закончилась (другая секция на верхнем уровне).
            break
    return entries


def build_covered_prefixes(entries: list[str]) -> tuple[set[str], set[str]]:
    """Разбивает записи на покрытые каталоги (`каталог/`) и файлы."""
    dirs: set[str] = set()
    files: set[str] = set()
    for entry in entries:
        if entry.endswith("/"):
            dirs.add(entry)
        else:
            files.add(entry)
    return dirs, files


def is_covered(
    rel: str,
    covered_dirs: set[str],
    covered_files: set[str],
) -> bool:
    """Покрыт ли файл (rel) зарегистрированным путём.

    Каталоги в `assets:` НЕ рекурсивны (flutter_tools читает их
    через listSync() без recursive): запись `images/no-way/`
    покрывает только файлы НЕПОСРЕДСТВЕННО в ней, а подпапки
    `poi-NN/` требуют своей строки. Поэтому файл покрыт, только
    если зарегистрирован ЕГО непосредственный родительский
    каталог (или сам файл). Прежняя проверка по всем предкам
    пропускала ту ошибку, ради которой скрипт написан —
    незарегистрированную подпапку нового POI (баг 10, замечания
    Sonnet).
    """
    if rel in covered_files:
        return True
    parent = Path(rel).parent.as_posix()
    if parent == ".":
        return False
    return parent + "/" in covered_dirs


def is_payload_file(rel: str) -> bool:
    """Является ли файл «контентом», который должен попасть в бандл.

    Проверяем только то, что реально грузит приложение:
    manifest.json/poi.json/trails.* в корне локации и всё под
    images/. Каталог audio/ ИСКЛЮЧЁН (TASK A1): аудио отдаёт
    audio-store, в бандл оно не входит. Каталог text/ из проверки ИСКЛЮЧЁН (30.11.2026):
    тексты живут в БД Frankfurt, в бандле их быть не должно —
    is_payload_file для text/ возвращает False.

    Служебные каталоги `content/_*` (`_copy` — снимок фотографий,
    `_new`/`_tmp` — черновики) никогда не грузятся приложением,
    даже когда внутри есть `images/`, и в `assets:` не регистрируются.
    """
    parts = Path(rel).parts
    if any(p.startswith("_") for p in parts[1:-1]):
        return False
    # Тексты статей — только БД: файлы text/ в бандл не идут.
    if "text" in parts:
        return False
    if "images" in parts:
        return True
    # Аудио в бандл не входит (TASK A1): раздаётся из audio-store.
    if "audio" in parts:
        return False
    return (
        rel.startswith("content/")
        and len(parts) == 4
        and (
            parts[3]
            in {"manifest.json", "poi.json", "trails.geojson", "trails.gpx",
                "search_index.json"}
            # Индекс другого языка контента (собран из БД тем же
            # build_search_index.py --lang): поиск обязан работать на
            # выбранном языке без сети.
            or bool(re.fullmatch(r"search_index\.[A-Za-z-]+\.json", parts[3]))
        )
    ) or (
        # Файлы РЕГИОНА: манифест и карта — тоже бандл.
        rel.startswith("content/")
        and len(parts) == 3
        and parts[2] in {"manifest.json", "map.pmtiles"}
    )


def validate_audio_manifests_registered(
    entries: list[str], root: Path = CONTENT
) -> list[str]:
    """Манифесты озвучки обязаны быть в бандле (TASK A1).

    mp3 в бандл не входят (их отдаёт audio-store), но manifest.json
    читает админка через rootBundle (сверка «текст ↔ аудио»). Файл
    маленький (~4 КБ), поэтому остаётся ассетом; потеря записи в
    pubspec молча ломает панель аудио.
    """
    registered = set(entries)
    problems: list[str] = []
    for path in sorted(root.glob("*/*/audio/*/*/manifest.json")):
        rel = path.relative_to(REPO if root == CONTENT else root.parent).as_posix()
        if rel not in registered:
            problems.append(
                f"{rel}: манифест озвучки не зарегистрирован в assets: "
                f"(админка читает его через rootBundle)"
            )
    return problems


def validate_no_text_files(root: Path = CONTENT) -> list[str]:
    """Ни одного `.md` под `content/**/text/` (30.11.2026).

    Статья точки живёт в `content_meta.text` БД Frankfurt — единственный
    источник. Маркеры ударений внутри текста не хранятся тоже: окраску
    рисует админка по `stress_places`. Поэтому локальные копии текста в
    бандле — дубль, и их появление означает откат прежней схемы.
    Черновики `content/_*` не проверяются: в бандл они не идут.

    [root] позволяет гейтить деплой-бандл (`--bundle build/web/assets`):
    артефакты прежних выкладок жили в `/srv/audioguide` как реликты.
    """
    problems: list[str] = []
    base = REPO if root == CONTENT else root.parent
    for path in sorted(root.glob("*/*/text/**/*.md")):
        rel = path.relative_to(base).as_posix()
        problems.append(
            f"{rel}: текст статьи в бандле — источник только БД Frankfurt "
            f"(удали файл и запись в assets:)"
        )
    return problems


# Маска сводок-черновиков текстов (TASK TEXTS-DRAFTS).
TEXTS_DRAFT_MASK = "*_texts*.md"


def is_texts_draft(rel: str) -> bool:
    """Матся ли путь маске черновика-сводки текстов.

    Только имя файла: каталог не важен, черновик запрещён на любой
    глубине под `content/`. Расширение `.md` обязательно — иначе маска
    зацепила бы случайный `poi.json` или служебный `.txt`.
    """
    return fnmatch.fnmatchcase(Path(rel).name, TEXTS_DRAFT_MASK)


def validate_no_texts_drafts(root: Path = CONTENT) -> list[str]:
    """Ни одного `*_texts*.md` под `content/` (TASK TEXTS-DRAFTS).

    Сводка `<локация>_texts.md` — черновик для вычитки, её собирает
    `tool/build_texts_doc.py` из БД Frankfurt ПРЯМО В `tmp/`. В content/
    она была мёртвым дублем статей: приложение файл не читает, источник —
    `content_meta.text`. Исключений нет намеренно: черновику место вне git,
    а правило .gitignore для такой маски снято, чтобы git не прятал файл.

    [root] позволяет гейтить деплой-бандл (`--bundle build/web/assets`).
    """
    problems: list[str] = []
    base = REPO if root == CONTENT else root.parent
    for path in sorted(root.rglob(TEXTS_DRAFT_MASK)):
        if not path.is_file():
            continue
        rel = path.relative_to(base).as_posix()
        problems.append(
            f"{rel}: сводка-черновик текстов под content/ — место ей в tmp/ "
            f"(удали файл; генератор: python3 tool/build_texts_doc.py)"
        )
    return problems


# Поля-дубли текста в poi.json (TASK G / F1b / SEARCH-INDEX-NO-TEXTS).
POI_TEXT_DUP_FIELDS = ("description", "title", "highlightedWords")

# Поля-дубли имён в манифестах регионов и локаций (K2 audit-data2).
MANIFEST_NAME_DUP_FIELDS = ("name", "description")


def validate_no_bundle_text_dupes(root: Path = CONTENT) -> list[str]:
    """Полей-дублей текста и имён в контенте нет (V5 audit-data2).

    Раньше эти источники контролировались только тестами репозитория и
    только по двум локациям (kekova, tashuju-mersin) — именно эти дырки
    дали находки аудита данных. Гейт считает по ВСЕМУ каталогу:
      * poi.json — ни `description`, ни `title`, ни `highlightedWords`;
      * manifest.json регионов и локаций — ни `name`, ни `description`;
      * trails.geojson — у фич нет свойства `name`.
    Источник имён и текстов один — БД Frankfurt (`content_meta`).
    """
    problems: list[str] = []

    base = REPO if root == CONTENT else root.parent

    def is_draft(rel: str) -> bool:
        # Черновики content/_* в бандл не идут — как is_payload_file.
        return any(part.startswith("_") for part in rel.split("/"))

    for poi_path in sorted(root.glob("*/*/poi.json")):
        rel = poi_path.relative_to(base).as_posix()
        if is_draft(rel):
            continue
        try:
            pois = json.loads(poi_path.read_text(encoding="utf-8"))
        except (json.JSONDecodeError, OSError) as error:
            problems.append(f"{rel}: не читается ({error})")
            continue
        for poi in pois:
            for field in POI_TEXT_DUP_FIELDS:
                if field in poi:
                    problems.append(
                        f"{rel}: POI {poi.get('id')} содержит {field} — "
                        f"текст и названия живут в content_meta БД Frankfurt"
                    )

    # Только манифесты регионов и локаций: манифесты озвучки
    # (audio/**/manifest.json) — другой формат, их гейтит отдельно.
    manifest_paths = sorted(
        set(root.glob("*/manifest.json")) | set(root.glob("*/*/manifest.json"))
    )
    for manifest_path in manifest_paths:
        rel = manifest_path.relative_to(base).as_posix()
        if is_draft(rel):
            continue
        try:
            manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        except (json.JSONDecodeError, OSError) as error:
            problems.append(f"{rel}: не читается ({error})")
            continue
        for field in MANIFEST_NAME_DUP_FIELDS:
            if field in manifest:
                problems.append(
                    f"{rel}: манифест содержит {field} — имена и описания "
                    f"каталога живут в content_meta БД Frankfurt"
                )

    for geojson_path in sorted(root.glob("*/*/trails.geojson")):
        rel = geojson_path.relative_to(base).as_posix()
        if is_draft(rel):
            continue
        try:
            data = json.loads(geojson_path.read_text(encoding="utf-8"))
        except (json.JSONDecodeError, OSError) as error:
            problems.append(f"{rel}: не читается ({error})")
            continue
        features = data["features"] if isinstance(data, dict) else data
        for feature in features or []:
            props = feature.get("properties") or {}
            if "name" in props:
                problems.append(
                    f"{rel}: свойство name у фичи — имена маршрутов живут "
                    f"в content_meta БД Frankfurt"
                )

    return problems


def validate_bundle_no_texts(bundle_root: Path) -> list[str]:
    """Деплой-бандл не несёт текстов вне БД (K1/V5 audit-data2).

    В живом `/srv/audioguide` реликтами лежали два `text/*.md` с
    маркерами ударений — git их не видел, а Caddy отдавал публично.
    [bundle_root] — каталог, ВНУТРИ которого лежит `content/`
    (например `build/web/assets`). Гейт зовётся из verify.sh после
    web-сборки и из build_deploy_web.sh перед выкладкой.
    """
    content_dir = bundle_root / "content"
    if not content_dir.is_dir():
        print(f"{bundle_root}/content не найден — гейт бандла пропущен",
              file=sys.stderr)
        return []
    return (validate_no_text_files(content_dir)
            + validate_no_texts_drafts(content_dir))


# Поля-дубли текста в манифесте озвучки (TASK AUDIO-MANIFEST-NO-TEXTS).
MANIFEST_TEXT_FIELDS = ("text", "marked")

# Служебные поля предложения: без них манифест бесполезен.
MANIFEST_REQUIRED_FIELDS = (
    "n", "file", "paragraph", "last_in_paragraph",
    "first_word", "last_word", "duration_ms",
)


def validate_audio_manifest_no_texts() -> list[str]:
    """Манифесты озвучки не несут текстов предложений (AUDIO-MANIFEST-NO-TEXTS).

    Текст предложения живёт только в `sentence_content.text` БД Frankfurt,
    метки ударений генерируются из `stress_places` на лету. Манифест
    (`content/<регион>/<локация>/audio/<way>/poi-NN/manifest.json`) остаётся
    служебным: номер, файл, абзац, краевые слова для сверки ASR и
    длительность — приложение в рантайме читает из него только краевые слова.
    Поля `text`/`marked` — дубль текста вне БД, гейт их не пропускает.
    Черновики `content/_*` не проверяются: в бандл они не идут.
    """
    problems: list[str] = []
    for path in sorted(CONTENT.glob("*/*/audio/*/*/manifest.json")):
        rel = path.relative_to(REPO).as_posix()
        try:
            data = json.loads(path.read_text(encoding="utf-8"))
        except (json.JSONDecodeError, OSError) as error:
            problems.append(f"{rel}: не читается ({error})")
            continue
        if isinstance(data, dict) and "title" in data:
            problems.append(
                f"{rel}: манифест несёт title — дубль content_meta.title БД "
                f"(название точки живёт только в БД)"
            )
        sentences = data.get("sentences") if isinstance(data, dict) else None
        if not isinstance(sentences, list):
            problems.append(f"{rel}: нет списка sentences")
            continue
        for sentence in sentences:
            if not isinstance(sentence, dict):
                problems.append(f"{rel}: предложение не объект")
                continue
            for field in MANIFEST_TEXT_FIELDS:
                if field in sentence:
                    problems.append(
                        f"{rel}: предложение {sentence.get('n')} несёт {field} — "
                        f"текст живёт только в sentence_content БД Frankfurt "
                        f"(снять: python3 tool/strip_manifest_texts.py --apply)"
                    )
            missing = [f for f in MANIFEST_REQUIRED_FIELDS if f not in sentence]
            if missing:
                problems.append(
                    f"{rel}: у предложения {sentence.get('n')} нет полей "
                    f"{', '.join(missing)} — манифест перестал быть служебным"
                )
    return problems


def validate_poi_audio_ms() -> list[str]:
    """У каждого POI с аудио обязателен audioMs (A8, 8-й проход).


    Длительность нужна плееру сразу — без неё он грузит весь mp3
    через rootBundle ради одной цифры. Проставляет
    tool/generate_audio.py (--durations-only тоже).
    """
    problems: list[str] = []
    for poi_path in sorted(CONTENT.glob("*/*/poi.json")):
        rel = poi_path.relative_to(REPO).as_posix()
        try:
            pois = json.loads(poi_path.read_text(encoding="utf-8"))
        except (json.JSONDecodeError, OSError) as error:
            problems.append(f"{rel}: не читается ({error})")
            continue
        for poi in pois:
            audio = poi.get("audio")
            if not audio:
                continue
            ms = poi.get("audioMs")
            if not isinstance(ms, int) or ms <= 0:
                problems.append(
                    f"{rel}: POI {poi.get('id')} с аудио без audioMs "
                    f"(запустите: python3 tool/generate_audio.py "
                    f"--durations-only)"
                )
    return problems


def _normalized_bytes(path: Path) -> bytes:
    """Байты файла в НОРМАЛИЗОВАННОМ виде: JSON-данные без форматирования.

    Хеш сырых байтов объявлял индекс устаревшим от одной
    переформатировки (админка пишет poi.json своим энкодером),
    хотя контент не менялся. Хешируем данные — см. 
    build_search_index.py (_normalized), алгоритм обязан быть тот же.
    """
    raw = path.read_bytes()
    try:
        data = json.loads(raw.decode("utf-8"))
    except (UnicodeDecodeError, json.JSONDecodeError):
        return raw
    return json.dumps(
        data,
        ensure_ascii=False,
        sort_keys=True,
        separators=(",", ":"),
    ).encode("utf-8")


def validate_search_index_fresh() -> list[str]:
    """Индексы поиска каждой локации обязаны существовать и не устареть
    (A10.2, 8-й проход): поиск больше не читает poi.json — протухший
    индекс молча теряет новые точки.

    Проверяются ВСЕ индексы локации (`search_index.json` и
    `search_index.<lang>.json`): названия в них приходят из БД, и на
    выбранном языке поиск обязан работать без сети.

    Свежесть — по digest из build_search_index.py (poi.json +
    манифест + треки).
    """
    import hashlib

    problems: list[str] = []
    for loc_dir in sorted(CONTENT.glob("*/*/")):
        if not (loc_dir / "poi.json").exists():
            continue
        digest = hashlib.sha256()
        for name in ["poi.json", "manifest.json", "trails.geojson"]:
            path = loc_dir / name
            if path.exists():
                try:
                    digest.update(name.encode())
                    digest.update(_normalized_bytes(path))
                except OSError as error:
                    rel = path.relative_to(REPO).as_posix()
                    problems.append(f"{rel}: не читается ({error})")
        expected = digest.hexdigest()
        index_paths = sorted(loc_dir.glob("search_index*.json"))
        if not index_paths:
            rel = (loc_dir / "search_index.json").relative_to(REPO).as_posix()
            problems.append(
                f"{rel}: нет индекса (запустите: "
                f"python3 tool/build_search_index.py)"
            )
            continue
        for index_path in index_paths:
            _check_one_index(index_path, expected, problems)

    return problems


def validate_search_index_no_texts() -> list[str]:
    """В индексах поиска нет текстов точек (TASK SEARCH-INDEX-NO-TEXTS).

    Название точки и фрагмент описания живут только в БД: читатель берёт
    их из ответа `/content/location/<island>` с кешем устройства. Поля
    `title`/`desc` у poi-записей индекса — дубль текста вне БД, гейт его
    не пропускает. У записей локаций/маршрутов `title` остаётся: это
    имена каталога из `content_meta.name`.
    """
    problems: list[str] = []
    for loc_dir in sorted(CONTENT.glob("*/*/")):
        if not (loc_dir / "poi.json").exists():
            continue
        for index_path in sorted(loc_dir.glob("search_index*.json")):
            rel = index_path.relative_to(REPO).as_posix()
            try:
                data = json.loads(index_path.read_text(encoding="utf-8"))
            except (json.JSONDecodeError, OSError) as error:
                problems.append(f"{rel}: не читается ({error})")
                continue
            items = data.get("items")
            if not isinstance(items, list):
                problems.append(f"{rel}: нет списка items")
                continue
            for item in items:
                if not isinstance(item, dict) or item.get("kind") != "poi":
                    continue
                for field in ("title", "desc"):
                    if field in item:
                        problems.append(
                            f"{rel}: у точки {item.get('id')} есть поле "
                            f"{field} — тексты точек живут только в БД"
                        )
    return problems


def _check_one_index(index_path: Path, expected: str, problems: list[str]) -> None:
    """Свежесть одного файла индекса: digest источника и язык записи."""
    rel = index_path.relative_to(REPO).as_posix()
    try:
        current = json.loads(index_path.read_text(encoding="utf-8"))
    except (json.JSONDecodeError, OSError) as error:
        problems.append(f"{rel}: не читается ({error})")
        return
    if current.get("source") != expected:
        problems.append(
            f"{rel}: устарел (запустите: "
            f"python3 tool/build_search_index.py)"
        )


def run_selftest() -> int:
    """Самотест покрытия (баг 10): файл в НЕзарегистрированной
    подпапке зарегистрированного каталога обязан быть НЕ покрыт.

    Выход != 0, если логика is_covered снова стала «рекурсивной».
    """
    covered_dirs = {
        "content/x/images/",
        "content/x/images/no-way/",
        "content/x/images/no-way/poi-01/",
    }
    covered_files = {"content/x/poi.json"}
    failures: list[str] = []

    def check(rel: str, expected: bool) -> None:
        actual = is_covered(rel, covered_dirs, covered_files)
        if actual != expected:
            failures.append(
                f"{rel}: ожидалось covered={expected}, получено {actual}"
            )

    # Файл в зарегистрированной подпапке — покрыт.
    check("content/x/images/no-way/poi-01/a.jpg", True)
    # Маска черновиков-сводок (TASK TEXTS-DRAFTS): свой файл ловим,
    # чужой контент — нет.
    for draft in (
        "content/x/x_texts.md",
        "content/x/x_texts_v3.md",
        "content/x/y/z_texts.md",
        "content/_texts.md",
    ):
        if not is_texts_draft(draft):
            failures.append(f"{draft}: маска {TEXTS_DRAFT_MASK} не узнала "
                            f"черновик — гейт ослеп")
    for other in (
        "content/x/poi.json",
        "content/x/manifest.json",
        "content/x/text/01 - Name.md",
        "content/x/my_texts_notes.txt",
        "content/x/texts.md",
    ):
        if is_texts_draft(other):
            failures.append(f"{other}: маска {TEXTS_DRAFT_MASK} зацепила "
                            f"не-черновик — гейт ложно падает")

    # Файл в НЕзарегистрированной подпапке зарегистрированного
    # каталога — НЕ покрыт (главный кейс скрипта).
    check("content/x/images/no-way/poi-42/a.jpg", False)
    # Файл непосредственно в зарегистрированном каталоге — покрыт.
    check("content/x/images/cover.jpg", True)
    # Файл в НЕзарегистрированном подкаталоге — не покрыт.
    check("content/x/audio/no-way/01.mp3", False)
    # Точечная регистрация файла — покрыт.
    check("content/x/poi.json", True)
    # Чужой файл — не покрыт.
    check("content/x/manifest.json", False)

    # Digest свежести индекса: переформатирование JSON индекс не
    # роняет, реальная правка данных — роняет.
    import hashlib
    import tempfile

    with tempfile.TemporaryDirectory() as tmp:
        base = Path(tmp) / "poi.json"
        pretty = json.dumps(
            [{"id": "poi-01", "title": "Тест"}],
            ensure_ascii=False, indent=2,
        ) + "\n"
        base.write_text(pretty, encoding="utf-8")
        digest_pretty = hashlib.sha256(_normalized_bytes(base)).hexdigest()
        # Тот же документ, другой отступ и без перевода строки —
        # как пишет админка своим энкодером.
        base.write_text(
            json.dumps(
                [{"id": "poi-01", "title": "Тест"}],
                ensure_ascii=False, indent=1,
            ),
            encoding="utf-8",
        )
        digest_compact = hashlib.sha256(
            _normalized_bytes(base)
        ).hexdigest()
        if digest_pretty != digest_compact:
            failures.append(
                "digest: переформатирование JSON изменило хеш — индекс "
                "будет ложно «устаревшим» после правки из админки"
            )
        # Правка данных — хеш обязан измениться.
        base.write_text(
            json.dumps(
                [{"id": "poi-01", "title": "Другое"}],
                ensure_ascii=False, indent=1,
            ),
            encoding="utf-8",
        )
        if hashlib.sha256(_normalized_bytes(base)).hexdigest() == digest_compact:
            failures.append(
                "digest: правка данных не изменила хеш — индекс никогда "
                "не обновится"
            )

    # Манифесты озвучки без текстов (TASK AUDIO-MANIFEST-NO-TEXTS): чистый
    # манифест проходит, дубль текста и потеря служебного поля — нет.
    clean = {
        "poi": "poi-01",
        "sentences": [{
            "n": 1, "file": "001.mp3", "paragraph": 1,
            "last_in_paragraph": False, "first_word": "стоите",
            "last_word": "эпохе", "duration_ms": 7560,
        }],
    }
    with_text = json.loads(json.dumps(clean))
    with_text["sentences"][0]["text"] = "Вы стоите на пороге острова."
    no_service = json.loads(json.dumps(clean))
    del no_service["sentences"][0]["duration_ms"]

    def manifest_problems(data: dict) -> list[str]:
        problems: list[str] = []
        for sentence in data["sentences"]:
            for field in MANIFEST_TEXT_FIELDS:
                if field in sentence:
                    problems.append(field)
            missing = [f for f in MANIFEST_REQUIRED_FIELDS
                       if f not in sentence]
            if missing:
                problems.extend(missing)
        return problems

    check_manifest = manifest_problems
    if check_manifest(clean):
        failures.append(f"манифест без текстов не прошёл: {check_manifest(clean)}")
    if not check_manifest(with_text):
        failures.append("манифест с полем text прошёл — гейт ослеп")
    if not check_manifest(no_service):
        failures.append("манифест без duration_ms прошёл — гейт ослеп")

    # V5 audit-data2: поля-дубли текста и имён по всему каталогу и гейт
    # деплой-бандла. Стабы во временном каталоге — без сети и без git.
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp) / "content"
        loc = root / "fethiye" / "gemiler"
        loc.mkdir(parents=True)
        (loc / "text" / "way").mkdir(parents=True)

        def write_json(path: Path, data) -> None:
            path.write_text(json.dumps(data, ensure_ascii=False),
                            encoding="utf-8")

        clean_poi = [{"id": "poi-01", "latitude": 36.0}]
        clean_manifest = {"id": "fethiye", "version": 2}
        clean_geojson = {"type": "FeatureCollection",
                         "features": [{"properties": {}}]}
        write_json(loc / "poi.json", clean_poi)
        write_json(root / "fethiye" / "manifest.json", clean_manifest)
        write_json(loc / "manifest.json", {"id": "gemiler", "version": 20})
        write_json(loc / "trails.geojson", clean_geojson)

        if validate_no_bundle_text_dupes(root):
            failures.append("чистый каталог не прошёл гейт дублей — "
                            "ложное падение")

        dupe_poi = [{"id": "poi-01", "description": "текст"}]
        write_json(loc / "poi.json", dupe_poi)
        if not validate_no_bundle_text_dupes(root):
            failures.append("poi.json с description прошёл — гейт ослеп")
        write_json(loc / "poi.json", clean_poi)

        named_manifest = {"id": "fethiye", "name": "Залив Фетхие"}
        write_json(root / "fethiye" / "manifest.json", named_manifest)
        if not validate_no_bundle_text_dupes(root):
            failures.append("манифест с name прошёл — гейт ослеп")
        write_json(root / "fethiye" / "manifest.json", clean_manifest)

        named_geojson = {
            "type": "FeatureCollection",
            "features": [{"properties": {"name": "Маршрут"}}],
        }
        write_json(loc / "trails.geojson", named_geojson)
        if not validate_no_bundle_text_dupes(root):
            failures.append("trails.geojson со свойством name прошёл — "
                            "гейт ослеп")
        write_json(loc / "trails.geojson", clean_geojson)

        # Гейт деплой-бандла: text/*.md и сводка-черновик внутри бандла.
        (loc / "text" / "way" / "01.md").write_text("текст", encoding="utf-8")
        (loc / "gemiler_texts.md").write_text("сводка", encoding="utf-8")
        bundle_root = Path(tmp) / "bundle"
        (bundle_root / "content").mkdir(parents=True)
        for relic in root.rglob("*"):
            if relic.is_file():
                target = bundle_root / "content" / relic.relative_to(root)
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(relic.read_bytes())
        bundle_problems = validate_bundle_no_texts(bundle_root)
        if len(bundle_problems) != 2:
            failures.append(f"гейт бандла: ожидали 2 реликта, получили "
                            f"{len(bundle_problems)}: {bundle_problems}")

    if failures:
        print("Самотест провален:", file=sys.stderr)
        for failure in failures:
            print(f"  - {failure}", file=sys.stderr)
        return 1

    print("Самотест (is_covered + digest свежести + дубли + бандл): OK")
    return 0


def main() -> int:
    if "--selftest" in sys.argv:
        return run_selftest()

    # Гейт деплой-бандла: build/web (или любой каталог с content/ внутри)
    # не должен нести text/*.md и сводки-черновики — реликты прежних
    # выкладок жили в /srv/audioguide и отдавались публично (K1 audit-data2).
    bundle_arg = next((a.split("=", 1)[1] for a in sys.argv[1:]
                       if a.startswith("--bundle=")), None)
    if bundle_arg:
        problems = validate_bundle_no_texts(Path(bundle_arg))
        if problems:
            print(f"Деплой-бандл {bundle_arg} несёт тексты вне БД:",
                  file=sys.stderr)
            for problem in problems:
                print(f"  ! {problem}", file=sys.stderr)
            return 1
        print(f"Деплой-бандл {bundle_arg}: текстов вне БД нет. OK")
        return 0

    if not CONTENT.is_dir():
        print("Нет каталога content/ — проверка пропущена", file=sys.stderr)
        return 0

    entries = read_registered_assets()
    covered_dirs, covered_files = build_covered_prefixes(entries)

    missing: list[str] = []
    for path in sorted(CONTENT.rglob("*")):
        if not path.is_file():
            continue
        rel = path.relative_to(REPO).as_posix()
        if not is_payload_file(rel):
            continue
        if not is_covered(rel, covered_dirs, covered_files):
            missing.append(rel)

    metadata_problems = validate_poi_audio_ms()

    metadata_problems += validate_audio_manifests_registered(entries)

    metadata_problems += validate_no_text_files()

    metadata_problems += validate_no_texts_drafts()

    metadata_problems += validate_no_bundle_text_dupes()

    metadata_problems += validate_audio_manifest_no_texts()

    index_problems = validate_search_index_fresh()

    index_problems += validate_search_index_no_texts()

    metadata_problems += index_problems

    if not missing and not metadata_problems:
        print(f"Ассеты контента: все файлы зарегистрированы "
              f"({len(entries)} записей в assets:), audioMs на месте. OK")
        return 0

    print(f"Незарегистрированные ассеты: {len(missing)}", file=sys.stderr)
    for rel in missing[:50]:
        print(f"  - {rel}", file=sys.stderr)
    if len(missing) > 50:
        print(f"  … и ещё {len(missing) - 50}", file=sys.stderr)
    for problem in metadata_problems:
        print(f"  ! {problem}", file=sys.stderr)
    print("Добавьте их в секцию assets: pubspec.yaml — КАЖДУЮ "
          "подпапку отдельной строкой (каталоги в assets "
          "нерекурсивны, только файлы непосредственно внутри).",
          file=sys.stderr)
    return 1


if __name__ == "__main__":
    sys.exit(main())