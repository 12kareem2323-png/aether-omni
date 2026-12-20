// Choose the stylesheet and its image before the first paint. No external request.
(() => {
  const root = document.documentElement;
  try {
    if (localStorage.getItem("aether-motion") === "quiet") root.setAttribute("data-quiet","");
    if (localStorage.getItem("aether-studio-v1") === "sticker") root.dataset.studio = "sticker";
  } catch { /* A private window can still switch for this visit. */ }
  const link = document.createElement("link");
  link.rel = "preload";
  link.as = "image";
  link.fetchPriority = "high";
  link.href = "assets/studio/" + (root.dataset.studio === "sticker" ? "ribbon" : "blue-hour") + ".webp";
  document.head.append(link);
})();
