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
    const kickoff = (card) => Date.parse(card.dataset.gameKickoff) || null
    const byKickoff = (a, b) => (kickoff(a) ?? Infinity) - (kickoff(b) ?? Infinity) ||
      Number(a.id.replace("threads_game_", "")) - Number(b.id.replace("threads_game_", ""))
    const live = cards.filter((card) => card.dataset.gameStatus === "live").sort(byKickoff)[0]
    const finals = cards.filter((card) => card.dataset.gameStatus === "final")
    const featured = live || finals.filter((card) => kickoff(card) !== null).sort(byKickoff).at(-1) ||
      finals.sort((a, b) => Number(a.id.replace("threads_game_", "")) - Number(b.id.replace("threads_game_", ""))).at(-1)
    for (const card of cards) card.dataset.featured = String(card === featured)
  }

}
