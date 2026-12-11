#!/usr/bin/env python3
"""Open Edge tabs, read from each profile's current session log (SNSS).

Prints one JSON object: {"windows": [{profile, name, active, tabs: [{title, url}]}]}
with tabs in strip order and `active` the selected tab's index. Read-only.
"""
import glob
import json
import os
import struct
import sys

ROOT = os.path.expanduser("~/.config/microsoft-edge")

SET_TAB_WINDOW = 0
SET_TAB_INDEX = 2
PRUNED_BACK = 5
UPDATE_NAV = 6
SELECTED_NAV = 7
SELECTED_TAB = 8
WINDOW_TYPE = 9
PRUNED_FRONT = 11
TAB_CLOSED = 16
WINDOW_CLOSED = 17
PRUNED = 24


def pickle_fields(data):
    """UpdateTabNavigation pickle: tab id, nav index, url, title."""
    off = 4
    tab, index = struct.unpack_from("<ii", data, off)
    off += 8
    (n,) = struct.unpack_from("<i", data, off)
    off += 4
    url = data[off:off + n].decode("utf-8", "replace")
    off += (n + 3) & ~3
    (n,) = struct.unpack_from("<i", data, off)
    off += 4
    title = data[off:off + n * 2].decode("utf-16-le", "replace")
    return tab, index, url, title


def read_session(path):
    with open(path, "rb") as f:
        blob = f.read()
    if blob[:4] != b"SNSS":
        return []
    off = 8
    tab_window, tab_index, navs, selected_nav = {}, {}, {}, {}
    selected_tab, window_type, closed_windows = {}, {}, set()
    while off + 2 <= len(blob):
        (size,) = struct.unpack_from("<H", blob, off)
        off += 2
        if size == 0 or off + size > len(blob):
            break
        cid, data = blob[off], blob[off + 1:off + size]
        off += size
        try:
            if cid == SET_TAB_WINDOW:
                w, t = struct.unpack_from("<ii", data)
                tab_window[t] = w
            elif cid == SET_TAB_INDEX:
                t, i = struct.unpack_from("<ii", data)
                tab_index[t] = i
            elif cid == UPDATE_NAV:
                t, i, url, title = pickle_fields(data)
                navs.setdefault(t, {})[i] = (url, title)
            elif cid == SELECTED_NAV:
                t, i = struct.unpack_from("<ii", data)
                selected_nav[t] = i
            elif cid == SELECTED_TAB:
                w, i = struct.unpack_from("<ii", data)
                selected_tab[w] = i
            elif cid == WINDOW_TYPE:
                w, kind = struct.unpack_from("<ii", data)
                window_type[w] = kind
            elif cid == TAB_CLOSED:
                (t,) = struct.unpack_from("<i", data)
                tab_window.pop(t, None)
            elif cid == WINDOW_CLOSED:
                (w,) = struct.unpack_from("<i", data)
                closed_windows.add(w)
            elif cid in (PRUNED_BACK, PRUNED_FRONT, PRUNED):
                pass
        except (struct.error, IndexError):
            continue

    windows = {}
    for t, w in tab_window.items():
        if w in closed_windows or window_type.get(w, 0) != 0 or t not in navs:
            continue
        entries = navs[t]
        pick = selected_nav.get(t, max(entries))
        if pick not in entries:
            lower = [i for i in entries if i <= pick]
            pick = max(lower) if lower else max(entries)
        url, title = entries[pick]
        windows.setdefault(w, []).append((tab_index.get(t, 1 << 30), t, url, title))

    out = []
    for w, tabs in windows.items():
        tabs.sort()
        out.append({
            "active": min(max(selected_tab.get(w, 0), 0), len(tabs) - 1),
            "tabs": [{"title": title[:200], "url": url[:300]} for _, _, url, title in tabs],
        })
    return out


def profile_names():
    try:
        with open(os.path.join(ROOT, "Local State")) as f:
            cache = json.load(f)["profile"]["info_cache"]
        return {key: str(value.get("name", key)) for key, value in cache.items()}
    except (OSError, ValueError, KeyError):
        return {}


def main():
    names = profile_names()
    result = []
    for sessions in glob.glob(os.path.join(ROOT, "*", "Sessions")):
        profile = os.path.basename(os.path.dirname(sessions))
        logs = glob.glob(os.path.join(sessions, "Session_*"))
        if not logs:
            continue
        newest = max(logs, key=os.path.getmtime)
        try:
            windows = read_session(newest)
        except OSError:
            continue
        for window in windows:
            window["profile"] = profile
            window["name"] = names.get(profile, profile)
            result.append(window)
    json.dump({"windows": result}, sys.stdout, ensure_ascii=False)


if __name__ == "__main__":
    main()
