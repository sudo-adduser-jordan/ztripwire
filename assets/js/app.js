import "phoenix_html"
import { Socket } from "phoenix"
import { LiveSocket } from "phoenix_live_view"
import { hooks as colocatedHooks } from "phoenix-colocated/ztripwire"
import topbar from "../vendor/topbar"
import mapDrag, { ChartMount } from "./mapDrag"
import AutoDismiss from "./autoDismiss"
import GridWidget from "./gridWidget"
import ScrollIntoView from "./scrollIntoView"
import NotesComposer from "./notesComposer"
import ColumnReorder from "./columnReorder"
import ResponsiveColumns from "./responsiveColumns"
import SignatureSelect from "./signatureSelect"
import CopyText from "./copyText"
import GlobalPaste from "./globalPaste"
import SearchSuggest from "./searchSuggest"
import CardGrid from "./cardGrid"
import CharacterSwitch from "./characterSwitch"
import ThemeSelect from "./themeSelect"
import BackgroundVideo from "./backgroundVideo"
import ImageFallback from "./imageFallback"
import SettingsShortcut from "./settingsShortcut"
import DraggableModal from "./draggableModal"

const GridStack = {
    mounted() {
        this._tries = 0
        this._bindLayoutEvents()
        this._ensure()
    },

    updated() {
        if (window.ZtripwireGridStack) {
            window.ZtripwireGridStack.init(this.el)
            window.ZtripwireGridStack.refresh(this.el)
            this._bindLayoutEvents()
        } else {
            this._ensure()
        }
    },

    _ensure() {
        if (!this.el.isConnected) return
        if (window.ZtripwireGridStack) {
            window.ZtripwireGridStack.init(this.el)
            window.ZtripwireGridStack.refresh(this.el)
            this._bindLayoutEvents()
            return
        }
        if (this._tries < 100) {
            this._tries += 1
            setTimeout(() => this._ensure(), 100)
            return
        }
        this.el.classList.remove('grid-stack-loading')
    },

    _bindLayoutEvents() {
        if (!this._layoutEventsBound) {
            this._layoutEventsBound = true
            this.handleEvent('layout-capture', () => {
                const widgets = window.ZtripwireGridStack?.snapshot() || {}
                this.pushEvent('layout-captured', { widgets: widgets })
            })
            this.handleEvent('layout-apply', ({ widgets }) => {
                window.ZtripwireGridStack?.apply(widgets)
            })
        }

        const grid = window.ZtripwireGrid
        if (!grid || grid._layoutChangeBound) return
        grid._layoutChangeBound = true
        grid.on('change', () => {
            window.ZtripwireGridStack?.syncHeight(grid.el)
            if (this.el._layoutApplying) return
            if (grid.opts && grid.opts.staticGrid) return
            this._queueLayoutChange()
        })
    },

    _queueLayoutChange() {
        if (this._layoutTimer) clearTimeout(this._layoutTimer)
        this._layoutTimer = setTimeout(() => {
            this._layoutTimer = null
            const widgets = window.ZtripwireGridStack?.snapshot() || {}
            this.pushEvent('layout-changed', { widgets: widgets })
        }, 250)
    },

    destroyed() {
        if (this._layoutTimer) clearTimeout(this._layoutTimer)
        window.ZtripwireGridStack?.destroy()
    },
}

const hooks = {
    ...colocatedHooks,
    AutoDismiss: AutoDismiss,
    MapDrag: mapDrag,
    ChartMount: ChartMount,
    GridStack: GridStack,
    GridWidget: GridWidget,
    ScrollIntoView: ScrollIntoView,
    NotesComposer: NotesComposer,
    ColumnReorder: ColumnReorder,
    ResponsiveColumns: ResponsiveColumns,
    SignatureSelect: SignatureSelect,
    CopyText: CopyText,
    GlobalPaste: GlobalPaste,
    SearchSuggest: SearchSuggest,
    CardGrid: CardGrid,
    CharacterSwitch: CharacterSwitch,
    ThemeSelect: ThemeSelect,
    BackgroundVideo: BackgroundVideo,
    ImageFallback: ImageFallback,
    SettingsShortcut: SettingsShortcut,
    DraggableModal: DraggableModal,
}

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")
const liveSocket = new LiveSocket("/live", Socket, {
    longPollFallbackMs: 2500,
    params: { _csrf_token: csrfToken },
    metadata: {
        click: (event) => ({ ctrlKey: event.ctrlKey, metaKey: event.metaKey }),
    },
    hooks,
})

topbar.config({ barColors: { 0: "#29d" }, shadowColor: "rgba(0, 0, 0, .3)" })
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())
window.addEventListener("phx:set-favicon", ({ detail }) => {
    const link = document.getElementById("favicon")
    if (link) link.href = detail.href
})

liveSocket.connect()

window.liveSocket = liveSocket

const reinitGrid = () => {
    const el = document.getElementById("grid-stack")
    if (!el || el.gridstack || !window.ZtripwireGridStack) return
    window.ZtripwireGridStack.init(el)
    window.ZtripwireGridStack.refresh(el)
}

window.addEventListener("phx-connected", reinitGrid)

const focusPrimaryAction = () => {
    const target = document.querySelector("[data-autofocus]")
    if (target && !target.disabled) target.focus()
}

const startHeroVideo = () => {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return
    if (navigator.connection && navigator.connection.saveData) return

    const video = document.querySelector(".eve-hero video")
    const source = video && video.querySelector("source[data-src]")
    if (!source) return

    const start = () => {
        if (video.dataset.backgroundVideo === "off") return
        if (getComputedStyle(video).display === "none") return
        source.src = source.dataset.src
        source.removeAttribute("data-src")
        video.load()
        const playback = video.play()
        if (playback && typeof playback.catch === "function") playback.catch(() => {})
    }

    if ("requestIdleCallback" in window) {
        window.requestIdleCallback(start, { timeout: 2500 })
    } else {
        setTimeout(start, 1200)
    }
}

if (document.readyState === "loading") {
    window.addEventListener("DOMContentLoaded", focusPrimaryAction)
} else {
    focusPrimaryAction()
}

startHeroVideo()

if (process.env.NODE_ENV === "development") {
    window.addEventListener("phx:live_reload:attached", ({ detail: reloader }) => {
        reloader.enableServerLogs()

        let keyDown
        window.addEventListener("keydown", e => keyDown = e.key)
        window.addEventListener("keyup", _e => keyDown = null)
        window.addEventListener("click", e => {
            if (keyDown === "c") {
                e.preventDefault()
                e.stopImmediatePropagation()
                reloader.openEditorAtCaller(e.target)
            } else if (keyDown === "d") {
                e.preventDefault()
                e.stopImmediatePropagation()
                reloader.openEditorAtDef(e.target)
            }
        }, true)

        window.liveReloader = reloader
    })
}
