"""The phone's Note and Checklist writes for the fake agent (S4), with the stock agent 0.10.19 rules
(NoteEdit.cs, ChecklistEdit.cs and the routes in Program.cs):

  POST /api/widget/{page}/{widget}/note?text=&version=                    200 {version} / 400 / 404 / 409
  POST /api/widget/{page}/{widget}/checklist?op=add|rename|remove&version=&index=&text=&expect=
                                                                           200 {version, items} / 400 / 404 / 409

A write over an older settings version than the served config is a 409 and changes nothing. `curl
localhost:18767/config/bump` on the control port changes the version, so the next write from the phone conflicts.
"""

import time
import urllib.parse

CONFLICT = ("The settings were changed in another tab or window after this one loaded them. Reload the page to see "
            "them; the changes made here were not saved.")
DEFAULT_ITEMS = ["Water the plants", "Stretch", "Inbox zero"]


def handles(path):
    return path.startswith("/api/widget/") and (path.endswith("/note") or path.endswith("/checklist"))


def read_items(value):
    if isinstance(value, list):
        raw = [("true" if v else "false") if isinstance(v, bool) else str(v) for v in value
               if isinstance(v, (str, int, float, bool))]
    elif isinstance(value, str):
        raw = value.split("\n")
    else:
        return list(DEFAULT_ITEMS)
    return [s.strip() for s in raw if s.strip()]


def text_error(text):
    if text is None:
        return "text expected"
    if any(ord(c) < 32 or 127 <= ord(c) < 160 or c in "  " for c in text):
        return "text has a line break or control character"
    if not text.strip():
        return "text is empty"
    if len(text.strip()) > 120:
        return "text too long"
    return None


def post(agent, path, query, log):
    parts = path.split("/")  # ['', 'api', 'widget', page, widget, kind]
    if len(parts) != 6:
        return 404, {"error": "widget not found"}
    page_id, widget_id, kind = urllib.parse.unquote(parts[3]), urllib.parse.unquote(parts[4]), parts[5]
    with agent.lock:
        config = agent.resources.get("config", {}).get("config", {})
        page = next((p for p in config.get("pages", []) if p.get("id") == page_id), None)
        widget = next((w for w in (page or {}).get("widgets", []) if w.get("id") == widget_id), None)
        version = query.get("version")
        if kind == "note":
            text = query.get("text")
            if text is None:
                return 400, {"error": "text expected"}
            if len(text) > 500:
                return 400, {"error": "text too long"}
            if widget is None:
                return 404, {"error": "widget not found"}
            if widget.get("type") != "note":
                return 400, {"error": "option not allowed"}
            if version is not None and version != agent.cfg_version:
                log(f"EDIT note {page_id}/{widget_id}: 409 (version {version}, current {agent.cfg_version})")
                return 409, {"error": CONFLICT}
            widget.setdefault("options", {})["text"] = text
            agent.cfg_version = str(int(time.time() * 1000))
            agent.changed.notify_all()
            log(f"EDIT note {page_id}/{widget_id}: saved {text!r}, version {agent.cfg_version}")
            return 200, {"version": agent.cfg_version}
        # checklist
        if version is None:
            return 400, {"error": "version is missing"}
        op = query.get("op")
        if op not in ("add", "rename", "remove"):
            return 400, {"error": "op must be add, rename or remove"}
        text = query.get("text")
        if op in ("add", "rename") and text_error(text):
            return 400, {"error": text_error(text)}
        index = -1
        if op in ("rename", "remove"):
            if not (query.get("index") or "").isdigit():
                return 400, {"error": "index expected"}
            index = int(query["index"])
            if query.get("expect") is None:
                return 400, {"error": "expect is missing"}
        if widget is None:
            return 404, {"error": "widget not found"}
        if widget.get("type") != "checklist":
            return 400, {"error": "option not allowed"}
        if version != agent.cfg_version:
            log(f"EDIT checklist {page_id}/{widget_id}: 409 (version {version}, current {agent.cfg_version})")
            return 409, {"error": CONFLICT}
        items = read_items(widget.get("options", {}).get("items"))
        if op in ("rename", "remove") and (index >= len(items) or items[index] != query["expect"].strip()):
            log(f"EDIT checklist {page_id}/{widget_id}: 409 (the list changed)")
            return 409, {"error": "the list changed"}
        if op == "add":
            if len(items) >= 50:
                return 400, {"error": "too many items"}
            items.append(text.strip())
        elif op == "rename":
            items[index] = text.strip()
        else:
            items.pop(index)
        widget.setdefault("options", {})["items"] = items
        agent.cfg_version = str(int(time.time() * 1000))
        agent.changed.notify_all()
        log(f"EDIT checklist {page_id}/{widget_id}: {op} -> {items}, version {agent.cfg_version}")
        return 200, {"version": agent.cfg_version, "items": items}
