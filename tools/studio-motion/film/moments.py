"""Optional offline Studio lesson. Uses Pango so a TeX installation isn't required."""
from manim import (
    Arrow, Circle, DOWN, FadeIn, FadeOut, GrowArrow, LEFT, Line,
    Scene, Polygon, Rectangle, RIGHT, RoundedRectangle, Text,
    UP, VGroup, config
)

config.background_color = "#171721"
INK, MIST, SLATE, PANEL = "#EDEDF3", "#C3C3CC", "#70707D", "#272735"
FONT = "Helvetica Neue"


def label(value, size=29, colour=INK, weight="NORMAL"):
    return Text(value, font=FONT, font_size=size, color=colour, weight=weight)


def point(x, y):
    return RIGHT * x + UP * y


def left_text(value, y, size=29, colour=INK):
    return label(value, size, colour).move_to(point(-6.24, y), aligned_edge=LEFT)


def arrow(x, start, end):
    return Arrow(point(x, start), point(x, end), buff=0, color=INK,
                 stroke_width=6, tip_length=.20, max_tip_length_to_length_ratio=.52)


class Moments(Scene):
    def construct(self):
        # In metres from A. Scaling is in drawing units per metre.
        span, load, distance, mid = 2, 120, .5, 1
        a, b, k = -4.8, 4.8, 4.8
        x = a + k * distance
        moment = int(load * distance)
        right = int(moment / span)
        left = load - right
        assert a + k * span == b and right * span == load * distance
        assert left + right == load

        def header(step, subject):
            return VGroup(
                left_text(subject, 2.67, 38),
                label(f"0{step}  /  03", 18, MIST).move_to(point(6.2, 3.46), aligned_edge=RIGHT)
            )

        def caption(main, detail):
            return VGroup(label(main, 33).move_to(DOWN * 2.52),
                          label(detail, 23, MIST).move_to(DOWN * 3.25))

        def support(pos, roller=False):
            group = VGroup(Polygon(point(pos, .29), point(pos - .34, -.20), point(pos + .34, -.20),
                                   stroke_width=3, color=INK))
            if roller:
                for i in range(-1, 2):
                    group.add(Circle(.075, stroke_width=2, color=INK).move_to(point(pos + i * .20, -.34)))
            h = -.47 if roller else -.27
            group.add(Line(point(pos - .52, h), point(pos + .52, h), stroke_width=3, color=INK))
            return group

        head = header(1, "Place the load")
        text = caption("The span is 2 m.", "Ignore the weight of the beam itself.")
        beam = Rectangle(width=10.20, height=.26, color=INK, stroke_width=3, fill_color=SLATE,
                         fill_opacity=.55).move_to(UP * .47)
        mark = VGroup(left_text("AETHER    /    MECHANICS", 3.46, 17, MIST),
                      Line(point(-6.24, 3.14), point(6.24, 3.14), color=SLATE, stroke_width=1))
        panel = RoundedRectangle(corner_radius=.22, width=12.58, height=3.96, stroke_width=0,
                                 fill_color=PANEL, fill_opacity=1).move_to(UP * .15)
        self.add(mark, panel, head, text, beam, support(a), support(b, True))
        self.add(label("A", 23).move_to(point(a - .66, -.84)), label("B", 23).move_to(point(b + .66, -.84)))
        self.add(Line(point(a + .4, -.84), point(-.72, -.84), color=SLATE, stroke_width=2),
                 Line(point(.72, -.84), point(b - .4, -.84), color=SLATE, stroke_width=2),
                 label("2 m", 23).move_to(point(0, -.84)))
        force = VGroup(arrow(0, 1.49, .68), label(f"{load} N", 24).move_to(point(0, 1.83)))
        self.play(FadeIn(force, shift=DOWN*.15), run_time=.5)
        self.wait(.75)
        self.play(force.animate.shift(LEFT * (mid - distance) * k), run_time=1)
        guide = VGroup(Line(point(a, 1.12), point(x - .18, 1.12), color=MIST, stroke_width=2),
                       Line(point(a, .96), point(a, 1.28), color=MIST, stroke_width=2),
                       label(f"{distance} m", 22).move_to(point((a + x) / 2, 1.49)))
        self.play(FadeIn(guide), run_time=.5)
        self.wait(1.75)  # 4.5 seconds
        ra, rb = arrow(a, -1.25, -.35), arrow(b, -.87, -.57)
        pivot = Circle(radius=.13, color=INK, fill_opacity=1, stroke_width=0).move_to(point(a, .45))
        self.play(FadeOut(head), FadeOut(text), run_time=.25)
        head = header(2, "Take moments about A")
        text = caption(f"{load} N  ×  {distance} m  =  {moment} N·m", "The reaction at B balances this turning effect.")
        self.play(FadeIn(head), FadeIn(text), FadeIn(pivot), run_time=.5)
        self.wait(2.25)
        self.play(FadeOut(text), run_time=.25)
        text = caption(f"{moment} N·m  ÷  {span} m  =  {right} N", "The right support pushes upwards.")
        right_label = label(f"{right} N", 24).move_to(point(b, -1.54))
        self.play(GrowArrow(rb), FadeIn(right_label), FadeIn(text), run_time=.5)
        self.wait(2.25)  # 10.5 seconds
        self.play(FadeOut(head), FadeOut(text), FadeOut(pivot), run_time=.25)
        head = header(3, "Balance the vertical forces")
        text = caption(f"{load} N  −  {right} N  =  {left} N", "The left support carries more because the load is closer to A.")
        left_label = label(f"{left} N", 24).move_to(point(a, -1.54))
        self.play(FadeIn(head), FadeIn(text), GrowArrow(ra), FadeIn(left_label), run_time=.5)
        self.wait(2.75)
        self.play(FadeOut(text), run_time=.25)
        text = caption(f"{left} N  +  {right} N  =  {load} N", "Move the load to 1.5 m. Which reaction is bigger now?")
        self.play(FadeIn(text), run_time=.5)
        self.wait(2.25)  # 17 seconds
