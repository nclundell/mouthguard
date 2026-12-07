import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["track", "slide", "context"]

  connect() {
    if (!this.hasTrackTarget) return

    this.refresh()
    this.observer = new MutationObserver((mutations) => {
      if (mutations.some(({ target }) => target !== this.trackTarget)) this.refresh()
    })
    this.observer.observe(this.trackTarget, { childList: true, subtree: true })
  }

  disconnect() {
    this.observer?.disconnect()
  }

  refresh() {
    const track = this.trackTarget
    const slides = this.slideTargets
    if (!slides.length) return

    const card = (slide) => slide.querySelector("[data-scoreboard-status]")
    const kickoff = (slide) => {
      const value = Date.parse(slide.querySelector("[data-scoreboard-status]")?.dataset.scoreboardKickoff)
      return Number.isNaN(value) ? null : value
    }
    const sorted = [...slides].sort((a, b) => {
      const aTime = kickoff(a)
      const bTime = kickoff(b)
      if (aTime === null && bTime !== null) return 1
      if (bTime === null && aTime !== null) return -1
      if (aTime !== null && bTime !== null && aTime !== bTime) return aTime - bTime
      return Number(card(a)?.id?.replace("game_", "")) - Number(card(b)?.id?.replace("game_", ""))
    })

    const reordered = sorted.some((slide, index) => track.children[index] !== slide)
    if (reordered) {
      const left = track.getBoundingClientRect().left + parseFloat(getComputedStyle(track).paddingLeft)
      const visible = slides.reduce((closest, slide) =>
        Math.abs(slide.getBoundingClientRect().left - left) <
        Math.abs(closest.getBoundingClientRect().left - left) ? slide : closest)
      const offset = visible.getBoundingClientRect().left - left

      sorted.forEach((slide, index) => {
        if (track.children[index] !== slide) track.insertBefore(slide, track.children[index])
      })
      const newOffset = visible.getBoundingClientRect().left - left
      track.scrollTo({
        left: track.scrollLeft + newOffset - offset,
        behavior: "instant"
      })
    }

    const status = (slide) => card(slide)?.dataset.scoreboardStatus
    const featured = sorted.find((slide) => status(slide) === "live") ||
      [...sorted].reverse().find((slide) => status(slide) === "final" && kickoff(slide) !== null) ||
      [...sorted].reverse().find((slide) => status(slide) === "final")
    for (const slide of slides) {
      const isFeatured = slide === featured
      slide.dataset.featured = String(isFeatured)
    }
    if (this.hasContextTarget) {
      this.contextTarget.textContent = featured && status(featured) === "live" ? "Live now · following the first kickoff" :
        featured && status(featured) === "final" ? "Latest results" : "Next up · your bowl season at a glance"
    }
  }
}
