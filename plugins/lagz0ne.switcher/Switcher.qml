import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Window
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// SUPER+SPACE, Raycast-style: every open window (special workspaces left
// out) as a snapshot, grouped by app (all Edge windows together, all Claude
// windows together), alphabetical, windows by workspace then left to right so
// the order is stable between opens. Typing fuzzy-matches windows (app name +
// title) and installed apps that have no open window; the best hit is picked,
// an open window winning a tie, so Enter focuses what is open and launches
// what is not. The first nine results carry 1-9.
Item {
  id: root

  property var shell: null
  property var manifest: null

  property bool opened: false
  property bool loaded: false
  property bool warm: false
  property string currentAddress: ""
  property string windowSig: ""
  property var titles: ({})
  property bool appsLoaded: false
  property var allWindows: []
  property string filterText: ""
  property var groups: []
  property var flat: []
  property int selectedIndex: 0
  property bool peek: false
  // True once the overlay has revealed its first frame; drives the entrance.
  readonly property bool entered: opened && panel.contentRevealed
  property string pendingQuery: ""
  property var allApps: []
  property var appResults: []
  property var cmdResults: []
  property var tabResults: []
  readonly property int maxTabs: 9

  // Edge tabs read from the profiles' session logs (edge-tabs.py): every
  // non-active tab is a result of its own; a window's active tab URL joins
  // that window's searchable text.
  property var edgeSession: []
  property var allTabs: []
  property var windowUrls: ({})
  readonly property int maxApps: 21
  readonly property int maxCommands: 9

  // Setup / Appearance / System / Update / toggles from the Omarchy menu (plus the user's
  // extension), the only parts of it the launcher searches.
  property var allCommands: []
  property var commandGuards: ({})
  readonly property var listSections: {
    var out = []
    if (root.tabResults.length > 0) out.push({ title: strings.t("tabs"), items: root.tabResults })
    if (root.appResults.length > 0) out.push({ title: strings.t("apps"), items: root.appResults })
    if (root.cmdResults.length > 0) out.push({ title: strings.t("settings"), items: root.cmdResults })
    return out
  }

  readonly property int numbered: 9

  readonly property var selectedItem: selectedIndex >= 0 && selectedIndex < flat.length ? flat[selectedIndex] : null
  readonly property string resultSummary: {
    var a = root.appResults.length
    var c = root.cmdResults.length
    var tb = root.tabResults.length
    var w = root.flat.length - a - c - tb
    var parts = []
    if (w > 0) parts.push(strings.tn("countWindows", w).arg(Commons.I18n.formatNumber(w)))
    if (tb > 0) parts.push(strings.tn("countTabs", tb).arg(Commons.I18n.formatNumber(tb)))
    if (a > 0) parts.push(strings.tn("countApps", a).arg(Commons.I18n.formatNumber(a)))
    if (c > 0) parts.push(strings.tn("countSettings", c).arg(Commons.I18n.formatNumber(c)))
    return parts.join("  ·  ")
  }

  readonly property real heroShotWidth: Math.floor(Math.min(innerWidth * 0.34, Style.space(420)))
  readonly property real heroHeight: Math.floor(heroShotWidth * 10 / 16)

  readonly property var actionHints: {
    var item = root.selectedItem
    if (!item) return [["esc", strings.t("actDismiss")]]
    if (item.kind === "app" || item.kind === "menu") return [["↵", strings.t("actLaunch")]]
    if (item.kind === "cmd") return [["↵", strings.t(item.action ? "actRun" : "actOpen")]]
    if (item.kind === "tab") return [["↵", strings.t("actSwitch")]]
    var out = [["↵", strings.t("actFocus")]]
    if (item.entryId) out.push(["⇧↵", strings.t("actNew")])
    out.push(["⇧X", strings.t("actClose")])
    return out
  }

  property color background: Commons.Color.menu.background
  property color foreground: Commons.Color.menu.text
  property color border: Commons.Color.menu.border
  property var borderSpec: Border.surfaceSpec("menu", "border", border, Math.max(1, Style.space(2)))
  property color scrim: Commons.Color.menu.scrim
  property color selectedBackground: Commons.Color.menu.selectedBackground
  property color selectedText: Commons.Color.menu.selectedText
  // The theme's selection outline (swiss-outline draws one, most themes
  // fill instead); without one, tiles still get an ink ring to read by.
  readonly property real themeRingWidth: Number(Commons.Color.shellValues["menu.selected-border-width"] || 0)
  readonly property bool themeRing: Commons.Color.menu.selectedBorder.a > 0 && themeRingWidth > 0
  property color ring: themeRing ? Commons.Color.menu.selectedBorder : foreground
  readonly property real ringWidth: themeRing ? Math.max(1, themeRingWidth) : Math.max(2, lineWidth * 2)
  property color muted: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.55)
  property color faint: Qt.rgba(foreground.r, foreground.g, foreground.b, 0.14)
  readonly property int cornerRadius: Style.cornerRadius
  property string fontFamily: Style.font.menuFamily
  property int contentMargin: Style.spacing.panelPadding
  property int gap: Style.spacing.lg
  property int sectionGap: Style.spacing.huge

  readonly property real lineWidth: Math.max(1, Style.bar.iconSize * 1.35 / 24)
  readonly property real badgeSize: Style.space(18)
  readonly property real labelHeight: Math.max(badgeSize, Style.font.caption * 1.6)
  readonly property real headerHeight: Math.max(Style.space(44), Style.font.heading + Style.spacing.controlPaddingY * 5)
  readonly property real groupHeaderHeight: Style.font.caption + Style.spacing.lg * 2

  readonly property real cardWidth: Math.min(Style.space(1500), panel.width * 0.82)
  readonly property real cardMaxHeight: panel.height * 0.84
  readonly property real innerWidth: cardWidth - card.contentLeftInset - card.contentRightInset
  readonly property int columns: Math.max(3, Math.min(7, Math.floor((innerWidth + gap) / (Style.space(100) + gap))))
  readonly property real tileWidth: Math.floor((innerWidth - gap * (columns - 1)) / columns)
  readonly property real shotHeight: Math.floor(tileWidth * 10 / 16)
  readonly property real tileHeight: shotHeight

  QtObject {
    id: tiles
    property var items: ({})
  }

  property var openIds: ({})

  function loadApps() {
    var apps = []
    var seen = ({})
    var values = DesktopEntries.applications.values || []
    for (var i = 0; i < values.length; i++) {
      var e = values[i]
      if (!e || e.noDisplay || !e.id || seen[e.id]) continue
      seen[e.id] = true
      apps.push({
        kind: "app",
        id: String(e.id),
        name: String(e.name || e.id).slice(0, 80),
        extra: (String(e.genericName || "") + " " + (e.keywords || []).join(" ") + " " + String(e.id)).toLowerCase().slice(0, 300),
        icon: e.icon ? Quickshell.iconPath(e.icon, true) : "",
        terminal: e.runInTerminal === true,
        command: (e.command || []).filter(function(w) { return !/^%[a-zA-Z]$/.test(String(w)) })
      })
    }
    apps.push({
      kind: "menu",
      id: "omarchy-menu",
      name: strings.t("omarchyMenu"),
      extra: "omarchy menu settings setup system learn",
      icon: Quickshell.iconPath("omarchy", true) || Quickshell.iconPath("preferences-system", true),
      terminal: false,
      command: []
    })
    root.allApps = apps
  }

  function parseJsonc(text) {
    var body = String(text || "").replace(/^\s*\/\/.*$/gm, "").replace(/,(\s*[\]}])/g, "$1")
    if (!body.trim()) return ({})
    try { return JSON.parse(body) } catch (e) { return ({}) }
  }

  function loadCommands(text) {
    var parts = String(text || "").split("\u001e")
    var items = Object.assign({}, root.parseJsonc(parts[0]))
    var extra = root.parseJsonc(parts[1] || "")
    for (var key in extra) items[key] = Object.assign({}, items[key] || {}, extra[key])
    var list = []
    for (var id in items) {
      if (!/^(setup|appearance|system|update|trigger\.toggle)(\.|$)/.test(id)) continue
      var v = items[id] || {}
      if (!v.label) continue
      var trail = []
      var segs = id.split(".")
      for (var d = id.indexOf("trigger.toggle") === 0 ? 2 : 1; d < segs.length; d++) {
        var up = items[segs.slice(0, d).join(".")]
        trail.push(up && up.label ? String(up.label) : segs[d - 1])
      }
      list.push({
        kind: "cmd",
        id: id,
        name: String(v.label).slice(0, 80),
        path: trail.join("  ›  "),
        parent: trail.length ? trail[trail.length - 1] : "",
        extra: (trail.join(" ") + " " + (v.aliases || []).join(" ") + " " + String(v.title || "") + " " + String(v.description || "")).toLowerCase().slice(0, 300),
        glyph: String(v.icon || ""),
        glyphFont: String(v.iconFont || ""),
        icon: "",
        action: String(v.action || ""),
        when: String(v.when || ""),
        checked: String(v.checked || ""),
        boost: (v.important === true ? 3 : 0) - trail.length * 0.5
      })
    }
    root.allCommands = list
    root.checkGuards()
  }

  // One bash batch answers every `when` / `checked`; lines come back as
  // "<id>\t<field>" for the ones that hold.
  function checkGuards() {
    if (guardProc.running || root.allCommands.length === 0) return
    var lines = []
    for (var i = 0; i < root.allCommands.length; i++) {
      var c = root.allCommands[i]
      if (c.when) lines.push("( " + c.when + " ) >/dev/null 2>&1 </dev/null && printf '%s\\twhen\\n' " + JSON.stringify(c.id))
      if (c.checked) lines.push("( " + c.checked + " ) >/dev/null 2>&1 </dev/null && printf '%s\\tchecked\\n' " + JSON.stringify(c.id))
    }
    if (lines.length === 0) return
    guardProc.command = ["bash", "-lc", lines.join("\n") + "\nexit 0"]
    guardProc.running = true
  }

  function commandShown(cmd) {
    var segs = cmd.id.split(".")
    for (var d = segs.length; d >= 1; d--) {
      var id = segs.slice(0, d).join(".")
      var c = root.commandById(id)
      if (c && c.when && !root.commandGuards[id + "\twhen"]) return false
    }
    return true
  }

  function commandById(id) {
    for (var i = 0; i < root.allCommands.length; i++) if (root.allCommands[i].id === id) return root.allCommands[i]
    return null
  }

  function runCommand(cmd) {
    if (cmd.action) Quickshell.execDetached(["bash", "-lc", cmd.action])
    else Quickshell.execDetached(["omarchy-menu", "summon", cmd.id])
  }

  function hostOf(url) {
    var m = /^[a-z-]+:\/\/(?:www\.)?([^\/?#]+)/i.exec(String(url || ""))
    return m ? m[1] : String(url || "")
  }

  // Pair each Edge window with its session window by the active tab's
  // title and the tab count its title announces ("and 3 more pages").
  function buildTabs() {
    var tabs = []
    var urls = ({})
    var used = ({})
    var session = root.edgeSession
    for (var i = 0; i < root.allWindows.length; i++) {
      var w = root.allWindows[i]
      if (w.cls !== "microsoft-edge") continue
      var m = /^(.*?)(?: and (\d+) more pages?)?(?: - ([^]*?))? - Microsoft\W*Edge$/.exec(w.title)
      if (!m) continue
      var active = m[1]
      var count = m[2] ? Number(m[2]) + 1 : 1
      var profile = m[3] || ""
      var pick = -1
      for (var k = 0; k < session.length; k++) {
        var sw = session[k]
        if (used[k] || !sw.tabs || sw.tabs.length !== count) continue
        var at = sw.tabs[sw.active]
        if (!at || at.title !== active) continue
        if (pick < 0 || sw.name === profile) pick = k
      }
      if (pick < 0) continue
      used[pick] = true
      var win = session[pick]
      urls[w.address] = String(win.tabs[win.active].url || "").slice(0, 300)
      for (var t = 0; t < win.tabs.length; t++) {
        if (t === win.active) continue
        var tab = win.tabs[t]
        var host = root.hostOf(tab.url)
        tabs.push({
          kind: "tab",
          id: w.address + "#" + t,
          address: w.address,
          name: String(tab.title || host).slice(0, 200),
          parent: host + (profile ? "  ·  " + profile : ""),
          host: host,
          profile: profile,
          extra: (String(tab.url || "") + " " + profile + " tab").toLowerCase().slice(0, 300),
          icon: w.icon,
          tabIndex: t,
          tabCount: win.tabs.length,
          workspace: w.workspace
        })
      }
    }
    root.windowUrls = urls
    root.allTabs = tabs
  }

  function appScore(query, app) {
    var terms = query.toLowerCase().split(/\s+/).filter(function(t) { return t.length > 0 })
    if (terms.length === 0) return -1
    var name = app.name.toLowerCase()
    var total = 0
    for (var i = 0; i < terms.length; i++) {
      var a = root.termScore(terms[i], name)
      var b = root.termScore(terms[i], app.extra)
      var s = Math.max(a >= 0 ? a + 2 : -1, b >= 0 ? b * 0.6 : -1)
      if (s < 0) return -1
      total += s
    }
    // The plain name wins over longer ones that contain it ("dock" → Dock).
    var whole = terms.join(" ")
    if (name === whole) total += 6
    else if (name.indexOf(whole) === 0) total += 2
    return total
  }

  function open(payloadJson) {
    var payload = ({})
    try { payload = JSON.parse(payloadJson || "{}") || ({}) } catch (e) { payload = ({}) }
    root.peek = payload.peek === true
    root.pendingQuery = typeof payload.query === "string" ? payload.query.slice(0, 80) : ""
    typer.pending = root.peek && typeof payload.type === "string" ? payload.type.slice(0, 40) : ""
    pointerGate.reset()
    var active = Hyprland.activeToplevel
    if (active && active.address) root.currentAddress = "0x" + root.bare(active.address)
    scrollAnim.stop()
    scroller.contentY = 0
    var focused = Hyprland.focusedMonitor
    if (root.warm && focused && panel.screen && panel.screen.name !== focused.name) panel.remap()
    root.warm = true
    root.opened = true
    if (root.pendingQuery) {
      root.filterText = root.pendingQuery
      root.rebuild(false)
    } else {
      if (root.filterText) { root.filterText = ""; root.rebuild(true) }
      else root.selectCurrent()
    }
    clients.running = true
    root.checkGuards()
    if (!edgeProc.running) edgeProc.running = true
    Qt.callLater(function() { keyCatcher.forceActiveFocus() })
  }

  function close() {
    root.opened = false
    Qt.callLater(root.resetHidden)
  }

  // Leave the hidden launcher in its empty-query state, so the next open
  // has nothing to build.
  function resetHidden() {
    if (root.opened || !root.filterText) return
    root.filterText = ""
    root.rebuild(true)
  }

  function selectCurrent() {
    var key = root.bare(root.currentAddress)
    var pick = 0
    for (var f = 0; f < root.flat.length; f++) if (root.flat[f].address && root.bare(root.flat[f].address) === key) pick = f
    root.selectedIndex = pick
    Qt.callLater(root.reveal)
  }

  function dismiss() {
    root.opened = false
    Qt.callLater(root.resetHidden)
    if (root.shell && typeof root.shell.hide === "function")
      root.shell.hide((root.manifest && root.manifest.id) || "lagz0ne.switcher")
  }

  function toggle() {
    if (root.opened) root.dismiss()
    else root.open("{}")
  }

  function bare(address) {
    return String(address || "").toLowerCase().replace(/^0x/, "")
  }

  function toplevelFor(address) {
    var key = root.bare(address)
    var values = Hyprland.toplevels.values
    for (var i = 0; i < values.length; i++) {
      if (root.bare(values[i].address) === key) return values[i].wayland
    }
    return null
  }

  // Edge/Chrome web apps report msedge-<site>__<profile>; their .desktop
  // entries carry chrome-<site>__<profile> as StartupWMClass.
  function entryFor(cls) {
    var lower = String(cls || "").toLowerCase()
    var alias = lower.replace(/^msedge-/, "chrome-")
    var exact = DesktopEntries.byId(String(cls || ""))
    if (exact) return exact
    var apps = DesktopEntries.applications.values
    for (var i = 0; i < apps.length; i++) {
      var wm = String(apps[i].startupClass || "").toLowerCase()
      if (wm && (wm === lower || wm === alias)) return apps[i]
    }
    return DesktopEntries.heuristicLookup(cls)
  }

  function appInfo(cls) {
    var entry = root.entryFor(cls)
    if (entry && entry.id) root.openIds[String(entry.id)] = true
    var site = /^(msedge|chrome)-([^_]+)__/.exec(String(cls || "").toLowerCase())
    var tail = String(cls || "?").split(".").pop()
    var pretty = tail.charAt(0).toUpperCase() + tail.slice(1)
    var name = entry && entry.name ? entry.name : (site ? site[2] : pretty)
    var candidates = [entry && entry.icon, site && "microsoft-edge", cls, tail.toLowerCase(), "omarchy-" + tail.toLowerCase()]
    var icon = ""
    for (var i = 0; i < candidates.length && !icon; i++)
      if (candidates[i]) icon = Quickshell.iconPath(candidates[i], true)
    return { name: String(name).slice(0, 80), icon: icon, id: entry && entry.id ? String(entry.id) : "" }
  }

  function load(raw) {
    var list = []
    try { list = JSON.parse(raw) } catch (e) { list = [] }
    if (!Array.isArray(list)) list = []
    root.openIds = ({})
    var current = ""
    var best = Infinity
    var out = []
    var info = ({})
    for (var i = 0; i < list.length; i++) {
      var w = list[i]
      if (!w || w.mapped === false || !w.workspace || !(w.workspace.id > 0)) continue
      if (!/^0x[0-9a-f]+$/i.test(String(w.address || ""))) continue
      var cls = String(w.class || "").slice(0, 120)
      if (!info[cls]) info[cls] = root.appInfo(cls)
      if (w.focusHistoryID < best) { best = w.focusHistoryID; current = w.address }
      out.push({
        address: String(w.address),
        title: String(w.title || cls).slice(0, 200),
        cls: cls,
        app: info[cls].name,
        icon: info[cls].icon,
        entryId: info[cls].id,
        workspace: w.workspace.id,
        recent: typeof w.focusHistoryID === "number" ? w.focusHistoryID : 999,
        x: Array.isArray(w.at) ? w.at[0] : 0,
        y: Array.isArray(w.at) ? w.at[1] : 0,
      })
    }
    Hyprland.refreshToplevels()
    root.allWindows = out
    if (!root.appsLoaded) { root.loadApps(); root.appsLoaded = true }
    if (root.allCommands.length === 0 && !menuFile.running) menuFile.running = true
    if (!root.opened) root.currentAddress = current
    root.buildTabs()
    var names = ({})
    for (var t = 0; t < out.length; t++) names[out[t].address] = out[t].title
    root.titles = names
    var sig = JSON.stringify(out.map(function(w) { return [w.address, w.app, w.workspace, w.x, w.y] }))
    if (sig === root.windowSig && root.loaded) return
    root.windowSig = sig
    root.loaded = true
    root.rebuild(!root.filterText && !root.opened)
  }

  // Subsequence match, every space-separated term must hit. Tried from each
  // place the first letter occurs, keeping the best: runs of adjacent
  // letters and letters at word starts score more, spread-out matches less.
  // Same match as termScore, also returning where the letters landed.
  function termMatch(term, text) {
    var best = { score: -1, pos: [] }
    for (var start = text.indexOf(term[0]); start >= 0; start = text.indexOf(term[0], start + 1)) {
      var score = 0
      var at = start
      var run = 0
      var pos = []
      var ok = true
      for (var i = 0; i < term.length; i++) {
        var found = text.indexOf(term[i], at)
        if (found < 0) { ok = false; break }
        run = found === at && i > 0 ? run + 1 : 0
        var wordStart = found === 0 || /[\s\-_.:/|·()]/.test(text[found - 1])
        score += 1 + run * 3 + (wordStart ? 4 : 0)
        pos.push(found)
        at = found + 1
      }
      if (!ok) break
      score -= (at - start - term.length) * 0.5
      if (score > best.score) best = { score: score, pos: pos }
    }
    return best
  }

  function escapeMarkup(text) {
    return String(text).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")
  }

  // StyledText for a label: letters the query matched in ink and bold, the
  // rest left to the Text's own (muted) colour. Text is escaped first.
  function marked(text, query) {
    text = String(text || "")
    var terms = String(query || "").toLowerCase().split(/\s+/).filter(function(t) { return t.length > 0 })
    if (terms.length === 0) return root.escapeMarkup(text)
    var lower = text.toLowerCase()
    var hit = ({})
    for (var t = 0; t < terms.length; t++) {
      var m = root.termMatch(terms[t], lower)
      for (var k = 0; k < m.pos.length; k++) hit[m.pos[k]] = true
    }
    var ink = String(root.foreground)
    var out = ""
    var open = false
    for (var i = 0; i < text.length; i++) {
      if (hit[i] && !open) { out += '<font color="' + ink + '"><b>'; open = true }
      if (!hit[i] && open) { out += "</b></font>"; open = false }
      out += root.escapeMarkup(text[i])
    }
    if (open) out += "</b></font>"
    return out
  }

  function termScore(term, text) {
    var best = -1
    for (var start = text.indexOf(term[0]); start >= 0; start = text.indexOf(term[0], start + 1)) {
      var score = 0
      var at = start
      var run = 0
      var ok = true
      for (var i = 0; i < term.length; i++) {
        var found = text.indexOf(term[i], at)
        if (found < 0) { ok = false; break }
        run = found === at && i > 0 ? run + 1 : 0
        var wordStart = found === 0 || /[\s\-_.:/|·()]/.test(text[found - 1])
        score += 1 + run * 3 + (wordStart ? 4 : 0)
        at = found + 1
      }
      if (!ok) break
      score -= (at - start - term.length) * 0.5
      if (score > best) best = score
    }
    return best
  }

  function matchScore(query, win) {
    var terms = query.toLowerCase().split(/\s+/).filter(function(t) { return t.length > 0 })
    if (terms.length === 0) return 0
    var text = (win.app + " " + win.title + " " + (root.windowUrls[win.address] || "")).toLowerCase()
    var total = 0
    for (var i = 0; i < terms.length; i++) {
      var s = root.termScore(terms[i], text)
      if (s < 0) return -1
      total += s
    }
    return total
  }

  function rebuild(selectCurrent) {
    var query = root.filterText
    var byApp = ({})
    var order = []
    var bestScore = -1
    var bestAddress = ""
    var windowScores = []
    var scored = []
    var top = 0
    for (var i0 = 0; i0 < root.allWindows.length; i0++) {
      var ws0 = root.matchScore(query, root.allWindows[i0])
      windowScores.push(ws0)
      if (ws0 > top) top = ws0
    }
    if (query) {
      for (var a = 0; a < root.allApps.length; a++) {
        var app = root.allApps[a]
        if (app.kind === "app" && root.openIds[app.id]) continue
        var sc = root.appScore(query, app)
        if (sc < 0) continue
        scored.push({ app: app, score: sc })
        if (sc > top) top = sc
      }
      for (var tI = 0; tI < root.allTabs.length; tI++) {
        var tabItem = root.allTabs[tI]
        var ts = root.appScore(query, tabItem)
        if (ts < 0) continue
        scored.push({ app: tabItem, score: ts })
        if (ts > top) top = ts
      }
      for (var cI = 0; cI < root.allCommands.length; cI++) {
        var cmd = root.allCommands[cI]
        if (!root.commandShown(cmd)) continue
        var cs = root.appScore(query, cmd)
        if (cs < 0) continue
        cs += cmd.boost
        scored.push({ app: cmd, score: cs })
        if (cs > top) top = cs
      }
    }
    // Raycast-like: keep only hits within reach of the best one, so a
    // scattered match ("tele" in "LibreOffice Writer") drops out.
    var cutoff = query ? top * 0.5 : 0
    for (var i = 0; i < root.allWindows.length; i++) {
      var w = root.allWindows[i]
      var score = windowScores[i]
      if (score < 0 || score < cutoff) continue
      if (query && score > bestScore) { bestScore = score; bestAddress = w.address }
      if (!byApp[w.app]) { byApp[w.app] = { app: w.app, icon: w.icon, windows: [] }; order.push(w.app) }
      byApp[w.app].windows.push(w)
    }
    // Near-ties go to the window used most recently.
    if (query && bestAddress) {
      var recent = Infinity
      for (var t = 0; t < root.allWindows.length; t++) {
        var tw = root.allWindows[t]
        if (windowScores[t] >= bestScore * 0.9 && windowScores[t] >= cutoff && tw.recent < recent) {
          recent = tw.recent
          bestAddress = tw.address
        }
      }
    }
    order.sort(function(a, b) { return a.toLowerCase().localeCompare(b.toLowerCase()) })
    var groups = []
    var flat = []
    for (var g = 0; g < order.length; g++) {
      var group = byApp[order[g]]
      group.windows.sort(function(a, b) {
        if (a.workspace !== b.workspace) return a.workspace - b.workspace
        if (a.x !== b.x) return a.x - b.x
        return a.y - b.y
      })
      var entries = []
      for (var k = 0; k < group.windows.length; k++) {
        var e = Object.assign({}, group.windows[k])
        e.n = flat.length
        flat.push(e)
        entries.push(e)
      }
      groups.push({ app: group.app, icon: group.icon, windows: entries })
    }
    var apps = []
    var cmdsOut = []
    var tabsOut = []
    var bestApp = -1
    if (query) {
      scored = scored.filter(function(x) { return x.score >= cutoff })
      scored.sort(function(x, y) { return y.score - x.score || x.app.name.localeCompare(y.app.name) })
      var onlyApps = scored.filter(function(x) { return x.app.kind !== "cmd" && x.app.kind !== "tab" }).slice(0, root.maxApps)
      var onlyTabs = scored.filter(function(x) { return x.app.kind === "tab" }).slice(0, root.maxTabs)
      var onlyCmds = scored.filter(function(x) { return x.app.kind === "cmd" }).slice(0, root.maxCommands)
      var bestOther = null
      if (scored.length > 0) bestOther = scored[0].app
      for (var cc = 0; cc < onlyCmds.length; cc++) {
        var ci = Object.assign({}, onlyCmds[cc].app)
        ci.on = !!root.commandGuards[ci.id + "\tchecked"]
        onlyCmds[cc] = { app: ci, score: onlyCmds[cc].score }
      }
      scored = onlyTabs.concat(onlyApps).concat(onlyCmds)
      if (scored.length > 0) bestApp = Math.max(onlyTabs.length ? onlyTabs[0].score : -1, onlyApps.length ? onlyApps[0].score : -1, onlyCmds.length ? onlyCmds[0].score : -1)
      for (var r = 0; r < scored.length; r++) {
        var item = Object.assign({}, scored[r].app)
        item.n = flat.length
        item.best = !!bestOther && bestOther.id === item.id && bestOther.kind === item.kind
        flat.push(item)
        if (item.kind === "cmd") { cmdsOut.push(item); continue }
        if (item.kind === "tab") { tabsOut.push(item); continue }
        apps.push(item)
      }
    }
    tiles.items = ({})
    root.flat = flat
    root.groups = groups
    root.appResults = apps
    root.cmdResults = query ? cmdsOut : []
    root.tabResults = query ? tabsOut : []
    var pick = 0
    for (var f = 0; f < flat.length; f++) {
      if (query ? flat[f].address === bestAddress : (selectCurrent && root.bare(flat[f].address) === root.bare(root.currentAddress))) pick = f
    }
    if (query && bestApp >= 0 && (bestAddress === "" || bestApp > bestScore * 1.25 + 2)) {
      var lists = root.tabResults.concat(apps).concat(root.cmdResults)
      for (var b = 0; b < lists.length; b++) if (lists[b].best) pick = lists[b].n
    }
    root.selectedIndex = pick
    // While searching the preview already shows the pick: stay at the top.
    if (query) { scrollAnim.stop(); scroller.contentY = 0 }
    else Qt.callLater(root.reveal)
  }

  function setFilter(text) {
    root.filterText = text
    pointerGate.reset()
    scrollAnim.stop()
    scroller.contentY = 0
    root.rebuild(false)
  }

  function startApp(app) {
    if (app.kind === "menu") {
      Quickshell.execDetached(["omarchy-menu", "toggle", "root"])
    } else if (app.terminal && app.command.length > 0) {
      Quickshell.execDetached(["omarchy-launch-tui"].concat(app.command))
    } else {
      Quickshell.execDetached(["uwsm-app", "--", "gtk-launch", "--", app.id + ".desktop"])
    }
  }

  function liveAddress(address) {
    var key = root.bare(address)
    var values = Hyprland.toplevels.values
    for (var i = 0; i < values.length; i++)
      if (root.bare(values[i].address) === key) return true
    return false
  }

  // Shift+Enter: another instance of the selected window's app (or the app).
  function spawn(index) {
    if (index < 0 || index >= root.flat.length) return
    var target = root.flat[index]
    if (target.kind === "app" || target.kind === "menu" || target.kind === "cmd" || target.kind === "tab") { root.activate(index); return }
    for (var i = 0; i < root.allApps.length; i++) {
      if (root.allApps[i].kind === "app" && root.allApps[i].id === target.entryId) {
        root.dismiss()
        root.startApp(root.allApps[i])
        return
      }
    }
  }

  // Shift+X: close the selected window, by address only, and only while it
  // still exists, so a missing window can never fall through to whichever
  // window has focus.
  function closeWindow(index) {
    if (index < 0 || index >= root.flat.length) return
    var target = root.flat[index]
    if (target.kind === "app" || target.kind === "menu" || target.kind === "cmd" || target.kind === "tab") return
    var address = String(target.address || "")
    if (!/^0x[0-9a-f]+$/i.test(address) || !root.liveAddress(address)) return
    // Ask the app itself to close over foreign-toplevel: Hyprland's
    // window.close focuses the window first, this leaves focus alone.
    var toplevel = root.toplevelFor(address)
    if (!toplevel) return
    toplevel.close()
    root.allWindows = root.allWindows.filter(function(w) { return w.address !== address })
    var keep = root.selectedIndex
    root.rebuild(false)
    root.selectedIndex = Math.max(0, Math.min(keep, root.flat.length - 1))
  }

  function activate(index) {
    if (index < 0 || index >= root.flat.length) return
    var target = root.flat[index]
    if (target.kind === "cmd") {
      root.dismiss()
      root.runCommand(target)
      return
    }
    if (target.kind === "app" || target.kind === "menu") {
      root.dismiss()
      root.startApp(target)
      return
    }
    var address = target.address
    root.dismiss()
    if (!/^0x[0-9a-f]+$/i.test(address)) return
    tabKeys.index = target.kind === "tab" ? target.tabIndex : -1
    tabKeys.count = target.kind === "tab" ? target.tabCount : 0
    tabKeys.tries = 0
    // The overlay surface stays mapped; Hyprland ignores a window focus
    // while it still holds exclusive keyboard focus, so focus once the
    // released focus has reached the compositor.
    focusLater.address = address
    focusLater.restart()
  }

  function focusWindow(address) {
    Hyprland.dispatch('hl.dsp.focus({window = hl.get_window("address:' + address + '")})')
  }

  function centerOf(index) {
    var item = tiles.items[index]
    if (!item) return null
    var p = item.mapToItem(content, item.width / 2, item.height / 2)
    return { x: p.x, y: p.y, top: p.y - item.height / 2, bottom: p.y + item.height / 2 }
  }

  function reveal() {
    var c = root.centerOf(root.selectedIndex)
    if (!c) return
    var top = c.top - root.groupHeaderHeight
    var target = scroller.contentY
    if (c.bottom <= scroller.height) target = 0
    else if (top < scroller.contentY) target = Math.max(0, top)
    else if (c.bottom > scroller.contentY + scroller.height)
      target = Math.min(scroller.contentHeight - scroller.height, c.bottom - scroller.height)
    if (target === scroller.contentY) return
    scrollAnim.stop()
    if (!root.entered) { scroller.contentY = target; return }
    scrollAnim.to = target
    scrollAnim.start()
  }

  function step(delta) {
    var n = root.flat.length
    if (n === 0) return
    root.selectedIndex = (root.selectedIndex + delta + n) % n
    root.reveal()
  }

  // Up/Down: the nearest tile in the next row above/below, across groups.
  function vertical(dir) {
    var from = root.centerOf(root.selectedIndex)
    if (!from) return
    var best = -1
    var bestCost = Infinity
    for (var i = 0; i < root.flat.length; i++) {
      var c = root.centerOf(i)
      if (!c) continue
      var dy = (c.y - from.y) * dir
      if (dy < 1) continue
      var cost = dy * 4 + Math.abs(c.x - from.x)
      if (cost < bestCost) { bestCost = cost; best = i }
    }
    if (best >= 0) {
      root.selectedIndex = best
      root.reveal()
    }
  }

  // Test aid: a peek payload {"type": "edge"} types one letter every 250 ms.
  Timer {
    id: typer
    property string pending: ""
    interval: 250
    repeat: true
    running: root.opened && root.loaded && pending.length > 0
    onTriggered: {
      root.setFilter(root.filterText + pending.charAt(0))
      pending = pending.slice(1)
    }
  }

  PointerMoveGate {
    id: pointerGate
    referenceItem: card
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  Process {
    id: menuFile
    command: ["bash", "-c", 'cat "${OMARCHY_PATH:-/usr/share/omarchy}/default/omarchy/omarchy-menu.jsonc"; printf "\\036"; cat "$HOME/.config/omarchy/extensions/omarchy-menu.jsonc" 2>/dev/null; true']
    stdout: StdioCollector { id: menuText }
    onExited: root.loadCommands(menuText.text)
  }

  Process {
    id: edgeProc
    command: ["python3", "-I", String(Qt.resolvedUrl("edge-tabs.py")).replace(/^file:\/\//, "")]
    stdout: StdioCollector { id: edgeText }
    onExited: function(exitCode, exitStatus) {
      if (exitCode !== 0 || exitStatus !== 0) return
      var data = ({})
      try { data = JSON.parse(edgeText.text) || ({}) } catch (e) { return }
      root.edgeSession = Array.isArray(data.windows) ? data.windows.slice(0, 64) : []
      root.buildTabs()
      if (root.opened && root.filterText) root.rebuild(false)
    }
  }

  Process {
    id: guardProc
    stdout: StdioCollector { id: guardText }
    onExited: function(exitCode, exitStatus) {
      if (exitStatus !== 0) return
      var map = ({})
      var lines = guardText.text.split("\n")
      for (var i = 0; i < lines.length; i++) if (lines[i]) map[lines[i]] = true
      root.commandGuards = map
      if (root.opened && root.filterText) root.rebuild(false)
    }
  }

  Component.onCompleted: {
    clients.running = true
    root.warm = true
  }

  Connections {
    target: Hyprland
    function onFocusedMonitorChanged() {
      if (root.warm && !root.opened) panel.remap()
    }
  }

  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var n = event && event.name ? String(event.name) : ""
      if (/^(openwindow|closewindow|movewindow|movewindowv2|changefloatingmode|fullscreen|workspace|activewindowv2|moveworkspace)$/.test(n))
        refresh.restart()
    }
  }

  Connections {
    target: DesktopEntries.applications
    function onValuesChanged() { root.appsLoaded = false; refresh.restart() }
  }

  Timer {
    id: focusLater
    property string address: ""
    interval: 40
    onTriggered: {
      root.focusWindow(address)
      confirmFocus.restart()
    }
  }

  // One retry if focus still did not land (slow frame).
  Timer {
    id: confirmFocus
    interval: 120
    onTriggered: {
      var active = Hyprland.activeToplevel
      if (!active || root.bare(active.address) !== root.bare(focusLater.address)) root.focusWindow(focusLater.address)
      if (tabKeys.index >= 0) tabKeys.restart()
    }
  }

  // Then pick the tab with Edge's own keys (Ctrl+1..8, Ctrl+9 = last,
  // Ctrl+PageDown past 8), only once Edge really has focus.
  Timer {
    id: tabKeys
    property int index: -1
    property int count: 0
    property int tries: 0
    interval: 60
    onTriggered: {
      var active = Hyprland.activeToplevel
      if (!active || root.bare(active.address) !== root.bare(focusLater.address)) {
        if (++tries < 6) restart()
        return
      }
      var keys = []
      if (index < 8) keys = ["-k", String(index + 1)]
      else if (index === count - 1) keys = ["-k", "9"]
      else {
        keys = ["-k", "8"]
        for (var i = 8; i < index; i++) keys.push("-k", "Next")
      }
      Quickshell.execDetached(["wtype", "-M", "ctrl"].concat(keys).concat(["-m", "ctrl"]))
      index = -1
    }
  }

  Timer {
    id: refresh
    interval: 250
    onTriggered: if (!clients.running) clients.running = true
  }

  Process {
    id: clients
    command: ["hyprctl", "clients", "-j"]
    stdout: StdioCollector { onStreamFinished: root.load(text) }
  }

  // A keyboard key: hairline cap, line-drawn ⏎ / ⇧ (bar icon stroke),
  // letters and words as small text. "⇧↵" → shift + enter in one cap.
  component KeyCap: Rectangle {
    id: cap
    property string keys: ""
    property real size: Style.font.caption
    readonly property var parts: {
      var out = []
      var k = String(keys)
      while (k.length > 0) {
        if (k[0] === "⇧") { out.push("shift"); k = k.slice(1) }
        else if (k[0] === "↵") { out.push("enter"); k = k.slice(1) }
        else { var m = /^[^⇧↵]+/.exec(k)[0]; out.push(m); k = k.slice(m.length) }
      }
      return out
    }
    readonly property real glyph: Math.round(size * 0.92)
    property real minWidth: 0
    implicitWidth: Math.max(minWidth, implicitHeight, partsRow.implicitWidth + Math.round(size * 0.7))
    implicitHeight: Math.round(size * 1.7)
    width: implicitWidth
    height: implicitHeight
    radius: Math.min(root.cornerRadius, Style.space(3))
    color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.05)
    border.width: Style.spacing.hairline
    border.color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.22)

    Row {
      id: partsRow
      anchors.centerIn: parent
      spacing: Math.round(cap.size * 0.18)

      Repeater {
        model: cap.parts

        delegate: Item {
          required property var modelData
          readonly property bool icon: modelData === "shift" || modelData === "enter"
          width: icon ? cap.glyph : word.implicitWidth
          height: cap.glyph
          anchors.verticalCenter: parent ? parent.verticalCenter : undefined

          Image {
            anchors.fill: parent
            visible: parent.icon
            sourceSize.width: Math.round(width * Screen.devicePixelRatio)
            sourceSize.height: Math.round(height * Screen.devicePixelRatio)
            source: !parent.icon ? "" : "data:image/svg+xml;utf8," + encodeURIComponent(
              '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="'
              + Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 1).toString()
              + '" stroke-opacity="0.85" stroke-width="' + Math.max(1.6, root.lineWidth * 24 / cap.glyph).toFixed(2)
              + '" stroke-linecap="round" stroke-linejoin="round">'
              + (parent.modelData === "enter"
                ? '<path d="M20 5v6a4 4 0 0 1-4 4H5"/><path d="m9 10-5 5 5 5"/>'
                : '<path d="M12 4 4 12h4.5v7h7v-7H20z"/>')
              + '</svg>')
          }

          Text {
            id: word
            anchors.centerIn: parent
            visible: !parent.icon
            textFormat: Text.PlainText
            text: parent.icon ? "" : parent.modelData
            color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.85)
            font.family: root.fontFamily
            font.pixelSize: Math.round(cap.size * 0.86)
          }
        }
      }
    }
  }

  component Label: Text {
    textFormat: Text.PlainText
    color: root.foreground
    font.family: root.fontFamily
    font.pixelSize: Style.font.caption
    elide: Text.ElideRight
  }

  OverlayWindow {
    id: panel
    // Mapped once and kept: a new layer surface waits ~100ms for its
    // fractional scale. Hidden it draws nothing, takes no input or keys.
    shown: root.warm
    shownKeyboardFocus: root.opened && !root.peek ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "omarchy-switcher"
    mask: root.opened ? null : emptyMask

    Region { id: emptyMask }

    Binding {
      target: panel.contentItem
      property: "visible"
      value: root.opened
    }

    Rectangle {
      anchors.fill: parent
      color: root.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.dismiss()
    }

    BorderSurface {
      id: card
      anchors.centerIn: parent
      width: root.cardWidth
      height: Math.min(root.cardMaxHeight,
        root.headerHeight + Style.spacing.lg + Style.spacing.sm + Math.max(Style.space(80), content.implicitHeight)
          + card.contentTopInset + card.contentBottomInset)
      radius: root.cornerRadius
      color: root.background
      borderSpec: root.borderSpec
      padding: root.contentMargin


      // Results growing or shrinking as you type glide instead of jumping.
      Behavior on height {
        enabled: root.entered
        NumberAnimation { duration: Style.duration(160); easing.type: Easing.Bezier; easing.bezierCurve: Style.easeOut }
      }

      MouseArea { anchors.fill: parent; onClicked: {} }

      Item {
        id: keyCatcher
        anchors.fill: parent
        focus: true

        Keys.priority: Keys.BeforeItem
        Keys.onPressed: function(event) {
          var key = Util.readingKey(event)
          var plain = !(event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
          if (event.key === Qt.Key_Escape) {
            if (root.filterText) root.setFilter("")
            else root.dismiss()
          } else if ((event.key === Qt.Key_Space || event.key === Qt.Key_Z) && (event.modifiers & Qt.MetaModifier)) {
            root.dismiss()
          } else if (plain && event.key >= Qt.Key_1 && event.key <= Qt.Key_9) {
            root.activate(event.key - Qt.Key_1)
          } else if (Util.editsFilter(event, root.filterText)) {
            root.setFilter(Util.editedFilter(event, root.filterText))
          } else if (key === Qt.Key_Left || event.key === Qt.Key_Backtab) {
            root.step(-1)
          } else if (key === Qt.Key_Right || event.key === Qt.Key_Tab) {
            root.step(1)
          } else if (event.key === Qt.Key_Up) {
            root.vertical(-1)
          } else if (event.key === Qt.Key_Down) {
            root.vertical(1)
          } else if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && (event.modifiers & Qt.ShiftModifier)) {
            root.spawn(root.selectedIndex)
          } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            root.activate(root.selectedIndex)
          } else if (event.key === Qt.Key_X && (event.modifiers & Qt.ShiftModifier) && plain) {
            root.closeWindow(root.selectedIndex)
          } else if (plain && event.text && event.text.length === 1
                     && event.text.charCodeAt(0) >= 32 && event.text.charCodeAt(0) !== 127
                     && !(event.text === " " && !root.filterText)) {
            root.setFilter(root.filterText + event.text)
          } else {
            return
          }
          event.accepted = true
        }
      }

      Item {
        anchors.fill: parent
        anchors.topMargin: card.contentTopInset
        anchors.rightMargin: card.contentRightInset
        anchors.bottomMargin: card.contentBottomInset
        anchors.leftMargin: card.contentLeftInset

        Rectangle {
          id: header
          width: parent.width
          height: root.headerHeight
          radius: root.cornerRadius
          color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, root.filterText ? 0.06 : 0.035)
          border.width: Style.spacing.hairline
          border.color: root.filterText ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.4) : root.faint
          Behavior on color { ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
          Behavior on border.color { ColorAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

          Image {
            id: lens
            anchors.left: parent.left
            anchors.leftMargin: Style.spacing.xxxl
            anchors.verticalCenter: parent.verticalCenter
            width: Math.round(Style.font.heading * 1.15)
            height: width
            sourceSize.width: Math.round(width * Screen.devicePixelRatio)
            sourceSize.height: Math.round(height * Screen.devicePixelRatio)
            source: "data:image/svg+xml;utf8," + encodeURIComponent(
              '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="'
              + Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 1).toString()
              + '" stroke-opacity="' + (root.filterText ? 1 : root.muted.a).toFixed(2) + '" stroke-width="' + (root.lineWidth * 24 / width * 1.1).toFixed(2) + '" stroke-linecap="round" stroke-linejoin="round">'
              + '<circle cx="10.5" cy="10.5" r="7"/><path d="m20.5 20.5-4.9-4.9"/></svg>')
          }

          Text {
            id: query
            textFormat: Text.PlainText
            anchors.left: lens.right
            anchors.leftMargin: Style.spacing.xl
            anchors.right: meta.left
            anchors.rightMargin: Style.spacing.huge
            anchors.verticalCenter: parent.verticalCenter
            text: root.filterText || strings.t("search")
            color: root.filterText ? root.foreground : root.muted
            font.family: root.fontFamily
            font.pixelSize: Style.font.heading
            elide: Text.ElideLeft
          }

          Rectangle {
            id: caret
            x: root.filterText ? Math.min(query.x + query.contentWidth + Style.space(1), query.x + query.width) : query.x - Style.space(2)
            anchors.verticalCenter: query.verticalCenter
            width: Math.max(1, Math.round(root.lineWidth * 1.5))
            height: Style.font.heading * 1.25
            color: root.foreground
            visible: root.opened && !root.peek

            SequentialAnimation on opacity {
              running: caret.visible
              loops: Animation.Infinite
              NumberAnimation { to: 1; duration: 0 }
              PauseAnimation { duration: 530 }
              NumberAnimation { to: 0; duration: Style.duration(90) }
              PauseAnimation { duration: 440 }
              NumberAnimation { to: 1; duration: Style.duration(90) }
            }
          }

          Item {
            id: meta
            anchors.right: parent.right
            anchors.rightMargin: Style.spacing.xxxl
            anchors.verticalCenter: parent.verticalCenter
            width: root.filterText ? count.implicitWidth : hints.implicitWidth
            height: parent.height

            Label {
              id: count
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              visible: root.filterText.length > 0
              text: root.resultSummary
              color: root.muted
              elide: Text.ElideNone
            }

            Row {
              id: hints
              anchors.right: parent.right
              anchors.verticalCenter: parent.verticalCenter
              visible: !root.filterText
              spacing: Style.spacing.xxl

              Repeater {
                model: root.actionHints

                delegate: Row {
                  required property var modelData
                  spacing: Style.spacing.md

                  KeyCap {
                    anchors.verticalCenter: parent.verticalCenter
                    keys: modelData[0]
                    size: Style.font.caption
                  }

                  Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData[1]
                    color: root.muted
                    elide: Text.ElideNone
                  }
                }
              }
            }
          }
        }

        Item {
          id: rule
          anchors.top: header.bottom
          width: parent.width
          height: Style.spacing.lg
        }

        Label {
          anchors.top: rule.bottom
          anchors.topMargin: root.sectionGap * 2
          anchors.horizontalCenter: parent.horizontalCenter
          visible: root.loaded && root.flat.length === 0
          text: root.filterText ? strings.t("noMatches").arg(root.filterText) : strings.t("empty")
          color: root.muted
          font.pixelSize: Style.font.subtitle
        }

        Flickable {
          id: scroller
          onHeightChanged: if (root.opened && !root.filterText) Qt.callLater(root.reveal)
          anchors.top: rule.bottom
          anchors.topMargin: Style.spacing.sm
          anchors.left: parent.left
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          contentHeight: content.implicitHeight
          clip: true
          boundsBehavior: Flickable.StopAtBounds

          NumberAnimation {
            id: scrollAnim
            target: scroller
            property: "contentY"
            duration: Style.duration(160)
            easing.type: Easing.Bezier
            easing.bezierCurve: Style.easeOut
          }

          WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            target: null
            onWheel: function(event) {
              var delta = event.pixelDelta.y * Style.touchpadScrollFactor || event.angleDelta.y / 120 * root.tileHeight / 2
              if (delta === 0) return
              pointerGate.reset()
              scrollAnim.stop()
              scroller.contentY = Math.max(0, Math.min(Math.max(0, scroller.contentHeight - scroller.height), scroller.contentY - delta))
              event.accepted = true
            }
          }

          Flow {
            id: content
            width: scroller.width
            spacing: root.sectionGap

            Item {
              id: hero
              readonly property var item: root.selectedItem
              readonly property bool isWindow: !!item && item.kind !== "app" && item.kind !== "menu" && item.kind !== "cmd" && item.kind !== "tab"
              readonly property bool isTab: !!item && item.kind === "tab"
              readonly property bool isCmd: !!item && item.kind === "cmd"
              visible: root.filterText.length > 0 && !!item
              width: content.width
              height: visible ? root.heroHeight : 0

              Rectangle {
                id: heroFrame
                width: root.heroShotWidth
                height: root.heroHeight
                radius: root.cornerRadius
                color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.04)
                border.width: root.ringWidth
                border.color: root.ring

                ScreencopyView {
                  id: heroShot
                  anchors.centerIn: parent
                  width: implicitWidth
                  height: implicitHeight
                  constraintSize: Qt.size(heroFrame.width - heroFrame.border.width * 2 - Style.space(8),
                                          heroFrame.height - heroFrame.border.width * 2 - Style.space(8))
                  captureSource: root.opened && hero.visible && hero.isWindow ? root.toplevelFor(hero.item.address) : null
                  live: root.opened && hero.visible
                  paintCursor: false
                }

                Image {
                  anchors.centerIn: parent
                  visible: !hero.isWindow || !heroShot.hasContent
                  width: Style.space(hero.isWindow ? 56 : 72)
                  height: width
                  sourceSize.width: width * 2
                  sourceSize.height: height * 2
                  source: hero.item ? hero.item.icon : ""
                  fillMode: Image.PreserveAspectFit
                  opacity: hero.isWindow ? 0.6 : 1
                }

                Text {
                  anchors.centerIn: parent
                  visible: hero.isCmd
                  textFormat: Text.PlainText
                  text: hero.isCmd ? (hero.item.glyph || "›") : ""
                  color: root.foreground
                  font.family: hero.isCmd && hero.item.glyphFont ? hero.item.glyphFont : root.fontFamily
                  font.pixelSize: Style.space(64)
                }
              }

              Column {
                anchors.left: heroFrame.right
                anchors.leftMargin: root.sectionGap * 1.5
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.topMargin: Style.spacing.sm
                spacing: Style.spacing.lg

                Row {
                  spacing: Style.spacing.md

                  Image {
                    width: Style.font.caption * 1.5
                    height: width
                    sourceSize.width: width * 2
                    sourceSize.height: height * 2
                    source: hero.item ? hero.item.icon : ""
                    fillMode: Image.PreserveAspectFit
                    anchors.verticalCenter: parent.verticalCenter
                  }

                  Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: !hero.item ? "" : hero.isWindow ? (hero.item.app || "") : hero.isCmd ? (hero.item.path || strings.t("settings")) : hero.isTab ? strings.t("heroTabOf").arg(hero.item.profile || "Edge") : strings.t("heroApp")
                    color: root.muted
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: Style.font.caption * 0.12
                    elide: Text.ElideNone
                  }
                }

                Text {
                  width: parent.width
                  textFormat: Text.StyledText
                  text: hero.item ? root.marked(hero.isWindow ? (root.titles[hero.item.address] || hero.item.title) : hero.item.name, root.filterText) : ""
                  color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.7)
                  font.family: root.fontFamily
                  font.pixelSize: Style.font.display
                  wrapMode: Text.Wrap
                  maximumLineCount: 3
                  elide: Text.ElideRight
                  lineHeight: 1.08
                }

                Label {
                  text: !hero.item ? "" : hero.isTab ? strings.t("heroTab").arg(hero.item.host).arg(hero.item.tabIndex + 1).arg(hero.item.tabCount)
                    : hero.isCmd ? (hero.item.on ? strings.t("heroOn") : hero.item.action ? strings.t("heroRun") : strings.t("heroSubmenu"))
                    : !hero.isWindow ? strings.t("heroLaunch")
                    : root.bare(hero.item.address) === root.bare(root.currentAddress) ? strings.t("heroCurrent") : strings.t("heroWorkspace").arg(hero.item.workspace)
                  color: root.muted
                  font.pixelSize: Style.font.body
                  elide: Text.ElideNone
                }

                Item { width: 1; height: Style.spacing.sm }

                Column {
                  spacing: Style.spacing.md

                  Repeater {
                    model: root.actionHints

                    delegate: Row {
                      required property var modelData
                      spacing: Style.spacing.lg

                      KeyCap {
                        anchors.verticalCenter: parent.verticalCenter
                        keys: modelData[0]
                        size: Style.font.body
                        minWidth: Math.round(Style.font.body * 3.4)
                      }

                      Label {
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData[1]
                        color: root.muted
                        font.pixelSize: Style.font.body
                        elide: Text.ElideNone
                      }
                    }
                  }
                }
              }
            }

            Repeater {
              model: root.groups

              delegate: Column {
                id: group
                required property var modelData
                width: Math.min(content.width,
                  modelData.windows.length * root.tileWidth + (modelData.windows.length - 1) * root.gap)
                spacing: 0

                Item {
                  width: parent.width
                  height: root.groupHeaderHeight

                  Image {
                    id: groupIcon
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: Style.font.caption * 1.5
                    height: width
                    sourceSize.width: width * 2
                    sourceSize.height: height * 2
                    source: group.modelData.icon
                    fillMode: Image.PreserveAspectFit
                  }

                  Label {
                    id: groupName
                    anchors.left: groupIcon.right
                    anchors.leftMargin: Style.spacing.md
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(implicitWidth, parent.width - groupIcon.width - Style.spacing.md - groupCount.implicitWidth - Style.spacing.md)
                    textFormat: Text.StyledText
                    text: root.marked(group.modelData.app, root.filterText)
                    color: root.muted
                    font.capitalization: Font.AllUppercase
                    font.letterSpacing: Style.font.caption * 0.12
                  }

                  Label {
                    id: groupCount
                    anchors.left: groupName.right
                    anchors.leftMargin: Style.spacing.md
                    anchors.verticalCenter: parent.verticalCenter
                    visible: group.modelData.windows.length > 1
                    text: Commons.I18n.formatNumber(group.modelData.windows.length)
                    color: root.faint.a > 0 ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.35) : root.muted
                    elide: Text.ElideNone
                  }
                }

                Flow {
                  width: parent.width
                  spacing: root.gap

                  Repeater {
                    model: group.modelData.windows

                    delegate: Item {
                      id: tile
                      required property var modelData

                      readonly property int n: modelData.n
                      readonly property bool selected: n === root.selectedIndex

                      width: root.tileWidth
                      height: root.tileHeight

                      Component.onCompleted: tiles.items[tile.n] = tile
                      Component.onDestruction: if (tiles.items[tile.n] === tile) delete tiles.items[tile.n]

                      Rectangle {
                        id: frame
                        width: parent.width
                        height: root.shotHeight
                        radius: root.cornerRadius
                        color: Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.05)
                        border.width: tile.selected ? root.ringWidth : Style.spacing.hairline
                        border.color: tile.selected ? root.ring : root.faint
                        Behavior on border.color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }

                        ScreencopyView {
                          id: shot
                          anchors.centerIn: parent
                          width: implicitWidth
                          height: implicitHeight
                          constraintSize: Qt.size(frame.width - frame.border.width * 2 - Style.space(6),
                                                  frame.height - frame.border.width * 2 - Style.space(6))
                          captureSource: root.opened ? root.toplevelFor(tile.modelData.address) : null
                          live: root.opened
                          paintCursor: false
                          opacity: tile.selected ? 1 : 0.72
                          Behavior on opacity { NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
                        }

                        Image {
                          anchors.centerIn: parent
                          visible: !shot.hasContent
                          width: Style.space(40)
                          height: width
                          sourceSize.width: width * 2
                          sourceSize.height: height * 2
                          source: tile.modelData.icon
                          fillMode: Image.PreserveAspectFit
                          opacity: 0.6
                        }

                        Rectangle {
                          anchors.top: parent.top
                          anchors.right: parent.right
                          anchors.margins: Style.space(6)
                          width: wsLabel.implicitWidth + Style.space(10)
                          height: wsLabel.implicitHeight + Style.space(2)
                          radius: Math.min(height / 2, root.cornerRadius)
                          color: Qt.rgba(root.background.r, root.background.g, root.background.b, 0.78)

                          Label {
                            id: wsLabel
                            anchors.centerIn: parent
                            text: root.bare(tile.modelData.address) === root.bare(root.currentAddress) ? strings.t("current") : strings.t("workspace").arg(tile.modelData.workspace)
                            color: root.muted
                            elide: Text.ElideNone
                          }
                        }

                        Rectangle {
                          anchors.left: parent.left
                          anchors.right: parent.right
                          anchors.bottom: parent.bottom
                          anchors.margins: frame.border.width
                          height: root.labelHeight + Style.space(10)
                          radius: Math.max(0, root.cornerRadius - frame.border.width)
                          gradient: Gradient {
                            GradientStop { position: 0; color: Qt.rgba(root.background.r, root.background.g, root.background.b, 0) }
                            GradientStop { position: 0.45; color: Qt.rgba(root.background.r, root.background.g, root.background.b, 0.82) }
                            GradientStop { position: 1; color: Qt.rgba(root.background.r, root.background.g, root.background.b, 0.92) }
                          }

                          LineText {
                            id: badge
                            visible: tile.n < root.numbered
                            anchors.left: parent.left
                            anchors.leftMargin: Style.space(6)
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: Style.space(5)
                            text: String(tile.n + 1)
                            capHeight: root.badgeSize * 0.42
                            strokePx: root.lineWidth
                            color: tile.selected ? root.background : root.foreground
                            frameSize: root.badgeSize
                            frameRadius: root.badgeSize * 0.22
                            frameWidth: root.lineWidth
                            frameColor: root.foreground
                            frameFilled: tile.selected
                            devicePixelRatio: Screen.devicePixelRatio
                          }

                          Label {
                            anchors.left: badge.visible ? badge.right : parent.left
                            anchors.leftMargin: Style.space(6)
                            anchors.right: parent.right
                            anchors.rightMargin: Style.space(6)
                            anchors.verticalCenter: badge.verticalCenter
                            textFormat: Text.StyledText
                            text: root.marked(root.titles[tile.modelData.address] || tile.modelData.title, root.filterText)
                            color: root.filterText ? root.muted : (tile.selected ? root.selectedText : root.foreground)
                            font.pixelSize: Style.font.bodySmall
                          }
                        }
                      }

                      MouseArea {
                        id: tileMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onPositionChanged: function(mouse) {
                          if (pointerGate.moved(tileMouse, mouse)) root.selectedIndex = tile.n
                        }
                        onClicked: root.activate(tile.n)
                      }
                    }
                  }
                }
              }
            }

            Repeater {
              model: root.listSections

            Column {
              id: section
              required property var modelData
              width: content.width
              spacing: 0

              Label {
                height: root.groupHeaderHeight
                verticalAlignment: Text.AlignVCenter
                text: section.modelData.title
                color: root.muted
                font.capitalization: Font.AllUppercase
                font.letterSpacing: Style.font.caption * 0.12
              }

              Flow {
                width: parent.width
                spacing: root.gap

                Repeater {
                  model: section.modelData.items

                  delegate: Rectangle {
                    id: appTile
                    required property var modelData

                    readonly property int n: modelData.n
                    readonly property bool selected: n === root.selectedIndex

                    width: Math.floor((content.width - root.gap * 2) / 3)
                    height: Math.max(Style.space(36), Style.font.body + Style.spacing.controlPaddingY * 4)
                    radius: root.cornerRadius
                    color: selected ? root.selectedBackground : Qt.rgba(root.selectedBackground.r, root.selectedBackground.g, root.selectedBackground.b, 0)
                    Behavior on color { ColorAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic } }
                    border.width: selected ? root.ringWidth : Style.spacing.hairline
                    border.color: selected ? root.ring : "transparent"

                    Component.onCompleted: tiles.items[appTile.n] = appTile
                    Component.onDestruction: if (tiles.items[appTile.n] === appTile) delete tiles.items[appTile.n]

                    LineText {
                      id: appBadge
                      visible: appTile.n < root.numbered
                      anchors.left: parent.left
                      anchors.leftMargin: Style.spacing.lg
                      anchors.verticalCenter: parent.verticalCenter
                      text: String(appTile.n + 1)
                      capHeight: root.badgeSize * 0.42
                      strokePx: root.lineWidth
                      color: appTile.selected ? root.background : root.foreground
                      frameSize: root.badgeSize
                      frameRadius: root.badgeSize * 0.22
                      frameWidth: root.lineWidth
                      frameColor: root.foreground
                      frameFilled: appTile.selected
                      devicePixelRatio: Screen.devicePixelRatio
                    }

                    Item {
                      id: appIcon
                      anchors.left: parent.left
                      anchors.leftMargin: Style.spacing.lg + root.badgeSize + Style.spacing.lg
                      anchors.verticalCenter: parent.verticalCenter
                      width: Style.space(22)
                      height: width

                      Image {
                        anchors.fill: parent
                        visible: appTile.modelData.kind !== "cmd"
                        sourceSize.width: width * 2
                        sourceSize.height: height * 2
                        source: appTile.modelData.kind !== "cmd" ? appTile.modelData.icon : ""
                        fillMode: Image.PreserveAspectFit
                      }

                      Text {
                        anchors.centerIn: parent
                        visible: appTile.modelData.kind === "cmd"
                        textFormat: Text.PlainText
                        text: appTile.modelData.glyph || "›"
                        color: appTile.selected ? root.foreground : root.muted
                        font.family: appTile.modelData.glyphFont || root.fontFamily
                        font.pixelSize: Style.font.subtitle
                      }
                    }

                    Label {
                      anchors.left: appIcon.right
                      anchors.leftMargin: Style.space(8)
                      anchors.right: kindLabel.left
                      anchors.rightMargin: Style.space(8)
                      anchors.verticalCenter: parent.verticalCenter
                      textFormat: Text.StyledText
                      text: root.marked(appTile.modelData.name, root.filterText)
                        + (appTile.modelData.parent ? '<font color="' + String(root.faint.a > 0 ? Qt.rgba(root.foreground.r, root.foreground.g, root.foreground.b, 0.32) : root.muted) + '">  ' + root.escapeMarkup(appTile.modelData.parent) + "</font>" : "")
                      color: root.muted
                      font.pixelSize: Style.font.body
                    }

                    Label {
                      id: kindLabel
                      anchors.right: parent.right
                      anchors.rightMargin: Style.space(10)
                      anchors.verticalCenter: parent.verticalCenter
                      text: appTile.selected ? "↵" : "✓"
                      color: appTile.selected ? root.muted : root.foreground
                      opacity: appTile.selected || appTile.modelData.on ? 1 : 0
                      elide: Text.ElideNone
                    }

                    MouseArea {
                      id: appMouse
                      anchors.fill: parent
                      hoverEnabled: true
                      cursorShape: Qt.PointingHandCursor
                      onPositionChanged: function(mouse) {
                        if (pointerGate.moved(appMouse, mouse)) root.selectedIndex = appTile.n
                      }
                      onClicked: root.activate(appTile.n)
                    }
                  }
                }
              }
            }
            }
          }
        }
      }
    }
  }
}
