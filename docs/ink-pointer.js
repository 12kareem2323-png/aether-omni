// Both sketch surfaces use SVG coordinates so ink stays aligned on resize.
function trackInkPointer(surface, handlers) {
  let pointer = null;

  function point(event) {
    const cursor = surface.createSVGPoint();
    cursor.x = event.clientX;
    cursor.y = event.clientY;
    const {x, y} = cursor.matrixTransform(surface.getScreenCTM().inverse());
    const box = surface.viewBox.baseVal;
    return {x: Math.max(0, Math.min(box.width, x)), y: Math.max(0, Math.min(box.height, y))};
  }

  surface.addEventListener("pointerdown", event => {
    if (!event.isPrimary || event.button !== 0 || pointer !== null) return;
    event.preventDefault();
    pointer = event.pointerId;
    surface.setPointerCapture(pointer);
    handlers.start(point(event), event);
  });
  surface.addEventListener("pointermove", event => {
    if (pointer !== event.pointerId) return;
    if (handlers.useCoalesced) {
      for (const sample of event.getCoalescedEvents?.() ?? []) handlers.move(point(sample));
    }
    handlers.move(point(event));
  });
  surface.addEventListener("pointerup", event => {
    if (pointer !== event.pointerId) return;
    pointer = null;
    handlers.move(point(event));
    handlers.end(event);
  });
  for (const name of ["pointercancel", "lostpointercapture"]) {
    surface.addEventListener(name, event => {
      if (pointer !== event.pointerId) return;
      pointer = null;
      handlers.cancel();
    });
  }
}
