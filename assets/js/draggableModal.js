const DRAG_IGNORE =
  'input, select, textarea, button, a[href], label, summary, option, [contenteditable="true"], [role="button"], [tabindex]:not([tabindex="-1"])'

const FOCUSABLE =
  'input:not([type="hidden"]), select, textarea, button, a[href], [tabindex]:not([tabindex="-1"])'

function clamp(value, low, high) {
  return Math.min(high, Math.max(low, value))
}

let pageScroll = null
let pageScrollAt = 0

function capturePageScroll() {
  pageScroll = window.scrollY
  pageScrollAt = Date.now()
}

window.addEventListener("pointerdown", capturePageScroll, true)
window.addEventListener("keydown", capturePageScroll, true)
window.addEventListener("click", capturePageScroll, true)

const DraggableModal = {
  mounted() {
    this.x = 0
    this.y = 0
    this.drag = null
    this.box = this.el.querySelector(":scope > .modal-box")
    this.returnFocus = document.activeElement

    this._open()
    this._focusFirst()
    this._restorePageScroll()

    this._onPointerDown = (ev) => this._start(ev)
    this._onPointerMove = (ev) => this._move(ev)
    this._onPointerUp = (ev) => this._end(ev)
    this._onBlur = () => this._end()
    this._onResize = () => this._reclamp()
    this._onKeyDown = (ev) => this._dismiss(ev)
    this._onKeyMove = (ev) => this._keyMove(ev)
    this._onClose = () => this._syncClose()
    this._onPointerDownOutside = (ev) => this._pressOutside(ev)
    this._onPointerUpOutside = (ev) => this._releaseOutside(ev)

    this.el.addEventListener("pointerdown", this._onPointerDown)
    this.el.addEventListener("close", this._onClose)
    window.addEventListener("blur", this._onBlur)
    window.addEventListener("resize", this._onResize)
    window.addEventListener("keydown", this._onKeyDown, true)
    window.addEventListener("keydown", this._onKeyMove)
    if (!("closedBy" in HTMLDialogElement.prototype)) {
      this.el.addEventListener("pointerdown", this._onPointerDownOutside)
      this.el.addEventListener("pointerup", this._onPointerUpOutside)
    }
  },

  updated() {
    const box = this.el.querySelector(":scope > .modal-box")
    if (box !== this.box) this.box = box
    this._open()
    this._apply()
  },

  destroyed() {
    this.endListeners()
    this.el.removeEventListener("pointerdown", this._onPointerDown)
    this.el.removeEventListener("close", this._onClose)
    this.el.removeEventListener("pointerdown", this._onPointerDownOutside)
    this.el.removeEventListener("pointerup", this._onPointerUpOutside)
    window.removeEventListener("blur", this._onBlur)
    window.removeEventListener("resize", this._onResize)
    window.removeEventListener("keydown", this._onKeyDown, true)
    window.removeEventListener("keydown", this._onKeyMove)
    this._restoreFocus()
  },

  endListeners() {
    window.removeEventListener("pointermove", this._onPointerMove)
    window.removeEventListener("pointerup", this._onPointerUp)
    window.removeEventListener("pointercancel", this._onPointerUp)
  },

  _open() {
    if (this.el.hasAttribute("popover")) {
      if (typeof this.el.showPopover !== "function" || this.el.matches(":popover-open")) return
      try {
        this.el.showPopover()
      } catch (_error) {}
      return
    }

    if (typeof this.el.showModal !== "function" || this.el.open) return
    try {
      this.el.showModal()
    } catch (_error) {}
  },

  _focusFirst() {
    const target =
      this.el.querySelector("[autofocus]") ||
      (this.box && this.box.querySelector(FOCUSABLE))
    if (target && typeof target.focus === "function") target.focus({ preventScroll: true })
  },

  _restoreFocus() {
    const target = this.returnFocus
    this.returnFocus = null
    if (target && target.isConnected && typeof target.focus === "function") {
      target.focus({ preventScroll: true })
    }
  },

  _restorePageScroll() {
    const saved = pageScroll
    pageScroll = null
    if (saved === null || Date.now() - pageScrollAt > 1000) return

    let frames = 2
    const restore = () => {
      if (Math.abs(window.scrollY - saved) < 1) return
      if (document.documentElement.scrollHeight - window.innerHeight < saved) {
        if (frames-- > 0) window.requestAnimationFrame(restore)
        return
      }
      window.scrollTo({ top: saved, behavior: "instant" })
    }

    restore()
  },

  _dismiss(ev) {
    if (ev.key !== "Escape" || ev.repeat || ev.defaultPrevented) return
    const event = this.el.dataset.closeEvent
    if (!event) return
    if (this.el.getAttribute("closedby") === "none") {
      ev.preventDefault()
      ev.stopImmediatePropagation()
      this.pushEvent(event, {})
      return
    }
    if (this.el.hasAttribute("popover")) {
      ev.preventDefault()
      ev.stopImmediatePropagation()
      this.pushEvent(event, {})
    }
  },

  _keyMove(ev) {
    if (this.drag) return
    if (!ev.target || !ev.target.closest || !ev.target.closest("[data-overlay-handle]")) return
    if (ev.target.closest(DRAG_IGNORE)) return
    const step = ev.shiftKey ? 40 : 15
    let dx = 0
    let dy = 0
    if (ev.key === "ArrowLeft") dx = -step
    else if (ev.key === "ArrowRight") dx = step
    else if (ev.key === "ArrowUp") dy = -step
    else if (ev.key === "ArrowDown") dy = step
    else return
    ev.preventDefault()
    const box = this.box
    if (!box) return
    const rect = box.getBoundingClientRect()
    const vw = document.documentElement.clientWidth
    const vh = document.documentElement.clientHeight
    this.x = clamp(this.x + dx, Math.min(0, vw - rect.width), Math.max(0, vw - rect.width))
    this.y = clamp(this.y + dy, Math.min(0, vh - rect.height), Math.max(0, vh - rect.height))
    this._apply()
    this._announce("Dialog moved")
  },

  _announce(message) {
    let live = this.el.querySelector("[data-overlay-live]")
    if (!live) {
      live = document.createElement("div")
      live.setAttribute("data-overlay-live", "true")
      live.setAttribute("aria-live", "polite")
      live.className = "sr-only"
      this.el.appendChild(live)
    }
    live.textContent = ""
    window.requestAnimationFrame(() => {
      live.textContent = message
    })
  },

  _syncClose() {
    const event = this.el.dataset.closeEvent
    if (!event) return
    if (!this.el.isConnected) return
    try {
      this.pushEvent(event, {})
    } catch (_error) {}
  },

  _outside(ev) {
    const rect = this.el.getBoundingClientRect()
    return (
      ev.clientX < rect.left ||
      ev.clientX > rect.right ||
      ev.clientY < rect.top ||
      ev.clientY > rect.bottom
    )
  },

  _pressOutside(ev) {
    if (this.el.getAttribute("closedby") !== "any") return
    this._pressedOutside = ev.target === this.el && this._outside(ev)
  },

  _releaseOutside(ev) {
    if (this.el.getAttribute("closedby") !== "any") return
    const pressed = this._pressedOutside
    this._pressedOutside = false
    if (!pressed || ev.target !== this.el || !this._outside(ev)) return
    const event = this.el.dataset.closeEvent
    if (!event) {
      try {
        this.el.close()
      } catch (_error) {}
      return
    }
    try {
      this.pushEvent(event, {})
    } catch (_error) {}
  },

  _start(ev) {
    this.el.focus({ preventScroll: true })
    const box = this.box
    if (!box || ev.button !== 0 || this.drag) return
    if (!ev.target.closest || !ev.target.closest("[data-overlay-handle]")) return
    if (ev.target.closest(DRAG_IGNORE)) return

    ev.preventDefault()
    const rect = box.getBoundingClientRect()
    this.drag = {
      id: ev.pointerId,
      pointerX: ev.clientX,
      pointerY: ev.clientY,
      left: rect.left,
      top: rect.top,
      width: rect.width,
      height: rect.height,
      baseX: this.x,
      baseY: this.y,
    }
    this.el.classList.add("overlay-dragging")
    window.addEventListener("pointermove", this._onPointerMove, { passive: false })
    window.addEventListener("pointerup", this._onPointerUp)
    window.addEventListener("pointercancel", this._onPointerUp)
  },

  _move(ev) {
    const drag = this.drag
    if (!drag || ev.pointerId !== drag.id) return
    ev.preventDefault()
    const bounds = this._bounds(drag)
    const left = clamp(drag.left + ev.clientX - drag.pointerX, bounds.minX, bounds.maxX)
    const top = clamp(drag.top + ev.clientY - drag.pointerY, bounds.minY, bounds.maxY)
    this.x = drag.baseX + left - drag.left
    this.y = drag.baseY + top - drag.top
    this._apply()
  },

  _end(ev) {
    if (!this.drag || (ev && ev.pointerId !== this.drag.id)) return
    this.drag = null
    this.el.classList.remove("overlay-dragging")
    this.endListeners()
  },

  _bounds(drag) {
    const vw = document.documentElement.clientWidth
    const vh = document.documentElement.clientHeight
    return {
      minX: Math.min(0, vw - drag.width),
      maxX: Math.max(0, vw - drag.width),
      minY: Math.min(0, vh - drag.height),
      maxY: Math.max(0, vh - drag.height),
    }
  },

  _reclamp() {
    const box = this.box
    if (!box) return
    const vw = document.documentElement.clientWidth
    const vh = document.documentElement.clientHeight
    const rect = box.getBoundingClientRect()
    if (rect.width <= vw && rect.left < 0) this.x -= rect.left
    if (rect.width <= vw && rect.right > vw) this.x -= rect.right - vw
    if (rect.height <= vh && rect.top < 0) this.y -= rect.top
    if (rect.height <= vh && rect.bottom > vh) this.y -= rect.bottom - vh
    this._apply()
  },

  _apply() {
    if (!this.box) return
    const moved = this.x !== 0 || this.y !== 0
    this.box.style.transform = moved ? `translate3d(${this.x}px, ${this.y}px, 0)` : ""
  },
}

export default DraggableModal
