// The bob is painted once. Only the arm's transform changes during a swing.
function paintPendulumBob(canvas) {
  const ctx = canvas.getContext("2d");
  if (!ctx) return;
  const radius = canvas.width / 2 - 3;
  const rings = 6, sides = 11;
  const faces = [];
  function vertex(ring, side) {
    const lat = Math.PI * ring / rings;
    const lon = (side + (ring % 2) / 2) * 2 * Math.PI / sides + .3;
    const x = Math.sin(lat) * Math.cos(lon), y = -Math.cos(lat), z = Math.sin(lat) * Math.sin(lon);
    return {x, y: y * .96 - z * .28, z: y * .28 + z * .96};
  }
  for (let ring = 0; ring < rings; ring++) {
    for (let side = 0; side < sides; side++) {
      const a = vertex(ring, side), b = vertex(ring, side + 1);
      const c = vertex(ring + 1, side), d = vertex(ring + 1, side + 1);
      faces.push(...(ring % 2 ? [[a,b,d],[a,d,c]] : [[a,b,c],[b,d,c]]));
    }
  }
  const depth = face => face.reduce((sum, v) => sum + v.z, 0);
  faces.sort((left, right) => depth(left) - depth(right));
  ctx.translate(canvas.width / 2, canvas.height / 2);
  for (const face of faces) {
    const light = face.reduce((sum, v) => sum - v.x * .38 - v.y * .57 + v.z * .55, 0) / 3;
    ctx.fillStyle = "hsl(37 48% " + (38 + light * 39) + "%)";
    ctx.strokeStyle = "rgba(255,228,179,.27)";
    ctx.beginPath();
    for (const [i, v] of face.entries()) {
      if (i === 0) ctx.moveTo(v.x * radius, v.y * radius);
      else ctx.lineTo(v.x * radius, v.y * radius);
    }
    ctx.closePath(); ctx.fill(); ctx.stroke();
  }
  canvas.classList.add("painted");
}

const fieldSettings = {length: .64, paused: false};

function mountFieldLab(panel, record) {
  const input = panel.querySelector("#string-length");
  const arm = panel.querySelector(".swing-arm");
  const pause = panel.querySelector("[data-pause]");
  const capture = panel.querySelector("[data-record]");
  const lengthOutput = panel.querySelector("[data-string]");
  const periodOutput = panel.querySelector("[data-period]");
  const motion = matchMedia("(prefers-reduced-motion: no-preference)");
  const ease = "cubic-bezier(.37,0,.63,1)";
  const swing = arm.animate?.([
    {transform: "rotate(-10deg)", easing: ease},
    {transform: "rotate(10deg)", easing: ease},
    {transform: "rotate(-10deg)"}
  ], {duration: 1000, iterations: Infinity});
  swing?.pause();
  let inView = !window.IntersectionObserver;

  function updateReading() {
    fieldSettings.length = input.valueAsNumber;
    const period = 2 * Math.PI * Math.sqrt(fieldSettings.length / 9.81);
    lengthOutput.value = fieldSettings.length.toFixed(2) + " m";
    periodOutput.value = period.toFixed(2) + " s";
    input.setAttribute("aria-valuetext", fieldSettings.length.toFixed(2) + " metres");
    arm.style.height = (fieldSettings.length * 55) + "%";
    if (swing) swing.updatePlaybackRate(1 / period);
  }

  function updateMotion() {
    pause.hidden = !motion.matches || !swing;
    pause.textContent = fieldSettings.paused ? "Resume swing" : "Pause swing";
    if (motion.matches && !fieldSettings.paused && inView && !document.hidden) swing?.play();
    else swing?.pause();
  }

  paintPendulumBob(panel.querySelector(".brass-bob"));
  input.value = fieldSettings.length;
  input.disabled = false;
  capture.hidden = false;
  updateReading();
  updateMotion();
  input.addEventListener("input", updateReading);
  pause.addEventListener("click", () => { fieldSettings.paused = !fieldSettings.paused; updateMotion(); });
  capture.addEventListener("click", () => record(lengthOutput.value, periodOutput.value));
  const observer = window.IntersectionObserver && new IntersectionObserver(([entry]) => {
    inView = entry.isIntersecting;
    updateMotion();
  });
  observer?.observe(arm.parentElement);
  motion.addEventListener("change", updateMotion);
  document.addEventListener("visibilitychange", updateMotion);
  return () => {
    observer?.disconnect();
    motion.removeEventListener("change", updateMotion);
    document.removeEventListener("visibilitychange", updateMotion);
    swing?.cancel();
  };
}
