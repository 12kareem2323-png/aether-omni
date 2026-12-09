// Browser-owned notes use ordered text strings and arrays of SVG polyline points.
// Each write is a separate IndexedDB transaction, independent of the sample pages.
function openNoteLibrary() {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open("aether-omni-demo-notes", 1);
    request.onupgradeneeded = () => request.result.createObjectStore("notes", {keyPath: "id"});
    request.onerror = () => reject(request.error);
    request.onblocked = () => reject(new Error("Notebook storage is busy"));
    request.onsuccess = () => {
      const db = request.result;
      db.onversionchange = () => db.close();
      resolve(db);
    };
  });
}

function readPersonalNotes(db) {
  return new Promise((resolve, reject) => {
    const request = db.transaction("notes").objectStore("notes").getAll();
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}

function writePersonalNote(db, note, baseRevision, remove = false) {
  return new Promise((resolve, reject) => {
    const tx = db.transaction("notes", "readwrite");
    const store = tx.objectStore("notes");
    const lookup = store.get(note.id);
    let preserved;
    lookup.onsuccess = () => {
      const previous = lookup.result;
      if (previous && previous.revision !== baseRevision) {
        // Two tabs edited the same revision. Keep the displaced version as a
        // separate, accessible note in this same atomic transaction.
        preserved = {...previous, id: "note-" + crypto.randomUUID(),
          title: (previous.title || "Untitled note") + " (another tab)"};
        store.add(preserved);
      }
      if (remove) store.delete(note.id);
      else store.put(note);
    };
    tx.oncomplete = () => resolve(preserved);
    tx.onabort = () => reject(tx.error || new Error("Notebook write interrupted"));
  });
}

function safeNoteFilename(title) {
  const stem = title.replace(/[\x00-\x1f<>:"/\\|?*]/g, "-").replace(/[. ]+$/g, "").trim();
  if (!stem) return "Untitled note";
  return /^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|$)/i.test(stem) ? "_" + stem : stem;
}
