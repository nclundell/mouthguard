import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    if (!window.matchMedia("(max-width: 639px)").matches) return

    this.frame = requestAnimationFrame(() => {
      if (!this.element.isConnected || !window.matchMedia("(max-width: 639px)").matches) return

      const game = this.element.querySelector("[data-featured='true']")
      if (!game || game.hidden || game.classList.contains("hidden")) return

      const navbarHeight = parseFloat(getComputedStyle(document.documentElement).getPropertyValue("--navbar-height")) || 0
      window.scrollTo({
        top: window.scrollY + game.getBoundingClientRect().top - navbarHeight,
        behavior: "instant"
      })
    })
  }

  disconnect() {
    if (this.frame) cancelAnimationFrame(this.frame)
  }
}
