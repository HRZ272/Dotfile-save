#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
weather_popup — прогноз на 3 дня для waybar (Wayland / gtk-layer-shell)
Тот же стиль, что у widgetL / widgetM / waybar-sysinfo: один Cairo-холст, Catppuccin Mocha,
aurora-фон (подкрашивается под погоду), градиентная рамка, пружинные анимации.

  sudo pacman -S python-gtk-layer-shell python-gobject python-cairo
  (requests больше не нужен — данные берутся через urllib)

Что внутри
  • векторные анимированные иконки погоды (солнце, луна по фазе, облака, дождь, снег, гроза, туман)
  • «Сейчас»: температура, описание, влажность / ветер (со стрелкой) / видимость / давление / УФ
  • 3 дня: плавный график температуры по часам, осадки столбиками, восход / закат / луна / УФ
  • наведи мышь на график — подсветится час и покажутся осадки
  • кэш: окно открывается мгновенно со старыми данными, пока тянутся свежие
  • автообновление раз в REFRESH_SEC, клавиша r — обновить сейчас

Клавиши: Esc / q — закрыть, r — обновить. Повторный запуск = закрыть (toggle).
"""

import gi
gi.require_version('Gtk', '3.0')
gi.require_version('Gdk', '3.0')
gi.require_version('GtkLayerShell', '0.1')
gi.require_version('Pango', '1.0')
gi.require_version('PangoCairo', '1.0')
from gi.repository import Gtk, Gdk, GtkLayerShell, GLib, Pango, PangoCairo

import cairo
import datetime
import json
import math
import os
import signal
import sys
import tempfile
import threading
import time
import urllib.request


# ═════════════════════════════════════════════════════════════
#  НАСТРОЙКИ
# ═════════════════════════════════════════════════════════════
LAT          = '55.697726'
LON          = '37.321721'
WLANG        = 'ru'          # язык описаний wttr.in

ANCHOR       = 'center'      # 'center' | 'left' | 'right'
X_OFFSET     = 80            # отступ от края (только для left / right)
TOP_TARGET   = 40            # отступ сверху (под waybar)
NAMESPACE    = 'weather_popup'    # для layerrule в Hyprland (blur / ignore_alpha)

CARD_W       = 780
CARD_RADIUS  = 24
CARD_OPACITY = 0.96          # < 1 -> сквозь карточку видно blur композитора
PAD          = 16
M            = 22            # запас вокруг карточки под тень/свечение

FONT         = 'JetBrainsMono Nerd Font'

ANIM_FPS     = 60
OPEN_DUR     = 0.55
CLOSE_DUR    = 0.26
IDLE_FPS     = 30            # частота перерисовки в покое (анимированные иконки)

REFRESH_SEC  = 900           # автообновление, пока окно открыто
TOGGLE       = True          # повторный запуск закрывает окно
CACHE_PATH   = os.path.expanduser('~/.cache/weather_popup.json')

# Catppuccin Mocha
LAVENDER = (0.706, 0.745, 0.996)   # #b4befe
MAUVE    = (0.796, 0.651, 0.969)   # #cba6f7
BLUE     = (0.537, 0.706, 0.980)   # #89b4fa
SKY      = (0.537, 0.863, 0.922)   # #89dceb
TEAL     = (0.580, 0.886, 0.835)   # #94e2d5
GREEN    = (0.651, 0.890, 0.631)   # #a6e3a1
YELLOW   = (0.976, 0.886, 0.686)   # #f9e2af
PEACH    = (0.980, 0.702, 0.529)   # #fab387
RED      = (0.953, 0.545, 0.659)   # #f38ba8
TEXT     = (0.804, 0.839, 0.957)   # #cdd6f4
SUBTEXT  = (0.651, 0.678, 0.784)   # #a6adc8
TINT     = (0.130, 0.130, 0.250)
WHITE    = (1.0, 1.0, 1.0)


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


def make_layout(cr, text, size, bold=False, spacing=0.0, maxw=None, lines=1):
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
        if lines > 1:
            lay.set_height(-lines)
    lay.set_text(text, -1)
    return lay


def put_text(cr, text, x, y, size, rgb, alpha=1.0, bold=False, spacing=0.0, align='l',
             maxw=None, lines=1):
    """Рисует строку; align: l / r / c относительно x. Возвращает ширину."""
    lay = make_layout(cr, text, size, bold, spacing, maxw, lines)
    w, _h = lay.get_pixel_size()
    if align == 'r':
        x -= w
    elif align == 'c':
        x -= w / 2
    cr.set_source_rgba(rgb[0], rgb[1], rgb[2], alpha)
    cr.move_to(x, y)
    PangoCairo.show_layout(cr, lay)
    return w


# ═════════════════════════════════════════════════════════════
#  ДАННЫЕ: wttr.in → простая структура
# ═════════════════════════════════════════════════════════════
MONTHS_RU   = ['', 'янв', 'фев', 'мар', 'апр', 'мая', 'июн', 'июл', 'авг', 'сен', 'окт', 'ноя', 'дек']
WEEKDAYS_RU = ['ПОНЕДЕЛЬНИК', 'ВТОРНИК', 'СРЕДА', 'ЧЕТВЕРГ', 'ПЯТНИЦА', 'СУББОТА', 'ВОСКРЕСЕНЬЕ']
WIND_DIRS   = ['С', 'СВ', 'В', 'ЮВ', 'Ю', 'ЮЗ', 'З', 'СЗ']

# фаза луны: (освещённая доля, растущая?)
MOON = {
    'New Moon': (0.0, True),        'Waxing Crescent': (0.25, True),
    'First Quarter': (0.5, True),   'Waxing Gibbous': (0.75, True),
    'Full Moon': (1.0, True),       'Waning Gibbous': (0.75, False),
    'Last Quarter': (0.5, False),   'Waning Crescent': (0.25, False),
}

CODES_CLEAR   = {'113'}
CODES_PARTLY  = {'116'}
CODES_CLOUD   = {'119', '122'}
CODES_FOG     = {'143', '248', '260'}
CODES_THUNDER = {'200', '386', '389', '392'}
CODES_SNOW    = {'227', '230', '323', '326', '329', '332', '335', '338', '368', '371', '395'}
CODES_SLEET   = {'179', '182', '185', '281', '284', '311', '314', '317', '320', '350',
                 '362', '365', '374', '377'}
CODES_RAIN    = {'176', '263', '266', '293', '296', '299', '302', '305', '308', '353', '356', '359'}


def icon_kind(code, night=False):
    code = str(code)
    if code in CODES_CLEAR:
        return 'clear_night' if night else 'clear'
    if code in CODES_PARTLY:
        return 'partly_night' if night else 'partly'
    if code in CODES_FOG:
        return 'fog'
    if code in CODES_THUNDER:
        return 'thunder'
    if code in CODES_SNOW:
        return 'snow'
    if code in CODES_SLEET:
        return 'sleet'
    if code in CODES_RAIN:
        return 'rain'
    return 'cloud'


COND_COLOR = {
    'clear': PEACH, 'partly': YELLOW, 'cloud': LAVENDER, 'fog': SUBTEXT, 'rain': BLUE,
    'sleet': SKY, 'snow': mix(SKY, WHITE, 0.4), 'thunder': MAUVE,
    'clear_night': LAVENDER, 'partly_night': LAVENDER,
}


def wind_dir(deg):
    return WIND_DIRS[int(round(float(deg) / 45)) % 8]


def parse12(s):
    """'08:13 AM' → (минуты от полуночи, '08:13')."""
    try:
        t = datetime.datetime.strptime(s.strip(), '%I:%M %p')
        return t.hour * 60 + t.minute, t.strftime('%H:%M')
    except ValueError:
        return None, s.strip()


def _desc(item):
    v = item.get('lang_' + WLANG)
    return (v[0]['value'] if v else item['weatherDesc'][0]['value']).strip()


def parse(data):
    """Сырой JSON wttr.in → компактный словарь для отрисовки. Бросает исключение при кривых данных."""
    cur = data['current_condition'][0]
    days = []
    for d in data['weather'][:3]:
        astro = d['astronomy'][0]
        hours = []
        for h in d['hourly']:
            hours.append({
                'h': int(h['time']) // 100,
                't': int(float(h['tempC'])),
                'p': float(h.get('precipMM') or 0),
                'code': str(h.get('weatherCode', '113')),
            })
        mid = d['hourly'][4] if len(d['hourly']) > 4 else d['hourly'][len(d['hourly']) // 2]
        sr_min, sr = parse12(astro['sunrise'])
        ss_min, ss = parse12(astro['sunset'])
        days.append({
            'date': datetime.date.fromisoformat(d['date']),
            'max': int(float(d['maxtempC'])), 'min': int(float(d['mintempC'])),
            'kind': icon_kind(mid.get('weatherCode', '113')),
            'desc': _desc(mid),
            'hours': hours,
            'sunrise': sr, 'sunset': ss, 'sr_min': sr_min, 'ss_min': ss_min,
            'moon': astro.get('moon_phase', ''),
            'uv': float(d.get('uvIndex') or 0),
            'precip': sum(x['p'] for x in hours),
        })
    if not days:
        raise ValueError('пустой прогноз')

    d0 = days[0]
    now = datetime.datetime.now()
    nmin = now.hour * 60 + now.minute
    night = bool(d0['sr_min'] is not None and d0['ss_min'] is not None
                 and (nmin < d0['sr_min'] or nmin > d0['ss_min']))
    code = str(cur.get('weatherCode', '113'))
    c = {
        'temp': int(float(cur['temp_C'])), 'feels': int(float(cur['FeelsLikeC'])),
        'kind': icon_kind(code, night), 'desc': _desc(cur),
        'humid': int(float(cur['humidity'])), 'wspd': int(float(cur['windspeedKmph'])),
        'wdeg': float(cur.get('winddirDegree', 0)), 'wdir': wind_dir(cur.get('winddirDegree', 0)),
        'vis': int(float(cur['visibility'])), 'pres': int(float(cur['pressure'])),
        'uv': float(cur.get('uvIndex') or d0['uv']),
    }
    return {'cur': c, 'days': days}


def fetch_json():
    url = f'https://wttr.in/{LAT},{LON}?format=j1&lang={WLANG}'
    req = urllib.request.Request(url, headers={'User-Agent': 'curl/8.0'})
    with urllib.request.urlopen(req, timeout=12) as r:
        return json.loads(r.read().decode('utf-8'))


class Source:
    """Загрузка прогноза в фоне + кэш на диске."""

    def __init__(self):
        self.fc = None
        self.updated = 0.0
        self.err = None
        self.loading = False
        self._load_cache()
        self.refresh()

    def _load_cache(self):
        try:
            with open(CACHE_PATH, encoding='utf-8') as f:
                self.fc = parse(json.load(f))
            self.updated = os.path.getmtime(CACHE_PATH)
        except Exception:
            self.fc = None

    def refresh(self):
        if self.loading:
            return
        self.loading = True
        threading.Thread(target=self._work, daemon=True).start()

    def _work(self):
        try:
            data = fetch_json()
            fc = parse(data)
            try:
                os.makedirs(os.path.dirname(CACHE_PATH), exist_ok=True)
                with open(CACHE_PATH, 'w', encoding='utf-8') as f:
                    json.dump(data, f)
            except OSError:
                pass
            self.fc = fc
            self.updated = time.time()
            self.err = None
        except Exception as exc:
            self.err = str(exc) or exc.__class__.__name__
        finally:
            self.loading = False


# ── форматирование ──
def t_str(v):
    v = int(round(v))
    if v == 0:
        return '0°'
    return f'+{v}°' if v > 0 else f'−{-v}°'


def day_label(i, date):
    if i == 0:
        return 'СЕГОДНЯ'
    if i == 1:
        return 'ЗАВТРА'
    return WEEKDAYS_RU[date.weekday()]


TEMP_STOPS = ((-25, BLUE), (-8, SKY), (2, TEAL), (12, GREEN), (20, YELLOW), (27, PEACH), (34, RED))

def temp_col(v):
    if v <= TEMP_STOPS[0][0]:
        return TEMP_STOPS[0][1]
    for (a, ca), (b, cb) in zip(TEMP_STOPS, TEMP_STOPS[1:]):
        if v <= b:
            return mix(ca, cb, (v - a) / (b - a))
    return TEMP_STOPS[-1][1]


def uv_col(u):
    return GREEN if u < 3 else YELLOW if u < 6 else PEACH if u < 8 else RED


# ═════════════════════════════════════════════════════════════
#  ИКОНКИ ПОГОДЫ (вокруг (0, 0), размер ≈ ±20, анимированные)
# ═════════════════════════════════════════════════════════════
def _sun(cr, t, s=1.0, ox=0.0, oy=0.0):
    cr.save()
    cr.translate(ox, oy)
    cr.scale(s, s)
    rg = cairo.RadialGradient(0, 0, 2, 0, 0, 24)
    rg.add_color_stop_rgba(0, *YELLOW, 0.34)
    rg.add_color_stop_rgba(1, *YELLOW, 0.0)
    cr.set_source(rg)
    cr.new_sub_path()
    cr.arc(0, 0, 24, 0, 2 * math.pi)
    cr.fill()
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_width(2.0)
    spin = t * 0.35
    for k in range(8):
        a = spin + k * math.pi / 4
        cr.set_source_rgba(*YELLOW, 0.92)
        cr.move_to(math.cos(a) * 10.5, math.sin(a) * 10.5)
        cr.line_to(math.cos(a) * 14.0, math.sin(a) * 14.0)
        cr.stroke()
    g = cairo.LinearGradient(0, -7, 0, 7)
    g.add_color_stop_rgba(0, *mix(YELLOW, WHITE, 0.3), 1)
    g.add_color_stop_rgba(1, *PEACH, 1)
    cr.set_source(g)
    cr.new_sub_path()
    cr.arc(0, 0, 7, 0, 2 * math.pi)
    cr.fill()
    cr.restore()


def _moon(cr, phase, r=11.0, ox=0.0, oy=0.0, glow=True):
    """Луна: тёмный диск + освещённая часть по фазе (вектором)."""
    f, wax = MOON.get(phase, (1.0, True))
    cr.save()
    cr.translate(ox, oy)
    if glow:
        rg = cairo.RadialGradient(0, 0, r * 0.5, 0, 0, r * 2.3)
        rg.add_color_stop_rgba(0, *LAVENDER, 0.24)
        rg.add_color_stop_rgba(1, *LAVENDER, 0.0)
        cr.set_source(rg)
        cr.new_sub_path()
        cr.arc(0, 0, r * 2.3, 0, 2 * math.pi)
        cr.fill()
    cr.new_sub_path()
    cr.arc(0, 0, r, 0, 2 * math.pi)
    cr.set_source_rgba(0.20, 0.21, 0.32, 0.95)
    cr.fill_preserve()
    cr.set_source_rgba(*SUBTEXT, 0.45)
    cr.set_line_width(1.0)
    cr.stroke()
    if f > 0.02:
        cr.save()
        if not wax:
            cr.scale(-1, 1)
        k = 1 - 2 * f
        rr = r - 0.5
        cr.new_sub_path()
        cr.arc(0, 0, rr, -math.pi / 2, math.pi / 2)        # правая полуокружность сверху вниз
        if abs(k) < 0.03:
            cr.close_path()
        else:
            cr.save()
            cr.scale(abs(k), 1)
            if k > 0:
                cr.arc_negative(0, 0, rr, math.pi / 2, -math.pi / 2)
            else:
                cr.arc(0, 0, rr, math.pi / 2, 3 * math.pi / 2)
            cr.restore()
            cr.close_path()
        cr.set_source_rgba(*mix(TEXT, YELLOW, 0.18), 0.97)
        cr.fill()
        cr.restore()
    cr.restore()


def _cloud(cr, s=1.0, ox=0.0, oy=0.0, alpha=1.0, tone=None):
    tone = tone or mix(TEXT, LAVENDER, 0.25)
    cr.save()
    cr.translate(ox, oy)
    cr.scale(s, s)
    cr.new_sub_path()
    cr.arc(-8, 3, 7, 0, 2 * math.pi)
    cr.new_sub_path()
    cr.arc(-0.5, -2.5, 9, 0, 2 * math.pi)
    cr.new_sub_path()
    cr.arc(9, 2, 6.5, 0, 2 * math.pi)
    rrect(cr, -9, 3, 18, 7, 3.5)
    g = cairo.LinearGradient(0, -12, 0, 10)
    g.add_color_stop_rgba(0, *mix(tone, WHITE, 0.45), alpha)
    g.add_color_stop_rgba(1, *mix(tone, LAVENDER, 0.35), alpha)
    cr.set_source(g)
    cr.fill()
    cr.restore()


def _drops(cr, t, mode):
    """Падающие капли / снежинки под облаком. mode: rain | snow | sleet."""
    n = 3
    for i in range(n):
        ph = (t * 1.25 + i / n) % 1.0
        x = -6 + i * 6.0 - ph * 2.4
        y = 9 + ph * 9.0
        a = math.sin(math.pi * ph)
        as_snow = mode == 'snow' or (mode == 'sleet' and i % 2 == 1)
        if as_snow:
            cr.set_source_rgba(*WHITE, 0.92 * a)
            cr.new_sub_path()
            cr.arc(x + 1.6 * math.sin(t * 2.0 + i * 2.1), y, 1.5, 0, 2 * math.pi)
            cr.fill()
        else:
            cr.set_source_rgba(*SKY, 0.95 * a)
            cr.set_line_width(1.9)
            cr.set_line_cap(cairo.LINE_CAP_ROUND)
            cr.move_to(x, y)
            cr.line_to(x - 1.6, y + 4.2)
            cr.stroke()


def draw_icon(cr, kind, t, phase='Full Moon'):
    """Анимированная иконка погоды вокруг (0, 0)."""
    if kind == 'clear':
        _sun(cr, t)
    elif kind == 'clear_night':
        _moon(cr, phase, 11.5)
    elif kind == 'partly':
        _sun(cr, t, 0.78, -6, -6)
        _cloud(cr, 1.0, 3, 4)
    elif kind == 'partly_night':
        _moon(cr, phase, 8.5, -6, -6)
        _cloud(cr, 1.0, 3, 4)
    elif kind == 'cloud':
        _cloud(cr, 0.9, 6, -6, 0.55, mix(SUBTEXT, LAVENDER, 0.3))
        _cloud(cr, 1.15, -1, 3)
    elif kind == 'fog':
        _cloud(cr, 0.95, 0, -7, 0.9)
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        cr.set_line_width(2.2)
        for i in range(3):
            off = 3.0 * math.sin(t * 0.8 + i * 1.7)
            cr.set_source_rgba(*mix(SUBTEXT, TEXT, 0.35), 0.62)
            cr.move_to(-12 + off, 8 + i * 4.6)
            cr.line_to(12 + off, 8 + i * 4.6)
            cr.stroke()
    elif kind in ('rain', 'snow', 'sleet'):
        tone = mix(SUBTEXT, LAVENDER, 0.35) if kind == 'rain' else None
        _cloud(cr, 1.1, 0, -4, 1.0, tone)
        _drops(cr, t, kind)
    elif kind == 'thunder':
        _cloud(cr, 1.1, 0, -5, 1.0, mix(SUBTEXT, MAUVE, 0.45))
        flick = 1.0 if (t % 2.2) < 0.18 else 0.80
        cr.move_to(2.5, 4)
        cr.line_to(-3.5, 13)
        cr.line_to(0.2, 13)
        cr.line_to(-2.5, 21)
        cr.line_to(5, 10.5)
        cr.line_to(1.4, 10.5)
        cr.close_path()
        cr.set_source_rgba(*YELLOW, flick)
        cr.fill()
    else:
        _cloud(cr, 1.15)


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


# ── мини-иконки футера ──
def mini_sun(cr, x, y, rising, rgb):
    cr.save()
    cr.translate(x, y)
    cr.set_source_rgba(*rgb, 0.95)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    cr.set_line_width(1.5)
    cr.move_to(-6, 3.2)
    cr.line_to(6, 3.2)
    cr.stroke()
    cr.new_sub_path()
    cr.arc(0, 3.2, 3.6, math.pi, 2 * math.pi)
    cr.fill()
    cr.move_to(0, -7)
    cr.line_to(0, -3)
    if rising:
        cr.move_to(-2, -5)
        cr.line_to(0, -7.2)
        cr.line_to(2, -5)
    else:
        cr.move_to(-2, -5.2)
        cr.line_to(0, -3)
        cr.line_to(2, -5.2)
    cr.stroke()
    cr.restore()


def mini_drop(cr, x, y, rgb):
    cr.save()
    cr.translate(x, y)
    cr.set_source_rgba(*rgb, 0.95)
    cr.move_to(0, -5)
    cr.curve_to(0.5, -3, 3.2, -0.6, 3.2, 1.6)
    cr.arc(0, 1.6, 3.2, 0, math.pi)
    cr.curve_to(-3.2, -0.6, -0.5, -3, 0, -5)
    cr.close_path()
    cr.fill()
    cr.restore()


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


# ═════════════════════════════════════════════════════════════
#  РАСКЛАДКА
# ═════════════════════════════════════════════════════════════
HEAD_H = 68
GAP    = 9
FULL_W = CARD_W - 2 * PAD
CUR_H  = 104
DAY_H  = 252
DAY_W  = (FULL_W - 2 * GAP) / 3
CARD_H = HEAD_H + CUR_H + GAP + DAY_H + PAD

# внутри блока дня
D_HEAD   = 36
SUM_Y    = 40
LBL_Y    = 110      # подписи температур над точками
PLOT_TOP = 128
PLOT_H   = 46
HR_Y     = PLOT_TOP + PLOT_H + 8
BAR_BASE = 212
BAR_H    = 12
FOOT_DIV = 224
FOOT_Y   = 233
CH_X0    = 20
CH_STEP  = (DAY_W - 2 * CH_X0) / 7


class Tile:
    def __init__(self, tid, kind, x, y, w, h, idx=0):
        self.id, self.kind, self.idx = tid, kind, idx
        self.x, self.y, self.w, self.h = x, y, w, h
        self.hover = Spring(0.0, 230.0, 22.0)
        self.enter = 0.0          # каскадное появление 0..1
        self.grow = 0.0           # «вырастание» графика 0..1


def build_tiles():
    tiles = [Tile('cur', 'cur', PAD, HEAD_H, FULL_W, CUR_H)]
    y = HEAD_H + CUR_H + GAP
    for i in range(3):
        tiles.append(Tile(f'd{i}', 'day', PAD + i * (DAY_W + GAP), y, DAY_W, DAY_H, i))
    return tiles


# ═════════════════════════════════════════════════════════════
#  КАРТОЧКА
# ═════════════════════════════════════════════════════════════
class Card:
    def __init__(self, src):
        self.src = src
        self.fc = None
        self.t0 = time.monotonic()
        self.t_open = None
        self.t_data = None
        self.tiles = build_tiles()
        self.hov = None
        self.mx = self.my = -1.0
        self.tint = mix(LAVENDER, WHITE, 0.2)
        self.tint_t = self.tint
        self.last_refresh = time.monotonic()

    def start_open(self, now):
        self.t_open = now

    def update(self, dt, now):
        fc = self.src.fc
        if fc is not self.fc:
            first = self.fc is None
            self.fc = fc
            if first and fc is not None:
                self.t_data = now
            if fc is not None:
                self.tint_t = COND_COLOR.get(fc['cur']['kind'], LAVENDER)
        k = min(1.0, dt * 2.5)
        self.tint = mix(self.tint, self.tint_t, k)

        if now - self.last_refresh > REFRESH_SEC:
            self.last_refresh = now
            self.src.refresh()

        if self.t_open is not None and self.t_data is not None:
            el = now - max(self.t_open, self.t_data)
        else:
            el = -1.0
        for i, tl in enumerate(self.tiles):
            tl.enter = clamp((el - 0.10 - i * 0.08) / 0.38)
            tl.grow = clamp((el - 0.28 - i * 0.08) / 0.75)
            tl.hover.t = 1.0 if tl is self.hov else 0.0
            tl.hover.update(dt)

    def busy(self, now):
        if self.fc is None or self.src.loading:
            return True
        for tl in self.tiles:
            if tl.enter < 1.0 or tl.grow < 1.0 or not tl.hover.settled:
                return True
        return False

    def refresh(self):
        self.last_refresh = time.monotonic()
        self.src.refresh()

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

    # ── отрисовка ──
    def draw(self, cr, now):
        t = now - self.t0
        W, H = CARD_W, CARD_H
        soft_shadow(cr, 0, 5, W, H, CARD_RADIUS, (0, 0, 0), 0.50, 15, 9)
        soft_shadow(cr, 0, 0, W, H, CARD_RADIUS, mix(LAVENDER, self.tint, 0.5), 0.15, 13, 8)

        cr.save()
        rrect(cr, 0, 0, W, H, CARD_RADIUS)
        cr.clip()
        self._draw_bg(cr, t)
        self._draw_header(cr, t)
        if self.fc is not None:
            for tl in self.tiles:
                self._draw_tile(cr, tl, now, t)
        else:
            self._draw_state(cr, t)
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

        tn = self.tint
        blobs = (
            (W * (0.14 + 0.14 * math.sin(t * 0.31)),       H * (0.20 + 0.14 * math.cos(t * 0.23)),       300, LAVENDER, 0.21),
            (W * (0.90 + 0.10 * math.cos(t * 0.27 + 1.0)), H * (0.92 + 0.06 * math.sin(t * 0.19)),       330, MAUVE,    0.18),
            (W * (0.60 + 0.20 * math.sin(t * 0.17 + 2.0)), H * (0.45 + 0.25 * math.cos(t * 0.21 + 0.5)), 230, tn,       0.10),
            (W * (0.22 + 0.10 * math.sin(t * 0.22)),       H * (0.78 + 0.08 * math.cos(t * 0.26)),       200, tn,       0.07),
        )
        for cx, cy, r, col, a in blobs:
            rg = cairo.RadialGradient(cx, cy, 0, cx, cy, r)
            rg.add_color_stop_rgba(0, *col, a)
            rg.add_color_stop_rgba(1, *col, 0.0)
            cr.set_source(rg)
            cr.paint()

        sh = cairo.RadialGradient(70, -20, 0, 70, -20, 320)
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
        # логотип: тёмное облачко с солнышком
        cr.save()
        cr.translate(x0 + s / 2, y0 + s / 2 + 1.5)
        cr.set_source_rgba(0.10, 0.10, 0.18, 0.88)
        cr.new_sub_path()
        cr.arc(5.5, -7.5, 3.2, 0, 2 * math.pi)
        cr.fill()
        _cloud(cr, 0.78, -0.5, 0.5, 0.9, (0.10, 0.10, 0.18))
        cr.restore()

        put_text(cr, 'Погода', x0 + s + 11, 13, 15, TEXT, 0.97, bold=True)

        src = self.src
        stamp = time.strftime('%H:%M', time.localtime(src.updated)) if src.updated else ''
        if src.loading:
            sub, col, al = 'обновляю…', SUBTEXT, 0.55
        elif src.err and self.fc is not None:
            sub, col, al = f'нет связи · данные от {stamp}', RED, 0.85
        elif self.fc is not None:
            sub, col, al = f'wttr.in · обновлено {stamp}', SUBTEXT, 0.55
        else:
            sub, col, al = 'wttr.in', SUBTEXT, 0.55
        sx = x0 + s + 11
        sw = put_text(cr, sub, sx, 33, 10, col, al)
        if src.loading and self.fc is not None:
            draw_spinner(cr, sx + sw + 12, 39.5, 4.2, 1.6, t, LAVENDER, 0.9)

        # подсказки клавиш
        px, py, ph = CARD_W - PAD, 22, 19
        for label, pw in (('esc', 36), ('r', 24)):
            px -= pw
            rrect(cr, px, py, pw, ph, 7)
            cr.set_source_rgba(1, 1, 1, 0.06)
            cr.fill_preserve()
            cr.set_source_rgba(1, 1, 1, 0.09)
            cr.set_line_width(1)
            cr.stroke()
            put_text(cr, label, px + pw / 2, py + 3, 10, SUBTEXT, 0.65, align='c')
            px -= 6

        dg = cairo.LinearGradient(PAD, 0, CARD_W - PAD, 0)
        dg.add_color_stop_rgba(0.0, 1, 1, 1, 0.0)
        dg.add_color_stop_rgba(0.5, 1, 1, 1, 0.12)
        dg.add_color_stop_rgba(1.0, 1, 1, 1, 0.0)
        cr.set_source(dg)
        cr.rectangle(PAD, 56, CARD_W - 2 * PAD, 1)
        cr.fill()

    def _draw_state(self, cr, t):
        """Загрузка / ошибка, пока нет данных."""
        cx = CARD_W / 2
        cy = (HEAD_H + CARD_H) / 2 - 8
        if self.src.err and not self.src.loading:
            cr.set_line_cap(cairo.LINE_CAP_ROUND)
            cr.set_line_width(3)
            cr.set_source_rgba(*RED, 0.22)
            cr.new_sub_path()
            cr.arc(cx, cy - 10, 22, 0, 2 * math.pi)
            cr.stroke()
            cr.set_source_rgba(*RED, 0.95)
            cr.move_to(cx - 7, cy - 17)
            cr.line_to(cx + 7, cy - 3)
            cr.move_to(cx + 7, cy - 17)
            cr.line_to(cx - 7, cy - 3)
            cr.stroke()
            put_text(cr, 'Не удалось получить прогноз', cx, cy + 26, 14, TEXT, 0.95, bold=True, align='c')
            lay = make_layout(cr, self.src.err, 10, maxw=520, lines=2)
            lay.set_alignment(Pango.Alignment.CENTER)
            cr.set_source_rgba(*RED, 0.75)
            cr.move_to(cx - 260, cy + 50)
            PangoCairo.show_layout(cr, lay)
            put_text(cr, 'r — повторить', cx, cy + 92, 10, SUBTEXT, 0.55, align='c')
        else:
            draw_spinner(cr, cx, cy - 6, 17, 3, t, LAVENDER)
            put_text(cr, 'Загрузка прогноза…', cx, cy + 26, 12, SUBTEXT, 0.7, align='c')

    # ── блоки ──
    def _draw_tile(self, cr, tl, now, t):
        e = ease_out_cubic(tl.enter)
        if e <= 0.002:
            return
        h = clamp(tl.hover.x, 0.0, 1.2)
        grouped = e < 0.999
        if grouped:
            cr.push_group()
        cr.save()
        cr.translate(tl.x, tl.y + (1 - e) * 14)
        acc = self._acc(tl)
        self._frame(cr, tl, acc, h)
        if tl.kind == 'cur':
            self._body_cur(cr, tl, acc, h, t)
        else:
            self._body_day(cr, tl, acc, h, now, t)
        cr.restore()
        if grouped:
            cr.pop_group_to_source()
            cr.paint_with_alpha(e)

    def _acc(self, tl):
        kind = self.fc['cur']['kind'] if tl.kind == 'cur' else self.fc['days'][tl.idx]['kind']
        return COND_COLOR.get(kind, LAVENDER)

    def _frame(self, cr, tl, acc, h):
        w, hh = tl.w, tl.h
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

    # ── «Сейчас» ──
    def _body_cur(self, cr, tl, acc, h, t):
        c = self.fc['cur']
        d0 = self.fc['days'][0]

        # ореол + иконка
        rg = cairo.RadialGradient(58, 52, 4, 58, 52, 52)
        rg.add_color_stop_rgba(0, *acc, 0.20 + 0.08 * h)
        rg.add_color_stop_rgba(1, *acc, 0.0)
        cr.set_source(rg)
        cr.new_sub_path()
        cr.arc(58, 52, 52, 0, 2 * math.pi)
        cr.fill()
        cr.save()
        cr.translate(58, 52)
        cr.scale(1.9, 1.9)
        draw_icon(cr, c['kind'], t, d0['moon'])
        cr.restore()

        # температура и описание
        put_text(cr, 'СЕЙЧАС', 116, 11, 9, SUBTEXT, 0.50, bold=True, spacing=1.6)
        put_text(cr, t_str(c['temp']), 114, 22, 34, temp_col(c['temp']), 0.98, bold=True)
        put_text(cr, c['desc'], 116, 70, 13, TEXT, 0.92, bold=True, maxw=228)
        put_text(cr, f"ощущается {t_str(c['feels'])}", 116, 87, 10, SUBTEXT, 0.65)

        # плитки показателей
        cells = (
            ('ВЛАЖНОСТЬ', f"{c['humid']}", '%', TEXT),
            ('ВЕТЕР', f"{c['wspd']}", f"км/ч {c['wdir']}", TEXT),
            ('ВИДИМОСТЬ', f"{c['vis']}", 'км', TEXT),
            ('ДАВЛЕНИЕ', f"{c['pres']}", 'гПа', TEXT),
            ('УФ-ИНДЕКС', f"{c['uv']:.0f}", 'индекс', uv_col(c['uv'])),
        )
        x0, cw = 352, 76
        for i, (lab, val, unit, vcol) in enumerate(cells):
            cx = x0 + i * cw
            if i:
                dg = cairo.LinearGradient(0, 20, 0, 84)
                dg.add_color_stop_rgba(0, 1, 1, 1, 0.0)
                dg.add_color_stop_rgba(0.5, 1, 1, 1, 0.10)
                dg.add_color_stop_rgba(1, 1, 1, 1, 0.0)
                cr.set_source(dg)
                cr.rectangle(cx, 20, 1, 64)
                cr.fill()
            mid = cx + cw / 2
            put_text(cr, lab, mid, 24, 8, SUBTEXT, 0.55, bold=True, spacing=0.6, align='c')
            put_text(cr, val, mid, 40, 17, vcol, 0.98, bold=True, align='c')
            put_text(cr, unit, mid, 64, 9, SUBTEXT, 0.62, align='c')
            if lab == 'ВЕТЕР':          # стрелка: куда дует ветер
                cr.save()
                cr.translate(cx + cw - 12, 29)
                cr.rotate(math.radians(c['wdeg'] + 180) + 0.10 * math.sin(t * 1.6))
                cr.move_to(0, -4.6)
                cr.line_to(3.2, 3.4)
                cr.line_to(0, 1.6)
                cr.line_to(-3.2, 3.4)
                cr.close_path()
                cr.set_source_rgba(*mix(SKY, WHITE, 0.2), 0.9)
                cr.fill()
                cr.restore()

    # ── блок дня ──
    def _body_day(self, cr, tl, acc, h, now, t):
        day = self.fc['days'][tl.idx]
        g = ease_out_cubic(tl.grow)
        w = tl.w

        # шапка: плитка с числом + название дня + дата
        bs, bx, by = 22, 10, 8
        ig = cairo.LinearGradient(bx, by, bx, by + bs)
        ig.add_color_stop_rgba(0, *acc, 0.34 + 0.18 * h)
        ig.add_color_stop_rgba(1, *acc, 0.12 + 0.10 * h)
        rrect(cr, bx, by, bs, bs, 8)
        cr.set_source(ig)
        cr.fill_preserve()
        cr.set_source_rgba(*acc, 0.30 + 0.35 * h)
        cr.set_line_width(1)
        cr.stroke()
        put_text(cr, str(day['date'].day), bx + bs / 2, by + 4.5, 11, mix(acc, WHITE, 0.6), 0.98,
                 bold=True, align='c')
        put_text(cr, day_label(tl.idx, day['date']), bx + bs + 9, 12, 10.5, TEXT, 0.92,
                 bold=True, spacing=1.2)
        put_text(cr, f"{day['date'].day} {MONTHS_RU[day['date'].month]}", w - 12, 12, 10, SUBTEXT, 0.60,
                 align='r')

        # иконка + температуры + описание
        cr.save()
        cr.translate(38, 72)
        cr.scale(1.5, 1.5)
        draw_icon(cr, day['kind'], t, day['moon'])
        cr.restore()
        x = 78
        w1 = put_text(cr, f"▲ {t_str(day['max'])}", x, SUM_Y + 4, 14, RED, 0.98, bold=True)
        put_text(cr, f"▼ {t_str(day['min'])}", x + w1 + 12, SUM_Y + 4, 14, SKY, 0.98, bold=True)
        put_text(cr, day['desc'], x, SUM_Y + 30, 10.5, TEXT, 0.85, maxw=w - x - 12, lines=2)

        # график, осадки, футер
        self._chart(cr, tl, day, g, h, t)
        self._footer(cr, tl, day)

    def _chart(self, cr, tl, day, g, h, t):
        hrs = day['hours']
        n = len(hrs)
        xs = [CH_X0 + i * CH_STEP for i in range(n)]
        vals = [x['t'] for x in hrs]
        lo, hi = min(vals), max(vals)
        if hi - lo < 4:
            mid = (hi + lo) / 2
            lo, hi = mid - 2, mid + 2
        base = PLOT_TOP + PLOT_H
        ys = [base - (v - lo) / (hi - lo) * PLOT_H * g for v in vals]
        pts = list(zip(xs, ys))

        # наведение: ближайший час
        hidx = None
        if self.hov is tl:
            ly = self.my - tl.y
            if LBL_Y - 8 <= ly <= BAR_BASE + 6:
                hidx = min(range(n), key=lambda i: abs(xs[i] - (self.mx - tl.x)))
        now_idx = None
        if tl.idx == 0:
            now = datetime.datetime.now()
            now_idx = min(range(n), key=lambda i: abs(hrs[i]['h'] - (now.hour + now.minute / 60)))

        # направляющая
        if hidx is not None:
            cr.set_source_rgba(1, 1, 1, 0.09)
            cr.rectangle(xs[hidx] - 0.5, LBL_Y - 4, 1, BAR_BASE - LBL_Y + 4)
            cr.fill()

        # заливка под кривой
        top_col = temp_col(max(vals))
        curve_path(cr, pts)
        cr.line_to(xs[-1], base)
        cr.line_to(xs[0], base)
        cr.close_path()
        ag = cairo.LinearGradient(0, PLOT_TOP, 0, base)
        ag.add_color_stop_rgba(0, *top_col, 0.26 * g)
        ag.add_color_stop_rgba(1, *top_col, 0.0)
        cr.set_source(ag)
        cr.fill()

        # линия: градиент по цвету температуры + свечение
        lg = cairo.LinearGradient(xs[0], 0, xs[-1], 0)
        for i in range(n):
            lg.add_color_stop_rgba(i / (n - 1), *temp_col(vals[i]), 0.95)
        cr.set_line_cap(cairo.LINE_CAP_ROUND)
        cr.set_line_join(cairo.LINE_JOIN_ROUND)
        for wdt, al in ((6.0, 0.10), (2.0, 1.0)):
            cr.push_group()
            curve_path(cr, pts)
            cr.set_source(lg)
            cr.set_line_width(wdt)
            cr.stroke()
            cr.pop_group_to_source()
            cr.paint_with_alpha(al)

        # точки, подписи, часы, осадки
        maxmm = max(3.0, max(x['p'] for x in hrs))
        for i, hr in enumerate(hrs):
            x, y = pts[i]
            col = temp_col(vals[i])
            hot = (i == hidx)
            cr.set_source_rgba(*col, 0.95)
            cr.new_sub_path()
            cr.arc(x, y, 3.3 if hot else 2.5, 0, 2 * math.pi)
            cr.fill()
            cr.set_source_rgba(1, 1, 1, 0.9)
            cr.new_sub_path()
            cr.arc(x, y, 1.0, 0, 2 * math.pi)
            cr.fill()
            if i == now_idx and hidx is None:
                cr.set_source_rgba(*col, 0.60)
                cr.set_line_width(1.2)
                cr.new_sub_path()
                cr.arc(x, y, 5.2 + 1.6 * math.sin(t * 3.0), 0, 2 * math.pi)
                cr.stroke()
            put_text(cr, t_str(vals[i]), x, y - 17, 8.5, TEXT if (hot or i == now_idx) else SUBTEXT,
                     (0.98 if hot else 0.85) * g, bold=hot or i == now_idx, align='c')
            put_text(cr, f"{hr['h']:02d}", x, HR_Y, 8.5, TEXT if hot else SUBTEXT, 0.95 if hot else 0.50,
                     bold=hot, align='c')

            mm = hr['p']
            snowy = icon_kind(hr['code']) in ('snow', 'sleet')
            pcol = mix(LAVENDER, WHITE, 0.55) if snowy else SKY
            rrect(cr, x - 5, BAR_BASE - 2, 10, 2, 1)
            cr.set_source_rgba(1, 1, 1, 0.07)
            cr.fill()
            if mm > 0.05:
                bh = max(3.0, mm / maxmm * BAR_H) * g
                rrect(cr, x - 5, BAR_BASE - bh, 10, bh, 3)
                cr.set_source_rgba(*pcol, 0.90 if hot else 0.68)
                cr.fill()
                if hot:
                    put_text(cr, f'{mm:.1f}', x, BAR_BASE - bh - 12, 8, pcol, 0.98, bold=True, align='c')

    def _footer(self, cr, tl, day):
        w = tl.w
        dg = cairo.LinearGradient(12, 0, w - 12, 0)
        dg.add_color_stop_rgba(0.0, 1, 1, 1, 0.0)
        dg.add_color_stop_rgba(0.5, 1, 1, 1, 0.10)
        dg.add_color_stop_rgba(1.0, 1, 1, 1, 0.0)
        cr.set_source(dg)
        cr.rectangle(12, FOOT_DIV, w - 24, 1)
        cr.fill()

        cy = FOOT_Y + 6
        mini_sun(cr, 19, cy + 1, True, YELLOW)
        put_text(cr, day['sunrise'], 29, FOOT_Y, 9, TEXT, 0.80)
        mini_sun(cr, 80, cy + 1, False, PEACH)
        put_text(cr, day['sunset'], 90, FOOT_Y, 9, TEXT, 0.80)
        _moon(cr, day['moon'], 6.0, 133, cy, glow=False)
        mini_drop(cr, 154, cy, SKY)
        mm = day['precip']
        put_text(cr, f'{mm:.1f} мм' if mm >= 0.05 else 'сухо', 163, FOOT_Y, 9, TEXT, 0.80)
        put_text(cr, f"UV {day['uv']:.0f}", w - 12, FOOT_Y, 9, uv_col(day['uv']), 0.95, bold=True, align='r')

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


class WeatherPopup(Gtk.Window):

    def __init__(self):
        super().__init__(title='weather_popup')
        self.src = Source()
        self.card = Card(self.src)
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
        if e.button == 3:
            self.close_animated()
        return True

    def _on_key(self, _w, e):
        if e.keyval in (Gdk.KEY_Escape, Gdk.KEY_q):
            self.close_animated()
        elif e.keyval == Gdk.KEY_r:
            self.card.refresh()
        return True


# ═════════════════════════════════════════════════════════════
#  ЗАПУСК
# ═════════════════════════════════════════════════════════════
def _pidfile():
    return os.path.join(os.environ.get('XDG_RUNTIME_DIR', tempfile.gettempdir()), 'weather_popup.pid')


def toggle_existing():
    """Если окно уже открыто — закрываем его и выходим (удобно для бинда на SUPER+X)."""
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

    win = WeatherPopup()
    win.connect('destroy', lambda *_: Gtk.main_quit())
    win.show_all()
    try:
        Gtk.main()
    finally:
        cleanup_pidfile()
