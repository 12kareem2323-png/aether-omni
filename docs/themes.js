// Palette values mirror NoteTheme.Design in apps/apple/Demo. The gallery reuses
// the artwork rendered by Aether's own SwiftUI theme painter.
(() => {
  const styles = [
    ["halo","Halo","Sky","soft",27,"round","plain","normal","relaxed","F8F8FF","1B2040","5244C4","007275","12142C","F4F2FF","B6A6FF","5BE0D5"],
    ["dusk","Copper Dusk","Sunlight","arch",23,"serif","plain","normal","relaxed","FFF3E7","402320","A33F15","763979","2C1922","FFE9DF","FF9C64","F6A5DF"],
    ["fjord","Northern Lights","Sky","facet",18,"sans","dots","generous","normal","EAF9F9","102F36","005F5F","55479F","09252F","D9FFFA","54EDD0","BAA3FF"],
    ["koi","Koi Pond","Ocean","pebble",29,"round","plain","normal","relaxed","FFF7EF","42232B","B12D31","00635C","18272A","FFF1E4","FF9485","63E6CD"],
    ["manuscript","Manuscript","Print","book",15,"serif","margin","compact","relaxed","FFF6DE","302419","814119","364D87","272019","F4E5C7","FFC478","9AB9FF"],
    ["blueprint","Blueprint","Studio","cut",12,"mono","grid","generous","compact","EAF4FF","0A2A51","07539F","854108","09264E","DEF3FF","5EE3FF","FFB051"],
    ["field","Field Journal","Botanical","book",17,"serif","dots","normal","normal","ECF4DF","21371A","325F23","914501","1B291B","E4F6D4","A1DD6B","FAC16B"],
    ["graphite","Graphite","Studio","facet",15,"sans","plain","normal","compact","F3F3F1","1A1D21","343D4B","96401F","1A1D20","EDF0F2","CDD4D9","FFAA73"],
    ["sakura","Sakura","Botanical","soft",28,"round","plain","normal","relaxed","FFF3F6","522639","A22A5A","1B695E","341A2B","FFE9F0","FF93BE","64DFC9"],
    ["marine","Marine Log","Ocean","book",19,"mono","ruled","generous","normal","EDF9F7","113C47","005972","99412A","0B293A","E1FBFF","6FDFFD","FFA690"],
    ["espresso","Espresso","Sunlight","book",21,"serif","margin","normal","compact","F9ECDC","372116","793E1C","53512B","261811","FEE6CD","F8AB76","C4D987"],
    ["nord","Nord","Sky","facet",20,"sans","plain","generous","normal","F0F4FB","233147","3A5682","00626D","242D40","E8F4FF","98C5F7","69E7E2"],
    ["arcade","Arcade","Play","cut",12,"mono","crosses","normal","normal","F6EFFF","351455","8026B6","006260","1E1033","F8EAFF","F399FF","56F0CF"],
    ["citrus","Citrus","Sunlight","soft",30,"round","dots","compact","relaxed","FFF8D9","353312","875100","3A621B","29250D","FFF5C2","FDD84D","ADF685"],
    ["mulberry","Mulberry","Print","arch",24,"serif","plain","compact","normal","F9EEF4","461933","892358","483989","31132E","FFE4F3","FF8BC5","C2A6FF"],
    ["desert","Desert Atlas","Sunlight","facet",19,"sans","crosses","generous","normal","FBF0D5","432B1B","934510","126065","322016","FCEACC","F8B062","60D5CE"],
    ["alpine","Alpine","Botanical","facet",17,"sans","plain","compact","relaxed","E9F6F1","11322C","0A6043","254DA0","0D2B25","DCFFF6","73E4AB","92C1FF"],
    ["letterpress","Letterpress","Print","book",11,"serif","ruled","generous","relaxed","FFFAF1","211D20","9A2626","244A70","252122","FFF5E3","FF9585","95C4F7"],
    ["terminal","Terminal","Play","cut",10,"mono","plain","generous","compact","ECFAEC","0D341D","13612D","36589E","0D1C14","D8F9DC","68FF8D","73CEFF"],
    ["lavender","Lavender","Play","pebble",27,"round","ruled","normal","relaxed","F6F2FF","302349","67459F","8A305B","251D3A","EFE9FF","BEA7FF","F3A5D5"],
    ["coral","Coral Reef","Ocean","pebble",26,"round","plain","generous","normal","FFF0E6","50231E","A43422","00665D","331F25","FFECE0","FF9D7A","71E9D7"],
    ["slate","Slate Studio","Studio","facet",16,"sans","dots","normal","compact","EEF3F6","162C37","325369","654E8E","192630","E9F5FF","A6DAED","C6ACFF"],
    ["brass","Brass Ledger","Play","arch",16,"mono","staff","normal","normal","FAF2D7","352D12","71500B","894332","282215","FFF1B9","F4C259","FFA58A"],
    ["glacier","Glacier","Ocean","facet",14,"sans","isometric","normal","relaxed","EAF9FF","14364C","11527C","3F4EAA","0D2235","E5F8FF","90E9FF","B2BEFF"],
    ["observatory","Observatory","Sky","arch",22,"serif","stars","normal","relaxed","F8F4FF","29233F","6636AD","915117","181329","F9EFFF","C3A7FF","F6C273"],
    ["herbarium","Herbarium","Botanical","book",20,"serif","margin","compact","relaxed","F5F5DE","22341B","415E28","903657","212818","F3F6D0","BADD72","F9A5C0"],
    ["drafting","Drafting Room","Studio","cut",13,"mono","isometric","generous","compact","EEF8F8","123446","0A5265","914518","102B31","D9F5F3","60DDDC","F9B276"],
    ["zine","Print Studio","Print","cut",12,"round","crosses","generous","relaxed","FFF0DA","291A20","AC2C1F","3237A1","281825","FFF0D4","FF8172","A9ADFF"]
  ].map(([id, name, group, shape, radius, face, ruling, width, leading, ...colors]) =>
    ({id, name, group, shape, radius, face, ruling, width, leading, light: colors.slice(0, 4), dark: colors.slice(4)}));
  const collections = [...new Set(styles.map(t => t.group))];
  const notebook = document.querySelector("#notebook");
  const groups = document.querySelector("#theme-sets");
  const choices = document.querySelector("#theme-covers");
  const notice = document.querySelector("#theme-notice");
  const cover = document.querySelector("#chosen-cover");
  const select = document.querySelector("#page-theme");
  const tone = document.querySelector("#theme-light");
  const localTone = document.querySelector("#change-paper");
  const reduce = deskMotion.reduce;
  const types = {
    sans: 'var(--sans)', round: 'ui-rounded, "Avenir Next", var(--sans)',
    serif: 'Georgia, "Times New Roman", serif', mono: 'ui-monospace, "SFMono-Regular", Menlo, monospace'
  };
  const key = "aether-paper-v1";
  let preference;
  try { preference = JSON.parse(localStorage.getItem(key)); } catch { /* private browsing */ }
  const suggestedStyle = name => name === "sticker" ? "zine" : "graphite";
  const saved = styles.find(t => t.id === preference?.id);
  let followStudio = !saved;
  const studio = document.documentElement.dataset.studio;
  let style = saved || styles.find(t => t.id === suggestedStyle(studio));
  let mode = (saved ? preference.mode === "light" : studio === "sticker") ? "light" : "dark";
  let activeGroup = style.group, gallery = mode;
  const image = (t, appearance) => "assets/themes/" + t.id + "-" + appearance + ".webp";
  const quick = {ink: ["halo", "dark"], sage: ["field", "light"], linen: ["manuscript", "light"]};

  function updatePicks() {
    for (const button of choices.children) {
      button.setAttribute("aria-pressed", String(button.dataset.style === style.id && gallery === mode));
    }
    for (const button of groups.children) {
      button.setAttribute("aria-pressed", String(button.textContent === activeGroup));
    }
    for (const chip of notebook.querySelectorAll("[data-theme]")) {
      const [id, light] = quick[chip.dataset.theme];
      chip.setAttribute("aria-pressed", String(style.id === id && mode === light));
    }
    notice.textContent = style.name + " · " + (mode === "dark" ? "Dark" : "Light") + " paper in the notebook";
  }

  function apply(next, appearance, moveGallery = false, auto = false) {
    const changed = next !== style || mode !== appearance;
    style = next;
    mode = appearance;
    if (!auto) {
      followStudio = false;
      try { localStorage.setItem(key, JSON.stringify({id:style.id, mode})); } catch { /* this tab only */ }
    }
    const [paper, ink, accent, detail] = style[mode].map(c => "#" + c);
    notebook.dataset.paper = mode === "dark" ? "ink" : style.id === "field" ? "sage" : "linen";
    notebook.dataset.ruling = style.ruling;
    notebook.dataset.shape = style.shape;
    notebook.dataset.face = style.face;
    notebook.dataset.leading = style.leading;
    notebook.dataset.width = style.width;
    notebook.style.colorScheme = mode;
    for (const [key, value] of Object.entries({
      paper, writing: ink, mark: accent, detail, "note-type": types[style.face],
      "paper-edge": "color-mix(in srgb, var(--writing) 13%, var(--paper))",
      stripes: "color-mix(in srgb, var(--detail) 13%, transparent)",
      quiet: "color-mix(in srgb, var(--writing) 72%, var(--paper))",
      hint: "color-mix(in srgb, var(--mark) 16%, var(--paper))",
      "board-paper": "var(--paper)", "board-grid": "var(--paper-edge)", pen: detail,
      corner: style.radius + "px"
    })) notebook.style.setProperty("--" + key, value);
    select.value = style.id;
    cover.querySelector("span").textContent = style.name;
    cover.querySelector("img").src = image(style, mode);
    localTone.querySelector("span").textContent = mode === "dark" ? "Use light paper" : "Use dark paper";
    if (moveGallery && (mode !== gallery || activeGroup !== style.group)) {
      activeGroup = style.group;
      gallery = mode;
      render();
    } else updatePicks();
    if (changed && !reduce.matches) {
      notebook.querySelector(".note-sheet").animate?.(
        [{opacity: .6, transform: "translateY(5px)"}, {opacity: 1, transform: "translateY(0)"}],
        {duration: 240, easing: "cubic-bezier(.2,.8,.25,1)"});
    }
    for (const field of document.querySelectorAll("#note-blocks textarea")) fitEditor(field);
  }

  function render() {
    const visible = styles.filter(t => t.group === activeGroup);
    tone.querySelector("span").textContent = gallery === "dark" ? "See light themes" : "See dark themes";
    const fragment = document.createDocumentFragment();
    for (const t of visible) {
      const b = document.createElement("button");
      b.type = "button";
      b.dataset.style = t.id;
      b.setAttribute("aria-description", "Apply this " + gallery + " theme");
      const [paper, ink, accent] = t[gallery];
      b.style.setProperty("--sheet", "#" + paper);
      b.style.setProperty("--text", "#" + ink);
      b.style.setProperty("--tint", "#" + accent);
      b.style.setProperty("--corner", t.radius + "px");
      b.style.setProperty("--face", types[t.face]);
      const img = document.createElement("img");
      img.width = 345;
      img.height = 207;
      img.src = image(t, gallery);
      img.alt = "";
      img.loading = "lazy";
      const label = document.createElement("strong");
      label.textContent = t.name;
      const caption = document.createElement("span");
      caption.textContent = t.face.charAt(0).toUpperCase() + t.face.slice(1) + " · " + t.ruling;
      b.append(img, label, caption);
      b.addEventListener("click", () => apply(t, gallery));
      fragment.append(b);
    }
    choices.replaceChildren(fragment);
    if (!reduce.matches) [...choices.children].forEach((card, index) => {
      card.animate?.([{opacity: 0, transform: "translateY(14px)"}, {opacity: 1, transform: "translateY(0)"}],
        {duration: 340, delay: 52 * index, fill: "backwards", easing: "cubic-bezier(.22,.84,.21,1)"});
    });
    updatePicks();
  }

  for (const name of collections) {
    const button = document.createElement("button");
    button.type = "button";
    button.textContent = name;
    button.addEventListener("click", () => {
      if (name === activeGroup) return;
      activeGroup = name;
      render();
    });
    groups.append(button);
    const section = document.createElement("optgroup");
    section.label = name;
    for (const t of styles.filter(t => t.group === name)) section.append(new Option(t.name, t.id));
    select.append(section);
  }
  select.addEventListener("change", () => apply(styles.find(t => t.id === select.value), mode, true));
  tone.addEventListener("click", () => {
    gallery = gallery === "dark" ? "light" : "dark";
    render();
  });
  localTone.addEventListener("click", () => apply(style, mode === "dark" ? "light" : "dark", true));
  notebook.addEventListener("click", e => {
    const chip = e.target.closest("[data-theme]");
    if (!chip) return;
    const [id, appearance] = quick[chip.dataset.theme];
    apply(styles.find(t => t.id === id), appearance, true);
  });
  render();
  apply(style, mode, false, true);
  document.addEventListener("aetherstudio", event => {
    if (!followStudio) return;
    apply(styles.find(s => s.id === suggestedStyle(event.detail)),
      event.detail === "sticker" ? "light" : "dark", true, true);
  });
})();
