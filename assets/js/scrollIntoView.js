const ScrollIntoView = {
  mounted() {
    const bar = document.getElementById("topbar")
    const offset = (bar ? bar.getBoundingClientRect().height : 0) + 16
    const top = this.el.getBoundingClientRect().top + window.scrollY - offset
    window.scrollTo({ top, behavior: "smooth" })
  },
}

export default ScrollIntoView
