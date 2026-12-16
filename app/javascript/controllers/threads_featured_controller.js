import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["track"]

  connect() {
    this.mutationObserver = new MutationObserver(() => this.refreshFeatured())
    this.mutationObserver.observe(this.trackTarget, { childList: true })
  }

  disconnect() {
    this.mutationObserver.disconnect()
  }

  refreshFeatured() {
    const cards = [...this.trackTarget.querySelectorAll("[data-game-status]")]
    const kickoff = (card) => {
      const value = Date.parse(card.dataset.gameKickoff)
      return Number.isNaN(value) ? null : value
    }
    const sorted = [...cards].sort((a, b) => {
      const aTime = kickoff(a)
      const bTime = kickoff(b)
      if (aTime === null && bTime !== null) return 1
      if (bTime === null && aTime !== null) return -1
      if (aTime !== null && bTime !== null && aTime !== bTime) return aTime - bTime
      return Number(a.id.replace("threads_game_", "")) - Number(b.id.replace("threads_game_", ""))
    })
    const featured = sorted.find((card) => card.dataset.gameStatus === "live") ||
      [...sorted].reverse().find((card) => card.dataset.gameStatus === "final" && kickoff(card) !== null) ||
      [...sorted].reverse().find((card) => card.dataset.gameStatus === "final")
    for (const card of cards) card.dataset.featured = String(card === featured)
  }
}
