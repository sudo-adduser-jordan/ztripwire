const GlobalPaste = {
    mounted() {
        this._onPaste = (e) => {
            const target = e.target
            const text = e.clipboardData && e.clipboardData.getData
                ? e.clipboardData.getData('text')
                : ''
            if (!text || !text.trim()) return
            // Scan results are tabular. A single-line paste into an input (for
            // example the system search) keeps its normal behaviour.
            const scan = /\t/.test(text) && /[A-Za-z0-9]{3}-[A-Za-z0-9]{3}/.test(text)
            const input = target && target.closest && target.closest('input')
            const field = target && target.closest &&
                target.closest('textarea, select, [contenteditable="true"]')
            if (input && !/[\r\n\t]/.test(text)) return
            if (field && !scan) return
            if (input || field) e.preventDefault()
            this.pushEvent('global-paste', { text })
        }
        window.addEventListener('paste', this._onPaste)
    },

    destroyed() {
        if (this._onPaste) window.removeEventListener('paste', this._onPaste)
    },
}

export default GlobalPaste
