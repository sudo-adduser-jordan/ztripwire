const BackgroundVideo = {
  mounted() {
    this.sync()
  },

  updated() {
    this.sync()
  },

  sync() {
    const video = document.querySelector(".eve-hero video")
    if (!video) return

    const hidden =
      this.el.dataset.video === "false" || this.el.dataset.customImage === "true"
    const wasHidden = video.dataset.backgroundVideo === "off"

    video.dataset.backgroundVideo = hidden ? "off" : "on"

    if (hidden || window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      video.pause()
      return
    }

    if (!wasHidden) return

    const source = video.querySelector("source[data-src]")

    if (source) {
      source.src = source.dataset.src
      source.removeAttribute("data-src")
      video.load()
    }

    const playback = video.play()
    if (playback && typeof playback.catch === "function") playback.catch(() => {})
  },
}

export default BackgroundVideo
