const csrfToken = () =>
  document.querySelector("meta[name='csrf-token']")?.getAttribute("content")

const storeSession = (path) =>
  fetch(path, {
    method: "POST",
    credentials: "same-origin",
    headers: { "x-csrf-token": csrfToken() },
  })

const CharacterSwitch = {
  mounted() {
    this.handleEvent("character-switched", ({ eve_id, mask_id }) => {
      this._switchCharacter(eve_id, mask_id)
    })

    this.handleEvent("mask-switched", ({ mask_id }) => {
      this._storeMask(mask_id)
    })

    this._publishHeight()
    this._heightObserver = new ResizeObserver(() => this._publishHeight())
    this._heightObserver.observe(this.el)
  },

  destroyed() {
    if (this._heightObserver) this._heightObserver.disconnect()
    document.documentElement.style.removeProperty("--topbar-height")
  },

  _publishHeight() {
    const height = Math.ceil(this.el.getBoundingClientRect().height)
    if (height > 0) {
      document.documentElement.style.setProperty("--topbar-height", `${height}px`)
    }
  },

  async _switchCharacter(eve_id, mask_id) {
    await storeSession(`/auth/session/${eve_id}`)
    if (mask_id) await this._storeMask(mask_id)
  },

  _storeMask(mask_id) {
    return storeSession(`/auth/session/mask/${mask_id}`)
  },
}

export default CharacterSwitch
