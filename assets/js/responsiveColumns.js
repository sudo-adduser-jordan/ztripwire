const MOBILE_WIDTH = 32 * 16

const ResponsiveColumns = {
    mounted() {
        this.mobile = null
        this.onResize = ([entry]) => {
            const mobile = entry.contentRect.width < MOBILE_WIDTH
            if (mobile === this.mobile) return
            this.mobile = mobile
            this.pushEventTo(this.el, "mobile-columns", { mobile: mobile })
        }
        this.observer = new ResizeObserver(this.onResize)
        this.observer.observe(this.el)
    },

    destroyed() {
        this.observer.disconnect()
    },
}

export default ResponsiveColumns
