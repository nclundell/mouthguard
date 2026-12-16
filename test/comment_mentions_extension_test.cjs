const assert = require("node:assert/strict")
const { readFileSync } = require("node:fs")
const { join } = require("node:path")
const { test } = require("node:test")
const vm = require("node:vm")

const source = readFileSync(join(__dirname, "../lib/lexxy/comment_mentions.js"), "utf8")
  .replace('import { Extension, Lexical } from "lexxy"', `const Extension = class {}
    const Lexical = {
      DecoratorNode: class { constructor(key) { this.__key = key } selectNext() {} },
      $getSelection: () => selection,
      $isRangeSelection: (selection) => Boolean(selection?.anchor),
      $isTextNode: (node) => Boolean(node?.getTextContent),
      $getNodeByKey: (key) => nodes[key]
    }`)
  .replace("export class MentionNode", "class MentionNode")
  .replace("export function activeMention", "function activeMention")
  .replace("export function mentionMenuPosition", "function mentionMenuPosition")
  .replace("export default class CommentMentionsExtension", "class CommentMentionsExtension")
const nodes = {}
let selection
const dom = { createElement: () => ({ dataset: {} }) }
const { MentionNode, activeMention, mentionMenuPosition, mentionIds, selectedMentions, restoreMentions, CommentMentionsExtension } = vm.runInNewContext(
  `${source}\n({ MentionNode, activeMention, mentionMenuPosition, mentionIds, selectedMentions, restoreMentions, CommentMentionsExtension })`, { nodes, document: dom })

function caret(text, offset = text.length) {
  nodes.text = { getTextContent: () => text, getKey: () => "text" }
  return { anchor: { key: "text", offset, type: "text" }, isCollapsed: () => true }
}

test("@ and partial handles open the mention query at the caret", () => {
  assert.equal(activeMention(caret("@")).query, "")
  assert.equal(activeMention(caret("Hi @ali")).query, "ali")
  assert.equal(activeMention(caret("Hi @ali and more", 7)).query, "ali")
  assert.equal(activeMention(caret("hello")), undefined)
  assert.equal(activeMention(caret("Hi @ali ")), undefined)
  assert.equal(activeMention(caret("mail@example")), undefined)
})

test("mention popup prefers above the caret and clamps horizontally", () => {
  const viewport = { width: 320, height: 300 }
  const menu = { width: 160, height: 100 }
  assert.deepEqual({ ...mentionMenuPosition({ left: 30, top: 40, bottom: 60 }, menu, viewport) }, { left: 30, top: 64 })
  assert.deepEqual({ ...mentionMenuPosition({ left: 300, top: 250, bottom: 270 }, menu, viewport) }, { left: 152, top: 146 })
  assert.deepEqual({ ...mentionMenuPosition({ left: -10, top: 125, bottom: 145 }, menu, viewport) }, { left: 8, top: 21 })
})

test("mention popup falls below only when above clips and below fits", () => {
  const viewport = { width: 320, height: 300 }
  const menu = { width: 160, height: 100 }
  assert.deepEqual({ ...mentionMenuPosition({ left: 30, top: 110, bottom: 130 }, menu, viewport) }, { left: 30, top: 134 })
  assert.deepEqual({ ...mentionMenuPosition({ left: 30, top: 112, bottom: 132 }, menu, viewport) }, { left: 30, top: 8 })
})

test("mention popup remains in the viewport when neither side fits", () => {
  const viewport = { width: 320, height: 300 }
  assert.deepEqual({ ...mentionMenuPosition({ left: 100, top: 120, bottom: 140 }, { width: 160, height: 210 }, viewport) }, { left: 100, top: 8 })
  assert.deepEqual({ ...mentionMenuPosition({ left: 100, top: 5, bottom: 25 }, { width: 160, height: 280 }, viewport) }, { left: 100, top: 8 })
})

test("selected mention displays the name but serializes the raw handle and identity", () => {
  const node = new MentionNode("one", 123, "Alice <One>")
  const editorSpan = node.createDOM()
  assert.equal(editorSpan.textContent, "Alice <One>")
  for (const style of ["comment-mention", "font-semibold", "rounded-sm", "px-1", "bg-pine-100", "dark:bg-pine-700"]) {
    assert.ok(editorSpan.className.split(" ").includes(style), `editor mention should include ${style}`)
  }
  const serialized = node.exportDOM().element
  assert.equal(serialized.textContent, "@one")
  assert.equal(serialized.dataset.commentMentionId, 123)
  assert.equal(serialized.className, undefined)
  assert.equal(node.getTextContent(), "@one")
  assert.equal(node.exportJSON().userId, 123)
  assert.equal(MentionNode.importJSON(node.exportJSON()).name, "Alice <One>")
  assert.equal(MentionNode.clone(node).name, "Alice <One>")
  assert.equal(node.isInline(), true)
})

test("only unselected mention chips gain a subtle pine hover outline", () => {
  const css = readFileSync(join(__dirname, "../app/assets/stylesheets/application.css"), "utf8")
  assert.match(css, /section\[data-comments\] lexxy-editor\.comment-composer \.comment-mention:hover:not\(\.node--selected\) \{\s*outline: 2px solid color-mix\(in oklch, var\(--lexxy-focus-ring-color\) 30%, transparent\);\s*outline-offset: -2px;\s*\}/)
  assert.doesNotMatch(css, /\.comment-composer-item|\.comment-mention\.node--selected/)
})

test("@all selection keeps its literal text and selected identity through serialization and recovery", () => {
  const mention = new MentionNode("all", "all", "@all")
  assert.equal(mention.createDOM().textContent, "@all")
  assert.equal(mention.getTextContent(), "@all")
  assert.equal(mention.exportDOM().element.dataset.commentMentionId, "all")
  assert.equal(MentionNode.importJSON(mention.exportJSON()).createDOM().textContent, "@all")
  const root = { getChildren: () => [mention, { getTextContent: () => " and " }, new MentionNode("one", 1, "One")] }
  assert.deepEqual(Array.from(selectedMentions(root), ({ id, occurrence }) => [id, occurrence]), [["all", 0], [1, 0]])
  assert.deepEqual(Array.from(mentionIds(root)), ["all", 1])
})

test("global mention remains literal and submits its selected occurrence", () => {
  const all = new MentionNode("all", "all", "@all")
  const person = new MentionNode("two", 2, "Player")
  const root = { getChildren: () => [
    { getTextContent: () => "@all " }, all, { getTextContent: () => " and " }, person
  ] }
  assert.equal(all.createDOM().textContent, "@all")
  assert.equal(all.exportDOM().element.dataset.commentMentionId, "all")
  assert.deepEqual(Array.from(selectedMentions(root), (entry) => [entry.id, entry.occurrence]),
    [["all", 1], [2, 0]])
})

test("suggestion visuals use safe DOM properties and hide decorative images and icons", () => {
  const elements = []
  const document = {
    createElement: (tag) => {
      const element = { tag, setAttribute(name, value) { this[name] = value }, append(child) { (this.children ||= []).push(child) } }
      elements.push(element)
      return element
    },
    createElementNS: (_, tag) => document.createElement(tag)
  }
  const suggestionAvatar = vm.runInNewContext(`${source}\nsuggestionAvatar`, { document, nodes })
  const image = suggestionAvatar({ avatar_url: "/rails/active_storage/avatar", name: "<img>", handle: "someone" })
  assert.equal(image.tag, "img")
  assert.equal(image.src, "/rails/active_storage/avatar")
  assert.equal(image.alt, "")
  const icon = suggestionAvatar({ avatar_url: null })
  assert.equal(icon.tag, "svg")
  assert.equal(icon["aria-hidden"], "true")
  assert.equal(icon.children.length, 3)
  assert.equal(elements.filter((element) => element.tag === "img").length, 1)
})

test("special suggestions use a decorative group icon without an image or @ glyph", () => {
  const document = {
    createElement: (tag) => ({
      tag,
      setAttribute(name, value) { this[name] = value },
      append(child) { (this.children ||= []).push(child) }
    }),
    createElementNS: (_, tag) => document.createElement(tag)
  }
  const suggestionAvatar = vm.runInNewContext(`${source}\nsuggestionAvatar`, { document, nodes })
  for (const id of ["all", "here"]) {
    const avatar = suggestionAvatar({ id, name: `@${id}`, avatar_url: null })
    assert.equal(avatar.tag, "svg")
    assert.equal(avatar["aria-hidden"], "true")
    assert.equal(avatar.children.length, 4)
    assert.equal(avatar.children[0].tag, "path")
    assert.equal(avatar.textContent, undefined)
  }
})

test("only surviving mention nodes submit IDs", () => {
  const first = new MentionNode("one", 1)
  const second = new MentionNode("one", 2)
  const root = { getChildren: () => [first, second] }
  assert.deepEqual(Array.from(mentionIds(root, new Set())), [1, 2])
  root.getChildren = () => [second]
  assert.deepEqual(Array.from(mentionIds(root, new Set())), [2])
})

test("duplicate handles restore in occurrence order and deletion drops only the removed ID", () => {
  const children = []
  function textNode(text) {
    return {
      getTextContent: () => text,
      splitText(start, end) {
        const parts = [text.slice(0, start), text.slice(start, end), text.slice(end)]
          .filter(Boolean).map(textNode)
        children.splice(children.indexOf(this), 1, ...parts)
        return parts
      },
      replace(node) { children.splice(children.indexOf(this), 1, node) }
    }
  }
  children.push(textNode("@one and @one"))
  const root = { getChildren: () => [...children] }
  restoreMentions(root, [
    { handle: "one", id: 1, name: "Alice", occurrence: 0 },
    { handle: "one", id: 2, name: "Other One", occurrence: 1 }
  ])
  assert.deepEqual(Array.from(mentionIds(root)), [1, 2])
  assert.deepEqual(children.filter((node) => node instanceof MentionNode).map((node) => node.name), ["Alice", "Other One"])
  assert.deepEqual(children.filter((node) => node instanceof MentionNode).map((node) => node.createDOM().textContent), ["Alice", "Other One"])
  assert.deepEqual(Array.from(selectedMentions(root), (entry) => [entry.id, entry.occurrence]), [[1, 0], [2, 1]])
  children.splice(children.findIndex((node) => node instanceof MentionNode && node.userId === 1), 1)
  assert.deepEqual(Array.from(selectedMentions(root), (entry) => entry.id), [2])
})

test("paragraph boundaries keep a mention after plain text selectable and recoverable", () => {
  const paragraphs = []
  const first = { getTextContent: () => "Hello" }
  const mention = new MentionNode("one", 1)
  paragraphs.push({ getChildren: () => [first] }, { getChildren: () => [mention] })
  const root = { getChildren: () => paragraphs }
  assert.deepEqual(Array.from(selectedMentions(root), (entry) => [entry.id, entry.occurrence]), [[1, 0]])
  const second = {
    getTextContent: () => "@one",
    splitText() { return [this] },
    replace(node) { paragraphs[1] = { getChildren: () => [node] } }
  }
  paragraphs[1] = { getChildren: () => [second] }
  restoreMentions(root, [{ handle: "one", id: 1, occurrence: 0 }])
  assert.deepEqual(Array.from(selectedMentions(root), (entry) => entry.id), [1])
})

test("repeated mentions of one user retain both positions through recovery", () => {
  const first = new MentionNode("one", 1)
  const second = new MentionNode("one", 1)
  const root = { getChildren: () => [first, { getTextContent: () => " and " }, second] }
  assert.deepEqual(Array.from(selectedMentions(root), (entry) => entry.occurrence), [0, 1])
})

test("extension is restricted to comment editors", () => {
  const extension = new CommentMentionsExtension()
  extension.editorElement = { matches: (selector) => selector === "lexxy-editor.comment-composer[name='comment[body]']" }
  assert.equal(extension.enabled, true)
  extension.editorElement.matches = () => false
  assert.equal(extension.enabled, false)
})

function popupHarness(
  fetch = async () => ({ ok: true, json: async () => [{ id: 1, handle: "alice", name: "Alice" }] }),
  { viewportHeight = 300, menuHeight = 100 } = {}
) {
  const listeners = {}
  const classes = new Set()
  const menu = {
    classList: {
      add: (name) => classes.add(name),
      remove: (name) => classes.delete(name),
      contains: (name) => classes.has(name)
    },
    style: {},
    children: [],
    setAttribute(name, value) { this[name] = value },
    replaceChildren() { this.children = [] },
    append(child) { this.children.push(child) },
    getBoundingClientRect: () => ({ width: 160, height: Math.min(menuHeight, parseInt(menu.style.maxHeight, 10) || menuHeight) }),
    remove() {}
  }
  function element(tag) {
    const handlers = {}
    return {
      tag, children: [], dataset: {}, className: "", textContent: "",
      setAttribute(name, value) { this[name] = value },
      addEventListener(name, handler) { handlers[name] = handler },
      click() { handlers.click?.() },
      scrollIntoView() {},
      append(...children) { this.children.push(...children) }
    }
  }
  const document = {
    createElement: (tag) => tag === "div" ? menu : element(tag),
    createElementNS: (_, tag) => element(tag),
    body: { append() {} }
  }
  const caretRect = { left: 30, right: 30, top: 40, bottom: 60 }
  const root = {
    addEventListener: (name, listener) => { listeners[name] = listener },
    setAttribute(name, value) { this[name] = value },
    removeAttribute(name) { delete this[name] },
    contains: (target) => target === editorContent
  }
  const editorContent = {}
  const submit = {}
  const form = {
    addEventListener(name, listener, capture) {
      if (name === "keydown") {
        assert.equal(capture, true)
        listeners.formKeydown = listener
      }
    },
    removeEventListener() {}
  }
  listeners.keydown = (event) => {
    event.target ??= editorContent
    listeners.formKeydown(event)
  }
  const window = {
    innerWidth: 320, innerHeight: viewportHeight,
    getSelection: () => ({
      rangeCount: 1, isCollapsed: true, anchorNode: editorContent,
      getRangeAt: () => ({ getBoundingClientRect: () => caretRect })
    }),
    addEventListener: (name, listener) => { listeners[name] = listener },
    removeEventListener() {}
  }
  const context = { nodes, selection: caret("@ali"), document, window, fetch }
  const { CommentMentionsExtension: ExtensionWithDOM } = vm.runInNewContext(
    `${source}\n({ CommentMentionsExtension })`, context
  )
  const extension = new ExtensionWithDOM()
  extension.editorElement = {
    dataset: { mentionUrl: "/mentions" },
    focus() {},
    closest: () => form
  }
  const editor = {
    getRootElement: () => root,
    update: (callback) => callback(),
    getEditorState: () => ({ read: (callback) => callback() }),
    registerRootListener: (callback) => { callback(root); return () => {} },
    registerUpdateListener: (callback) => { listeners.update = callback; return () => {} }
  }
  extension.defineExtension = (configuration) => configuration
  extension.lexicalExtension.register(editor)
  return { listeners, context, menu, caretRect, root, editorContent, submit }
}

const flush = () => new Promise((resolve) => setImmediate(resolve))

test("arrow keys navigate announced suggestions and Enter selects the active identity", async () => {
  const { listeners, menu, root } = popupHarness(async () => ({
    ok: true, json: async () => [
      { id: 1, handle: "ali", name: "First" },
      { id: 2, handle: "ali", name: "Second" }
    ]
  }))
  let selected
  nodes.text.splitText = () => [{ replace: (node) => { selected = node } }]
  listeners.update()
  await flush()
  assert.equal(root["aria-controls"], menu.id)
  assert.equal(root["aria-expanded"], "true")
  assert.equal(root["aria-activedescendant"], menu.children[0].id)
  assert.equal(menu.children[0]["aria-selected"], "true")
  const event = { key: "ArrowDown", preventDefault() { this.prevented = true } }
  listeners.keydown(event)
  assert.equal(event.prevented, true)
  assert.equal(root["aria-activedescendant"], menu.children[1].id)
  assert.equal(menu.children[1]["aria-selected"], "true")
  assert.equal(menu.children[0]["aria-selected"], "false")
  listeners.keydown({ key: "ArrowUp", preventDefault() {} })
  assert.equal(root["aria-activedescendant"], menu.children[0].id)
  listeners.keydown({ key: "ArrowUp", preventDefault() {} })
  assert.equal(root["aria-activedescendant"], menu.children[1].id)
  const enter = { key: "Enter", preventDefault() { this.prevented = true } }
  listeners.keydown(enter)
  assert.equal(enter.prevented, true)
  assert.equal(selected.userId, 2)
  assert.equal(menu.classList.contains("hidden"), true)
  assert.equal(root["aria-expanded"], "false")
  assert.equal(root["aria-activedescendant"], undefined)
})

test("selecting the global suggestion inserts a literal @all mention", async () => {
  const { listeners, menu } = popupHarness(async () => ({
    ok: true, json: async () => [{ id: "all", handle: "all", name: "@all", avatar_url: null }]
  }))
  let selected
  nodes.text.splitText = () => [{ replace: (node) => { selected = node } }]
  listeners.update()
  await flush()
  assert.equal(menu.children[0].children[1].textContent, "@all")
  listeners.keydown({ key: "Enter", preventDefault() {} })
  assert.equal(selected.userId, "all")
  assert.equal(selected.createDOM().textContent, "@all")
  assert.equal(selected.exportDOM().element.textContent, "@all")
})

test("selecting @here keeps its literal text and selected ID through recovery", async () => {
  const { listeners, context, menu } = popupHarness(async () => ({
    ok: true, json: async () => [{ id: "here", handle: "here", name: "@here", avatar_url: null }]
  }))
  context.selection = caret("@here")
  let selected
  nodes.text.splitText = () => [{ replace: (node) => { selected = node } }]
  listeners.update()
  await flush()
  assert.equal(menu.children[0].children[1].textContent, "@here")
  listeners.keydown({ key: "Enter", preventDefault() {} })
  assert.equal(selected.userId, "here")
  assert.equal(selected.createDOM().textContent, "@here")
  assert.equal(selected.exportDOM().element.textContent, "@here")
  assert.equal(selected.exportDOM().element.dataset.commentMentionId, "here")

  const mention = MentionNode.importJSON(selected.exportJSON())
  const children = [{ getTextContent: () => "@here " }, mention]
  const root = { getChildren: () => children }
  const recovery = [{ handle: "here", id: "here", name: "@here", occurrence: 1 }]
  assert.deepEqual(Array.from(selectedMentions(root), ({ id, occurrence }) => [id, occurrence]), [["here", 1]])
  children[1] = {
    getTextContent: () => "@here",
    splitText() { return [this] },
    replace(node) { children[1] = node }
  }
  restoreMentions(root, recovery)
  assert.equal(children[1].createDOM().textContent, "@here")
  assert.deepEqual(Array.from(selectedMentions(root), ({ id, occurrence }) => [id, occurrence]), [["here", 1]])
})

test("Space selects the active suggestion", async () => {
  const { listeners, menu, root } = popupHarness(async () => ({
    ok: true, json: async () => [
      { id: 1, handle: "ali", name: "First" },
      { id: 2, handle: "ali", name: "Second" }
    ]
  }))
  let selected
  nodes.text.splitText = () => [{ replace: (node) => { selected = node } }]
  listeners.update()
  await flush()
  listeners.keydown({ key: "ArrowDown", preventDefault() {} })
  const space = { key: " ", preventDefault() { this.prevented = true } }
  listeners.keydown(space)
  assert.equal(space.prevented, true)
  assert.equal(selected.userId, 2)
  assert.equal(menu.classList.contains("hidden"), true)
  assert.equal(root["aria-expanded"], "false")
  assert.equal(root["aria-activedescendant"], undefined)
})

test("Tab and Shift+Tab leave focus navigation untouched while suggestions load or display", async () => {
  let resolve
  const { listeners, menu, root, caretRect, editorContent, submit } =
    popupHarness(() => new Promise((done) => { resolve = done }))
  function assertNavigationUntouched() {
    for (const target of [editorContent, submit]) {
      for (const shiftKey of [false, true]) {
        const event = {
          key: "Tab", shiftKey, target,
          preventDefault() { this.prevented = true },
          stopPropagation() { this.stopped = true }
        }
        listeners.keydown(event)
        assert.equal(event.prevented, undefined)
        assert.equal(event.stopped, undefined)
      }
    }
  }
  assertNavigationUntouched()
  listeners.update()
  assertNavigationUntouched()
  resolve({ ok: true, json: async () => [{ id: 1, handle: "ali", name: "First" }] })
  await flush()
  assert.equal(menu.classList.contains("hidden"), false)
  const active = root["aria-activedescendant"]
  assertNavigationUntouched()
  assert.equal(root["aria-activedescendant"], active)
  caretRect.top = -100
  caretRect.bottom = -80
  listeners.scroll()
  assert.equal(menu.classList.contains("hidden"), true)
  assertNavigationUntouched()
})

test("composition keydowns leave the visible suggestion menu untouched", async () => {
  const { listeners, menu, root } = popupHarness(async () => ({
    ok: true, json: async () => [
      { id: 1, handle: "ali", name: "First" },
      { id: 2, handle: "ali", name: "Second" }
    ]
  }))
  let selected = false
  nodes.text.splitText = () => [{ replace: () => { selected = true } }]
  listeners.update()
  await flush()
  for (const key of ["ArrowDown", "ArrowUp", "Enter", "Tab", " ", "Escape"]) {
    const event = { key, isComposing: true, preventDefault() { this.prevented = true } }
    listeners.keydown(event)
    assert.equal(event.prevented, undefined)
    assert.equal(root["aria-activedescendant"], menu.children[0].id)
    assert.equal(menu.classList.contains("hidden"), false)
    assert.equal(selected, false)
  }
  for (const key of ["ArrowDown", "ArrowUp", "Enter", "Tab", " "]) {
    const fallback = { key, keyCode: 229, preventDefault() { this.prevented = true } }
    listeners.keydown(fallback)
    assert.equal(fallback.prevented, undefined)
    assert.equal(selected, false)
  }
  listeners.keydown({ key: "ArrowDown", preventDefault() {} })
  assert.equal(root["aria-activedescendant"], menu.children[1].id)
})

test("scrolling offscreen conceals suggestions and re-entry reuses them without another fetch", async () => {
  let fetches = 0
  const { listeners, context, menu, caretRect } = popupHarness(async () => {
    fetches++
    return { ok: true, json: async () => [{ id: 1, handle: "alice", name: "Alice" }] }
  })
  listeners.update()
  await flush()
  assert.equal(menu.children.length, 1)
  assert.equal(fetches, 1)
  caretRect.top = -100
  caretRect.bottom = -80
  for (let i = 0; i < 5; i++) listeners.scroll()
  assert.equal(menu.classList.contains("hidden"), true)
  assert.equal(menu.children.length, 1)
  assert.equal(fetches, 1)
  caretRect.top = 40
  caretRect.bottom = 60
  listeners.scroll()
  assert.equal(menu.children.length, 1)
  assert.equal(menu.classList.contains("hidden"), false)
  assert.equal(menu.style.top, "64px")
  assert.equal(fetches, 1)
  caretRect.top = 160
  caretRect.bottom = 180
  listeners.scroll()
  assert.equal(menu.style.top, "56px")
  assert.equal(fetches, 1)
  caretRect.top = -100
  caretRect.bottom = -80
  listeners.resize()
  context.selection = caret("plain")
  caretRect.top = 40
  caretRect.bottom = 60
  listeners.scroll()
  assert.equal(fetches, 1)
  assert.equal(menu.classList.contains("hidden"), true)
})

test("unchanged empty mention results do not fetch again on editor updates", async () => {
  let fetches = 0
  const { listeners, menu } = popupHarness(async () => {
    fetches++
    return { ok: true, json: async () => [] }
  })
  listeners.update()
  await flush()
  for (let i = 0; i < 5; i++) listeners.update()
  await flush()
  listeners.scroll()
  assert.equal(menu.classList.contains("hidden"), true)
  listeners.resize()
  assert.equal(fetches, 1)
  assert.equal(menu.children.length, 0)
  assert.equal(menu.classList.contains("hidden"), true)
})

test("a tall mention menu fits within a short viewport", async () => {
  const { listeners, menu, caretRect } = popupHarness(undefined, { viewportHeight: 180, menuHeight: 256 })
  caretRect.top = 80
  caretRect.bottom = 100
  listeners.update()
  await flush()
  assert.equal(menu.classList.contains("hidden"), false)
  assert.equal(menu.style.maxHeight, "164px")
  assert.ok(parseInt(menu.style.top, 10) + menu.getBoundingClientRect().height <= 172)
})

test("Escape dismissal survives scrolling and unchanged updates, then a changed query reopens", async () => {
  let fetches = 0
  const { listeners, context, menu, caretRect } = popupHarness(async () => {
    fetches++
    return { ok: true, json: async () => [{ id: 1, handle: "alice", name: "Alice" }] }
  })
  listeners.update()
  await flush()
  listeners.keydown({ key: "Escape" })
  assert.equal(menu.classList.contains("hidden"), true)
  caretRect.top = -100
  caretRect.bottom = -80
  listeners.scroll()
  caretRect.top = 40
  caretRect.bottom = 60
  listeners.resize()
  listeners.update()
  await flush()
  assert.equal(fetches, 1)
  assert.equal(menu.classList.contains("hidden"), true)
  context.selection = caret("@alic")
  listeners.update()
  await flush()
  assert.equal(fetches, 2)
  assert.equal(menu.classList.contains("hidden"), false)
})

test("typing after Escape re-enables a changed mention query", async () => {
  let fetches = 0
  const { listeners, context, menu } = popupHarness(async () => {
    fetches++
    return { ok: true, json: async () => [{ id: 1, handle: "alice", name: "Alice" }] }
  })
  listeners.update()
  await flush()
  listeners.keydown({ key: "Escape" })
  listeners.update()
  assert.equal(menu.classList.contains("hidden"), true)
  listeners.keydown({ key: "x" })
  context.selection = caret("@alix")
  listeners.update()
  await flush()
  assert.equal(menu.classList.contains("hidden"), false)
  assert.equal(fetches, 2)
})

test("unrelated modified one-character keydown does not reopen an escaped query", async () => {
  let fetches = 0
  const { listeners, menu } = popupHarness(async () => {
    fetches++
    return { ok: true, json: async () => [{ id: 1, handle: "alice", name: "Alice" }] }
  })
  listeners.update()
  await flush()
  listeners.keydown({ key: "Escape" })
  listeners.keydown({ key: "a", ctrlKey: true })
  listeners.update()
  await flush()
  assert.equal(fetches, 1)
  assert.equal(menu.classList.contains("hidden"), true)
})

test("a stale failed response cannot hide newer mention results", async () => {
  let resolveFirst
  let fetches = 0
  const { listeners, context, menu } = popupHarness(() => {
    fetches++
    if (fetches === 1) return new Promise((resolve) => { resolveFirst = resolve })
    return Promise.resolve({ ok: true, json: async () => [{ id: 2, handle: "bob", name: "Bob" }] })
  })
  listeners.update()
  context.selection = caret("@bob")
  listeners.update()
  await flush()
  assert.equal(menu.children[0].children[1].textContent, "Bob")
  resolveFirst({ ok: false })
  await flush()
  assert.equal(menu.children[0].children[1].textContent, "Bob")
  assert.equal(menu.classList.contains("hidden"), false)
})

test("suggestions display only names alongside avatars or decorative fallback icons", async () => {
  const { listeners, menu } = popupHarness(async () => ({
    ok: true, json: async () => [
      { id: 1, handle: "alice", name: "Alice <One>", avatar_url: "/rails/active_storage/alice" },
      { id: 2, handle: "alice", name: "Other Alice", avatar_url: null }
    ]
  }))
  listeners.update()
  await flush()
  assert.equal(menu.children[0].children[0].tag, "img")
  assert.equal(menu.children[0].children[0].alt, "")
  assert.equal(menu.children[0].children[1].textContent, "Alice <One>")
  assert.equal(menu.children[0].textContent, "")
  assert.equal(menu.children[1].children[0].tag, "svg")
  assert.equal(menu.children[1].children[0]["aria-hidden"], "true")
  assert.equal(menu.children[1].children[1].textContent, "Other Alice")
})
