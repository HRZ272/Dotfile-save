#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
calendaR — календарь-попап для waybar (Wayland / gtk-layer-shell)
Тот же стиль, что у widgetL / widgetM / waybar-sysinfo: один Cairo-холст, Catppuccin Mocha,
aurora-фон, градиентная рамка, пружинные анимации.

  sudo pacman -S python-gtk-layer-shell python-gobject python-cairo

Что внутри
  • шапка: сегодняшнее число на «листке», день недели и полная дата
  • сетка месяца с номерами недель, подсветкой текущей недели и «сегодня» с мягким свечением
  • плавная смена месяца (контент выезжает со стороны), hover и выбор дня кликом
  • клик по серому дню соседнего месяца — переход в тот месяц
  • полоска «сколько года прошло»

Управление
  ‹ › / колесо мыши — месяц (с Shift — год)     ← → — месяц,  PgUp / PgDn — год
  t / Home / клик по «сегодня» — вернуться к текущему месяцу
  Esc / q / ПКМ / потеря фокуса — закрыть;  повторный запуск = закрыть (toggle)
"""

import gi
gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
gi.require_version('GtkLayerShell', '0.1')
gi.require_version('Pango', '1.0')
gi.require_version('PangoCairo', '1.0')
from gi.repository import Gtk, Gdk, GtkLayerShell, GLib, Pango, PangoCairo

import calendar as cal_mod
import cairo
import datetime
import math
import os
import signal
import sys
import tempfile
import time


# ═════════════════════════════════════════════════════════════
#  НАСТРОЙКИ
# ═════════════════════════════════════════════════════════════
ANCHOR       = 'center'      # 'center' | 'left' | 'right'
X_OFFSET     = 80            # отступ от края (только для left / right)
TOP_TARGET   = 42            # отступ сверху (под waybar)
NAMESPACE    = 'calendaR'    # для layerrule в Hyprland (blur / ignore_alpha)

CARD_W       = 360
CARD_RADIUS  = 24
CARD_OPACITY = 0.96          # < 1 -> сквозь карточку видно blur композитора
PAD          = 16
M            = 22            # запас вокруг карточки под тень/свечение

FONT         = 'JetBrainsMono Nerd Font'

ANIM_FPS     = 60
OPEN_DUR     = 0.55
CLOSE_DUR    = 0.26
IDLE_FPS     = 20            # частота перерисовки в покое (aurora-фон)

RUSSIAN         = True       # False -> английские названия
FIRST_WEEKDAY   = 0          # 0 = понедельник, 6 = воскресенье
CLOSE_ON_FOCUS_OUT = False    # как в старом calendaR: закрывать при потере фокуса
TOGGLE          = True       # повторный запуск закрывает окно

# Catppuccin Mocha
LAVENDER = (0.706, 0.745, 0.996)   # #b4befe
MAUVE    = (0.796, 0.651, 0.969)   # #cba6f7
BLUE     = (0.537, 0.706, 0.980)   # #89b4fa
GREEN    = (0.651, 0.890, 0.631)   # #a6e3a1
PEACH    = (0.980, 0.702, 0.529)   # #fab387
RED      = (0.953, 0.545, 0.659)   # #f38ba8
TEXT     = (0.804, 0.839, 0.957)   # #cdd6f4
SUBTEXT  = (0.651, 0.678, 0.784)   # #a6adc8
TINT     = (0.130, 0.130, 0.250)
WHITE    = (1.0, 1.0, 1.0)
DARK     = (0.10, 0.10, 0.18)

if RUSSIAN:
    MONTHS     = ['Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь', 'Июль', 'Август',
                  'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь']
    MONTHS_GEN = ['января', 'февраля', 'марта', 'апреля', 'мая', 'июня', 'июля', 'августа',
                  'сентября', 'октября', 'ноября', 'декабря']
    MONTHS_ABR = ['янв', 'фев', 'мар', 'апр', 'май', 'июн', 'июл', 'авг', 'сен', 'окт', 'ноя', 'дек']
    DOW        = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс']
    DOW_FULL   = ['Понедельник', 'Вторник', 'Среда', 'Четверг', 'Пятница', 'Суббота', 'Воскресенье']
    L_WEEK, L_TODAY, L_YEAR_DAY, L_OF, L_WEEK_N = 'нед', 'сегодня', 'день', 'из', 'неделя'
else:
    MONTHS     = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
                  'September', 'October', 'November', 'December']
    MONTHS_GEN = MONTHS
    MONTHS_ABR = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
    DOW        = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su']
    DOW_FULL   = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday']
    L_WEEK, L_TODAY, L_YEAR_DAY, L_OF, L_WEEK_N = 'wk', 'today', 'day', 'of', 'week'


# ═════════════════════════════════════════════════════════════
#  МАТЕМАТИКА / ПРИМИТИВЫ
# ═════════════════════════════════════════════════════════════
def clamp(x, a=0.0, b=1.0):
    return a if x < a else b if x > b else x

def lerp(a, b, t):
    return a + (b - a) * t

def mix(c1, c2, t):
    return (lerp(c1[0], c2[0], t), lerp(c1[1], c2[1], t), lerp(c1[2], c2[2], t))

def ease_out_cubic(t):
    return 1 - (1 - t) ** 3

def ease_in_cubic(t):
    return t ** 3

def ease_out_back(t, s=1.5):
    t -= 1
    return t * t * ((s + 1) * t + s) + 1


class Spring:
    """Пружина: живой отклик с лёгким перелётом."""
    def __init__(self, value=0.0, k=170.0, d=19.0):
        self.x, self.v, self.t, self.k, self.d = value, 0.0, value, k, d

    def update(self, dt):
        dt = min(dt, 0.033)
        a = self.k * (self.t - self.x) - self.d * self.v
        self.v += a * dt
        self.x += self.v * dt

    @property
    def settled(self):
        return abs(self.t - self.x) < 1e-3 and abs(self.v) < 1e-3


def rrect(cr, x, y, w, h, r):
    r = max(0.0, min(r, w / 2, h / 2))
    cr.new_sub_path()
    cr.arc(x + w - r, y + r,     r, -math.pi / 2, 0)
    cr.arc(x + w - r, y + h - r, r, 0,            math.pi / 2)
    cr.arc(x + r,     y + h - r, r, math.pi / 2,  math.pi)
    cr.arc(x + r,     y + r,     r, math.pi,      1.5 * math.pi)
    cr.close_path()


def soft_shadow(cr, x, y, w, h, r, rgb, alpha, spread, steps=9):
    """Мягкая тень/свечение из набора расходящихся скруглённых прямоугольников."""
    a = alpha / steps
    for i in range(steps, 0, -1):
        e = spread * i / steps
        rrect(cr, x - e, y - e, w + 2 * e, h + 2 * e, r + e)
        cr.set_source_rgba(rgb[0], rgb[1], rgb[2], a)
        cr.fill()


def make_layout(cr, text, size, bold=False, spacing=0.0):
    lay = PangoCairo.create_layout(cr)
    fd = Pango.FontDescription()
    fd.set_family(FONT)
    fd.set_weight(Pango.Weight.BOLD if bold else Pango.Weight.NORMAL)
    fd.set_absolute_size(size * Pango.SCALE)
    lay.set_font_description(fd)
    if spacing:
        al = Pango.AttrList()
        al.insert(Pango.attr_letter_spacing_new(int(spacing * Pango.SCALE)))
        lay.set_attributes(al)
    lay.set_text(text, -1)
    return lay


def text_w(cr, text, size, bold=False, spacing=0.0):
    return make_layout(cr, text, size, bold, spacing).get_pixel_size()[0]


def put_text(cr, text, x, y, size, rgb, alpha=1.0, bold=False, spacing=0.0, align='l'):
    """Рисует строку; align: l / r / c относительно x. Возвращает ширину."""
    lay = make_layout(cr, text, size, bold, spacing)
    w, _h = lay.get_pixel_size()
    if align == 'r':
        x -= w
    elif align == 'c':
        x -= w / 2
    cr.set_source_rgba(rgb[0], rgb[1], rgb[2], alpha)
    cr.move_to(x, y)
    PangoCairo.show_layout(cr, lay)
    return w


def iso_week(week):
    """Номер ISO-недели по четвергу этой недели (работает и при FIRST_WEEKDAY=6)."""
    for d in week:
        if d.weekday() == 3:
            return d.isocalendar()[1]
    return week[0].isocalendar()[1]


# ═════════════════════════════════════════════════════════════
#  РАСКЛАДКА
# ═════════════════════════════════════════════════════════════
HEAD_H  = 68
GAP     = 9
FULL_W  = CARD_W - 2 * PAD
NAV_H   = 44
DOW_Y   = NAV_H + 2
ROWS_Y  = DOW_Y + 22
CELL_H  = 34
WK_W    = 30
COL0    = 10 + WK_W
CELL_W  = (FULL_W - 10 - COL0) / 7
GRID_H  = ROWS_Y + 6 * CELL_H + 8
YEAR_H  = 54
CARD_H  = HEAD_H + GRID_H + GAP + YEAR_H + PAD
TP_W    = 72                  # ширина плашки «сегодня»
SLIDE   = 34                  # на сколько пикселей «выезжает» сетка при смене месяца


class Tile:
    def __init__(self, tid, y, h, acc):
        self.id, self.x, self.y, self.w, self.h, self.acc = tid, PAD, y, FULL_W, h, acc
        self.hover = Spring(0.0, 230.0, 22.0)
        self.enter = 0.0          # каскадное появление 0..1
        self.grow = 0.0


# ═════════════════════════════════════════════════════════════
#  КАРТОЧКА
# ═════════════════════════════════════════════════════════════
class Card:
    def __init__(self):
        self.t0 = time.monotonic()
        self.t_open = None
        self.today = datetime.date.today()
        self.vy, self.vm = self.today.year, self.today.month
        self.sel = None
        self.sel_pop = Spring(1.0, 260.0, 20.0)
        self.slide = Spring(0.0, 210.0, 23.0)
        self.tp = Spring(0.0, 200.0, 22.0)             # плашка «сегодня»: видна не в текущем месяце
        self.springs = {}                               # hover-пружины: 'prev' / 'next' / 'today' / ('c', r, c)
        self.grid = Tile('grid', HEAD_H, GRID_H, LAVENDER)
        self.year = Tile('year', HEAD_H + GRID_H + GAP, YEAR_H, MAUVE)
        self.tiles = [self.grid, self.year]
        self.mx = self.my = -1.0
        self.hkey = None
        self._weeks_key = None
        self._weeks = []

    # ── данные месяца ──
    def weeks(self):
        key = (self.vy, self.vm, FIRST_WEEKDAY)
        if key != self._weeks_key:
            ws = cal_mod.Calendar(FIRST_WEEKDAY).monthdatescalendar(self.vy, self.vm)
            while len(ws) < 6:
                ws.append([d + datetime.timedelta(days=7) for d in ws[-1]])
            self._weeks, self._weeks_key = ws[:6], key
        return self._weeks

    def _is_current_view(self):
        return (self.vy, self.vm) == (self.today.year, self.today.month)

    # ── действия ──
    def _move_to(self, year, month, direction):
        if (year, month) == (self.vy, self.vm):
            return
        self.vy, self.vm = year, month
        self.slide.x = SLIDE * direction
        self.slide.v = 0.0
        self.slide.t = 0.0

    def shift(self, delta):
        m = self.vm - 1 + delta
        self._move_to(self.vy + m // 12, m % 12 + 1, 1 if delta > 0 else -1)

    def shift_year(self, delta):
        y = clamp(self.vy + delta, 1, 9998)
        self._move_to(int(y), self.vm, 1 if delta > 0 else -1)

    def go_today(self):
        t = datetime.date.today()
        direction = 1 if (t.year, t.month) > (self.vy, self.vm) else -1
        self._move_to(t.year, t.month, direction)
        self.sel = t
        self.sel_pop.x, self.sel_pop.v, self.sel_pop.t = 0.5, 0.0, 1.0

    def click(self, x, y):
        k = self.hit(x, y)
        if k == 'prev':
            self.shift(-1)
        elif k == 'next':
            self.shift(1)
        elif k in ('today', 'title'):
            self.go_today()
        elif isinstance(k, tuple):
            day = self.weeks()[k[1]][k[2]]
            self.sel = day
            self.sel_pop.x, self.sel_pop.v, self.sel_pop.t = 0.5, 0.0, 1.0
            if (day.year, day.month) != (self.vy, self.vm):
                self._move_to(day.year, day.month, 1 if (day.year, day.month) > (self.vy, self.vm) else -1)

    # ── попадание мышью ──
    def hit(self, x, y):
        if x < 0:
            return None
        if self.tp.x > 0.4:
            px = CARD_W - PAD - 36 - 6 - TP_W
            if px <= x <= px + TP_W and 22 <= y <= 41:
                return 'today'
        g = self.grid
        lx, ly = x - g.x, y - g.y
        if not (0 <= lx <= g.w and 0 <= ly <= g.h):
            return None
        if 8 <= ly <= 36:
            if 10 <= lx <= 40:
                return 'prev'
            if g.w - 40 <= lx <= g.w - 10:
                return 'next'
            if 50 <= lx <= g.w - 50:
                return 'title'
            return None
        if ly >= ROWS_Y and lx >= COL0:
            c = int((lx - COL0) // CELL_W)
            r = int((ly - ROWS_Y) // CELL_H)
            if 0 <= c < 7 and 0 <= r < 6:
                return ('c', r, c)
        return None

    def on_motion(self, x, y):
        self.mx, self.my = x, y

    def on_leave(self):
        self.mx = self.my = -1.0

    def sp(self, key):
        s = self.springs.get(key)
        if s is None:
            s = self.springs[key] = Spring(0.0, 230.0, 22.0)
        return s

    # ── логика кадра ──
    def start_open(self, now):
        self.t_open = now

    def update(self, dt, now):
        self.today = datetime.date.today()
        self.hkey = self.hit(self.mx, self.my)
        if self.hkey is not None and self.hkey != 'title':
            self.sp(self.hkey)                           # создаём пружину при первом наведении
        for key, s in self.springs.items():
            s.t = 1.0 if key == self.hkey else 0.0
            s.update(dt)
        self.slide.update(dt)
        self.sel_pop.update(dt)
        self.tp.t = 0.0 if self._is_current_view() else 1.0
        self.tp.update(dt)

        el = (now - self.t_open) if self.t_open is not None else -1.0
        for i, tl in enumerate(self.tiles):
            tl.enter = clamp((el - 0.10 - i * 0.09) / 0.38)
            tl.grow = clamp((el - 0.30 - i * 0.09) / 0.80)
            inside = (tl.x <= self.mx <= tl.x + tl.w and tl.y <= self.my <= tl.y + tl.h)
            tl.hover.t = 1.0 if inside else 0.0
            tl.hover.update(dt)

    def busy(self, now):
        if (not self.slide.settled or not self.tp.settled or not self.sel_pop.settled
                or any(not s.settled for s in self.springs.values())):
            return True
        for tl in self.tiles:
            if tl.enter < 1.0 or tl.grow < 1.0 or not tl.hover.settled:
                return True
        return False

    # ── отрисовка ──
    def draw(self, cr, now):
        t = now - self.t0
        W, H = CARD_W, CARD_H
        soft_shadow(cr, 0, 5, W, H, CARD_RADIUS, (0, 0, 0), 0.50, 15, 9)
        soft_shadow(cr, 0, 0, W, H, CARD_RADIUS, LAVENDER, 0.15, 13, 8)

        cr.save()
        rrect(cr, 0, 0, W, H, CARD_RADIUS)
        cr.clip()
        self._draw_bg(cr, t)
        self._draw_header(cr, t)
        for tl in self.tiles:
            self._draw_tile(cr, tl, t)
        cr.restore()
        self._draw_border(cr)

    def _draw_bg(self, cr, t):
        W, H = CARD_W, CARD_H
        c0 = mix((0.105, 0.105, 0.155), TINT, 0.42)
        c1 = mix((0.040, 0.040, 0.070), TINT, 0.26)
        g = cairo.LinearGradient(0, 0, W, H)
        g.add_color_stop_rgba(0, *c0, CARD_OPACITY)
        g.add_color_stop_rgba(1, *c1, CARD_OPACITY)
        cr.set_source(g)
        cr.paint()

        sg = cairo.LinearGradient(0, 0, 0, H)
        sg.add_color_stop_rgba(0, 0, 0, 0, 0.10)
        sg.add_color_stop_rgba(1, 0, 0, 0, 0.40)
        cr.set_source(sg)
        cr.paint()

        blobs = (
            (W * (0.14 + 0.14 * math.sin(t * 0.31)),       H * (0.16 + 0.12 * math.cos(t * 0.23)),       250, LAVENDER, 0.22),
            (W * (0.90 + 0.10 * math.cos(t * 0.27 + 1.0)), H * (0.90 + 0.07 * math.sin(t * 0.19)),       280, MAUVE,    0.19),
            (W * (0.60 + 0.20 * math.sin(t * 0.17 + 2.0)), H * (0.50 + 0.30 * math.cos(t * 0.21 + 0.5)), 180, mix(LAVENDER, WHITE, 0.45), 0.06),
            (W * (0.85 + 0.08 * math.sin(t * 0.22)),       H * (0.45 + 0.12 * math.cos(t * 0.26)),       150, PEACH,    0.05),
        )
        for cx, cy, r, col, a in blobs:
            rg = cairo.RadialGradient(cx, cy, 0, cx, cy, r)
            rg.add_color_stop_rgba(0, *col, a)
            rg.add_color_stop_rgba(1, *col, 0.0)
            cr.set_source(rg)
            cr.paint()

        sh = cairo.RadialGradient(70, -20, 0, 70, -20, 300)
        sh.add_color_stop_rgba(0, 1, 1, 1, 0.085)
        sh.add_color_stop_rgba(1, 1, 1, 1, 0.0)
        cr.set_source(sh)
        cr.paint()

    def _pill(self, cr, x, y, w, h, label, alpha=1.0, hov=0.0):
        rrect(cr, x, y, w, h, 7)
        cr.set_source_rgba(1, 1, 1, (0.06 + 0.07 * hov) * alpha)
        cr.fill_preserve()
        cr.set_source_rgba(*mix(WHITE, LAVENDER, hov), (0.09 + 0.30 * hov) * alpha)
        cr.set_line_width(1)
        cr.stroke()
        put_text(cr, label, x + w / 2, y + 3, 10, mix(SUBTEXT, TEXT, hov), (0.65 + 0.3 * hov) * alpha, align='c')

    def _draw_header(self, cr, t):
        td = self.today
        s = 34
        x0, y0 = PAD, 14
        g = cairo.LinearGradient(x0, y0, x0 + s, y0 + s)
        g.add_color_stop_rgba(0, *mix(LAVENDER, WHITE, 0.25), 1)
        g.add_color_stop_rgba(1, *MAUVE, 1)
        rrect(cr, x0, y0, s, s, 11)
        cr.set_source(g)
        cr.fill()
        # «листок календаря»: месяц сверху, число крупно
        put_text(cr, MONTHS_ABR[td.month - 1].upper(), x0 + s / 2, y0 + 3.5, 7.5, DARK, 0.65, bold=True,
                 spacing=0.6, align='c')
        put_text(cr, str(td.day), x0 + s / 2, y0 + 11.5, 16, DARK, 0.92, bold=True, align='c')

        put_text(cr, DOW_FULL[td.weekday()], x0 + s + 11, 13, 15, TEXT, 0.97, bold=True)
        put_text(cr, f'{td.day} {MONTHS_GEN[td.month - 1]} {td.year}', x0 + s + 11, 33, 10, SUBTEXT, 0.55)

        # плашки: esc и «сегодня» (появляется, когда открыт другой месяц)
        px = CARD_W - PAD - 36
        self._pill(cr, px, 22, 36, 19, 'esc')
        if self.tp.x > 0.02:
            a = clamp(self.tp.x)
            hov = clamp(self.sp('today').x) if 'today' in self.springs else 0.0
            self._pill(cr, px - 6 - TP_W, 22 + (1 - a) * 4, TP_W, 19, L_TODAY, a, hov)

        dg = cairo.LinearGradient(PAD, 0, CARD_W - PAD, 0)
        dg.add_color_stop_rgba(0.0, 1, 1, 1, 0.0)
        dg.add_color_stop_rgba(0.5, 1, 1, 1, 0.12)
        dg.add_color_stop_rgba(1.0, 1, 1, 1, 0.0)
        cr.set_source(dg)
        cr.rectangle(PAD, 56, CARD_W - 2 * PAD, 1)
        cr.fill()

    # ── блоки ──
    def _draw_tile(self, cr, tl, t):
        e = ease_out_cubic(tl.enter)
        if e <= 0.002:
            return
        h = clamp(tl.hover.x, 0.0, 1.2)
        grouped = e < 0.999
        if grouped:
            cr.push_group()
        cr.save()
        cr.translate(tl.x, tl.y + (1 - e) * 14)
        self._frame(cr, tl, h)
        if tl.id == 'grid':
            self._body_grid(cr, tl, t)
        else:
            self._body_year(cr, tl, t)
        cr.restore()
        if grouped:
            cr.pop_group_to_source()
            cr.paint_with_alpha(e)

    def _frame(self, cr, tl, h):
        acc, w, hh = tl.acc, tl.w, tl.h
        if h > 0.02:
            soft_shadow(cr, 0, 0, w, hh, 16, acc, 0.12 * h, 9, 6)
        rrect(cr, 0, 0, w, hh, 16)
        cr.set_source_rgba(0, 0, 0, 0.22)
        cr.fill()
        g = cairo.LinearGradient(0, 0, w, 0)
        g.add_color_stop_rgba(0.0, *acc, 0.08 + 0.08 * h)
        g.add_color_stop_rgba(0.6, 1, 1, 1, 0.035 + 0.025 * h)
        g.add_color_stop_rgba(1.0, 1, 1, 1, 0.025 + 0.015 * h)
        rrect(cr, 0, 0, w, hh, 16)
        cr.set_source(g)
        cr.fill()
        rrect(cr, 0.5, 0.5, w - 1, hh - 1, 15.5)
        cr.set_source_rgba(*mix(acc, WHITE, 0.25), 0.10 + 0.35 * h)
        cr.set_line_width(1.0)
        cr.stroke()

    # ── сетка месяца ──
    def _nav_button(self, cr, x, y, w, h, key, direction):
        hv = clamp(self.springs[key].x) if key in self.springs else 0.0
        rrect(cr, x, y, w, h, 10)
        cr.set_source_rgba(1, 1, 1, 0.05 + 0.08 * hv)
        cr.fill_preserve()
        cr.set_source_rgba(*mix(WHITE, LAVENDER, 0.6), 0.08 + 0.40 * hv)
        cr.set_line_width(1)
        cr.stroke()
        cx, cy = x + w / 2 + direction * 1.6 * hv, y + h / 2
        cr.set_source_rgba(*mix(LAVENDER, WHITE, 0.2), 0.75 + 0.2 * hv)
        cr.set_line_width(2.0)
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        cr.set_line_join(cairo.LINE_JOIN_ROUND)
        cr.move_to(cx - direction * 2.2, cy - 4.5)
        cr.line_to(cx + direction * 2.2, cy)
        cr.line_to(cx - direction * 2.2, cy + 4.5)
        cr.stroke()

    def _body_grid(self, cr, tl, t):
        w = tl.w
        sx = self.slide.x
        fade = 1.0 - clamp(abs(sx) / SLIDE) * 0.85

        self._nav_button(cr, 10, 8, 30, 28, 'prev', -1)
        self._nav_button(cr, w - 40, 8, 30, 28, 'next', +1)

        # заголовок месяца (едет вместе с сеткой)
        name, year = MONTHS[self.vm - 1], str(self.vy)
        wn = text_w(cr, name, 16, True)
        wy = text_w(cr, year, 13, True)
        x0 = w / 2 - (wn + 8 + wy) / 2 + sx * 0.5
        put_text(cr, name, x0, 11, 16, TEXT, 0.97 * fade, bold=True)
        put_text(cr, year, x0 + wn + 8, 13.5, 13, LAVENDER, 0.92 * fade, bold=True)

        dg = cairo.LinearGradient(10, 0, w - 10, 0)
        dg.add_color_stop_rgba(0.0, 1, 1, 1, 0.0)
        dg.add_color_stop_rgba(0.5, 1, 1, 1, 0.10)
        dg.add_color_stop_rgba(1.0, 1, 1, 1, 0.0)
        cr.set_source(dg)
        cr.rectangle(10, NAV_H - 1, w - 20, 1)
        cr.fill()

        # сетка с эффектом «выезда»
        cr.push_group()
        cr.save()
        cr.rectangle(6, DOW_Y - 2, w - 12, tl.h - DOW_Y)
        cr.clip()
        cr.translate(sx, 0)
        self._grid_content(cr, tl, t)
        cr.restore()
        cr.pop_group_to_source()
        cr.paint_with_alpha(fade)

    def _grid_content(self, cr, tl, t):
        w = tl.w
        td = self.today

        put_text(cr, L_WEEK, 10 + WK_W / 2 - 2, DOW_Y + 6, 8.5, SUBTEXT, 0.35, align='c')
        for c in range(7):
            wd = (FIRST_WEEKDAY + c) % 7
            put_text(cr, DOW[wd], COL0 + c * CELL_W + CELL_W / 2, DOW_Y + 4, 10,
                     RED if wd >= 5 else PEACH, 0.85, bold=True, align='c')

        weeks = self.weeks()
        for r, week in enumerate(weeks):
            ry = ROWS_Y + r * CELL_H
            cur_week = td in week
            if cur_week:                                   # подсветка текущей недели
                rrect(cr, 8, ry + 1, w - 16, CELL_H - 2, 11)
                cr.set_source_rgba(1, 1, 1, 0.045)
                cr.fill()
            put_text(cr, str(iso_week(week)), 10 + WK_W - 2, ry + CELL_H / 2 - 6, 9.5,
                     GREEN, 0.80 if cur_week else 0.45, align='r')
            for c, day in enumerate(week):
                self._cell(cr, r, c, day, COL0 + c * CELL_W + CELL_W / 2, ry + CELL_H / 2, t)

    def _cell(self, cr, r, c, day, cx, cy, t):
        key = ('c', r, c)
        hv = clamp(self.springs[key].x) if key in self.springs else 0.0
        bw, bh = CELL_W - 4, CELL_H - 6
        x, y = cx - bw / 2, cy - bh / 2
        is_today = (day == self.today)
        other = (day.month != self.vm)
        weekend = day.weekday() >= 5

        if is_today:
            soft_shadow(cr, x, y, bw, bh, 10, LAVENDER, 0.32 + 0.07 * math.sin(t * 2.0) + 0.12 * hv, 8, 6)
            g = cairo.LinearGradient(x, y, x + bw, y + bh)
            g.add_color_stop_rgba(0, *mix(LAVENDER, WHITE, 0.25), 1)
            g.add_color_stop_rgba(1, *MAUVE, 1)
            rrect(cr, x, y, bw, bh, 10)
            cr.set_source(g)
            cr.fill()
        else:
            if hv > 0.01:
                rrect(cr, x, y, bw, bh, 10)
                cr.set_source_rgba(1, 1, 1, 0.08 * hv)
                cr.fill_preserve()
                cr.set_source_rgba(*mix(LAVENDER, WHITE, 0.25), 0.35 * hv)
                cr.set_line_width(1)
                cr.stroke()
        if self.sel == day and not is_today:
            p = clamp(self.sel_pop.x, 0.0, 1.2)
            rrect(cr, x, y, bw, bh, 10)
            cr.set_source_rgba(*LAVENDER, 0.12 * p)
            cr.fill_preserve()
            cr.set_source_rgba(*LAVENDER, 0.85 * min(p, 1.0))
            cr.set_line_width(1.5)
            cr.stroke()
        elif self.sel == day and is_today:
            p = clamp(self.sel_pop.x, 0.0, 1.2)
            rrect(cr, x - 2, y - 2, bw + 4, bh + 4, 12)
            cr.set_source_rgba(*mix(LAVENDER, WHITE, 0.5), 0.8 * min(p, 1.0))
            cr.set_line_width(1.2)
            cr.stroke()

        if is_today:
            col, al = DARK, 0.95
        elif other:
            col, al = SUBTEXT, 0.28 + 0.45 * hv
        elif weekend:
            col, al = RED, 0.92
        else:
            col, al = TEXT, 0.95
        put_text(cr, str(day.day), cx, cy - 8, 12.5, col, al, bold=is_today, align='c')

    # ── «сколько года прошло» ──
    def _body_year(self, cr, tl, t):
        td = self.today
        nd = 366 if cal_mod.isleap(td.year) else 365
        doy = td.timetuple().tm_yday
        pct = doy / nd * 100.0 * ease_out_cubic(tl.grow)
        w = tl.w

        wn = put_text(cr, str(td.year), 12, 10, 10.5, TEXT, 0.92, bold=True)
        put_text(cr, f'{L_YEAR_DAY} {doy} {L_OF} {nd}', 12 + wn + 8, 10.5, 10, SUBTEXT, 0.65)
        wp = put_text(cr, f'{pct:.0f}%', w - 12, 10, 10.5, LAVENDER, 0.95, bold=True, align='r')
        put_text(cr, f'{L_WEEK_N} {td.isocalendar()[1]}', w - 12 - wp - 8, 10.5, 10, SUBTEXT, 0.60, align='r')

        bx, by, bw, bh = 12, 29, w - 24, 7
        rrect(cr, bx, by, bw, bh, bh / 2)
        cr.set_source_rgba(1, 1, 1, 0.07)
        cr.fill()
        fw = max(bh, bw * pct / 100.0) if pct > 0.4 else 0.0
        if fw > 0:
            soft_shadow(cr, bx, by, fw, bh, bh / 2, LAVENDER, 0.30, 5, 5)
            g = cairo.LinearGradient(bx, 0, bx + fw, 0)
            g.add_color_stop_rgba(0, *LAVENDER, 0.85)
            g.add_color_stop_rgba(1, *mix(MAUVE, WHITE, 0.30), 0.98)
            rrect(cr, bx, by, fw, bh, bh / 2)
            cr.set_source(g)
            cr.fill()

    def _draw_border(self, cr):
        W, H = CARD_W, CARD_H
        rrect(cr, 0.75, 0.75, W - 1.5, H - 1.5, CARD_RADIUS - 0.75)
        g = cairo.LinearGradient(0, 0, W, H)
        g.add_color_stop_rgba(0.0, *mix(LAVENDER, WHITE, 0.35), 0.95)
        g.add_color_stop_rgba(0.5, *MAUVE, 0.26)
        g.add_color_stop_rgba(1.0, *LAVENDER, 0.72)
        cr.set_source(g)
        cr.set_line_width(1.5)
        cr.stroke()
        rrect(cr, 2.3, 2.3, W - 4.6, H - 4.6, CARD_RADIUS - 2.3)
        cr.set_source_rgba(1, 1, 1, 0.05)
        cr.set_line_width(1.0)
        cr.stroke()


# ═════════════════════════════════════════════════════════════
#  ОКНО
# ═════════════════════════════════════════════════════════════
CSS = b'window { background-color: rgba(0,0,0,0); }'


class CalendarPopup(Gtk.Window):

    def __init__(self):
        super().__init__(title='calendaR')
        self.card = Card()
        W, H = CARD_W + 2 * M, CARD_H + 2 * M
        self._y_start = -(H + 26)
        self._y_end = TOP_TARGET - M

        self.set_decorated(False)
        self.set_app_paintable(True)
        self.set_resizable(False)
        self.set_default_size(W, H)
        vis = self.get_screen().get_rgba_visual()
        if vis:
            self.set_visual(vis)

        GtkLayerShell.init_for_window(self)
        GtkLayerShell.set_namespace(self, NAMESPACE)
        GtkLayerShell.set_layer(self, GtkLayerShell.Layer.OVERLAY)
        GtkLayerShell.set_anchor(self, GtkLayerShell.Edge.TOP, True)
        if ANCHOR in ('left', 'right'):      # без боковых якорей окно центрируется
            side = GtkLayerShell.Edge.RIGHT if ANCHOR == 'right' else GtkLayerShell.Edge.LEFT
            GtkLayerShell.set_anchor(self, side, True)
            GtkLayerShell.set_margin(self, side, X_OFFSET - M)
        GtkLayerShell.set_margin(self, GtkLayerShell.Edge.TOP, self._y_start)
        GtkLayerShell.set_keyboard_mode(self, GtkLayerShell.KeyboardMode.ON_DEMAND)
        self._margin = self._y_start

        prov = Gtk.CssProvider()
        prov.load_from_data(CSS)
        Gtk.StyleContext.add_provider_for_screen(Gdk.Screen.get_default(), prov,
                                                 Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

        self.canvas = Gtk.DrawingArea()
        self.canvas.set_size_request(W, H)
        self.canvas.add_events(Gdk.EventMask.POINTER_MOTION_MASK | Gdk.EventMask.BUTTON_PRESS_MASK |
                               Gdk.EventMask.LEAVE_NOTIFY_MASK | Gdk.EventMask.SCROLL_MASK |
                               Gdk.EventMask.SMOOTH_SCROLL_MASK)
        self.canvas.connect('draw', self._on_draw)
        self.canvas.connect('motion-notify-event', self._on_motion)
        self.canvas.connect('button-press-event', self._on_press)
        self.canvas.connect('leave-notify-event', self._on_leave)
        self.canvas.connect('scroll-event', self._on_scroll)
        self.add(self.canvas)

        self.connect('key-press-event', self._on_key)
        self.connect('realize', self._on_realize)
        self.connect('focus-in-event', self._on_focus_in)
        self.connect('focus-out-event', self._on_focus_out)

        self._open_a = 0.0
        self._t_open = None
        self._t_close = None
        self._last = time.monotonic()
        self._last_draw = 0.0
        self._done = False
        self._had_focus = False
        self._scroll_acc = 0.0
        self._pointer = False

        GLib.timeout_add(int(1000 / ANIM_FPS), self._tick)
        for sig in (signal.SIGTERM, signal.SIGINT):
            GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, sig, self.close_animated)

    # ── служебное ──
    def _on_realize(self, *_):
        try:   # клики только по самой карточке, а не по прозрачной тени
            rg = cairo.Region(cairo.RectangleInt(M, M, CARD_W, CARD_H))
            self.input_shape_combine_region(rg)
        except Exception:
            pass

    def close_animated(self, *_):
        if self._t_close is None:
            self._t_close = time.monotonic()
        return False

    def _shutdown(self):
        if self._done:
            return
        self._done = True
        Gtk.main_quit()

    def _set_pointer(self, on):
        if on == self._pointer:
            return
        self._pointer = on
        gw = self.get_window()
        if gw is None:
            return
        gw.set_cursor(Gdk.Cursor.new_from_name(self.get_display(), 'pointer') if on else None)

    # ── кадр ──
    def _tick(self):
        now = time.monotonic()
        dt = min(now - self._last, 0.05)
        self._last = now

        busy_win = True
        if self._t_close is not None:
            q = clamp((now - self._t_close) / CLOSE_DUR)
            y = lerp(self._y_end, self._y_start, ease_in_cubic(q))
            self._open_a = 1.0 - q
            if q >= 1.0:
                self._shutdown()
                return False
        elif self._t_open is None:
            y = self._y_start
            self._open_a = 0.0
            if self.get_mapped():
                self._t_open = now
                self.card.start_open(now)
        else:
            p = clamp((now - self._t_open) / OPEN_DUR)
            y = lerp(self._y_start, self._y_end, ease_out_back(p))
            self._open_a = clamp(p * 3.0)
            busy_win = p < 1.0
        iy = int(round(y))
        if iy != self._margin:
            GtkLayerShell.set_margin(self, GtkLayerShell.Edge.TOP, iy)
            self._margin = iy

        self.card.update(dt, now)
        self._set_pointer(self.card.hkey is not None)
        if busy_win or self.card.busy(now) or now - self._last_draw > 1.0 / IDLE_FPS:
            self._last_draw = now
            self.canvas.queue_draw()
        return True

    def _on_draw(self, widget, cr):
        cr.set_operator(cairo.OPERATOR_SOURCE)
        cr.set_source_rgba(0, 0, 0, 0)
        cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        a = self._open_a
        if a <= 0.001:
            return False
        grouped = a < 0.999
        if grouped:
            cr.push_group()
        cr.save()
        cr.translate(M, M)
        self.card.draw(cr, time.monotonic())
        cr.restore()
        if grouped:
            cr.pop_group_to_source()
            cr.paint_with_alpha(a)
        return False

    # ── ввод ──
    def _on_motion(self, _w, e):
        self.card.on_motion(e.x - M, e.y - M)
        return True

    def _on_leave(self, *_):
        self.card.on_leave()
        return True

    def _on_press(self, _w, e):
        if e.button == 1:
            self.card.click(e.x - M, e.y - M)
        elif e.button == 3:
            self.close_animated()
        return True

    def _on_scroll(self, _w, e):
        d = 0
        if e.direction == Gdk.ScrollDirection.UP:
            d = -1
        elif e.direction == Gdk.ScrollDirection.DOWN:
            d = 1
        elif e.direction == Gdk.ScrollDirection.SMOOTH:
            self._scroll_acc += e.delta_y
            if abs(self._scroll_acc) >= 1.0:
                d = 1 if self._scroll_acc > 0 else -1
                self._scroll_acc = 0.0
        if d:
            if e.state & Gdk.ModifierType.SHIFT_MASK:
                self.card.shift_year(d)
            else:
                self.card.shift(d)
        return True

    def _on_key(self, _w, e):
        k = e.keyval
        if k in (Gdk.KEY_Escape, Gdk.KEY_q):
            self.close_animated()
        elif k in (Gdk.KEY_Left, Gdk.KEY_h):
            self.card.shift(-1)
        elif k in (Gdk.KEY_Right, Gdk.KEY_l):
            self.card.shift(1)
        elif k == Gdk.KEY_Page_Up:
            self.card.shift_year(-1)
        elif k == Gdk.KEY_Page_Down:
            self.card.shift_year(1)
        elif k in (Gdk.KEY_t, Gdk.KEY_Home):
            self.card.go_today()
        return True

    def _on_focus_in(self, *_):
        self._had_focus = True
        return False

    def _on_focus_out(self, *_):
        if CLOSE_ON_FOCUS_OUT and self._had_focus:
            self.close_animated()
        return False


# ═════════════════════════════════════════════════════════════
#  ЗАПУСК
# ═════════════════════════════════════════════════════════════
def _pidfile():
    return os.path.join(os.environ.get('XDG_RUNTIME_DIR', tempfile.gettempdir()), 'calendaR.pid')


def toggle_existing():
    """Если окно уже открыто — закрываем его и выходим (удобно для on-click в waybar)."""
    try:
        with open(_pidfile()) as f:
            pid = int(f.read().strip())
        if pid != os.getpid():
            with open(f'/proc/{pid}/cmdline', 'rb') as f:
                cmd = f.read()
            if os.path.basename(__file__).encode() in cmd:
                os.kill(pid, signal.SIGTERM)
                return True
    except (OSError, ValueError):
        pass
    try:
        with open(_pidfile(), 'w') as f:
            f.write(str(os.getpid()))
    except OSError:
        pass
    return False


def cleanup_pidfile():
    try:
        with open(_pidfile()) as f:
            if int(f.read().strip()) == os.getpid():
                os.unlink(_pidfile())
    except (OSError, ValueError):
        pass


if __name__ == '__main__':
    if TOGGLE and toggle_existing():
        sys.exit(0)

    win = CalendarPopup()
    win.connect('destroy', lambda *_: Gtk.main_quit())
    win.show_all()
    try:
        Gtk.main()
    finally:
        cleanup_pidfile()
