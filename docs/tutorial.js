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
  if (!player.canPlayType("video/mp4")) return
  const times = buttons.map(button => Number(button.dataset.at))
  let pendingTime = null
  let lastStep = -1

  function markChapter() {
    if (player.ended) {
      buttons.forEach(button => button.removeAttribute("aria-current"))
      lastStep = -1
      return
    }
    let step = -1
    for (let i = 0; i < times.length; i++) {
      if (times[i] <= player.currentTime + 0.02) step = i
    }
    if (lastStep === step) return
    lastStep = step
    buttons.forEach((button, i) => {
      if (step === i) button.setAttribute("aria-current", "step")
      else button.removeAttribute("aria-current")
    })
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
    play.hidden = true
    player.controls = true
  })
  player.addEventListener("error", () => {
    notice("Playback failed. Download the MP4 or read the walkthrough below.")
  })
  for (const event of ["timeupdate", "seeked", "ended"]) player.addEventListener(event, markChapter)
  buttons.forEach((button, i) => button.addEventListener("click", () => start(times[i])))
  play.addEventListener("click", () => start(0))
  play.hidden = false
  chapters.hidden = false
  player.controls = false
})()
