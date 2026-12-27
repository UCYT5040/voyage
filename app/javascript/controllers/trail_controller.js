import { Controller } from "@hotwired/stimulus"

const HERE = "map-trail__node--here"
const FRESH = "map-trail__node--fresh"

// Where a label can go around its stop, in order of preference. "above-left" is above, reaching out to the left.
const CORNERS = ["above-right", "above-left", "below-right", "below-left"]
const TAG_SIDES = ["above", "below", "right", "left", ...CORNERS]
const CROWD_SIDES = ["right", "above", "below", "left", ...CORNERS]
const LABEL_GAP = 8

const rectAt = (x, y, { w, h }) => ({ left: x - w / 2, right: x + w / 2, top: y - h / 2, bottom: y + h / 2 })

// From the middle of the stop to the middle of the label.
const offsetFor = (side, stop, label) => {
  const beside = (stop.w + label.w) / 2 + LABEL_GAP
  if (side === "left") return [-beside, 0]
  if (side === "right") return [beside, 0]
  const [row, reach] = side.split("-")
  const slide = Math.max(0, label.w - stop.w) / 2
  const dy = (stop.h + label.h) / 2 + LABEL_GAP
  return [reach === "left" ? -slide : reach === "right" ? slide : 0, row === "above" ? -dy : dy]
}

const overlap = (a, b) =>
  Math.max(0, Math.min(a.right, b.right) - Math.max(a.left, b.left)) *
  Math.max(0, Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top))

// The stops on a region's campaign trail. Clicking one asks the region panel to show that step.
export default class extends Controller {
  static targets = ["node", "path", "arrow", "tag"]
  static values = { enrollment: String, done: Array, here: String }

  connect() {
    this.home = this.nodeTargets.find((n) => n.classList.contains(HERE)) || null
    this.resizeObserver = new ResizeObserver(() => {
      this.sizes = null
      this.arrange()
    })
    this.resizeObserver.observe(this.element)
    this.restore()
    this.compare()
    this.seen()
  }

  get storageKey() {
    return `trail-seen:${this.enrollmentValue}`
  }

  // Steps finished since this browser last showed the region pulse, and the island view walks the voyager
  // from where it stood then. Nothing is shown on the first visit, or when storage is unavailable.
  compare() {
    if (!this.enrollmentValue) return
    let last = null
    try { last = JSON.parse(localStorage.getItem(this.storageKey)) } catch {}
    if (!last || !Array.isArray(last.done)) return
    const fresh = this.doneValue.filter((id) => !last.done.includes(id))
    if (!fresh.length) return
    this.nodeTargets.forEach((n) => n.classList.toggle(FRESH, fresh.includes(n.dataset.trailIndex)))
    if (last.here && last.here !== this.hereValue) this.element.dataset.walkFrom = last.here
  }

  // Records the progress as seen once its region is open.
  seen() {
    if (!this.enrollmentValue) return
    const overview = this.element.closest("[data-explore-depth]")
    if (overview?.dataset.exploreDepth !== "region" || overview.dataset.exploreRegion !== this.region) return
    try { localStorage.setItem(this.storageKey, JSON.stringify({ done: this.doneValue, here: this.hereValue })) } catch {}
  }

  restore() {
    this.reposition()
  }

  disconnect() {
    this.resizeObserver.disconnect()
  }

  select(event) {
    const node = event.currentTarget
    this.nodeTargets.forEach((n) => n.setAttribute("aria-pressed", String(n === node)))
    this.dispatch("select", { detail: { region: this.region, index: node.dataset.trailIndex } })
  }

  showPath({ detail: { region, path } }) {
    if (region !== this.region) return
    const parts = [...this.nodeTargets, ...this.pathTargets, ...this.tagTargets]
    parts.forEach((part) => {
      if (part.dataset.pathId) part.toggleAttribute("hidden", part.dataset.pathId !== path)
    })
    this.arrange()
  }

  clear() {
    this.nodeTargets.forEach((n) => n.setAttribute("aria-pressed", "false"))
  }

  get region() {
    return this.element.closest("[data-region]")?.dataset.region
  }

  // map_zoom_controller keeps the trail over the box the server laid it out in, so the stops are
  // percentages of that box, not of the view box the map currently shows.
  reposition() {
    const viewBox = this.element.closest("[data-view-box]")?.dataset.viewBox.split(" ").map(Number)
    if (viewBox?.length !== 4 || viewBox.some(isNaN)) return
    const [vx, vy, vw, vh] = viewBox
    this.place((x, y) => [((x - vx) / vw) * 100, ((y - vy) / vh) * 100])
  }

  // The 3D island view sends a projection from map units to client pixels on every frame it draws,
  // and null when it closes.
  follow({ detail: { project, here } }) {
    if (!project) {
      this.markHere(this.home)
      return this.restore()
    }
    if (this.element.closest("[hidden]")) return
    const box = this.element.getBoundingClientRect()
    if (!box.width || !box.height) return
    this.place((x, y) => {
      const p = project(x, y)
      return [((p.x - box.left) / box.width) * 100, ((p.y - box.top) / box.height) * 100]
    }, box)
    if (here !== undefined) this.markHere(this.nodeTargets.find((n) => n.dataset.trailIndex === here) || null)
  }

  markHere(node) {
    this.nodeTargets.forEach((n) => {
      if (n.classList.contains(HERE) === (n === node)) return
      n.classList.toggle(HERE, n === node)
      this.sizes?.delete(n)
    })
  }

  place(percent, box) {
    const points = {}
    this.nodeTargets.forEach((node) => {
      const [x, y] = percent(Number(node.dataset.mapX), Number(node.dataset.mapY))
      node.style.left = `${x}%`
      node.style.top = `${y}%`
      points[node.dataset.trailIndex] = [x, y]
    })
    this.tagTargets.forEach((tag) => {
      const [x, y] = percent(Number(tag.dataset.mapX), Number(tag.dataset.mapY))
      tag.style.left = `${x}%`
      tag.style.top = `${y}%`
    })
    this.pathTargets.forEach((line) => {
      const from = points[line.dataset.from]
      const to = points[line.dataset.to]
      if (!from || !to) return
      line.setAttribute("x1", from[0])
      line.setAttribute("y1", from[1])
      line.setAttribute("x2", to[0])
      line.setAttribute("y2", to[1])
    })
    this.points = points
    this.arrange(box)
  }

  // Percent coordinates stretch with the trail box, so the arrow angle is worked out in pixels.
  placeArrows({ width: w, height: h } = { width: this.element.offsetWidth, height: this.element.offsetHeight }) {
    if (!this.points) return
    const shown = this.shownPath
    this.arrowTargets.forEach((arrow) => {
      const from = this.points[arrow.dataset.from]
      const to = this.points[arrow.dataset.to]
      if (!from || !to) return
      const dx = ((to[0] - from[0]) / 100) * w
      const dy = ((to[1] - from[1]) / 100) * h
      arrow.style.left = `${(from[0] + to[0]) / 2}%`
      arrow.style.top = `${(from[1] + to[1]) / 2}%`
      arrow.style.rotate = `${Math.atan2(dy, dx)}rad`
      const offPath = arrow.dataset.pathId && arrow.dataset.pathId !== shown
      arrow.hidden = offPath || Math.hypot(dx, dy) < 64
    })
  }

  arrange(box = this.element.getBoundingClientRect()) {
    this.placeArrows(box)
    this.placeLabels(box)
  }

  // Puts each path tag and row of avatars on the side of its stop where the least of it is off the stage or
  // over the region panel, another stop or another label. The current side is favoured, so labels don't jump
  // around while the island turns.
  placeLabels({ left, top, width: w, height: h }) {
    if (!this.points || !w || !h) return
    const within = (element) => {
      const rect = element.getBoundingClientRect()
      return { left: rect.left - left, right: rect.right - left, top: rect.top - top, bottom: rect.bottom - top }
    }
    const stage = within(this.element.closest(".overview__stage") || this.element)
    const panel = document.querySelector(`.map-panel[data-region="${this.region}"]:not([hidden])`)
    const stops = this.nodeTargets.filter((node) => !node.hidden).map((node) => {
      const [x, y] = this.points[node.dataset.trailIndex]
      const crowd = node.querySelector(".map-trail__crowd")
      const count = node.querySelector(".map-trail__count")
      return { node, crowd, count, x: (x / 100) * w, y: (y / 100) * h, size: this.sizeOf(node) }
    })
    const taken = stops.map(({ x, y, size }) => rectAt(x, y, size))
    if (panel) taken.push(within(panel))
    stops.forEach(({ count, x, y, size }) => {
      if (!count) return
      const countSize = this.sizeOf(count)
      taken.push(rectAt(x, y + offsetFor("below", size, countSize)[1], countSize))
    })

    const settle = (label, sides, { x, y, size }) => {
      const labelSize = this.sizeOf(label)
      const options = sides.map((side) => {
        const [dx, dy] = offsetFor(side, size, labelSize)
        const rect = rectAt(x + dx, y + dy, labelSize)
        const offStage = labelSize.w * labelSize.h - overlap(rect, stage)
        const covered = taken.reduce((sum, other) => sum + overlap(rect, other), offStage)
        return { side, rect, dx, dy, cost: side === label.dataset.side ? covered * 0.7 - 1 : covered }
      })
      const best = options.reduce((a, b) => (b.cost < a.cost ? b : a))
      label.dataset.side = best.side
      label.style.translate = `calc(-50% + ${best.dx}px) calc(-50% + ${best.dy}px)`
      taken.push(best.rect)
    }

    this.tagTargets.filter((tag) => !tag.hidden).forEach((tag) => {
      const stop = stops.find(({ node }) => node.dataset.mapX === tag.dataset.mapX && node.dataset.mapY === tag.dataset.mapY)
      if (stop) settle(tag, TAG_SIDES, stop)
    })
    stops.filter((stop) => stop.crowd).forEach((stop) => settle(stop.crowd, CROWD_SIDES, stop))
  }

  // Reading a size forces a layout, and the island view places the trail on every frame.
  sizeOf(element) {
    this.sizes ||= new Map()
    let size = this.sizes.get(element)
    if (!size) {
      size = { w: element.offsetWidth, h: element.offsetHeight }
      if (size.w) this.sizes.set(element, size)
    }
    return size
  }

  get shownPath() {
    return this.nodeTargets.find((node) => node.dataset.pathId && !node.hidden)?.dataset.pathId
  }
}
