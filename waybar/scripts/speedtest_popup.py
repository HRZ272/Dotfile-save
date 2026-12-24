#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
speedtest_popup — тест скорости интернета для waybar (Wayland / gtk-layer-shell)
Тот же стиль, что у widgetL / widgetM / waybar-sysinfo: один Cairo-холст, Catppuccin Mocha,
aurora-фон, градиентная рамка, пружинные анимации.

  sudo pacman -S python-gtk-layer-shell python-gobject python-cairo
  опционально: nmcli (имя подключения), ping

Что внутри
  • большой спидометр: стрелка-дуга «доезжает» до текущей скорости, шкала подстраивается сама
  • пинг (+ jitter), вход ↓ и исход ↑ карточками; активная фаза подсвечена
  • живой график скорости по ходу теста (вход и исход поверх друг друга)
  • кнопка «Повторить» с hover-эффектом

Тест — как раньше: Cloudflare (speed.cloudflare.com), ping 1.1.1.1, 4 потока по 8 секунд на фазу.

Клавиши: Esc / q — закрыть, r / Enter / Пробел — повторить тест. ПКМ — закрыть.
Повторный запуск = закрыть (toggle).
"""

import gi
gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
gi.require_version('GtkLayerShell', '0.1')
gi.require_version('Pango', '1.0')
gi.require_version('PangoCairo', '1.0')
from gi.repository import Gtk, Gdk, GtkLayerShell, GLib, Pango, PangoCairo

import cairo
import math
import os
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time
from urllib.request import Request, urlopen


# ═════════════════════════════════════════════════════════════
#  НАСТРОЙКИ
# ═════════════════════════════════════════════════════════════
ANCHOR       = 'right'       # 'left' | 'right' | 'center'
X_OFFSET     = 12            # отступ от края (для left / right)
TOP_TARGET   = 42            # отступ сверху (под waybar)
NAMESPACE    = 'speedtest_popup'   # для layerrule в Hyprland (blur / ignore_alpha)

CARD_W       = 400
CARD_RADIUS  = 24
CARD_OPACITY = 0.96          # < 1 -> сквозь карточку видно blur композитора
PAD          = 16
M            = 22            # запас вокруг карточки под тень/свечение

FONT         = 'JetBrainsMono Nerd Font'

ANIM_FPS     = 60
OPEN_DUR     = 0.55
CLOSE_DUR    = 0.26
IDLE_FPS     = 20            # частота перерисовки в покое (aurora-фон)

TOGGLE       = True          # повторный запуск закрывает окно

# ── параметры теста (как в старом скрипте) ──
CF           = 'https://speed.cloudflare.com'
HDR          = {'User-Agent': 'Mozilla/5.0'}
PING_HOST    = '1.1.1.1'
DURATION     = 8             # секунд на каждую фазу
THREADS      = 4
SAMPLE_DT    = 0.25          # шаг замеров для спидометра и графика

# Catppuccin Mocha
LAVENDER = (0.706, 0.745, 0.996)   # #b4befe
MAUVE    = (0.796, 0.651, 0.969)   # #cba6f7
TEAL     = (0.580, 0.886, 0.835)   # #94e2d5
GREEN    = (0.651, 0.890, 0.631)   # #a6e3a1
YELLOW   = (0.976, 0.886, 0.686)   # #f9e2af
PEACH    = (0.980, 0.702, 0.529)   # #fab387
RED      = (0.953, 0.545, 0.659)   # #f38ba8
TEXT     = (0.804, 0.839, 0.957)   # #cdd6f4
SUBTEXT  = (0.651, 0.678, 0.784)   # #a6adc8
TINT     = (0.130, 0.130, 0.250)
WHITE    = (1.0, 1.0, 1.0)
DARK     = (0.10, 0.10, 0.18)

PHASES = {
    'idle': ('ОЖИДАНИЕ', SUBTEXT),
    'ping': ('ПИНГ', GREEN),
    'down': ('СКАЧИВАНИЕ', TEAL),
    'up':   ('ОТДАЧА', MAUVE),
    'done': ('ГОТОВО', LAVENDER),
}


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


def make_layout(cr, text, size, bold=False, spacing=0.0, maxw=None):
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
    if maxw is not None:
        lay.set_width(int(maxw * Pango.SCALE))
        lay.set_ellipsize(Pango.EllipsizeMode.END)
    lay.set_text(text, -1)
    return lay


def text_w(cr, text, size, bold=False, spacing=0.0):
    return make_layout(cr, text, size, bold, spacing).get_pixel_size()[0]


def put_text(cr, text, x, y, size, rgb, alpha=1.0, bold=False, spacing=0.0, align='l', maxw=None):
    """Рисует строку; align: l / r / c относительно x. Возвращает ширину."""
    lay = make_layout(cr, text, size, bold, spacing, maxw)
    w, _h = lay.get_pixel_size()
    if align == 'r':
        x -= w
    elif align == 'c':
        x -= w / 2
    cr.set_source_rgba(rgb[0], rgb[1], rgb[2], alpha)
    cr.move_to(x, y)
    PangoCairo.show_layout(cr, lay)
    return w


def curve_path(cr, pts):
    """Гладкая кривая через точки (Catmull-Rom → Безье). Начинает с move_to."""
    cr.move_to(*pts[0])
    n = len(pts)
    for i in range(n - 1):
        p0 = pts[i - 1] if i > 0 else pts[i]
        p1, p2 = pts[i], pts[i + 1]
        p3 = pts[i + 2] if i + 2 < n else p2
        cr.curve_to(p1[0] + (p2[0] - p0[0]) / 6, p1[1] + (p2[1] - p0[1]) / 6,
                    p2[0] - (p3[0] - p1[0]) / 6, p2[1] - (p3[1] - p1[1]) / 6,
                    p2[0], p2[1])


def draw_spinner(cr, cx, cy, r, lw, t, col, alpha=1.0):
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_width(lw)
    cr.set_source_rgba(1, 1, 1, 0.08 * alpha)
    cr.new_sub_path()
    cr.arc(cx, cy, r, 0, 2 * math.pi)
    cr.stroke()
    a = t * 4.5
    cr.set_source_rgba(*col, 0.95 * alpha)
    cr.new_sub_path()
    cr.arc(cx, cy, r, a, a + 1.9)
    cr.stroke()


_NICE = (10, 25, 50, 100, 250, 500, 1000, 2500, 5000, 10000)

def nice_max(v):
    """Ближайший «красивый» максимум шкалы с запасом ~15 %."""
    need = max(v, 0.0) * 1.15
    for n in _NICE:
        if n >= need:
            return float(n)
    return float(_NICE[-1])


def fmt_num(v):
    return f'{v:.1f}' if v < 100 else f'{v:.0f}'


# ═════════════════════════════════════════════════════════════
#  СЕТЬ: тест скорости (логика из старого скрипта)
# ═════════════════════════════════════════════════════════════
def default_iface():
    try:
        with open('/proc/net/route') as f:
            next(f)
            for line in f:
                p = line.split()
                if p[1] == '00000000' and int(p[3], 16) & 2:
                    return p[0]
    except Exception:
        pass
    return None


def conn_name(iface):
    if not iface:
        return 'Нет подключения'
    try:
        out = subprocess.run(
            ['nmcli', '-t', '-f', 'NAME,DEVICE', 'connection', 'show', '--active'],
            capture_output=True, text=True, timeout=3).stdout
        for l in out.splitlines():
            name, _, dev = l.rpartition(':')
            if dev == iface:
                return name.replace('\\:', ':')
    except Exception:
        pass
    return iface


def do_ping():
    try:
        out = subprocess.run(['ping', '-c', '5', '-i', '0.2', '-q', PING_HOST],
                             capture_output=True, text=True, timeout=10).stdout
        m = re.search(r'= ([\d.]+)/([\d.]+)/([\d.]+)/([\d.]+)', out)
        if m:
            return float(m.group(2)), float(m.group(4))     # avg, jitter
    except Exception:
        pass
    return None


class Body:
    """file-like тело для upload со счётчиком"""
    def __init__(self, size, add, stop):
        self.left, self.add, self.stop = size, add, stop

    def read(self, n=-1):
        if self.left <= 0 or time.time() > self.stop:
            return b''
        n = min(n if n and n > 0 else 65536, self.left)
        self.left -= n
        self.add(n)
        return bytes(n)


def dl_worker(add, stop):
    while time.time() < stop:
        try:
            with urlopen(Request(f'{CF}/__down?bytes=25000000', headers=HDR), timeout=10) as r:
                while time.time() < stop:
                    b = r.read(65536)
                    if not b:
                        break
                    add(len(b))
        except Exception:
            time.sleep(0.2)


def ul_worker(add, stop):
    size = 10_000_000
    while time.time() < stop:
        try:
            req = Request(f'{CF}/__up', data=Body(size, add, stop), method='POST',
                          headers={**HDR, 'Content-Length': str(size),
                                   'Content-Type': 'application/octet-stream'})
            urlopen(req, timeout=15).read()
        except Exception:
            time.sleep(0.2)


class Test:
    """Состояние и фоновый поток теста. Поля читает отрисовка, пишет только рабочий поток."""

    def __init__(self):
        self.phase = 'idle'          # idle | ping | down | up | done
        self.running = False
        self.name, self.iface = '…', None
        self._reset()

    def _reset(self):
        self.ping = self.jitter = None
        self.ping_fail = False
        self.dl = self.ul = 0.0
        self.dl_fail = self.ul_fail = False
        self.speed = 0.0             # текущая скорость для спидометра
        self.dl_hist, self.ul_hist = [], []

    def start(self):
        if self.running:
            return
        self.running = True
        self._reset()
        self.phase = 'ping'
        threading.Thread(target=self._run, daemon=True).start()

    def _run(self):
        try:
            self.iface = default_iface()
            self.name = conn_name(self.iface)

            self.phase = 'ping'
            p = do_ping()
            if p:
                self.ping, self.jitter = p
            else:
                self.ping_fail = True

            self.speed = 0.0
            self.phase = 'down'
            self._measure(dl_worker, 'dl')

            self.speed = 0.0
            self.phase = 'up'
            self._measure(ul_worker, 'ul')

            self.speed = self.dl
            self.phase = 'done'
        finally:
            self.running = False

    def _measure(self, worker, which):
        total = [0]
        lock = threading.Lock()

        def add(n):
            with lock:
                total[0] += n

        hist = self.dl_hist if which == 'dl' else self.ul_hist
        start = time.time()
        stop = start + DURATION
        for _ in range(THREADS):
            threading.Thread(target=worker, args=(add, stop), daemon=True).start()
        last, lastt = 0, start
        while time.time() < stop:
            time.sleep(SAMPLE_DT)
            now, cur = time.time(), total[0]
            mbit = (cur - last) * 8 / max(now - lastt, 1e-6) / 1e6
            last, lastt = cur, now
            self.speed = mbit
            setattr(self, which, mbit)
            hist.append(mbit)
        avg = total[0] * 8 / max(time.time() - start, 1e-6) / 1e6
        setattr(self, which, avg)
        self.speed = avg
        if total[0] == 0:
            setattr(self, which + '_fail', True)


# ═════════════════════════════════════════════════════════════
#  ИКОНКИ (вокруг (0, 0), размер ≈ 24 px)
# ═════════════════════════════════════════════════════════════
def icon_gauge(cr, rgb, alpha, hover, t):
    """Спидометр: дуга и стрелка, которая «дышит»."""
    cr.set_source_rgba(*rgb, alpha)
    cr.set_line_width(1.9)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.new_sub_path()
    cr.arc(0, 1.5, 9, 0.75 * math.pi, 2.25 * math.pi)
    cr.stroke()
    a = -0.65 * math.pi + 0.5 * math.sin(t * (1.5 + 3.0 * clamp(hover)))
    cr.move_to(0, 1.5)
    cr.line_to(math.cos(a) * 6.2, 1.5 + math.sin(a) * 6.2)
    cr.stroke()
    cr.new_sub_path()
    cr.arc(0, 1.5, 1.5, 0, 2 * math.pi)
    cr.fill()


def icon_ping(cr, rgb, alpha, hover, t):
    """Импульс (как на кардиограмме)."""
    amp = 1.0 + 0.22 * math.sin(t * 3.0) + 0.3 * clamp(hover)
    cr.set_source_rgba(*rgb, alpha)
    cr.set_line_width(1.9)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    cr.move_to(-10.5, 1)
    cr.line_to(-5, 1)
    cr.line_to(-2.8, -7 * amp)
    cr.line_to(0.6, 8 * amp)
    cr.line_to(3.2, -3 * amp)
    cr.line_to(5, 1)
    cr.line_to(10.5, 1)
    cr.stroke()


def _arrow_icon(cr, rgb, alpha, hover, t, up):
    off = 1.6 * math.sin(t * 2.6) * (0.35 + 0.65 * clamp(hover))
    cr.set_source_rgba(*rgb, alpha)
    cr.set_line_width(1.9)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    cr.save()
    cr.translate(0, -off if up else off)
    s = -1 if up else 1
    cr.move_to(0, -6.5 * s)
    cr.line_to(0, 5.5 * s)
    cr.move_to(-4, 1.8 * s)
    cr.line_to(0, 5.8 * s)
    cr.line_to(4, 1.8 * s)
    cr.stroke()
    cr.restore()
    cr.set_line_width(1.6)
    y = 9.2 if not up else -9.2
    cr.move_to(-6, y)
    cr.line_to(6, y)
    cr.stroke()


def icon_down(cr, rgb, alpha, hover, t):
    _arrow_icon(cr, rgb, alpha, hover, t, False)


def icon_up(cr, rgb, alpha, hover, t):
    _arrow_icon(cr, rgb, alpha, hover, t, True)


ICONS = {'gauge': icon_gauge, 'ping': icon_ping, 'down': icon_down, 'up': icon_up}


# ═════════════════════════════════════════════════════════════
#  РАСКЛАДКА
# ═════════════════════════════════════════════════════════════
HEAD_H  = 68
GAP     = 9
FULL_W  = CARD_W - 2 * PAD
GAUGE_H = 200
RES_H   = 84
GRAPH_H = 104
FOOT_H  = 52
RES_W   = (FULL_W - 2 * GAP) / 3

Y_GAUGE = HEAD_H
Y_RES   = Y_GAUGE + GAUGE_H + GAP
Y_GRAPH = Y_RES + RES_H + GAP
Y_FOOT  = Y_GRAPH + GRAPH_H + GAP
CARD_H  = Y_FOOT + FOOT_H + PAD

BTN_W, BTN_H = 118, 32
BTN_X = PAD + FULL_W - 12 - BTN_W
BTN_Y = Y_FOOT + 10

NSAMP = int(DURATION / SAMPLE_DT)


class Tile:
    def __init__(self, tid, x, y, w, h, acc, icon=None, title=''):
        self.id, self.x, self.y, self.w, self.h = tid, x, y, w, h
        self.acc, self.icon, self.title = acc, icon, title
        self.hover = Spring(0.0, 230.0, 22.0)
        self.enter = 0.0             # каскадное появление 0..1
        self.grow = 0.0


def build_tiles():
    tiles = [Tile('gauge', PAD, Y_GAUGE, FULL_W, GAUGE_H, LAVENDER, 'gauge', '')]
    for i, (tid, icon, title, acc) in enumerate((('ping', 'ping', 'ПИНГ', GREEN),
                                                 ('dl', 'down', 'ВХОД', TEAL),
                                                 ('ul', 'up', 'ИСХОД', MAUVE))):
        tiles.append(Tile(tid, PAD + i * (RES_W + GAP), Y_RES, RES_W, RES_H, acc, icon, title))
    tiles.append(Tile('graph', PAD, Y_GRAPH, FULL_W, GRAPH_H, TEAL))
    tiles.append(Tile('foot', PAD, Y_FOOT, FULL_W, FOOT_H, LAVENDER))
    return tiles


# ═════════════════════════════════════════════════════════════
#  КАРТОЧКА
# ═════════════════════════════════════════════════════════════
class Card:
    def __init__(self, test):
        self.test = test
        self.t0 = time.monotonic()
        self.t_open = None
        self.tiles = build_tiles()
        self.by_id = {t.id: t for t in self.tiles}
        self.mx = self.my = -1.0
        self.hov = None
        self.btn_hover = Spring(0.0, 230.0, 22.0)
        self.over_btn = False

        self.speed_s = 0.0
        self.gmax_s = self.gmax_t = 50.0
        self.ping_s = self.dl_s = self.ul_s = 0.0
        self.gscale = 50.0
        self._phase = None
        self.moving = False

    # ── действия ──
    def hit_button(self, x, y):
        return (not self.test.running) and BTN_X <= x <= BTN_X + BTN_W and BTN_Y <= y <= BTN_Y + BTN_H

    def restart(self):
        if not self.test.running:
            self.test.start()
            self.speed_s = 0.0
            self.gmax_t = 50.0

    def click(self, x, y):
        if self.hit_button(x, y):
            self.restart()

    def on_motion(self, x, y):
        self.mx, self.my = x, y
        self.hov = None
        for tl in self.tiles:
            if tl.x <= x <= tl.x + tl.w and tl.y <= y <= tl.y + tl.h:
                self.hov = tl
                break

    def on_leave(self):
        self.hov = None
        self.mx = self.my = -1.0

    # ── логика кадра ──
    def start_open(self, now):
        self.t_open = now

    def update(self, dt, now):
        T = self.test
        mv = False

        def ease(cur, tgt, k):
            nonlocal mv
            if abs(tgt - cur) > 0.05 * max(1.0, abs(tgt)) * 0.1 + 0.02:
                mv = True
            return cur + (tgt - cur) * min(1.0, dt * k)

        # смена фазы → переустановка шкалы спидометра
        if T.phase != self._phase:
            self._phase = T.phase
            if T.phase in ('ping', 'down', 'up'):
                self.gmax_t = 50.0
            elif T.phase == 'done':
                self.gmax_t = nice_max(T.dl)
        if T.phase in ('down', 'up'):
            self.gmax_t = max(self.gmax_t, nice_max(T.speed))

        self.gmax_s = ease(self.gmax_s, self.gmax_t, 4.0)
        self.speed_s = ease(self.speed_s, T.speed if T.phase in ('down', 'up', 'done') else 0.0, 9.0)
        self.ping_s = ease(self.ping_s, T.ping or 0.0, 8.0)
        self.dl_s = ease(self.dl_s, T.dl, 8.0)
        self.ul_s = ease(self.ul_s, T.ul, 8.0)

        peak = max([10.0] + list(T.dl_hist) + list(T.ul_hist))
        self.gscale = ease(self.gscale, max(10.0, peak * 1.15), 4.0)
        self.moving = mv or T.running

        self.over_btn = self.hit_button(self.mx, self.my)
        self.btn_hover.t = 1.0 if self.over_btn else 0.0
        self.btn_hover.update(dt)

        el = (now - self.t_open) if self.t_open is not None else -1.0
        for i, tl in enumerate(self.tiles):
            tl.enter = clamp((el - 0.10 - i * 0.07) / 0.38)
            tl.grow = clamp((el - 0.25 - i * 0.07) / 0.75)
            tl.hover.t = 1.0 if tl is self.hov else 0.0
            tl.hover.update(dt)

    def busy(self, now):
        if self.moving or not self.btn_hover.settled:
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

        col = PHASES.get(self.test.phase, PHASES['idle'])[1]
        blobs = (
            (W * (0.14 + 0.14 * math.sin(t * 0.31)),       H * (0.16 + 0.12 * math.cos(t * 0.23)),       250, LAVENDER, 0.22),
            (W * (0.90 + 0.10 * math.cos(t * 0.27 + 1.0)), H * (0.90 + 0.07 * math.sin(t * 0.19)),       280, MAUVE,    0.19),
            (W * (0.60 + 0.20 * math.sin(t * 0.17 + 2.0)), H * (0.40 + 0.20 * math.cos(t * 0.21 + 0.5)), 200, col,      0.07),
            (W * (0.85 + 0.08 * math.sin(t * 0.22)),       H * (0.60 + 0.12 * math.cos(t * 0.26)),       150, PEACH,    0.04),
        )
        for cx, cy, r, c, a in blobs:
            rg = cairo.RadialGradient(cx, cy, 0, cx, cy, r)
            rg.add_color_stop_rgba(0, *c, a)
            rg.add_color_stop_rgba(1, *c, 0.0)
            cr.set_source(rg)
            cr.paint()

        sh = cairo.RadialGradient(70, -20, 0, 70, -20, 300)
        sh.add_color_stop_rgba(0, 1, 1, 1, 0.085)
        sh.add_color_stop_rgba(1, 1, 1, 1, 0.0)
        cr.set_source(sh)
        cr.paint()

    def _draw_header(self, cr, t):
        s = 34
        x0, y0 = PAD, 14
        g = cairo.LinearGradient(x0, y0, x0 + s, y0 + s)
        g.add_color_stop_rgba(0, *mix(LAVENDER, WHITE, 0.25), 1)
        g.add_color_stop_rgba(1, *MAUVE, 1)
        rrect(cr, x0, y0, s, s, 11)
        cr.set_source(g)
        cr.fill()
        # логотип: тёмный спидометр
        cr.save()
        cr.translate(x0 + s / 2, y0 + s / 2 + 1)
        cr.scale(1.15, 1.15)
        icon_gauge(cr, DARK, 0.9, 0.0, t)
        cr.restore()

        T = self.test
        put_text(cr, 'Тест скорости', x0 + s + 11, 13, 15, TEXT, 0.97, bold=True)
        put_text(cr, f'{T.name} · {T.iface or "нет"}', x0 + s + 11, 33, 10, SUBTEXT, 0.55, maxw=230)

        px, py, pw, ph = CARD_W - PAD - 36, 22, 36, 19
        rrect(cr, px, py, pw, ph, 7)
        cr.set_source_rgba(1, 1, 1, 0.06)
        cr.fill_preserve()
        cr.set_source_rgba(1, 1, 1, 0.09)
        cr.set_line_width(1)
        cr.stroke()
        put_text(cr, 'esc', px + pw / 2, py + 3, 10, SUBTEXT, 0.65, align='c')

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
        T = self.test
        # активная фаза пульсирует рамкой
        if (tl.id, T.phase) in (('ping', 'ping'), ('dl', 'down'), ('ul', 'up')):
            h = max(h, 0.55 + 0.20 * math.sin(t * 4.0))
        grouped = e < 0.999
        if grouped:
            cr.push_group()
        cr.save()
        cr.translate(tl.x, tl.y + (1 - e) * 14)
        self._frame(cr, tl, h)
        getattr(self, '_body_' + tl.id)(cr, tl, h, t)
        cr.restore()
        if grouped:
            cr.pop_group_to_source()
            cr.paint_with_alpha(e)

    def _frame(self, cr, tl, h):
        acc, w, hh = tl.acc, tl.w, tl.h
        if h > 0.02:
            soft_shadow(cr, 0, 0, w, hh, 16, acc, 0.16 * h, 9, 6)
        rrect(cr, 0, 0, w, hh, 16)
        cr.set_source_rgba(0, 0, 0, 0.22)
        cr.fill()
        g = cairo.LinearGradient(0, 0, w, 0)
        g.add_color_stop_rgba(0.0, *acc, 0.08 + 0.10 * h)
        g.add_color_stop_rgba(0.6, 1, 1, 1, 0.035 + 0.030 * h)
        g.add_color_stop_rgba(1.0, 1, 1, 1, 0.025 + 0.020 * h)
        rrect(cr, 0, 0, w, hh, 16)
        cr.set_source(g)
        cr.fill()
        rrect(cr, 0.5, 0.5, w - 1, hh - 1, 15.5)
        cr.set_source_rgba(*mix(acc, WHITE, 0.25), 0.10 + 0.45 * h)
        cr.set_line_width(1.0)
        cr.stroke()

    def _icon_tile(self, cr, acc, icon, h, t, x=10, y=8, s=22):
        ig = cairo.LinearGradient(x, y, x, y + s)
        ig.add_color_stop_rgba(0, *acc, 0.34 + 0.18 * h)
        ig.add_color_stop_rgba(1, *acc, 0.12 + 0.10 * h)
        rrect(cr, x, y, s, s, 8)
        cr.set_source(ig)
        cr.fill_preserve()
        cr.set_source_rgba(*acc, 0.30 + 0.35 * h)
        cr.set_line_width(1)
        cr.stroke()
        cr.save()
        cr.translate(x + s / 2, y + s / 2)
        cr.scale(0.72, 0.72)
        ICONS[icon](cr, mix(acc, WHITE, 0.30), 0.95, h, t)
        cr.restore()

    # ── спидометр ──
    def _body_gauge(self, cr, tl, h, t):
        T = self.test
        w = tl.w
        title, col = PHASES.get(T.phase, PHASES['idle'])
        self._icon_tile(cr, col, 'gauge', h, t)
        put_text(cr, title, 41, 12, 10.5, col, 0.98, bold=True, spacing=1.2)
        put_text(cr, 'Cloudflare', w - 12, 12, 9.5, SUBTEXT, 0.40, align='r')

        cx, cy, R, lw = w / 2, 118, 70, 12
        a0, span = 0.75 * math.pi, 1.5 * math.pi
        active = T.phase in ('down', 'up', 'done')
        frac = clamp(self.speed_s / max(self.gmax_s, 1.0)) if active else 0.0
        gcol = col if T.phase != 'idle' else mix(SUBTEXT, TINT, 0.4)

        cr.set_line_cap(cairo.LINE_CAP_ROUND)

        # риски шкалы
        N = 45
        r0 = R + lw / 2 + 4
        for i in range(N + 1):
            f = i / N
            a = a0 + span * f
            major = (i % 5 == 0)
            r1 = r0 + (5 if major else 3)
            if active and f <= frac:
                cr.set_source_rgba(*gcol, 0.60)
            else:
                cr.set_source_rgba(1, 1, 1, 0.09)
            cr.set_line_width(1.4 if major else 1.0)
            cr.move_to(cx + math.cos(a) * r0, cy + math.sin(a) * r0)
            cr.line_to(cx + math.cos(a) * r1, cy + math.sin(a) * r1)
            cr.stroke()

        # дорожка
        cr.set_line_width(lw)
        cr.set_source_rgba(1, 1, 1, 0.07)
        cr.new_sub_path()
        cr.arc(cx, cy, R, a0, a0 + span)
        cr.stroke()

        # дуга: во время пинга — «бегунок», дальше — по скорости
        if T.phase == 'ping':
            seg = 0.22
            pos = (0.5 - 0.5 * math.cos(t * 2.4)) * (1 - seg)
            s0, s1 = a0 + span * pos, a0 + span * (pos + seg)
            on = True
        else:
            s0, s1 = a0, a0 + span * frac
            on = frac > 0.004
        if on:
            for extra, al in ((9, 0.08), (4, 0.12)):
                cr.set_source_rgba(*gcol, al)
                cr.set_line_width(lw + extra)
                cr.new_sub_path()
                cr.arc(cx, cy, R, s0, s1)
                cr.stroke()
            cr.set_source_rgba(*gcol, 0.95)
            cr.set_line_width(lw)
            cr.new_sub_path()
            cr.arc(cx, cy, R, s0, s1)
            cr.stroke()
            cr.set_source_rgba(*mix(gcol, WHITE, 0.55), 0.35)
            cr.set_line_width(lw * 0.32)
            cr.new_sub_path()
            cr.arc(cx, cy, R - lw * 0.17, s0, s1)
            cr.stroke()
            cr.set_source_rgba(1, 1, 1, 0.92)
            cr.new_sub_path()
            cr.arc(cx + R * math.cos(s1), cy + R * math.sin(s1), lw * 0.20, 0, 2 * math.pi)
            cr.fill()

        # подписи шкалы
        ex = math.cos(a0) * R
        ey = math.sin(a0) * R + 17
        put_text(cr, '0', cx + ex, cy + ey, 9, SUBTEXT, 0.50, align='c')
        put_text(cr, f'{self.gmax_s:.0f}', cx - ex, cy + ey, 9, SUBTEXT, 0.50, align='c')

        # значение в центре
        hint = {'ping': 'измеряю пинг…', 'down': 'вход  ↓', 'up': 'исход  ↑',
                'done': 'итог · вход ↓', 'idle': ''}[T.phase]
        if T.phase == 'ping':
            put_text(cr, '—', cx, cy - 30, 38, SUBTEXT, 0.45, bold=True, align='c')
        else:
            put_text(cr, fmt_num(self.speed_s), cx, cy - 30, 38, TEXT, 0.98, bold=True, align='c')
        put_text(cr, 'Мбит/с', cx, cy + 16, 10, SUBTEXT, 0.70, align='c')
        put_text(cr, hint, cx, cy + 32, 9.5, gcol, 0.85, align='c')

    # ── карточки пинг / вход / исход ──
    def _body_result(self, cr, tl, h, t, value, unit, vcol, fail):
        self._icon_tile(cr, tl.acc, tl.icon, h, t)
        put_text(cr, tl.title, 41, 12, 9.5, TEXT, 0.92, bold=True, spacing=1.0)
        if fail:
            put_text(cr, '—', 12, 36, 22, SUBTEXT, 0.5, bold=True)
            put_text(cr, 'нет данных', 12, 66, 9, RED, 0.85)
        else:
            put_text(cr, value, 12, 36, 22, vcol, 0.98, bold=True)
            put_text(cr, unit, 12, 66, 9, SUBTEXT, 0.62)

    def _body_ping(self, cr, tl, h, t):
        T = self.test
        if T.ping is None:
            val, unit, vcol = '—', 'мс', SUBTEXT
        else:
            p = self.ping_s
            val = f'{p:.0f}' if p >= 10 else f'{p:.1f}'
            unit = f'мс · ±{T.jitter:.1f}' if T.jitter is not None else 'мс'
            vcol = GREEN if p < 30 else YELLOW if p < 80 else PEACH if p < 150 else RED
        self._body_result(cr, tl, h, t, val, unit, vcol, T.ping_fail)

    def _body_dl(self, cr, tl, h, t):
        T = self.test
        self._body_result(cr, tl, h, t, fmt_num(self.dl_s), 'Мбит/с', TEXT, T.dl_fail)

    def _body_ul(self, cr, tl, h, t):
        T = self.test
        self._body_result(cr, tl, h, t, fmt_num(self.ul_s), 'Мбит/с', TEXT, T.ul_fail)

    # ── график ──
    def _body_graph(self, cr, tl, h, t):
        T = self.test
        w = tl.w
        g = ease_out_cubic(tl.grow)
        dl, ul = list(T.dl_hist), list(T.ul_hist)

        # легенда
        for x, col, label in ((14, TEAL, 'вход'), (62, MAUVE, 'исход')):
            cr.set_source_rgba(*col, 0.95)
            cr.new_sub_path()
            cr.arc(x, 17, 3, 0, 2 * math.pi)
            cr.fill()
            put_text(cr, label, x + 8, 11, 9.5, SUBTEXT, 0.75)
        peak = max([0.0] + dl + ul)
        if peak > 0:
            put_text(cr, f'пик {fmt_num(peak)} Мбит/с', w - 12, 11, 9.5, SUBTEXT, 0.60, align='r')

        gx, gy, gw, gh = 12, 34, w - 24, 58
        for i in range(4):                                   # сетка
            cr.set_source_rgba(1, 1, 1, 0.05 if i < 3 else 0.09)
            cr.rectangle(gx, gy + gh * i / 3.0 - (0 if i < 3 else 1), gw, 1)
            cr.fill()

        step = gw / (NSAMP - 1)

        def series(vals, col):
            if len(vals) < 2:
                return
            pts = [(gx + i * step, gy + gh - clamp(v / self.gscale) * gh * g) for i, v in enumerate(vals)]
            curve_path(cr, pts)
            cr.line_to(pts[-1][0], gy + gh)
            cr.line_to(pts[0][0], gy + gh)
            cr.close_path()
            ag = cairo.LinearGradient(0, gy, 0, gy + gh)
            ag.add_color_stop_rgba(0, *col, 0.26)
            ag.add_color_stop_rgba(1, *col, 0.0)
            cr.set_source(ag)
            cr.fill()
            cr.push_group()
            curve_path(cr, pts)
            cr.set_source_rgba(*col, 1.0)
            cr.set_line_width(6)
            cr.set_line_cap(cairo.LINE_CAP_ROUND)
            cr.stroke()
            cr.pop_group_to_source()
            cr.paint_with_alpha(0.10)
            curve_path(cr, pts)
            cr.set_source_rgba(*col, 0.95)
            cr.set_line_width(2.0)
            cr.set_line_join(cairo.LINE_JOIN_ROUND)
            cr.stroke()
            ex, ey = pts[-1]
            cr.set_source_rgba(1, 1, 1, 0.92)
            cr.new_sub_path()
            cr.arc(ex, ey, 2.2, 0, 2 * math.pi)
            cr.fill()

        series(dl, TEAL)
        series(ul, MAUVE)
        if not dl and not ul:
            put_text(cr, 'график появится во время теста', w / 2, gy + gh / 2 - 7, 10, SUBTEXT, 0.35, align='c')

    # ── низ: статус + кнопка ──
    def _body_foot(self, cr, tl, h, t):
        T = self.test
        w = tl.w
        if T.running:
            txt = {'ping': 'Измеряю пинг…', 'down': 'Скачивание…', 'up': 'Отдача…'}.get(T.phase, 'Тест…')
            draw_spinner(cr, 22, tl.h / 2, 6.5, 2.2, t, LAVENDER)
            put_text(cr, txt, 38, tl.h / 2 - 7.5, 10.5, TEXT, 0.88)
        elif T.dl_fail and T.ul_fail:
            put_text(cr, 'Нет связи с сервером', 14, tl.h / 2 - 7.5, 10.5, RED, 0.90)
        else:
            put_text(cr, 'Готово · сервер: Cloudflare', 14, tl.h / 2 - 7.5, 10.5, SUBTEXT, 0.75)

        # кнопка «Повторить»
        bx, by = w - 12 - BTN_W, 10
        hv = clamp(self.btn_hover.x, 0.0, 1.2)
        on = not T.running
        rrect(cr, bx, by, BTN_W, BTN_H, 12)
        if on:
            soft_shadow(cr, bx, by, BTN_W, BTN_H, 12, LAVENDER, 0.18 + 0.22 * hv, 8, 6)
            g = cairo.LinearGradient(bx, by, bx + BTN_W, by + BTN_H)
            g.add_color_stop_rgba(0, *mix(LAVENDER, WHITE, 0.15 + 0.15 * hv), 0.95)
            g.add_color_stop_rgba(1, *mix(MAUVE, WHITE, 0.10 * hv), 0.95)
            rrect(cr, bx, by, BTN_W, BTN_H, 12)
            cr.set_source(g)
            cr.fill()
            fg, fa = DARK, 0.92
        else:
            rrect(cr, bx, by, BTN_W, BTN_H, 12)
            cr.set_source_rgba(1, 1, 1, 0.06)
            cr.fill_preserve()
            cr.set_source_rgba(1, 1, 1, 0.08)
            cr.set_line_width(1)
            cr.stroke()
            fg, fa = SUBTEXT, 0.45

        # значок «обновить» (крутится на hover)
        cr.save()
        cr.translate(bx + 22, by + BTN_H / 2)
        cr.rotate(hv * 1.2 + (t * 3.0 if not on else 0.0))
        cr.set_source_rgba(*fg, fa)
        cr.set_line_width(1.8)
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        cr.new_sub_path()
        cr.arc(0, 0, 5.2, 0.35, 1.5 * math.pi + 0.35)
        cr.stroke()
        ax, ay = 5.2 * math.cos(0.35), 5.2 * math.sin(0.35)
        cr.move_to(ax + 3.0, ay - 0.6)
        cr.line_to(ax, ay)
        cr.line_to(ax - 0.6, ay - 3.2)
        cr.stroke()
        cr.restore()
        put_text(cr, 'Повторить' if on else 'Идёт тест', bx + 38, by + BTN_H / 2 - 7, 11.5, fg, fa, bold=True)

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


class SpeedtestPopup(Gtk.Window):

    def __init__(self):
        super().__init__(title='speedtest_popup')
        self.test = Test()
        self.card = Card(self.test)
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
                               Gdk.EventMask.LEAVE_NOTIFY_MASK)
        self.canvas.connect('draw', self._on_draw)
        self.canvas.connect('motion-notify-event', self._on_motion)
        self.canvas.connect('button-press-event', self._on_press)
        self.canvas.connect('leave-notify-event', self._on_leave)
        self.add(self.canvas)

        self.connect('key-press-event', self._on_key)
        self.connect('realize', self._on_realize)

        self._open_a = 0.0
        self._t_open = None
        self._t_close = None
        self._last = time.monotonic()
        self._last_draw = 0.0
        self._done = False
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
                self.test.start()                      # тест стартует вместе с открытием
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
        self._set_pointer(self.card.over_btn)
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

    def _on_key(self, _w, e):
        if e.keyval in (Gdk.KEY_Escape, Gdk.KEY_q):
            self.close_animated()
        elif e.keyval in (Gdk.KEY_r, Gdk.KEY_Return, Gdk.KEY_KP_Enter, Gdk.KEY_space):
            self.card.restart()
        return True


# ═════════════════════════════════════════════════════════════
#  ЗАПУСК
# ═════════════════════════════════════════════════════════════
def _pidfile():
    return os.path.join(os.environ.get('XDG_RUNTIME_DIR', tempfile.gettempdir()), 'speedtest_popup.pid')


def toggle_existing():
    """Если окно уже открыто — закрываем его и выходим (повторный клик по кнопке в waybar)."""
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

    win = SpeedtestPopup()
    win.connect('destroy', lambda *_: Gtk.main_quit())
    win.show_all()
    try:
        Gtk.main()
    finally:
        cleanup_pidfile()
