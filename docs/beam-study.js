// One load, two reactions. Keep distance in 0.1 m steps so the example,
// the annotated whiteboard, and the exported answer agree exactly.
const beamStudy = (() => {
  const result = tick => {
    if (!Number.isInteger(tick) || tick < 2 || tick > 18) throw new RangeError("Outside this beam");
    const right = 6 * tick;
    return {key: "balance-" + tick, tick, distance: (tick / 10).toFixed(1),
      left: 120 - right, right, moment: 2 * right};
  };

  function note(value) {
    const {left, right, moment, distance, key} = value;
    return [
      "A 120 N point load acts " + distance + " m from the left support on a simply supported 2 m beam. Ignore the beam’s own weight.",
      {type:"whiteboard", diagram:key, pen:"blue", width:3, strokes:[]},
      "## Reactions\n" +
      "Taking moments about the left support\n120 N × " + distance + " m = " + moment + " N·m\n" +
      "Right reaction = " + moment + " N·m ÷ 2 m = " + right + " N upwards\n" +
      "Left reaction = 120 N − " + right + " N = " + left + " N upwards\n\n" +
      "## Check my reasoning\n- [ ] Label both reactions on the diagram\n" +
      "- [ ] Explain what changes if the load moves towards the left support\n\n"
    ];
  }

  // A guide is a set of editable geometry in the Mac export and a removable
  // underlay in the browser. It survives reopening without loading this demo.
  function guide(value) {
    const {left, right, distance, tick} = value;
    const x = 100 + 20 * tick;
    return {
      name: "Beam · " + distance + " m",
      description: "120 N down at " + distance + " m from the left on a 2 m beam. " +
        left + " N up on the left and " + right + " N up on the right.",
      draw({shape,label}) {
        shape("rectangle", 80, 115, 520, 137);
        shape("arrow", x, 46, x, 106, "coral");
        label("120 N", x, 32);
        label(distance + " m from left", x < 300 ? 399 : 201, 81);
        for (const [position, reaction] of [[100, left], [500, right]]) {
          shape("triangle", position - 23, 141, position + 23, 170, "blue", 3);
          shape("line", position - 30, 188, position + 30, 188, "blue", 3);
          if (position === 100) shape("line", 77, 176, 123, 176, "blue", 3);
          else for (const dx of [-13, 0, 13]) {
            shape("ellipse", position + dx - 5, 175, position + dx + 5, 185, "blue", 2);
          }
          shape("arrow", position, 210 + .27 * reaction, position, 195, "green", 3);
          label(reaction + " N", position, 264);
        }
        label("2 m span", 300, 222);
      }
    };
  }

  function register(registry) {
    for (let tick = 2; tick <= 18; tick++) {
      const value = result(tick);
      registry.set(value.key, guide(value));
    }
  }
  return Object.freeze({result, note, register});
})();
