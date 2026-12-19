export const ScrollBottom = {
  mounted() {
    this.el.scrollTop = this.el.scrollHeight
    this.prevFirstId = this.el.firstElementChild?.id
  },

  beforeUpdate() {
    this.prevScrollHeight = this.el.scrollHeight
    this.prevScrollTop = this.el.scrollTop
    this.prevFirstId = this.el.firstElementChild?.id
    this.wasAtBottom =
      this.el.scrollTop + this.el.clientHeight >= this.el.scrollHeight - 40
  },

  updated() {
    const firstId = this.el.firstElementChild?.id

    if (this.wasAtBottom) {
      this.el.scrollTop = this.el.scrollHeight
    } else if (firstId && this.prevFirstId && firstId !== this.prevFirstId) {
      // Older messages were prepended; keep the current viewport stable.
      const delta = this.el.scrollHeight - this.prevScrollHeight
      this.el.scrollTop = this.prevScrollTop + delta
    }

    this.prevFirstId = firstId
  }
}
