const DRAG_THRESHOLD = 4
const VIEW_W = 1000
const VIEW_H = 700
const COMPACT_VIEW_W = 640
const COMPACT_BREAKPOINT = 640
const PAD = 40
const NODE_W = 156
const NODE_H = 88
const MIN_ZOOM = 0.25
const MAX_ZOOM = 4
const ZOOM_STEP = 1.25
const DEFAULT_ZOOM = 1 / ZOOM_STEP ** 3

function clampZoom(z) {
    return Math.min(MAX_ZOOM, Math.max(MIN_ZOOM, z))
}

function clampValue(value, low, high) {
    return Math.min(high, Math.max(low, value))
}

function clampAxis(value, min, max, size, align) {
    const low = min - PAD
    const high = max + PAD - size
    if (low <= high) return clampValue(value, low, high)
    return align === "start" ? low : (min + max - size) / 2
}

const MapDrag = {
  mounted() {
    this.svg = this.el
    if (!this.svg) return
    if (!this.svg.hasAttribute("tabindex")) this.svg.setAttribute("tabindex", "0")
    if (!this.svg.hasAttribute("role")) this.svg.setAttribute("role", "application")
    if (!this.svg.hasAttribute("aria-label")) this.svg.setAttribute("aria-label", "Chain map. Use arrow keys to pan, plus and minus to zoom.")
    this.panning = false
    this.suppressed = false
    this.startClient = null
    this.origin = null
    this.scale = null
    this._bounds = null
    this._raf = 0
    this._pending = null
    this._tipId = null
    this.zoom = DEFAULT_ZOOM
    this.mapId = this.el.dataset.mapId
    const at = this.viewBox()
    this.ox = at.x
    this.oy = at.y
    this._homeX = at.x
    if (at.w) this.zoom = clampZoom(VIEW_W / at.w)
    this._aspect = VIEW_H / VIEW_W
    this._compact = false
    this.measureAspect()
    this._bounds = this.bounds()
    this.setView(this.ox, this.oy, this.zoom)

    this._guideResize = new ResizeObserver(() => {
      if (this.measureAspect()) this.setView(this.ox, this.oy, this.zoom)
      else {
        this.syncGuides()
        this.syncTooltips()
      }
    })
    this._guideResize.observe(this.svg)

    this.onPointerDown = (ev) => {
      if (this.isLocked()) return
      if (ev.target.closest("g[data-system-id]")) return
      const ctm = this.svg.getScreenCTM()
      if (!ctm || !ctm.a || !ctm.d) return
      this.panning = true
      this.suppressed = false
      this.startClient = { x: ev.clientX, y: ev.clientY }
      this.scale = { x: ctm.a, y: ctm.d }
      this.origin = { x: this.ox, y: this.oy }
      this._bounds = this.bounds()
      ev.preventDefault()
    }

    this.onPointerMove = (ev) => {
      if (!this.panning || !this.startClient) return
      const dx = (ev.clientX - this.startClient.x) / this.scale.x
      const dy = (ev.clientY - this.startClient.y) / this.scale.y
      if (!this.suppressed && Math.hypot(dx, dy) > DRAG_THRESHOLD) this.suppressed = true
      this._pending = { x: this.origin.x - dx, y: this.origin.y - dy }
      if (!this._raf) {
        this._raf = requestAnimationFrame(() => {
          this._raf = 0
          if (this._pending) {
            const next = this._pending
            this._pending = null
            this.setView(next.x, next.y, this.zoom)
          }
        })
      }
      ev.preventDefault()
    }

    this.onPointerUp = (_ev) => {
      this.panning = false
      this.startClient = null
      if (this._raf) {
        cancelAnimationFrame(this._raf)
        this._raf = 0
        if (this._pending) {
          const next = this._pending
          this._pending = null
          this.setView(next.x, next.y, this.zoom)
        }
      }
    }

    this.onClick = (ev) => {
      if (!this.suppressed) return
      this.suppressed = false
      ev.stopPropagation()
      ev.preventDefault()
    }

    this.onTipOver = (ev) => {
      const badge = this.tipBadge(ev.target)
      if (!badge) return
      if (ev.relatedTarget instanceof Node && badge.contains(ev.relatedTarget)) return
      this.showTip(badge.dataset.occupantBadge)
    }

    this.onTipOut = (ev) => {
      const badge = this.tipBadge(ev.target)
      if (!badge) return
      if (ev.relatedTarget instanceof Node && badge.contains(ev.relatedTarget)) return
      this.hideTip(badge.dataset.occupantBadge)
    }

    this.onZoomIn = () => {
      if (this.isLocked()) return
      this.zoomBy(ZOOM_STEP)
    }
    this.onZoomOut = () => {
      if (this.isLocked()) return
      this.zoomBy(1 / ZOOM_STEP)
    }
    this.onZoomReset = () => {
      if (this.isLocked()) return
      this.zoomTo(DEFAULT_ZOOM)
    }

    this.onKeyDown = (ev) => {
      if (this.isLocked()) return
      if (ev.key === "+" || ev.key === "=") {
        ev.preventDefault()
        this.zoomBy(ZOOM_STEP)
      } else if (ev.key === "-" || ev.key === "_") {
        ev.preventDefault()
        this.zoomBy(1 / ZOOM_STEP)
      } else if (ev.key === "0") {
        ev.preventDefault()
        this.zoomTo(DEFAULT_ZOOM)
      } else if (ev.key === "ArrowLeft") {
        ev.preventDefault()
        this.setView(this.ox - 80 / this.zoom, this.oy, this.zoom)
      } else if (ev.key === "ArrowRight") {
        ev.preventDefault()
        this.setView(this.ox + 80 / this.zoom, this.oy, this.zoom)
      } else if (ev.key === "ArrowUp") {
        ev.preventDefault()
        this.setView(this.ox, this.oy - 80 / this.zoom, this.zoom)
      } else if (ev.key === "ArrowDown") {
        ev.preventDefault()
        this.setView(this.ox, this.oy + 80 / this.zoom, this.zoom)
      }
    }

    this.onDblClick = (ev) => {
      const node = ev.target.closest && ev.target.closest("g[data-system-id]")
      if (node) {
        ev.preventDefault()
        ev.stopPropagation()
        if (node.dataset.favorite === "true") return
        if (!ev.target.closest("text[phx-click]")) {
          this.pushEvent("toggle-collapse", { id: node.dataset.systemId })
        }
        return
      }
      if (this.isLocked()) return
      ev.preventDefault()
      const rect = this.svg.getBoundingClientRect()
      const { w, h } = this.viewSize(this.zoom)
      const fx = rect.width ? (ev.clientX - rect.left) / rect.width : 0.5
      const fy = rect.height ? (ev.clientY - rect.top) / rect.height : 0.5
      this.zoomAt(this.ox + fx * w, this.oy + fy * h, ev.shiftKey ? 1 / ZOOM_STEP : ZOOM_STEP)
    }

    this.handleEvent("reset-pan", ({ x, y, zoom, force }) => {
      if (this.isLocked() && !force) return
      this._bounds = this.bounds()
      this._homeX = x
      this.setView(x, y, zoom || DEFAULT_ZOOM)
    })

    this.handleEvent("map-zoom", ({ zoom }) => {
      if (this.isLocked()) return
      this.zoomTo((zoom || 1) * DEFAULT_ZOOM)
      this.anchorTop()
    })

    this.handleEvent("center-home", ({ id }) => {
      if (this.isLocked()) return
      const node = this.svg.querySelector(`#map-nodes g[data-system-id="${id}"]`)
      const bounds = this.bounds()
      if (!node || !bounds) return
      const [x] = parseTransform(node.getAttribute("transform"))
      const { w } = this.nodeSize()
      const { w: viewW } = this.viewSize(this.zoom)
      const homeX = x + w / 2 - viewW / 2
      this._bounds = bounds
      this._homeX = homeX
      this.setView(homeX, bounds.minY - PAD, this.zoom)
    })

    this.svg.addEventListener("pointerdown", this.onPointerDown)
    this.svg.addEventListener("click", this.onClick, true)
    this.svg.addEventListener("pointerover", this.onTipOver)
    this.svg.addEventListener("pointerout", this.onTipOut)
    this.svg.addEventListener("ztripwire:zoom-in", this.onZoomIn)
    this.svg.addEventListener("ztripwire:zoom-out", this.onZoomOut)
    this.svg.addEventListener("ztripwire:zoom-reset", this.onZoomReset)
    this.svg.addEventListener("keydown", this.onKeyDown)
    this.svg.addEventListener("dblclick", this.onDblClick)
    window.addEventListener("pointermove", this.onPointerMove, { passive: false })
    window.addEventListener("pointerup", this.onPointerUp)
  },

  updated() {
    if (this.el.dataset.mapId !== this.mapId) {
      this.mapId = this.el.dataset.mapId
      const at = this.viewBox()
      this.ox = at.x
      this.oy = at.y
      this._homeX = at.x
      if (at.w) this.zoom = clampZoom(VIEW_W / at.w)
      this.measureAspect()
    }
    this._bounds = this.bounds()
    this.setView(this.ox, this.oy, this.zoom)
    this.syncTip()
  },

  destroyed() {
    if (this._raf) cancelAnimationFrame(this._raf)
    if (this._guideResize) this._guideResize.disconnect()
    if (!this.svg) return
    this.svg.removeEventListener("pointerdown", this.onPointerDown)
    this.svg.removeEventListener("click", this.onClick, true)
    this.svg.removeEventListener("pointerover", this.onTipOver)
    this.svg.removeEventListener("pointerout", this.onTipOut)
    this.svg.removeEventListener("ztripwire:zoom-in", this.onZoomIn)
    this.svg.removeEventListener("ztripwire:zoom-out", this.onZoomOut)
    this.svg.removeEventListener("ztripwire:zoom-reset", this.onZoomReset)
    this.svg.removeEventListener("keydown", this.onKeyDown)
    this.svg.removeEventListener("dblclick", this.onDblClick)
    window.removeEventListener("pointermove", this.onPointerMove)
    window.removeEventListener("pointerup", this.onPointerUp)
  },

  measureAspect() {
    const rect = this.svg.getBoundingClientRect()
    if (!rect.width || !rect.height) return false
    const aspect = rect.height / rect.width
    const compact = rect.width < COMPACT_BREAKPOINT
    if (Math.abs(aspect - this._aspect) < 0.001 && compact === this._compact) return false
    const before = this.viewWidth() / this.zoom
    this._aspect = aspect
    this._compact = compact
    const shift = (before - this.viewWidth() / this.zoom) / 2
    this.ox += shift
    this._homeX += shift
    return true
  },

  viewWidth() {
    return this._compact ? COMPACT_VIEW_W : VIEW_W
  },

  viewSize(zoom) {
    const z = clampZoom(zoom || this.zoom)
    const w = this.viewWidth() / z
    return { w, h: this._aspect ? w * this._aspect : VIEW_H / z }
  },

  viewBox() {
    const fallback = `0 0 ${VIEW_W / DEFAULT_ZOOM} ${VIEW_H / DEFAULT_ZOOM}`
    const parts = (this.svg.getAttribute("viewBox") || fallback).split(/\s+/).map(Number)
    return {
      x: parts[0] || 0,
      y: parts[1] || 0,
      w: parts[2] || VIEW_W / DEFAULT_ZOOM,
      h: parts[3] || VIEW_H / DEFAULT_ZOOM,
    }
  },

  isLocked() {
    return this.el && this.el.dataset && this.el.dataset.locked === "true"
  },

  setView(x, y, zoom) {
    const z = clampZoom(zoom || this.zoom)
    const next = this.clampView(x, y, z)
    const { w, h } = this.viewSize(z)
    this.zoom = z
    this.ox = next.x
    this.oy = next.y
    const box = `${next.x} ${next.y} ${w} ${h}`
    this.svg.setAttribute("viewBox", box)
    const guides = document.getElementById("map-row-guides")
    if (guides) guides.setAttribute("viewBox", box)
    this.syncTipsView()
    this.updateZoomLabel()
    this.syncGuides()
    this.syncTooltips()
  },

  syncTipsView() {
    const layer = document.getElementById("occupant-tips")
    if (layer) layer.setAttribute("viewBox", this.svg.getAttribute("viewBox"))
  },

  syncTooltips() {
    const layer = document.getElementById("occupant-tips")
    if (!layer) return
    const view = this.visibleBounds()
    if (!view) return
    layer.querySelectorAll("[data-occupant-tip-id]").forEach((tip) => this.placeTip(tip, view))
  },

  tipScale() {
    return DEFAULT_ZOOM / this.zoom
  },

  visibleBounds() {
    const layer = document.getElementById("occupant-tips")
    if (!layer) return null
    const ctm = layer.getScreenCTM()
    const rect = layer.getBoundingClientRect()
    if (!ctm || !ctm.a || !ctm.d || !rect.width || !rect.height) return this.viewBox()
    return {
      x: (rect.left - ctm.e) / ctm.a,
      y: (rect.top - ctm.f) / ctm.d,
      w: rect.width / ctm.a,
      h: rect.height / ctm.d,
    }
  },

  placeTip(tip, view) {
    const box = tip.querySelector("[data-occupant-tip]")
    const bounds = view || this.visibleBounds()
    if (!box || !bounds) return
    const scale = this.tipScale()
    const width = (Number.parseFloat(tip.dataset.tipW) || 0) * scale
    const height = (Number.parseFloat(tip.dataset.tipH) || 0) * scale
    const nodeX = Number.parseFloat(tip.dataset.tipNodeX) || 0
    const nodeY = Number.parseFloat(tip.dataset.tipNodeY) || 0
    const nodeW = Number.parseFloat(tip.dataset.tipNodeW) || 0
    const nodeH = Number.parseFloat(tip.dataset.tipNodeH) || 0
    const badgeX = Number.parseFloat(tip.dataset.tipBadgeX) || 0
    const gapX = 6 * scale
    const gapY = 8 * scale
    const pad = 4 * scale
    const x = this.fitTip(
      nodeX - gapX,
      nodeX + nodeW - gapX - width,
      width,
      bounds.x + pad,
      bounds.x + bounds.w - pad
    )
    const y = this.fitTip(
      nodeY + nodeH + gapY,
      nodeY - gapY - height,
      height,
      bounds.y + pad,
      bounds.y + bounds.h - pad
    )
    const left = x - (nodeX + badgeX)
    const top = y - nodeY
    box.setAttribute("x", left)
    box.setAttribute("y", top)
    box.setAttribute(
      "transform",
      `translate(${left * (1 - scale)} ${top * (1 - scale)}) scale(${scale})`
    )
  },

  fitTip(preferred, alternate, size, min, max) {
    if (preferred >= min && preferred + size <= max) return preferred
    if (alternate >= min && alternate + size <= max) return alternate
    if (size > max - min) return min
    return clampValue(preferred, min, max - size)
  },

  tipBadge(target) {
    if (!target || !target.closest) return null
    const badge = target.closest("[data-occupant-badge]")
    return badge && this.svg.contains(badge) ? badge : null
  },

  showTip(id) {
    this._tipId = String(id)
    this.syncTip()
  },

  hideTip(id) {
    if (this._tipId !== String(id)) return
    this._tipId = null
    this.syncTip()
  },

  syncTip() {
    const layer = document.getElementById("occupant-tips")
    if (!layer) return
    let found = null
    layer.querySelectorAll("[data-occupant-tip-id]").forEach((tip) => {
      const active = tip.dataset.occupantTipId === this._tipId
      if (active) found = tip
      tip.classList.toggle("opacity-0", !active)
    })
    if (found) this.placeTip(found)
    if (!found) this._tipId = null
  },

  syncGuides() {
    if (!this.svg) return
    const ctm = this.svg.getScreenCTM()
    if (!ctm || !ctm.d) return
    const view = this.viewBox()
    const { w, h } = this.viewSize(this.zoom)
    const guides = document.getElementById("map-row-guides")
    if (guides) guides.setAttribute("viewBox", `${view.x} ${view.y} ${w} ${h}`)
    const container = this.svg.parentElement
    if (!container) return
    container.querySelectorAll("[data-guide-y]").forEach((label) => {
      const y = Number.parseFloat(label.dataset.guideY)
      if (Number.isFinite(y)) label.style.top = `${(y - view.y) * ctm.d}px`
    })
  },

  zoomBy(factor) {
    const { w, h } = this.viewSize(this.zoom)
    this.zoomAt(this.ox + w / 2, this.oy + h / 2, factor)
  },

  anchorTop() {
    this._bounds = this.bounds()
    if (!this._bounds) return
    this.setView(this.ox, this._bounds.minY - PAD, this.zoom)
  },

  zoomTo(zoom) {
    const target = clampZoom(zoom)
    if (target === this.zoom) return
    this.zoomBy(target / this.zoom)
  },

  zoomAt(svgX, svgY, factor) {
    const next = clampZoom(this.zoom * factor)
    if (next === this.zoom) return
    const ratio = this.zoom / next
    const nx = svgX - (svgX - this.ox) * ratio
    const ny = svgY - (svgY - this.oy) * ratio
    this.setView(nx, ny, next)
  },

  updateZoomLabel() {
    const label = document.getElementById("chain-zoom-level")
    if (label) label.textContent = `${Math.round((this.zoom / DEFAULT_ZOOM) * 100)}%`
  },

  clampView(x, y, zoom) {
    const bounds = this._bounds
    if (!bounds) return { x, y }
    const z = zoom || this.zoom
    const { w, h } = this.viewSize(z)
    const lowX = Math.min(bounds.minX - PAD, this._homeX)
    const highX = Math.max(bounds.maxX + PAD - w, this._homeX)
    return {
      x: lowX <= highX ? clampValue(x, lowX, highX) : (bounds.minX + bounds.maxX - w) / 2,
      y: clampAxis(y, bounds.minY, bounds.maxY, h, "start"),
    }
  },

  nodeSize() {
    const w = Number.parseFloat(this.svg.dataset.nodeW)
    const h = Number.parseFloat(this.svg.dataset.nodeH)
    return {
      w: Number.isFinite(w) ? w : NODE_W,
      h: Number.isFinite(h) ? h : NODE_H,
    }
  },

  bounds() {
    const nodes = this.svg.querySelectorAll("g[data-system-id]")
    if (!nodes.length) return null
    const { w, h } = this.nodeSize()
    let minX = Infinity
    let minY = Infinity
    let maxX = -Infinity
    let maxY = -Infinity
    nodes.forEach((node) => {
      const [x, y] = parseTransform(node.getAttribute("transform"))
      if (x < minX) minX = x
      if (y < minY) minY = y
      if (x + w > maxX) maxX = x + w
      if (y + h > maxY) maxY = y + h
    })
    return { minX, minY, maxX, maxY }
  },
}

const ChartMount = {
  mounted() {
    const name = this.el.dataset.chartFn
    const init = name && window.ZtripwireCharts && window.ZtripwireCharts[name]
    if (typeof init === "function") init(this.el)
    this.handleEvent("system-chart-data", (payload) => {
      if (window.ZtripwireCharts && typeof window.ZtripwireCharts.updateSystemChart === "function") {
        window.ZtripwireCharts.updateSystemChart(payload)
      }
    })
  },
}

function parseTransform(transform) {
  const match = /translate\(([-\d.]+),\s*([-\d.]+)\)/.exec(transform || "")
  return match ? [parseFloat(match[1]), parseFloat(match[2])] : [0, 0]
}

export { MapDrag as default, ChartMount }
