import QtQuick
import QtQuick.Window

// Text drawn as single-stroke line art, matching the bar's line icons
// (~/.config/omarchy/line-icons: round caps/joins, same stroke weight).
// The image is cropped to the ink, so centring it centres the drawing itself.
// Shared verbatim by lagz0ne.clock / lagz0ne.workspaces / lagz0ne.switcher — edit one, copy.
Image {
  id: root

  property string text: ""
  // Cap height of the letters, in logical px.
  property real capHeight: 10
  // Line weight in logical px (bar icons: iconSize * 1.35 / 24).
  property real strokePx: 1
  property color color: "white"
  // Gap between letters, in glyph units (cap height = 10).
  property real tracking: 1.7

  // Glyphs on a 10-unit cap height: [path, inkLeft, inkRight, advance].
  readonly property var glyphs: ({
    "0": ["M3 0C1.3 0 0 1.6 0 3.6v2.8C0 8.4 1.3 10 3 10s3-1.6 3-3.6V3.6C6 1.6 4.7 0 3 0Z", 0, 6, 6],
    "1": ["M1.6 2.2L3.8 0v10", 2.9, 3.8, 6],  // optical: centre on the stem, not the flag
    "2": ["M.3 2.3C.8 .9 1.8 0 3 0c1.7 0 3 1.2 3 2.8 0 1.2-.6 2-1.6 3L0 10h6", 0, 6, 6],
    "3": ["M.4 1.3C1 .5 1.9 0 3 0c1.6 0 2.8 1.1 2.8 2.6S4.6 5 3 5h-.7M3 5c1.8 0 3 1.1 3 2.5S4.7 10 3 10c-1.2 0-2.2-.5-2.8-1.4", 0, 6, 6],
    "4": ["M4.6 10V0L0 7h6", 0, 6, 6],
    "5": ["M5.6 0H1.1L.6 4.6c.6-.5 1.4-.8 2.4-.8 1.8 0 3 1.4 3 3.1S4.7 10 3 10c-1.2 0-2.2-.5-2.8-1.3", 0, 6, 6],
    "6": ["M4.9.5C4.4.2 3.7 0 3 0 1.3 0 0 1.8 0 4.5v2C0 8.5 1.3 10 3 10s3-1.4 3-3.1-1.3-3.1-3-3.1S0 5.1 0 6.9", 0, 6, 6],
    "7": ["M0 0h6L2.2 10", 0, 6, 6],
    "8": ["M3 4.7C1.5 4.7.4 3.7.4 2.35S1.5 0 3 0s2.6 1 2.6 2.35S4.5 4.7 3 4.7Zm0 0c1.7 0 3 1.2 3 2.65S4.7 10 3 10 0 8.8 0 7.35 1.3 4.7 3 4.7Z", 0, 6, 6],
    "9": ["M1.1 9.5c.5.3 1.2.5 1.9.5 1.7 0 3-1.8 3-4.5v-2C6 1.5 4.7 0 3 0S0 1.4 0 3.1s1.3 3.1 3 3.1 3-1.3 3-3.1", 0, 6, 6],
    "A": ["M0 10L3 0l3 10M1 6.7h4", 0, 6, 6],
    "D": ["M0 0v10h2.4C4.5 10 6 8 6 5S4.5 0 2.4 0Z", 0, 6, 6],
    "E": ["M5.5 0H0v10h5.5M0 5h4.5", 0, 5.5, 5.5],
    "F": ["M5.5 0H0v10M0 5h4.5", 0, 5.5, 5.5],
    "H": ["M0 0v10M6 0v10M0 5h6", 0, 6, 6],
    "I": ["M3 0v10M1.5 0h3M1.5 10h3", 1.5, 4.5, 6],
    "M": ["M0 10V0l3.5 6.5L7 0v10", 0, 7, 7],
    "N": ["M0 10V0l6 10V0", 0, 6, 6],
    "O": ["M3 0C1.3 0 0 2.2 0 5s1.3 5 3 5 3-2.2 3-5-1.3-5-3-5Z", 0, 6, 6],
    "R": ["M0 10V0h3.2C4.8 0 6 1.1 6 2.6S4.8 5.2 3.2 5.2H0m3.2 0L6 10", 0, 6, 6],
    "S": ["M5.6 1.3C5.1.5 4.2 0 3 0 1.5 0 .4.9.4 2.4c0 3.2 5.6 1.9 5.6 5C6 9 4.7 10 3 10c-1.3 0-2.4-.6-3-1.5", 0, 6, 6],
    "T": ["M0 0h6M3 0v10", 0, 6, 6],
    "U": ["M0 0v6.5C0 8.5 1.3 10 3 10s3-1.5 3-3.5V0", 0, 6, 6],
    "W": ["M0 0l1.7 10 1.9-7.2 1.9 7.2L7.2 0", 0, 7.2, 7.2],
    ":": ["M3 3h.01M3 7h.01", 3, 3, 6]
  })

  function hex(c) {
    function h(v) { var s = Math.round(v * 255).toString(16); return s.length < 2 ? "0" + s : s }
    return "#" + h(c.r) + h(c.g) + h(c.b)
  }

  readonly property var layout: {
    var t = String(text || "").toUpperCase()
    var x = 0, paths = [], left = Infinity, right = -Infinity
    for (var i = 0; i < t.length; i++) {
      var g = glyphs[t[i]]
      if (t[i] === " ") { x += 4; continue }
      if (!g) continue
      paths.push('<path transform="translate(' + x.toFixed(2) + ' 0)" d="' + g[0] + '"/>')
      left = Math.min(left, x + g[1])
      right = Math.max(right, x + g[2])
      x += g[3] + tracking
    }
    if (paths.length === 0) return { paths: "", left: 0, width: 0 }
    return { paths: paths.join(""), left: left, width: right - left }
  }

  // Pixel grid of the screen this is on. Strokes are whole device pixels and
  // the cap height a whole (even, on low-density screens) number of device
  // pixels, so 1px lines at scale 1 stay crisp instead of smearing.
  readonly property real dpr: Screen.devicePixelRatio > 0 ? Screen.devicePixelRatio : 1
  readonly property int strokeDev: Math.max(1, Math.round(strokePx * dpr))
  readonly property int capDev: {
    var c = Math.max(5, Math.round(capHeight * dpr))
    return dpr < 1.5 && c % 2 === 1 ? c + 1 : c
  }
  readonly property real strokeSnapped: strokeDev / dpr
  readonly property real capSnapped: capDev / dpr

  // Stroke in glyph units so the rendered weight is strokeSnapped.
  readonly property real unit: capSnapped / 10
  readonly property real sw: strokeSnapped / unit

  // Optional frame: a rounded square of frameSize logical px with the text
  // centred inside, drawn in the same SVG. Frame and text share one raster,
  // so the text stays centred in the frame on every screen scale.
  property real frameSize: 0
  property real frameRadius: 0
  property real frameWidth: strokePx
  property color frameColor: color
  property bool frameFilled: false
  readonly property bool framed: frameSize > 0
  // Rendered at the screen's device pixels.
  property real devicePixelRatio: 1

  function textSvg() {
    return '<g fill="none" stroke="' + hex(color) + '" stroke-width="' + sw.toFixed(3)
      + '" stroke-linecap="round" stroke-linejoin="round">' + layout.paths + '</g>'
  }

  readonly property string svg: {
    if (layout.width <= 0 && !framed) return ""
    if (framed) {
      var S = width, fw = frameWidth, inset = frameFilled ? 0 : fw / 2
      var rect = '<rect x="' + inset + '" y="' + inset + '" width="' + (S - 2 * inset) + '" height="' + (S - 2 * inset)
        + '" rx="' + Math.max(0, frameRadius - inset) + '" '
        + (frameFilled ? 'fill="' + hex(frameColor) + '"' : 'fill="none" stroke="' + hex(frameColor) + '" stroke-width="' + fw + '"') + '/>'
      var tx = S / 2 - (layout.left + layout.width / 2) * unit
      var ty = S / 2 - 5 * unit
      return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ' + S + ' ' + S + '">' + rect
        + '<g transform="translate(' + tx.toFixed(3) + ' ' + ty.toFixed(3) + ') scale(' + unit.toFixed(4) + ')">' + textSvg() + '</g></svg>'
    }
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="'
      + (layout.left - sw / 2 - (width / unit - layout.width - sw) / 2).toFixed(3) + ' '
      + (-sw / 2 - (height / unit - 10 - sw) / 2).toFixed(3) + ' '
      + (width / unit).toFixed(3) + ' ' + (height / unit).toFixed(3) + '">' + textSvg() + '</svg>'
  }

  // Whole device pixels, rasterized 1:1 (no GPU rescale blur).
  width: framed ? Math.round(frameSize * dpr) / dpr : (layout.width > 0 ? Math.ceil((layout.width + sw) * unit * dpr) / dpr : 0)
  height: framed ? Math.round(frameSize * dpr) / dpr : (layout.width > 0 ? (capDev + strokeDev) / dpr : 0)
  sourceSize.width: Math.round(width * dpr)
  sourceSize.height: Math.round(height * dpr)
  fillMode: Image.Stretch
  smooth: true
  source: svg !== "" ? "data:image/svg+xml;utf8," + encodeURIComponent(svg) : ""
}
