import Konva from "konva/lib/Core";
import {Line} from "konva/lib/shapes/Line";
import {Circle} from "konva/lib/shapes/Circle";

export function mount(root, onMove) {
  const stage = new Konva.Stage({container:root, width:300, height:96});
  const layer = new Konva.Layer();
  stage.add(layer);
  const rail = new Line({points:[20,67,280,67], stroke:"#ededf3", strokeWidth:4, listening:false});
  const dot = new Circle({x:150, y:45, radius:16, fill:"#bad4ff", draggable:true,
    dragBoundFunc:pos => ({x:Math.min(254,Math.max(46,pos.x)), y:45})});
  dot.on("dragmove", () => onMove((dot.x()-20)/13));
  dot.on("dragend", () => onMove((dot.x()-20)/13));
  layer.add(rail, dot);
  return {draw:n => dot.x(20+13*n), dispose:() => stage.destroy()};
}
