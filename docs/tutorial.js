// Chapter controls are an enhancement. With scripts off the video retains
// native controls, a direct download and the full text walkthrough.
(() => {
  const section = document.querySelector("#tutorial")
  if (!section) return
  const player = section.querySelector("video")
  const play = section.querySelector(".film-play")
  const chapters = section.querySelector(".film-chapters")
  const feedback = section.querySelector(".film-status")
  const buttons = Array.from(chapters.querySelectorAll("[data-at]"))
  const trolley = section.querySelector(".practice-sketch")
  if (trolley && "IntersectionObserver" in window) {
    const arrival = new IntersectionObserver(([entry]) => {
      if (!entry.isIntersecting) return
      trolley.classList.add("is-visible")
      arrival.disconnect()
    }, {threshold: 0.5})
    arrival.observe(trolley)
  }
  // A local copy can live inside a private folder. Generate every shared link
  // from the published address, never the current file path or query string.
  const publicSite = document.querySelector('link[rel="canonical"]')?.href
  function enableCopy(button, status, input, anchor, currentChapter) {
    if (!button || !status || !input || !publicSite?.startsWith("https://")) return
    let dismissNotice
    let attempt = 0
    button.addEventListener("click", async () => {
      const id = ++attempt
      clearTimeout(dismissNotice)
      input.hidden = true
      const target = new URL(publicSite)
      target.search = ""
      target.hash = anchor
      const step = currentChapter?.()
      if (step) target.searchParams.set("step", step)
      try {
        await navigator.clipboard.writeText(target.href)
        if (id !== attempt) return
        status.textContent = anchor === "practice" ? "Exercise link copied. Your answer stays here." :
          step ? "Chapter link copied." : "Tutorial link copied."
        dismissNotice = setTimeout(() => { status.textContent = "" }, 3000)
      } catch {
        if (id !== attempt) return
        status.textContent = "Select and copy this link."
        input.value = target.href
        input.hidden = false
        input.focus({preventScroll: true})
        input.select()
      }
    })
    button.hidden = false
  }
  enableCopy(section.querySelector(".practice-link"), section.querySelector(".practice-link-status"),
    section.querySelector(".practice-url"), "practice")
  if (!player.canPlayType("video/mp4")) return
  const times = buttons.map(button => Number(button.dataset.at))
  let pendingTime = null
  let lastStep = -1
  const frame = player.closest(".film-screen")
  const share = section.querySelector(".film-share")
  const shareMessage = section.querySelector(".film-share-status")
  const linkBox = section.querySelector(".film-url")
  const linked = new URLSearchParams(location.search).get("step")
  const entry = location.hash === "#tutorial" ? buttons.findIndex(b => b.dataset.step === linked) : -1
  const compact = matchMedia("(max-width: 655px) and (orientation: portrait)")
  const widePoster = player.getAttribute("poster")
  const wideFilm = player.querySelector("source").getAttribute("src")
  let started = false

  // The two edits have identical chapters, audio and caption times. Keep the
  // chosen edit through rotation, pausing, seeking and replaying.
  function fitPlayer() {
    if (started) return
    if (frame.classList.contains("is-tall") === compact.matches) return
    frame.classList.toggle("is-tall", compact.matches)
    player.poster = compact.matches ? player.dataset.phonePoster : widePoster
    player.src = compact.matches ? player.dataset.phoneFilm : wideFilm
  }
  fitPlayer()
  compact.addEventListener("change", fitPlayer)

  function showStep(step) {
    if (lastStep === step) return
    lastStep = step
    buttons.forEach((button, i) => {
      if (step === i) button.setAttribute("aria-current", "step")
      else button.removeAttribute("aria-current")
    })
    share.textContent = step === -1 ? "Copy tutorial link" : "Copy link to " + buttons[step].querySelector("span").textContent
  }

  enableCopy(share, shareMessage, linkBox, "tutorial", () => buttons[lastStep]?.dataset.step)

  function markChapter() {
    if (!started) return
    if (player.ended) return showStep(-1)
    let step = -1
    for (let i = 0; i < times.length; i++) {
      if (times[i] <= player.currentTime + 0.02) step = i
    }
    showStep(step)
  }

  function applySeek() {
    if (pendingTime === null || player.readyState < 1) return
    player.currentTime = pendingTime
    pendingTime = null
    markChapter()
  }

  function notice(message) {
    feedback.textContent = message
    feedback.hidden = !message
  }

  function start(seconds) {
    started = true
    play.hidden = true
    player.controls = true
    pendingTime = seconds
    if (player.error) player.load()
    notice("")
    applySeek()
    // Start in the same gesture on iPhone. Seeking before metadata arrives
    // may be ignored, so a cold player also seeks from loadedmetadata.
    const result = player.play()
    if (result) result.catch(error => {
      if (error.name !== "AbortError" && !player.error) {
        notice("Press play in the video controls to start the walkthrough.")
      }
    })
    player.focus({ preventScroll: true })
    const bounds = player.getBoundingClientRect()
    if (bounds.top < 64 || bounds.bottom > innerHeight) {
      player.scrollIntoView({ block: "center", behavior: "instant" })
    }
  }

  player.addEventListener("loadedmetadata", applySeek)
  player.addEventListener("playing", () => notice(""))
  player.addEventListener("play", () => {
    started = true
    play.hidden = true
    player.controls = true
  })
  player.addEventListener("error", () => {
    notice("Playback failed. Download the MP4 or read the walkthrough below.")
  })
  for (const event of ["timeupdate", "seeked", "ended"]) player.addEventListener(event, markChapter)
  buttons.forEach((button, i) => button.addEventListener("click", () => start(times[i])))
  const sketch = section.querySelector("#watch-sketch")
  const sketchIndex = buttons.findIndex(button => button.dataset.step === "whiteboard")
  if (sketch && sketchIndex >= 0) {
    sketch.hidden = false
    sketch.addEventListener("click", () => start(times[sketchIndex]))
  }
  if (entry !== -1) {
    showStep(entry)
    const clock = buttons[entry].querySelector("span").textContent
    play.querySelector("span").textContent = "Play from " + clock
    play.setAttribute("aria-label", "Play from " + clock + " · " + buttons[entry].lastChild.textContent)
  }
  play.addEventListener("click", () => start(entry === -1 ? 0 : times[entry]))
  play.hidden = false
  chapters.hidden = false
  player.controls = false
})()
