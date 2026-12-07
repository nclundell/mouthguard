import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["track", "slide", "previous", "next"]

  connect() {
    if (!this.hasTrackTarget) return

    const featured = (this.hasSlideTarget && this.slideTargets.find((slide) => slide.dataset.featured === "true")) ||
      this.trackTarget.querySelector("[data-featured='true']")
    if (featured) {
      requestAnimationFrame(() => {
        if (this.element.isConnected) {
          this.scrollToSlide(featured)
          this.update()
        }
      })
    }
    this.update = this.update.bind(this)
    this.trackTarget.addEventListener("scroll", this.update, { passive: true })
    this.resizeObserver = new ResizeObserver(this.update)
    this.resizeObserver.observe(this.trackTarget)
    this.observer = new MutationObserver(this.update)
    this.observer.observe(this.trackTarget, { childList: true, subtree: true })
    this.update()
  }

  disconnect() {
    this.observer?.disconnect()
    this.resizeObserver?.disconnect()
    if (this.hasTrackTarget && this.update) this.trackTarget.removeEventListener("scroll", this.update)
    if (this.hasPreviousTarget) this.previousTarget.classList.replace("flex", "hidden")
    if (this.hasNextTarget) this.nextTarget.classList.replace("flex", "hidden")
  }

  update() {
    const track = this.trackTarget
    const max = track.scrollWidth - track.clientWidth
    const overflowing = max > 1
    for (const button of [this.previousTarget, this.nextTarget]) {
      button.classList.toggle("hidden", !overflowing)
      button.classList.toggle("flex", overflowing)
    }
    this.previousTarget.disabled = !overflowing || track.scrollLeft <= 1
    this.nextTarget.disabled = !overflowing || track.scrollLeft >= max - 1
  }

  previous() { this.move(-1) }
  next() { this.move(1) }

  move(direction) {
    const track = this.trackTarget
    const card = track.firstElementChild
    if (!card) return

    const gap = parseFloat(getComputedStyle(track).columnGap) || 0
    track.scrollBy({
      left: direction * (card.getBoundingClientRect().width + gap),
      behavior: window.matchMedia("(prefers-reduced-motion: reduce)").matches ? "instant" : "smooth"
    })
  }

  scrollToSlide(slide) {
    const track = this.trackTarget
    const left = track.getBoundingClientRect().left + parseFloat(getComputedStyle(track).paddingLeft)
    track.scrollTo({
      left: track.scrollLeft + slide.getBoundingClientRect().left - left,
      behavior: "instant"
    })
  }
}
