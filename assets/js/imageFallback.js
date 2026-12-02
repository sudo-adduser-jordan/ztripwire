const sourceOf = (el) =>
  typeof SVGImageElement !== "undefined" && el instanceof SVGImageElement
    ? el.getAttribute("href")
    : el.getAttribute("src")

const ImageFallback = {
  mounted() {
    this._source = sourceOf(this.el)
    this._failedFor = null
    this._onError = () => this._applyFallback()
    this.el.addEventListener("error", this._onError)

    if (
      this.el instanceof HTMLImageElement &&
      this.el.complete &&
      this.el.naturalWidth === 0
    ) {
      this._applyFallback()
    }
  },

  updated() {
    const source = sourceOf(this.el)
    if (source === this._source) return
    this._source = source
    this._failedFor = null
  },

  destroyed() {
    this.el.removeEventListener("error", this._onError)
  },

  _applyFallback() {
    const fallback = this.el.dataset.imgFallback
    if (!fallback || this._failedFor === fallback) return
    this._failedFor = fallback

    if (this.el.dataset.imgFallbackMode === "hide") {
      this.el.style.display = "none"
      const sibling = this.el.nextElementSibling
      if (sibling) sibling.classList.remove("hidden")
      return
    }

    if (typeof SVGImageElement !== "undefined" && this.el instanceof SVGImageElement) {
      this.el.setAttribute("href", fallback)
    } else {
      this.el.src = fallback
    }
  },
}

export default ImageFallback
