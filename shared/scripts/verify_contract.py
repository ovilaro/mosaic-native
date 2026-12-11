#!/usr/bin/env python3
"""Contract checks for shared/ (docs/data-contract.md).

Run from anywhere:  python3 shared/scripts/verify_contract.py

Standard library only, so it runs on any machine with Python 3. It proves the parts of the
IOS0a gate that do not need a client:

  * every fixture is valid JSON;
  * the four identity vectors reproduce (UUIDv5, RFC 4122);
  * shared/schema.sql creates both tables and their indexes on a scratch SQLite database;
  * every merge fixture has the documented shape, its rows obey the local schema, its ids match
    the identity rule, and every payload's `display` matches docs/data-contract.md §1.1;
  * expected rows/uploads/conflicts are sorted by id and agree with each other.

It is a contract smoke test, not a replacement for the client suites: it does not execute the
merge algorithm. The clients implement that and compare against the same files.
"""

from __future__ import annotations

import hashlib
import json
import sqlite3
import sys
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FIXTURES = ROOT / "shared" / "fixtures"
SCHEMA = ROOT / "shared" / "schema.sql"
NAMESPACE = uuid.UUID("b1e7a4c2-6f3d-4a58-9c0e-7d2b5f8a1c93")

CATEGORIES = {"game", "book"}
STATUSES = {"notStarted", "inProgress", "finished"}
DETAIL_STATES = {"pending", "complete", "failed"}

PAYLOAD_SCHEMA = json.loads((ROOT / "shared" / "item.schema.json").read_text(encoding="utf-8"))
LOCAL_ROW_KEYS = {
    "id", "api_id", "category", "status", "created_at", "modified_at", "detail_state",
    "payload", "updated_at", "deleted_at", "rev", "dirty",
}
WIRE_ROW_KEYS = {
    "id", "rev", "updated_at", "deleted_at", "status", "created_at", "modified_at",
    "detail_state", "payload",
}
STUB_DISPLAY = {
    "name": "Stub name", "shortDesc": "", "thumbURL": None, "coverURL": None,
    "summary": None, "storyInfo": [], "itemInfo": [],
}
EXPORT_ENVELOPE_KEYS = {"format", "schemaVersion", "exportedAt", "items"}
EXPORT_ITEM_KEYS = {
    "id", "status", "createdAt", "modifiedAt", "detailState", "deletedAt", "payload",
}
EXPORT_ROWS_KEYS = {"description", "rows"}

failures: list[str] = []
checks = 0


def check(condition: bool, message: str) -> None:
    global checks
    checks += 1
    if not condition:
        failures.append(message)


def item_id(category: str, api_id: str) -> str:
    return str(uuid.uuid5(NAMESPACE, f"{category}:{api_id}"))


def load(path: Path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as error:
        failures.append(f"{path.relative_to(ROOT)}: invalid JSON ({error})")
        return None


# --------------------------------------------------------------------------- display derivation


def unwrap_text(value) -> str | None:
    """Open Library's description/first_sentence can be a string or {type, value}."""
    if isinstance(value, str):
        return value
    if isinstance(value, dict):
        inner = value.get("value")
        return inner if isinstance(inner, str) else None
    return None


def first_search_edition(payload: dict) -> dict | None:
    book = payload.get("book") or {}
    search = book.get("search") or {}
    editions = ((search.get("editions") or {}).get("docs")) or []
    first = editions[0] if editions else None
    return first if isinstance(first, dict) else None


def join_names(items) -> str:
    names = []
    for item in items or []:
        name = item.get("name") if isinstance(item, dict) else None
        if isinstance(name, str) and name != "":
            names.append(name)
    return "\n".join(names)


def join_strings(values) -> str:
    """Comma-join a real string array, ignoring nil/non-string entries."""
    if not isinstance(values, list):
        return ""
    strings = [v for v in values if isinstance(v, str) and v != ""]
    return ", ".join(strings)


def join_contributions(values) -> str:
    """contributions is [String] or [{ name }]; render the name."""
    if not isinstance(values, list):
        return ""
    rendered = []
    for entry in values:
        if isinstance(entry, str):
            if entry != "":
                rendered.append(entry)
        elif isinstance(entry, dict):
            name = entry.get("name")
            if isinstance(name, str) and name != "":
                rendered.append(name)
    return ", ".join(rendered)


def non_empty(value) -> str | None:
    return value if isinstance(value, str) and value.strip() != "" else None


def derived_display(payload: dict) -> dict:
    """docs/data-contract.md §1.1, used to keep the fixtures honest."""
    if payload.get("category") == "game":
        game = payload.get("game") or {}
        name = game.get("name")
        name = name if isinstance(name, str) and name != "" else "No title"

        short = ""
        game_type = game.get("game_type") or {}
        label = game_type.get("type") if isinstance(game_type, dict) else None
        if isinstance(label, str) and label != "":
            short += f" {label}"
        release = game.get("first_release_date")
        if isinstance(release, (int, float)) and not isinstance(release, bool):
            short += f" ({_year(release)})"
        elif short:
            short += " (No release date)"
        else:
            short = "No release date"

        cover = game.get("cover") or {}
        raw = cover.get("url") if isinstance(cover, dict) else None
        thumb = full = None
        if isinstance(raw, str) and raw != "":
            full = raw if raw.startswith("https:") else "https:" + raw
            thumb = full.replace("thumb", "thumb_2x", 1)
            full = full.replace("thumb", "cover_big_2x", 1)

        summary = non_empty(game.get("summary"))
        story = []
        storyline = non_empty(game.get("storyline"))
        if storyline is not None:
            story.append({"label": "Storyline", "value": storyline})

        info = []
        for label, key in (("Platforms", "platforms"), ("Game modes", "game_modes"),
                           ("Genres", "genres"), ("Themes", "themes")):
            joined = join_names(game.get(key))
            if joined != "":
                info.append({"label": label, "value": joined})

        return {
            "name": name,
            "shortDesc": short,
            "thumbURL": thumb,
            "coverURL": full,
            "summary": summary,
            "storyInfo": story,
            "itemInfo": info,
        }

    book = payload.get("book") or {}
    search = book.get("search") or {}
    work = book.get("work") or {}
    edition = book.get("edition") or {}
    first = first_search_edition(payload)

    name = None
    if first is not None:
        title = first.get("title")
        subtitle = first.get("subtitle")
        if isinstance(title, str) and title != "":
            name = title
            if isinstance(subtitle, str) and subtitle != "":
                name += f": {subtitle}"
    if name is None:
        title = search.get("title")
        name = title if isinstance(title, str) and title != "" else "No title"

    authors = (first.get("author_name") if first is not None else search.get("author_name")) or []
    if not isinstance(authors, list):
        authors = []
    short = "".join(f" {a}," for a in authors if isinstance(a, str) and a != "")
    if first is not None:
        dates = first.get("publish_date")
        date = dates[0] if isinstance(dates, list) and dates and isinstance(dates[0], str) else None
    else:
        year = search.get("first_publish_year")
        date = year if isinstance(year, (int, float)) and not isinstance(year, bool) else None
    short += f" ({date})" if date is not None else " (No publication date)"

    thumb = cover = None
    if first is not None:
        cover_i = first.get("cover_i")
        if isinstance(cover_i, (int, str)) and not isinstance(cover_i, bool) and str(cover_i) != "":
            thumb = f"https://covers.openlibrary.org/b/id/{cover_i}-S.jpg"
            cover = f"https://covers.openlibrary.org/b/id/{cover_i}-L.jpg"
        else:
            key = first.get("key")
            if isinstance(key, str) and key.startswith("/books/"):
                olid = key[len("/books/"):]
                if olid != "":
                    thumb = f"https://covers.openlibrary.org/b/olid/{olid}-S.jpg"
                    cover = f"https://covers.openlibrary.org/b/olid/{olid}-L.jpg"

    summary = unwrap_text(work.get("description"))
    summary = summary.strip() if summary is not None and summary.strip() != "" else None

    story = []
    counts: dict[str, int] = {}
    for excerpt in (work.get("excerpts") or []) if isinstance(work.get("excerpts"), list) else []:
        if not isinstance(excerpt, dict):
            continue
        text = non_empty(excerpt.get("excerpt"))
        if text is None:
            continue
        comment = excerpt.get("comment")
        base = comment.strip() if isinstance(comment, str) and comment.strip() != "" else "Excerpt"
        counts[base] = counts.get(base, 0) + 1
        label = base if counts[base] == 1 else f"{base} {counts[base]}"
        story.append({"label": label, "value": text})
    first_sentence = unwrap_text(work.get("first_sentence"))
    first_sentence = non_empty(first_sentence)
    if first_sentence is not None:
        story.append({"label": "First sentence", "value": first_sentence})
    subjects = join_strings(search.get("subject"))
    if subjects != "":
        story.append({"label": "Subjects", "value": subjects})

    info = []
    publishers = join_strings(edition.get("publishers"))
    if publishers != "":
        info.append({"label": "Publishers", "value": publishers})
    contributors = edition.get("contributors")
    for contributor in contributors if isinstance(contributors, list) else []:
        if not isinstance(contributor, dict):
            continue
        role = contributor.get("role")
        person = contributor.get("name")
        if isinstance(role, str) and role != "" and isinstance(person, str) and person != "":
            info.append({"label": role, "value": person})
    fmt = non_empty(edition.get("physical_format"))
    if fmt is not None:
        info.append({"label": "Format", "value": fmt})
    contributions = join_contributions(edition.get("contributions"))
    if contributions != "":
        info.append({"label": "Contributors", "value": contributions})

    isbn = ""
    if first is not None:
        isbn = join_strings(first.get("isbn"))
    if isbn != "":
        info.append({"label": "ISBN", "value": isbn})
    original = non_empty(search.get("title"))
    if original is not None:
        info.append({"label": "Original title", "value": original})
    year = search.get("first_publish_year")
    if isinstance(year, (int, float)) and not isinstance(year, bool):
        info.append({"label": "First publication", "value": str(int(year))})
    pages = search.get("number_of_pages_median")
    if isinstance(pages, (int, float)) and not isinstance(pages, bool):
        info.append({"label": "Pages", "value": str(int(pages))})
    places = join_strings(search.get("place"))
    if places != "":
        info.append({"label": "Places", "value": places})
    characters = join_strings(search.get("person"))
    if characters != "":
        info.append({"label": "Characters", "value": characters})

    return {
        "name": name,
        "shortDesc": short,
        "thumbURL": thumb,
        "coverURL": cover,
        "summary": summary,
        "storyInfo": story,
        "itemInfo": info,
    }


def _year(seconds: float) -> int:
    import datetime

    return datetime.datetime.fromtimestamp(seconds, tz=datetime.timezone.utc).year


# --------------------------------------------------------------------------- payload checks


def is_stub(payload: dict) -> bool:
    return payload.get("game") is None and payload.get("book") is None


# A deliberately small JSON Schema evaluator: it understands exactly the keywords used by
# shared/item.schema.json (type, const, enum, oneOf, $ref/$defs, required, properties,
# additionalProperties, items). `format` is an annotation, as the specification allows.
def _resolve_ref(ref: str) -> dict:
    node = PAYLOAD_SCHEMA
    for part in ref.removeprefix("#/").split("/"):
        node = node[part]
    return node


def _type_ok(value, name: str) -> bool:
    if name == "null":
        return value is None
    if name == "object":
        return isinstance(value, dict)
    if name == "array":
        return isinstance(value, list)
    if name == "string":
        return isinstance(value, str)
    if name == "integer":
        return isinstance(value, int) and not isinstance(value, bool)
    if name == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    if name == "boolean":
        return isinstance(value, bool)
    raise ValueError(f"unsupported schema type {name!r}")


def schema_errors(instance, schema: dict, path: str = "$") -> list[str]:
    if "$ref" in schema:
        return schema_errors(instance, _resolve_ref(schema["$ref"]), path)
    errors: list[str] = []
    types = schema.get("type")
    if types is not None:
        names = types if isinstance(types, list) else [types]
        if not any(_type_ok(instance, name) for name in names):
            return [f"{path}: expected {names}, got {type(instance).__name__}"]
    if "const" in schema and instance != schema["const"]:
        errors.append(f"{path}: expected {schema['const']!r}")
    if "enum" in schema and instance not in schema["enum"]:
        errors.append(f"{path}: {instance!r} not in {schema['enum']}")
    if "oneOf" in schema:
        matches = sum(1 for branch in schema["oneOf"] if not schema_errors(instance, branch, path))
        if matches != 1:
            errors.append(f"{path}: matches {matches} oneOf branches")
    if isinstance(instance, dict):
        for key in schema.get("required") or []:
            if key not in instance:
                errors.append(f"{path}: missing {key!r}")
        properties = schema.get("properties") or {}
        for key, subschema in properties.items():
            if key in instance:
                errors.extend(schema_errors(instance[key], subschema, f"{path}.{key}"))
        additional = schema.get("additionalProperties", True)
        for key in instance:
            if key in properties:
                continue
            if additional is False:
                errors.append(f"{path}: unexpected {key!r}")
            elif isinstance(additional, dict):
                errors.extend(schema_errors(instance[key], additional, f"{path}.{key}"))
    if isinstance(instance, list) and isinstance(schema.get("items"), dict):
        for index, value in enumerate(instance):
            errors.extend(schema_errors(value, schema["items"], f"{path}[{index}]"))
    return errors


def check_payload(payload, where: str, allow_stub: bool) -> None:
    global checks
    if not isinstance(payload, dict):
        check(False, f"{where}: payload is not an object")
        return
    if is_stub(payload):
        check(allow_stub, f"{where}: a stored envelope has both game and book null")
        check(set(payload) == {"schemaVersion", "category", "apiId", "game", "book", "display"},
              f"{where}: stub keys are {sorted(payload)}")
        check(payload.get("schemaVersion") == 1, f"{where}: stub schemaVersion is not 1")
        check(payload.get("category") in CATEGORIES, f"{where}: stub category is bad")
        check(isinstance(payload.get("apiId"), str), f"{where}: stub apiId is not a string")
        display = payload.get("display")
        check(isinstance(display, dict), f"{where}: stub display is not an object")
        if isinstance(display, dict):
            check(set(display) == {"name", "shortDesc", "thumbURL", "coverURL", "summary",
                                   "storyInfo", "itemInfo"},
                  f"{where}: stub display keys are {sorted(display)}")
            check(isinstance(display.get("name"), str), f"{where}: stub display.name is not a string")
            check(display.get("shortDesc") == "", f"{where}: stub shortDesc is not empty")
            for key in ("thumbURL", "coverURL", "summary"):
                check(display.get(key) is None, f"{where}: stub {key} is not null")
            for key in ("storyInfo", "itemInfo"):
                check(display.get(key) == [], f"{where}: stub {key} is not empty")
        return

    for error in schema_errors(payload, PAYLOAD_SCHEMA):
        check(False, f"{where}: item.schema.json: {error}")

    display = payload.get("display")
    if not isinstance(display, dict):
        return
    for key in ("storyInfo", "itemInfo"):
        for row in display.get(key) or []:
            if isinstance(row, dict):
                check(row.get("value", "") != "", f"{where}: display.{key} has an empty value")

    expected = derived_display(payload)
    check(display == expected,
          f"{where}: display does not match §1.1\n  expected: {json.dumps(expected, ensure_ascii=False)}\n  actual:   {json.dumps(display, ensure_ascii=False)}")


# --------------------------------------------------------------------------- row checks


def check_row(row, where: str) -> None:
    if not isinstance(row, dict):
        check(False, f"{where}: row is not an object")
        return
    check(set(row) == LOCAL_ROW_KEYS, f"{where}: local row keys are {sorted(row)}")
    check(isinstance(row.get("id"), str), f"{where}: id is not a string")
    check(isinstance(row.get("api_id"), str), f"{where}: api_id is not a string")
    check(row.get("category") in CATEGORIES, f"{where}: bad category")
    check(row.get("status") in STATUSES, f"{where}: bad status")
    check(row.get("detail_state") in DETAIL_STATES, f"{where}: bad detail_state")
    for key in ("created_at", "modified_at", "updated_at"):
        value = row.get(key)
        check(isinstance(value, (int, float)) and not isinstance(value, bool),
              f"{where}: {key} is not numeric")
    check(row.get("deleted_at") is None or isinstance(row.get("deleted_at"), (int, float)),
          f"{where}: deleted_at is neither null nor numeric")
    check(isinstance(row.get("rev"), int) and not isinstance(row.get("rev"), bool),
          f"{where}: rev is not an integer")
    check(row.get("dirty") in (0, 1), f"{where}: dirty is not 0/1")
    check_payload(row.get("payload"), f"{where}.payload", allow_stub=False)
    payload = row.get("payload") if isinstance(row.get("payload"), dict) else {}
    check(payload.get("category") == row.get("category"), f"{where}: payload category != row category")
    check(payload.get("apiId") == row.get("api_id"), f"{where}: payload apiId != row api_id")
    expected_id = item_id(row.get("category", ""), row.get("api_id", ""))
    check(row.get("id") == expected_id, f"{where}: id is not UUIDv5(category:apiId)")


def check_wire(row, where: str, allow_stub: bool) -> None:
    if not isinstance(row, dict):
        check(False, f"{where}: wire row is not an object")
        return
    check(set(row) == WIRE_ROW_KEYS, f"{where}: wire row keys are {sorted(row)}")
    check(isinstance(row.get("id"), str), f"{where}: id is not a string")
    check(row.get("status") in STATUSES, f"{where}: bad status")
    check(row.get("detail_state") in DETAIL_STATES, f"{where}: bad detail_state")
    for key in ("created_at", "modified_at", "updated_at"):
        value = row.get(key)
        check(isinstance(value, (int, float)) and not isinstance(value, bool),
              f"{where}: {key} is not numeric")
    check(isinstance(row.get("rev"), int) and not isinstance(row.get("rev"), bool),
          f"{where}: rev is not an integer")
    check_payload(row.get("payload"), f"{where}.payload", allow_stub=allow_stub)


def check_sorted(rows, key: str, where: str) -> None:
    ids = [row.get(key) for row in rows if isinstance(row, dict)]
    check(ids == sorted(ids), f"{where}: not sorted by {key}")


def check_merge_case(path: Path) -> None:
    data = load(path)
    if data is None:
        return
    rel = path.relative_to(ROOT)
    check(set(data) == {"case", "description", "orderIndependent", "local", "remote", "resolution", "expected"},
          f"{rel}: top-level keys are {sorted(data)}")
    check(data.get("case") == path.stem, f"{rel}: case name does not match the file name")
    check(isinstance(data.get("orderIndependent"), bool), f"{rel}: orderIndependent is not a boolean")
    check(isinstance(data.get("local"), list), f"{rel}: local is not an array")
    check(isinstance(data.get("remote"), list), f"{rel}: remote is not an array")

    for index, row in enumerate(data.get("local") or []):
        check_row(row, f"{rel}: local[{index}]")
    for index, row in enumerate(data.get("remote") or []):
        check_wire(row, f"{rel}: remote[{index}]", allow_stub=True)

    resolution = data.get("resolution")
    if resolution is not None:
        check(isinstance(resolution, dict) and set(resolution) == {"itemId", "choice"},
              f"{rel}: resolution must be null or {{itemId, choice}}")
        if isinstance(resolution, dict):
            check(resolution.get("choice") in ("keepLocal", "keepRemote"),
                  f"{rel}: bad resolution choice")

    expected = data.get("expected")
    check(isinstance(expected, dict) and set(expected) == {"rows", "upload", "conflicts"},
          f"{rel}: expected keys are {sorted(expected) if isinstance(expected, dict) else expected}")
    if not isinstance(expected, dict):
        return
    rows = expected.get("rows") or []
    upload = expected.get("upload") or []
    conflicts = expected.get("conflicts") or []
    check(isinstance(rows, list), f"{rel}: expected.rows is not an array")
    check(isinstance(upload, list), f"{rel}: expected.upload is not an array")
    check(isinstance(conflicts, list), f"{rel}: expected.conflicts is not an array")

    for index, row in enumerate(rows):
        check_row(row, f"{rel}: expected.rows[{index}]")
    for index, row in enumerate(upload):
        check_wire(row, f"{rel}: expected.upload[{index}]", allow_stub=True)
    for index, conflict in enumerate(conflicts):
        where = f"{rel}: expected.conflicts[{index}]"
        check(isinstance(conflict, dict) and set(conflict) == {"item_id", "remote_rev", "remote"},
              f"{where}: keys are {sorted(conflict) if isinstance(conflict, dict) else conflict}")
        if not isinstance(conflict, dict):
            continue
        check(isinstance(conflict.get("item_id"), str), f"{where}: item_id is not a string")
        check(isinstance(conflict.get("remote_rev"), int), f"{where}: remote_rev is not an integer")
        check_wire(conflict.get("remote"), f"{where}.remote", allow_stub=True)
        remote = conflict.get("remote") if isinstance(conflict.get("remote"), dict) else {}
        check(remote.get("rev") == conflict.get("remote_rev"), f"{where}: remote_rev != remote.rev")
        check(remote.get("id") == conflict.get("item_id"), f"{where}: remote.id != item_id")

    check_sorted(rows, "id", f"{rel}: expected.rows")
    check_sorted(upload, "id", f"{rel}: expected.upload")
    check_sorted(conflicts, "item_id", f"{rel}: expected.conflicts")

    by_id = {row.get("id"): row for row in rows if isinstance(row, dict)}
    check(len(by_id) == len(rows), f"{rel}: duplicate ids in expected.rows")
    for index, wire in enumerate(upload):
        if not isinstance(wire, dict):
            continue
        row = by_id.get(wire.get("id"))
        check(row is not None, f"{rel}: upload[{index}] has no row in expected.rows")
        if row is None:
            continue
        check(row.get("dirty") == 1, f"{rel}: upload[{index}] row is not dirty")
        for key in ("rev", "updated_at", "deleted_at", "status", "created_at", "modified_at", "detail_state"):
            check(wire.get(key) == row.get(key), f"{rel}: upload[{index}].{key} != expected row")
        if row.get("deleted_at") is None:
            check(wire.get("payload") == row.get("payload"),
                  f"{rel}: live upload[{index}] payload != row payload")
        else:
            check(is_stub(wire.get("payload") or {}),
                  f"{rel}: tombstone upload[{index}] is not a §5.2 stub")
            payload = wire.get("payload") or {}
            check(payload.get("category") == row.get("category"), f"{rel}: stub category changed")
            check(payload.get("apiId") == row.get("api_id"), f"{rel}: stub apiId changed")
            check((payload.get("display") or {}).get("name") == (row.get("payload") or {}).get("display", {}).get("name"),
                  f"{rel}: stub display.name is not the last known name")
    for index, conflict in enumerate(conflicts):
        if isinstance(conflict, dict):
            check(conflict.get("item_id") in by_id, f"{rel}: conflict[{index}] has no row")


# --------------------------------------------------------------------------- export vectors


def check_export_item(item, where: str) -> None:
    if not isinstance(item, dict):
        check(False, f"{where}: item is not an object")
        return
    check(set(item) == EXPORT_ITEM_KEYS, f"{where}: export item keys are {sorted(item)}")
    check(item.get("status") in STATUSES, f"{where}: bad status")
    check(item.get("detailState") in DETAIL_STATES, f"{where}: bad detailState")
    for key in ("createdAt", "modifiedAt"):
        value = item.get(key)
        check(isinstance(value, (int, float)) and not isinstance(value, bool),
              f"{where}: {key} is not numeric")
    deleted = item.get("deletedAt")
    check(deleted is None or isinstance(deleted, (int, float)) and not isinstance(deleted, bool),
          f"{where}: deletedAt is neither null nor numeric")
    check_payload(item.get("payload"), f"{where}.payload", allow_stub=False)
    payload = item.get("payload") if isinstance(item.get("payload"), dict) else {}
    check(item.get("id") == item_id(payload.get("category", ""), payload.get("apiId", "")),
          f"{where}: id is not UUIDv5(category:apiId)")


def check_export_envelope(path: Path):
    data = load(path)
    if data is None:
        return None
    rel = path.relative_to(ROOT)
    check(set(data) == EXPORT_ENVELOPE_KEYS, f"{rel}: top-level keys are {sorted(data)}")
    check(data.get("format") == "mosaic-collection", f"{rel}: bad format")
    check(data.get("schemaVersion") == 1, f"{rel}: schemaVersion is not 1")
    check(isinstance(data.get("exportedAt"), str) and data.get("exportedAt") != "",
          f"{rel}: exportedAt is not a non-empty string")
    items = data.get("items")
    check(isinstance(items, list), f"{rel}: items is not an array")
    items = items if isinstance(items, list) else []
    ids = [item.get("id") for item in items if isinstance(item, dict)]
    check(len(ids) == len(set(ids)), f"{rel}: duplicate ids")
    for index, item in enumerate(items):
        check_export_item(item, f"{rel}: items[{index}]")
    # §6: a file with no live items is not a collection — it would wipe the
    # collection it is imported into, so both clients refuse it.
    check(any(isinstance(item, dict) and item.get("deletedAt") is None for item in items),
          f"{rel}: items must include at least one live item")
    return data


def check_export_rows(path: Path):
    data = load(path)
    if data is None:
        return None
    rel = path.relative_to(ROOT)
    check(set(data) == EXPORT_ROWS_KEYS, f"{rel}: top-level keys are {sorted(data)}")
    rows = data.get("rows")
    check(isinstance(rows, list), f"{rel}: rows is not an array")
    rows = rows if isinstance(rows, list) else []
    for index, row in enumerate(rows):
        check_row(row, f"{rel}: rows[{index}]")
    check_sorted(rows, "id", f"{rel}: rows")
    return data


def simulate_replace(items: list, before_rows: list) -> tuple[dict, set]:
    """docs/data-contract.md §6: the file wins; nothing is hard-deleted.

    `updated_at` is the import's `now` and the deleted_at of a row tombstoned by
    absence is the import time too, so both are compared loosely.
    """
    rows = {row["id"]: dict(row) for row in before_rows}
    file_ids = set()

    for item in items:
        payload = item["payload"]
        identifier = item["id"]
        file_ids.add(identifier)
        existing = rows.get(identifier)
        rows[identifier] = {
            "id": identifier,
            "api_id": payload.get("apiId"),
            "category": payload.get("category"),
            "status": item["status"],
            "created_at": item["createdAt"],
            "modified_at": item["modifiedAt"],
            "detail_state": item["detailState"],
            "payload": payload,
            "updated_at": 0,
            "deleted_at": item["deletedAt"],
            "rev": existing["rev"] if existing is not None else 0,
            "dirty": 1,
        }

    absent = set(rows) - file_ids
    for identifier in absent:
        row = rows[identifier]
        if row["deleted_at"] is None:
            row["deleted_at"] = "now"
            row["dirty"] = 1

    return rows, absent


def check_export_vectors() -> None:
    collection = check_export_envelope(FIXTURES / "export" / "collection.json")
    before = check_export_rows(FIXTURES / "export" / "replace-before.json")
    after = check_export_rows(FIXTURES / "export" / "replace-after.json")
    if collection is None or before is None or after is None:
        return

    simulated, absent = simulate_replace(collection["items"], before["rows"])
    expected = {row["id"]: row for row in after["rows"]}
    check(set(simulated) == set(expected), "replace-after: row set does not match the §6 result")

    for identifier, want in expected.items():
        got = simulated.get(identifier)
        if got is None:
            continue
        where = f"replace-after: {identifier[:8]}"
        for key in ("status", "created_at", "modified_at", "detail_state", "payload", "rev", "dirty"):
            check(got[key] == want[key], f"{where}: {key} does not match the §6 result")
        if identifier in absent:
            check(want["deleted_at"] is not None,
                  f"{where}: a row absent from the file must be tombstoned")
        else:
            check(got["deleted_at"] == want["deleted_at"], f"{where}: deleted_at is wrong")

    # One deliberately broken id, nothing else different: an importer must refuse it whole.
    bad = load(FIXTURES / "export" / "reject-bad-item.json")
    if bad is None:
        return
    check(bad.get("format") == collection.get("format"), "reject-bad-item: format changed")
    check(bad.get("schemaVersion") == collection.get("schemaVersion"),
          "reject-bad-item: schemaVersion changed")
    bad_items = bad.get("items") if isinstance(bad.get("items"), list) else []
    check(len(bad_items) == len(collection["items"]), "reject-bad-item: item count changed")
    differences = [
        index for index, (good, broken) in enumerate(zip(collection["items"], bad_items))
        if good != broken
    ]
    check(len(differences) == 1, "reject-bad-item: expected exactly one broken item")
    if len(differences) == 1:
        index = differences[0]
        good = collection["items"][index]
        broken = bad_items[index]
        check(isinstance(broken, dict) and {**broken, "id": good["id"]} == good,
              "reject-bad-item: the broken item differs beyond its id")
        payload = broken.get("payload") if isinstance(broken, dict) else {}
        check(broken.get("id") != item_id(payload.get("category", ""), payload.get("apiId", "")),
              "reject-bad-item: the broken id must violate the UUIDv5 rule")


# --------------------------------------------------------------------------- top level


def check_identity() -> None:
    path = FIXTURES / "identity.json"
    data = load(path)
    if data is None:
        return
    check(data.get("namespace") == str(NAMESPACE), "identity.json: namespace changed")
    vectors = data.get("vectors") or []
    check(len(vectors) == 4, "identity.json: expected four vectors")
    for index, vector in enumerate(vectors):
        where = f"identity.json: vectors[{index}]"
        check(vector.get("name") == f"{vector.get('category')}:{vector.get('apiId')}", f"{where}: bad name")
        check(item_id(vector.get("category", ""), vector.get("apiId", "")) == vector.get("id"),
              f"{where}: id does not reproduce")


def check_schema() -> None:
    text = SCHEMA.read_text(encoding="utf-8")
    db = sqlite3.connect(":memory:")
    try:
        db.executescript(text)
        tables = {row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type = 'table'")}
        indexes = {row[0] for row in db.execute("SELECT name FROM sqlite_master WHERE type = 'index'")}
        check({"item", "sync_conflict"} <= tables, "schema.sql: missing item/sync_conflict")
        check({"item_api_unique", "item_bucket", "item_sync"} <= indexes, "schema.sql: missing indexes")
        item_columns = [row[1] for row in db.execute("PRAGMA table_info(item)")]
        conflict_columns = [row[1] for row in db.execute("PRAGMA table_info(sync_conflict)")]
        check(item_columns == [
            "id", "api_id", "category", "status", "created_at", "modified_at",
            "detail_state", "payload", "updated_at", "deleted_at", "rev", "dirty",
        ], f"schema.sql: item columns are {item_columns}")
        check(conflict_columns == ["item_id", "remote", "remote_rev", "detected_at"],
              f"schema.sql: sync_conflict columns are {conflict_columns}")
    finally:
        db.close()


def main() -> int:
    json_files = sorted(FIXTURES.rglob("*.json"))
    check(len(json_files) > 0, "no fixtures found")
    for path in json_files:
        load(path)
    load(ROOT / "shared" / "item.schema.json")

    check_identity()
    check_schema()

    api = sorted((FIXTURES / "api").glob("*.json"))
    check(len(api) >= 6, f"fixtures/api: expected at least six files, found {len(api)}")

    merge_files = sorted((FIXTURES / "merge").glob("*.json"))
    check(len(merge_files) == 10, f"fixtures/merge: expected ten cases, found {len(merge_files)}")
    for path in merge_files:
        check_merge_case(path)

    export_files = sorted((FIXTURES / "export").glob("*.json"))
    check(len(export_files) == 4, f"fixtures/export: expected four files, found {len(export_files)}")
    check_export_vectors()

    for failure in failures:
        print(f"FAIL {failure}")
    if failures:
        print(f"\n{len(failures)} failure(s) across {checks} checks")
        return 1
    print(
        f"PASS {len(json_files)} JSON files, {len(merge_files)} merge cases, "
        f"{len(export_files)} export vectors, {checks} checks"
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
