// Include phoenix_html to handle method=PUT/DELETE in forms and buttons.
import "phoenix_html"
import {Socket} from "phoenix"
import {LiveSocket} from "phoenix_live_view"
import {hooks as colocatedHooks} from "phoenix-colocated/mallorca_server"
import topbar from "../vendor/topbar"

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")

// Match operator names in src/main.odin.
const OP_NAMES = {
  A: "add", B: "subtract", C: "clock", D: "delay",
  E: "move east", F: "if", G: "generator", H: "halt",
  I: "increment", J: "jump", K: "konkat", L: "lesser",
  M: "multiply", N: "move north", O: "offset (read)", P: "push",
  Q: "query", R: "random", S: "move south", T: "track",
  U: "euclid", V: "variable", W: "move west", X: "teleport",
  Y: "yump", Z: "lerp",
  "*": "bang", "#": "comment", ":": "midi (note)", "%": "midi (mono)",
  "!": "midi cc", "?": "pitch bend", ";": "udp", "=": "osc",
}

function operatorName(ch) {
  if (!ch) return ""
  const lower = ch.length === 1 && ch >= "a" && ch <= "z"
  const name = OP_NAMES[lower ? ch.toUpperCase() : ch] || ""
  if (!name || !lower) return name
  return name === "offset (read)" ? "offset (read, bang)" : `${name} (bang)`
}

const Hooks = {
  Paste: {
    mounted() {
      this.handler = (e) => {
        const text = (e.clipboardData || window.clipboardData).getData("text")
        if (text) {
          e.preventDefault()
          this.pushEvent("paste", {text})
        }
      }
      window.addEventListener("paste", this.handler)
    },
    destroyed() {
      window.removeEventListener("paste", this.handler)
    },
  },

  // Delegate hover events to the container so listeners survive grid
  // updates. The keyboard cursor supplies the fallback hint.
  OpReadout: {
    mounted() {
      this.out = document.getElementById("op-readout")
      this.showCursor = () => {
        const cursor = this.el.querySelector("[data-edit-cursor]")
        if (this.out) this.out.textContent = operatorName(cursor?.dataset.glyph)
      }
      this.showActive = () => {
        const hovered = this.el.querySelector("[data-glyph]:hover")
        if (hovered && this.out) {
          this.out.textContent = operatorName(hovered.dataset.glyph)
        } else {
          this.showCursor()
        }
      }
      this.over = (e) => {
        const cell = e.target.closest("[data-glyph]")
        if (!cell || !this.el.contains(cell)) return
        if (this.out) this.out.textContent = operatorName(cell.dataset.glyph)
      }
      this.out_ = (e) => {
        const nextCell = e.relatedTarget?.closest?.("[data-glyph]")
        if (!nextCell || !this.el.contains(nextCell)) this.showCursor()
      }
      this.el.addEventListener("mouseover", this.over)
      this.el.addEventListener("mouseout", this.out_)
      this.showActive()
    },
    updated() {
      this.showActive()
    },
    destroyed() {
      this.el.removeEventListener("mouseover", this.over)
      this.el.removeEventListener("mouseout", this.out_)
      if (this.out) this.out.textContent = ""
    },
  },
}

const liveSocket = new LiveSocket("/live", Socket, {
  longPollFallbackMs: 2500,
  params: {_csrf_token: csrfToken},
  hooks: {...colocatedHooks, ...Hooks},
  // Surface modifier keys so Cmd/Ctrl chords (paste, copy) don't type a glyph.
  metadata: {
    keydown: (e) => ({metaKey: e.metaKey, ctrlKey: e.ctrlKey}),
  },
})

// Show progress bar on live navigation and form submits
topbar.config({barColors: {0: "#29d"}, shadowColor: "rgba(0, 0, 0, .3)"})
window.addEventListener("phx:page-loading-start", _info => topbar.show(300))
window.addEventListener("phx:page-loading-stop", _info => topbar.hide())

liveSocket.connect()

// expose liveSocket on window for web console debug logs and latency simulation:
// >> liveSocket.enableDebug()
// >> liveSocket.enableLatencySim(1000)  // enabled for duration of browser session
// >> liveSocket.disableLatencySim()
window.liveSocket = liveSocket

// Development shortcuts for logs and source navigation.
if (process.env.NODE_ENV === "development") {
  window.addEventListener("phx:live_reload:attached", ({detail: reloader}) => {
    // Enable server log streaming to client.
    // Disable with reloader.disableServerLogs()
    reloader.enableServerLogs()

    // Open configured PLUG_EDITOR at file:line of the clicked element's HEEx component
    //
    //   * click with "c" key pressed to open at caller location
    //   * click with "d" key pressed to open at function component definition location
    let keyDown
    window.addEventListener("keydown", e => keyDown = e.key)
    window.addEventListener("keyup", _e => keyDown = null)
    window.addEventListener("click", e => {
      if(keyDown === "c"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtCaller(e.target)
      } else if(keyDown === "d"){
        e.preventDefault()
        e.stopImmediatePropagation()
        reloader.openEditorAtDef(e.target)
      }
    }, true)

    window.liveReloader = reloader
  })
}
