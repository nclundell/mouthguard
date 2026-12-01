import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  beforeStreamRender(event) {
    const stream = event.target
    if (stream.getAttribute("target") !== this.element.id ||
        stream.getAttribute("action") !== "replace" ||
        !stream.hasAttribute("data-notification-refresh")) return

    const wasOpen = this.element.open
    const focused = this.element.contains(document.activeElement)
      ? document.activeElement.closest("[data-notification-focus]")?.dataset.notificationFocus
      : null
    const render = event.detail.render
    event.detail.render = async (streamElement) => {
      await render(streamElement)
      const menu = document.getElementById(this.element.id)
      if (!menu) return

      menu.open = wasOpen
      if (focused) {
        const control = [...menu.querySelectorAll("[data-notification-focus]")]
          .find((element) => element.dataset.notificationFocus === focused)
        const target = control || menu.querySelector("summary")
        target?.focus()
      }
    }
  }
}
