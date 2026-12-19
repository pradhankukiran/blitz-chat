export const ScrollBottom = {
  mounted() {
    this.indicator = document.getElementById("new-messages-indicator")
    this.onIndicatorClick = () => {
      this.el.scrollTop = this.el.scrollHeight
      this.hideIndicator()
    }
    this.onScroll = () => {
      if (this.isNearBottom()) this.hideIndicator()
    }

    this.indicator?.addEventListener("click", this.onIndicatorClick)
    this.el.addEventListener("scroll", this.onScroll)

    this.el.scrollTop = this.el.scrollHeight
    this.prevFirstId = this.el.firstElementChild?.id
  },

  destroyed() {
    this.indicator?.removeEventListener("click", this.onIndicatorClick)
    this.el.removeEventListener("scroll", this.onScroll)
  },

  beforeUpdate() {
    this.prevScrollHeight = this.el.scrollHeight
    this.prevScrollTop = this.el.scrollTop
    this.prevFirstId = this.el.firstElementChild?.id
    this.wasAtBottom = this.isNearBottom()
  },

  updated() {
    const firstId = this.el.firstElementChild?.id
    const prepended =
      firstId && this.prevFirstId && firstId !== this.prevFirstId

    if (this.wasAtBottom) {
      this.el.scrollTop = this.el.scrollHeight
      this.hideIndicator()
    } else if (prepended) {
      // Older messages were prepended; keep the current viewport stable.
      const delta = this.el.scrollHeight - this.prevScrollHeight
      this.el.scrollTop = this.prevScrollTop + delta
    } else if (this.el.scrollHeight > this.prevScrollHeight) {
      this.showIndicator()
    }

    this.prevFirstId = firstId
  },

  isNearBottom() {
    return this.el.scrollTop + this.el.clientHeight >= this.el.scrollHeight - 40
  },

  showIndicator() {
    this.indicator?.classList.remove("hidden")
  },

  hideIndicator() {
    this.indicator?.classList.add("hidden")
  }
}
