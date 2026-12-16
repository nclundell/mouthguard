import { Extension, Lexical } from "lexxy"

const { DecoratorNode, $getSelection, $getRoot, $isRangeSelection, $getNodeByKey, $isTextNode } = Lexical

export class MentionNode extends DecoratorNode {
  static getType() { return "comment_mention" }
  static clone(node) { return new MentionNode(node.handle, node.userId, node.name, node.__key) }
  static importJSON(node) { return new MentionNode(node.handle, node.userId, node.name) }

  constructor(handle, userId, name, key) {
    super(key)
    this.handle = handle
    this.userId = userId
    this.name = name
  }

  createDOM() {
    const span = document.createElement("span")
    span.textContent = ["all", "here"].includes(this.userId) ? `@${this.userId}` : this.name
    span.className = "comment-mention rounded-sm bg-pine-100 px-1 font-semibold dark:bg-pine-700"
    return span
  }

  updateDOM(previous) { return previous.name !== this.name }
  decorate() { return null }
  isInline() { return true }
  isKeyboardSelectable() { return true }
  getTextContent() { return `@${this.handle}` }
  exportDOM() {
    const span = document.createElement("span")
    span.dataset.commentMentionId = this.userId
    span.textContent = this.getTextContent()
    return { element: span }
  }
  exportJSON() { return { type: "comment_mention", version: 1, handle: this.handle, userId: this.userId, name: this.name } }
}

export function activeMention(selection) {
  if (!$isRangeSelection(selection) || !selection.isCollapsed() || selection.anchor.type !== "text") return
  const node = $getNodeByKey(selection.anchor.key)
  if (!$isTextNode(node)) return
  const before = node.getTextContent().slice(0, selection.anchor.offset)
  const match = before.match(/(?:^|[\s(])@([\w.+~!#$%&'*\/=?^`{|}-]*)$/)
  if (match) return { key: node.getKey(), start: before.length - match[1].length - 1, end: before.length, query: match[1] }
}

export function mentionMenuPosition(caret, menu, viewport) {
  const gap = 4
  const margin = 8
  const left = Math.max(margin, Math.min(caret.left, viewport.width - menu.width - margin))
  const below = caret.bottom + gap
  const above = caret.top - menu.height - gap
  const top = above >= margin
    ? above
    : below + menu.height <= viewport.height - margin
      ? below
      : Math.max(margin, Math.min(above, viewport.height - menu.height - margin))
  return { left, top }
}

function sameMention(first, second) {
  return first && second && first.key === second.key && first.start === second.start &&
    first.end === second.end && first.query === second.query
}

function mentionIds(node, ids = new Set()) {
  if (node instanceof MentionNode) ids.add(node.userId)
  if (typeof node.getChildren === "function") node.getChildren().forEach((child) => mentionIds(child, ids))
  return ids
}

function editorText(root) {
  const leaves = []
  let text = ""
  function append(node) {
    if (typeof node.getChildren === "function") node.getChildren().forEach(append)
    else {
      leaves.push({ node, start: text.length })
      text += node.getTextContent()
    }
  }
  root.getChildren().forEach((child, index) => {
    if (index) text += "\n"
    append(child)
  })
  return { leaves, text }
}

function handleMatches(text, handle) {
  const escaped = handle.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
  return [...text.matchAll(new RegExp(`(?<![\\w@])@${escaped}(?![\\w@.+~'-])`, "gi"))]
}

function selectedMentions(root) {
  const { leaves, text } = editorText(root)
  return leaves.flatMap(({ node, start }) => {
    if (!(node instanceof MentionNode)) return []
    const occurrence = handleMatches(text, node.handle).findIndex((match) => match.index === start)
    return occurrence < 0 ? [] : [{ id: node.userId, occurrence }]
  })
}

function restoreMentions(root, recovery) {
  const { leaves, text } = editorText(root)
  const positions = recovery.flatMap((entry) => {
    const match = handleMatches(text, entry.handle)[entry.occurrence]
    return match ? [{ ...entry, index: match.index }] : []
  })
  for (const { node, start } of leaves) {
    if (!$isTextNode(node)) continue
    const entries = positions.filter(({ index }) => index >= start && index < start + node.getTextContent().length).sort((a, b) => b.index - a.index)
    let remaining = node
    for (const entry of entries) {
      const position = entry.index - start
      const parts = remaining.splitText(position, position + entry.handle.length + 1)
      parts[position === 0 ? 0 : 1].replace(new MentionNode(entry.handle, entry.id, entry.name))
      remaining = parts[0]
    }
  }
}

function suggestionAvatar(user) {
  if (user.id === "all" || user.id === "here") {
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg")
    svg.setAttribute("viewBox", "0 0 24 24")
    svg.setAttribute("fill", "none")
    svg.setAttribute("stroke", "currentColor")
    svg.setAttribute("stroke-width", "2")
    svg.setAttribute("aria-hidden", "true")
    svg.setAttribute("class", "size-6 shrink-0")
    for (const pathData of ["M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2", "M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8Z", "M22 21v-2a4 4 0 0 0-3-3.87", "M16 3.13a4 4 0 0 1 0 7.75"]) {
      const path = document.createElementNS("http://www.w3.org/2000/svg", "path")
      path.setAttribute("d", pathData)
      svg.append(path)
    }
    return svg
  }
  if (user.avatar_url) {
    const image = document.createElement("img")
    image.src = user.avatar_url
    image.alt = ""
    image.className = "size-6 shrink-0 rounded-full object-cover"
    return image
  }
  const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg")
  svg.setAttribute("viewBox", "0 0 24 24")
  svg.setAttribute("fill", "none")
  svg.setAttribute("stroke", "currentColor")
  svg.setAttribute("stroke-width", "2")
  svg.setAttribute("aria-hidden", "true")
  svg.setAttribute("class", "size-6 shrink-0")
  for (const pathData of ["M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8Z", "M4 21a8 8 0 0 1 16 0", "M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20Z"]) {
    const path = document.createElementNS("http://www.w3.org/2000/svg", "path")
    path.setAttribute("d", pathData)
    svg.append(path)
  }
  return svg
}

export default class CommentMentionsExtension extends Extension {
  get enabled() {
    return this.editorElement.matches("lexxy-editor.comment-composer[name='comment[body]']")
  }

  get lexicalExtension() {
    const element = this.editorElement
    return this.defineExtension({
      name: "mouthguard/comment-mentions",
      nodes: [MentionNode],
      register(editor) {
        const form = element.closest("form")
        const recovery = JSON.parse(element.dataset.mentionRecovery || "[]")
        let restored = !recovery.length
        function restore() {
          if (restored || !editor.getEditorState().read(() => $getRoot().getTextContent())) return
          restored = true
          editor.update(() => restoreMentions($getRoot(), recovery), { discrete: true })
        }
        const menu = document.createElement("div")
        menu.className = "fixed z-50 hidden max-h-64 w-64 max-w-[calc(100vw-16px)] overflow-y-auto rounded-lg border border-pine-600/40 bg-white p-1 shadow-lg dark:bg-neutral-900"
        menu.setAttribute("role", "listbox")
        menu.id = `comment-mentions-${Math.random().toString(36).slice(2)}`
        document.body.append(menu)
        let current
        let pending
        let dismissed
        let request = 0
        let activeIndex = 0

        function setActive(index) {
          activeIndex = index
          Array.from(menu.children).forEach((option, position) => {
            option.setAttribute("aria-selected", String(position === index))
          })
          const option = menu.children[index]
          const root = editor.getRootElement()
          if (option && !menu.classList.contains("hidden")) {
            root?.setAttribute("aria-activedescendant", option.id)
            option.scrollIntoView?.({ block: "nearest" })
          } else {
            root?.removeAttribute("aria-activedescendant")
          }
        }

        function visibleCaret() {
          const selection = window.getSelection()
          const root = editor.getRootElement()
          if (!selection?.rangeCount || !selection.isCollapsed || !root?.contains(selection.anchorNode)) return
          const caret = selection.getRangeAt(0).getBoundingClientRect()
          if (caret.bottom < 0 || caret.top > window.innerHeight || caret.right < 0 || caret.left > window.innerWidth) return
          return caret
        }

        function position() {
          if (!menu.children.length) return conceal()
          const caret = visibleCaret()
          if (!caret) return conceal()
          menu.style.maxHeight = `${Math.max(0, Math.min(256, window.innerHeight - 16))}px`
          menu.classList.remove("hidden")
          menu.style.visibility = "hidden"
          const { left, top } = mentionMenuPosition(caret, menu.getBoundingClientRect(), { width: window.innerWidth, height: window.innerHeight })
          menu.style.left = `${left}px`
          menu.style.top = `${top}px`
          menu.style.visibility = ""
          editor.getRootElement()?.setAttribute("aria-expanded", "true")
          setActive(activeIndex)
        }

        function conceal() {
          menu.classList.add("hidden")
          editor.getRootElement()?.setAttribute("aria-expanded", "false")
          editor.getRootElement()?.removeAttribute("aria-activedescendant")
        }

        function hide() {
          menu.replaceChildren()
          conceal()
          current = undefined
          activeIndex = 0
        }

        async function update() {
          const match = editor.getEditorState().read(() => activeMention($getSelection()))
          if (dismissed && sameMention(dismissed, match)) return
          dismissed = undefined
          if (sameMention(current, match)) return menu.children.length ? position() : conceal()
          if (sameMention(pending, match)) return
          const generation = ++request
          hide()
          if (!match) {
            pending = undefined
            return
          }
          pending = match
          try {
            const response = await fetch(`${element.dataset.mentionUrl}?q=${encodeURIComponent(match.query)}`, { headers: { Accept: "application/json" } })
            if (generation !== request) return
            if (!response.ok) return hide()
            const users = await response.json()
            if (generation !== request) return
            const latest = editor.getEditorState().read(() => activeMention($getSelection()))
            if (!sameMention(latest, match)) return hide()
            current = latest
            if (!users.length) return conceal()
            menu.replaceChildren()
            for (const [index, user] of users.entries()) {
              const option = document.createElement("button")
              option.type = "button"
              option.setAttribute("role", "option")
              option.id = `${menu.id}-option-${index}`
              option.className = "flex w-full items-center gap-2 rounded px-3 py-2 text-left text-sm text-neutral-900 hover:bg-pine-100 dark:text-neutral-100 dark:hover:bg-pine-800"
              const label = document.createElement("span")
              label.textContent = user.name
              option.append(suggestionAvatar(user), label)
              option.addEventListener("mousedown", (event) => event.preventDefault())
              option.addEventListener("click", () => select(user))
              option.addEventListener("mouseenter", () => setActive(index))
              menu.append(option)
            }
            position()
          } catch {
            if (generation === request) hide()
          } finally {
            if (generation === request) pending = undefined
          }
        }

        function select(user) {
          const expected = current
          if (!expected) return
          editor.update(() => {
            const match = activeMention($getSelection())
            if (!match || match.key !== expected.key || match.end !== expected.end || match.query !== expected.query) return
            const node = $getNodeByKey(match.key)
            const parts = node.splitText(match.start, match.end)
            const mention = new MentionNode(user.handle, user.id, user.name)
            parts[match.start === 0 ? 0 : 1].replace(mention)
            mention.selectNext(0, 0)
          })
          hide()
          element.focus()
        }

        const onSubmit = () => {
          restore()
          form.querySelectorAll("input[data-mention-id]").forEach((input) => input.remove())
          const entries = editor.getEditorState().read(() => selectedMentions($getRoot()))
          for (const entry of entries) {
            for (const [field, value] of Object.entries({ mention_user_ids: entry.id, mention_occurrences: entry.occurrence })) {
              const input = document.createElement("input")
              input.type = "hidden"
              input.name = `comment[${field}][]`
              input.value = value
              input.dataset.mentionId = ""
              form.append(input)
            }
          }
        }
        const onKeyDown = (event) => {
          const root = editor.getRootElement()
          if (!root || !(event.target === element || root.contains(event.target) || event.composedPath?.().includes(root))) return
          if (event.isComposing || event.keyCode === 229) return
          if (event.key === "Escape") {
            dismissed = editor.getEditorState().read(() => activeMention($getSelection()))
            ++request
            pending = undefined
            hide()
          }
          if (menu.children.length && !menu.classList.contains("hidden") && ["ArrowDown", "ArrowUp"].includes(event.key)) {
            event.preventDefault()
            setActive((activeIndex + (event.key === "ArrowDown" ? 1 : -1) + menu.children.length) % menu.children.length)
          }
          if (menu.children.length && !menu.classList.contains("hidden") && ["Enter", " "].includes(event.key)) {
            event.preventDefault()
            menu.children[activeIndex]?.click()
          }
        }
        const unregisterRoot = editor.registerRootListener((root, previous) => {
          previous?.removeAttribute("aria-controls")
          previous?.removeAttribute("aria-expanded")
          previous?.removeAttribute("aria-activedescendant")
          root?.setAttribute("aria-controls", menu.id)
          root?.setAttribute("aria-expanded", "false")
          if (root) restore()
        })
        const unregisterUpdate = editor.registerUpdateListener(() => { restore(); update() })
        const onViewportChange = () => {
          const match = editor.getEditorState().read(() => activeMention($getSelection()))
          if (menu.children.length && sameMention(current, match) && !sameMention(dismissed, match)) position()
          else conceal()
        }
        window.addEventListener("scroll", onViewportChange, true)
        window.addEventListener("resize", onViewportChange)
        form.addEventListener("submit", onSubmit)
        form.addEventListener("keydown", onKeyDown, true)
        return () => {
          unregisterRoot()
          unregisterUpdate()
          window.removeEventListener("scroll", onViewportChange, true)
          window.removeEventListener("resize", onViewportChange)
          form.removeEventListener("submit", onSubmit)
          form.removeEventListener("keydown", onKeyDown, true)
          const root = editor.getRootElement()
          root?.removeAttribute("aria-controls")
          root?.removeAttribute("aria-expanded")
          root?.removeAttribute("aria-activedescendant")
          menu.remove()
        }
      }
    })
  }
}
