#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Помощник для quickshell-music. Живёт, только пока открыт попап.

  stdout (по JSON-строке):
    {"t":"bars","v":[...]}                       — спектр 0..1, ~30 раз/с
    {"t":"art","url":..,"file":..,"acc":[r,g,b],"acc2":[..],"tint":[..]}   — обложка + палитра
    {"t":"vol","state":"streams|none|nopactl","v":0..1|null}               — громкость потоков (pactl)
  stdin (команды):
    art <url>      — скачать обложку, посчитать палитру
    playing 0|1    — нужен для процедурного спектра, если cava нет
    vol <0..1>     — выставить громкость потокам Chromium/Yandex
    quit

  sudo pacman -S python-gobject playerctl pipewire-pulse cava(опционально)
"""
import colorsys
import glob
import json
import math
import os
import shutil
import signal
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
from urllib.parse import unquote, urlparse

try:
    import gi
    gi.require_version('GdkPixbuf', '2.0')
    from gi.repository import GdkPixbuf
    HAVE_GI = True
except Exception:
    HAVE_GI = False

# ═════════ НАСТРОЙКИ ═════════
ART            = 108          # размер обложки в карточке (рендерим x2)
BARS           = 34
EMIT_FPS       = 30
USE_CAVA       = True
SPECTRUM_ALL   = True         # спектр со ВСЕГО системного звука
SPECTRUM_SENS  = 1000
SPECTRUM_CURVE = 0.45
SPECTRUM_MAX_SINKS = 4
PA_VOLUME      = True
VOLUME_APPS    = ('chromium', 'yandex')

DEFAULT_THEME = {
    'acc':  (0.706, 0.745, 0.996),
    'acc2': (0.796, 0.651, 0.969),
    'tint': (0.130, 0.130, 0.250),
}

_out_lock = threading.Lock()


def emit(obj):
    line = json.dumps(obj, separators=(',', ':'))
    with _out_lock:
        try:
            sys.stdout.write(line + '\n')
            sys.stdout.flush()
        except (BrokenPipeError, OSError):
            os._exit(0)


def clamp(x, a=0.0, b=1.0):
    return a if x < a else b if x > b else x


def _run(args, timeout=2.0):
    try:
        r = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
        return r.stdout if r.returncode == 0 else ''
    except Exception:
        return ''


HAVE_PACTL = shutil.which('pactl') is not None


# ═════════ pactl: громкость потоков ═════════
def pa_streams():
    """[(id, громкость 0..1, mute)] · None — pactl недоступен · [] — подходящих потоков нет."""
    if not (PA_VOLUME and HAVE_PACTL):
        return None
    out = _run(['pactl', '--format=json', 'list', 'sink-inputs'], timeout=2.5)
    if not out:
        return None
    try:
        items = json.loads(out)
    except ValueError:
        return None
    res = []
    for it in items:
        pr = it.get('properties') or {}
        hay = ' '.join(str(pr.get(k, '')) for k in
                       ('application.name', 'application.process.binary')).lower()
        if not any(a in hay for a in VOLUME_APPS):
            continue
        vols = [c.get('value', 0) for c in (it.get('volume') or {}).values() if isinstance(c, dict)]
        if not vols:
            continue
        res.append((it.get('index'), clamp(max(vols) / 65536.0), bool(it.get('mute'))))
    return res


def pa_apply(v, streams):
    pct = '%d%%' % round(clamp(v) * 100)
    for sid, _vol, muted in streams:
        _run(['pactl', 'set-sink-input-volume', str(sid), pct])
        if muted and v > 0.001:
            _run(['pactl', 'set-sink-input-mute', str(sid), '0'])


class Volume:
    def __init__(self):
        self.pending = None            # то, что нужно применить
        self.wait_stream = None        # применим, когда у приложения появится поток
        self.wake = threading.Event()
        threading.Thread(target=self._worker, daemon=True).start()
        threading.Thread(target=self._poll, daemon=True).start()

    def set(self, v):
        self.pending = clamp(v)
        self.wake.set()

    def _worker(self):
        while True:
            self.wake.wait()
            self.wake.clear()
            v, self.pending = self.pending, None
            if v is None:
                continue
            st = pa_streams()
            if st is None:
                continue                           # QML сам поставит громкость плеера по MPRIS
            if not st:
                self.wait_stream = v
            else:
                pa_apply(v, st)
            if self.pending is not None:
                self.wake.set()

    def _poll(self):
        while True:
            st = pa_streams()
            if st is None:
                emit({'t': 'vol', 'state': 'nopactl', 'v': None})
            elif not st:
                emit({'t': 'vol', 'state': 'none', 'v': None})
            else:
                if self.wait_stream is not None:
                    v, self.wait_stream = self.wait_stream, None
                    pa_apply(v, st)
                v = 0.0 if all(m for _, _, m in st) else max(x for _, x, _ in st)
                emit({'t': 'vol', 'state': 'streams', 'v': round(v, 4)})
            time.sleep(1.0)


# ═════════ обложка + палитра ═════════
def extract_palette(pb):
    w, h, ch, rs = pb.get_width(), pb.get_height(), pb.get_n_channels(), pb.get_rowstride()
    px = pb.get_pixels()
    bins = [[0.0, 0.0, 0.0, 0.0] for _ in range(12)]
    for y in range(h):
        for x in range(w):
            i = y * rs + x * ch
            r, g, b = px[i] / 255.0, px[i + 1] / 255.0, px[i + 2] / 255.0
            hh, s, v = colorsys.rgb_to_hsv(r, g, b)
            if v < 0.14:
                continue
            wt = (s ** 1.4) * (0.25 + v)
            if s < 0.14:
                wt *= 0.15
            k = int(hh * 12) % 12
            bins[k][0] += wt
            bins[k][1] += r * wt
            bins[k][2] += g * wt
            bins[k][3] += b * wt
    best = max(bins, key=lambda b: b[0])
    if best[0] < 0.6:
        return dict(DEFAULT_THEME)
    r, g, b = best[1] / best[0], best[2] / best[0], best[3] / best[0]
    hh, s, v = colorsys.rgb_to_hsv(r, g, b)
    acc = colorsys.hsv_to_rgb(hh, clamp(s, 0.42, 0.88), max(v, 0.90))
    acc2 = colorsys.hsv_to_rgb((hh + 0.085) % 1.0, clamp(s * 0.85, 0.34, 0.80), 1.0)
    tint = colorsys.hsv_to_rgb(hh, 0.62, 0.20)
    return {'acc': acc, 'acc2': acc2, 'tint': tint}


CACHE = os.path.join(os.environ.get('XDG_RUNTIME_DIR', tempfile.gettempdir()), 'widgetM-qs')
os.makedirs(CACHE, exist_ok=True)
_art_n = 0
_art_lock = threading.Lock()
_art_latest = ''


def do_art(url):
    global _art_n, _art_latest
    _art_latest = url
    res = {'t': 'art', 'url': url, 'file': ''}
    res.update({k: list(v) for k, v in DEFAULT_THEME.items()})
    try:
        if not HAVE_GI:
            raise RuntimeError('нет python-gobject')
        if url.startswith('file://'):
            pb = GdkPixbuf.Pixbuf.new_from_file(unquote(urlparse(url).path))
        elif url.startswith(('http://', 'https://')):
            req = urllib.request.Request(url, headers={'User-Agent': 'widgetM/qs'})
            with urllib.request.urlopen(req, timeout=5) as r:
                data = r.read()
            ld = GdkPixbuf.PixbufLoader()
            ld.write(data)
            ld.close()
            pb = ld.get_pixbuf()
        else:
            raise RuntimeError('неизвестная схема')
        w, h = pb.get_width(), pb.get_height()
        side = min(w, h)
        pb = pb.new_subpixbuf((w - side) // 2, (h - side) // 2, side, side)
        big = pb.scale_simple(ART * 2, ART * 2, GdkPixbuf.InterpType.BILINEAR)
        pal = extract_palette(pb.scale_simple(24, 24, GdkPixbuf.InterpType.BILINEAR))
        with _art_lock:
            _art_n += 1
            path = os.path.join(CACHE, 'cover-%d-%d.png' % (os.getpid(), _art_n))
        big.savev(path, 'png', [], [])
        res['file'] = path
        res.update({k: list(v) for k, v in pal.items()})
        # чистим старые обложки (оставляем 3 последних)
        old = sorted(glob.glob(os.path.join(CACHE, 'cover-%d-*.png' % os.getpid())),
                     key=os.path.getmtime)[:-3]
        for f in old:
            try:
                os.unlink(f)
            except OSError:
                pass
    except Exception as e:
        print('[widgetM] art: %s' % e, file=sys.stderr)
    if url == _art_latest:
        emit(res)


# ═════════ спектр: cava + процедурный фолбэк ═════════
class Spectrum:
    def __init__(self, n):
        self.n = n
        self.live = False
        self.data = [0.0] * n
        self._last = 0.0
        self._fr = {}
        self._procs = {}
        self._bad = {}
        self._cnt = 0
        self._lock = threading.Lock()
        self._stop_ev = threading.Event()
        if USE_CAVA and shutil.which('cava'):
            threading.Thread(target=self._manage, daemon=True).start()

    def _config(self, source):
        inp = ('[input]\nmethod = pulse\nsource = %s\n' % source) if source else ''
        return (
            '[general]\nbars = %d\nframerate = 30\nautosens = 0\nsensitivity = %d\n'
            '%s'
            '[smoothing]\nnoise_reduction = 55\n'
            '[output]\nmethod = raw\nraw_target = /dev/stdout\n'
            'data_format = ascii\nascii_max_range = 1000\n'
            'bar_delimiter = 59\nframe_delimiter = 10\n' % (self.n, SPECTRUM_SENS, inp))

    @staticmethod
    def _monitors():
        if not HAVE_PACTL:
            return []
        out = _run(['pactl', 'list', 'short', 'sinks'])
        mons = []
        for ln in out.splitlines():
            p = ln.split('\t')
            if len(p) >= 2 and p[1]:
                mons.append(p[1] + '.monitor')
        sink = _run(['pactl', 'get-default-sink']).strip()
        d = sink + '.monitor' if sink else ''
        if d in mons:
            mons.remove(d)
            mons.insert(0, d)
        return mons

    def _wanted(self):
        now = time.monotonic()
        mons = self._monitors()[:SPECTRUM_MAX_SINKS] if SPECTRUM_ALL else []
        alive = [m for m in mons if self._bad.get(m, 0) < now]
        return alive if alive else ['']

    def _start(self, mon):
        self._cnt += 1
        cfg = os.path.join(tempfile.gettempdir(), 'widgetM-cava-%d-%d.conf' % (os.getpid(), self._cnt))
        try:
            with open(cfg, 'w') as f:
                f.write(self._config(mon))
            proc = subprocess.Popen(['cava', '-p', cfg], stdout=subprocess.PIPE,
                                    stderr=subprocess.DEVNULL, text=True, bufsize=1)
        except Exception as e:
            print('[widgetM] cava: %s' % e, file=sys.stderr)
            self._bad[mon] = time.monotonic() + 30
            return
        self._procs[mon] = (proc, time.monotonic(), cfg)
        threading.Thread(target=self._reader, args=(mon, proc, cfg), daemon=True).start()

    def _reader(self, mon, proc, cfg):
        t0 = time.monotonic()
        try:
            for line in proc.stdout:
                vals = [int(p) for p in line.strip().split(';') if p.strip().isdigit()]
                if len(vals) >= self.n:
                    self._fr[mon] = (time.monotonic(), vals[:self.n])
                    self._publish()
        except Exception:
            pass
        finally:
            self._fr.pop(mon, None)
            cur = self._procs.get(mon)
            if cur and cur[0] is proc:
                self._procs.pop(mon, None)
            if time.monotonic() - t0 < 3.0 and not self._stop_ev.is_set():
                self._bad[mon] = time.monotonic() + 30
            try:
                os.unlink(cfg)
            except OSError:
                pass
            self._publish()

    def _publish(self):
        now = time.monotonic()
        with self._lock:
            fr = [v for t, v in list(self._fr.values()) if now - t < 0.6]
            if fr:
                k = SPECTRUM_CURVE
                self.data = [min(1.0, max(col) / 1000.0) ** k for col in zip(*fr)]
                self.live, self._last = True, now
            else:
                self.live = False

    def _manage(self):
        while not self._stop_ev.is_set():
            want = self._wanted()
            for mon in list(self._procs):
                if mon not in want:
                    self._procs[mon][0].terminate()
            now = time.monotonic()
            for mon, (proc, t0, _cfg) in list(self._procs.items()):
                last = self._fr.get(mon, (0,))[0]
                if now - max(t0, last) > 6.0:
                    proc.terminate()
            for mon in want:
                if mon not in self._procs:
                    self._start(mon)
            self._stop_ev.wait(2.5)

    def target(self, t, playing):
        if self.live and time.monotonic() - self._last < 0.8:
            return self.data
        if not playing:
            return [0.0] * self.n
        out = []
        beat = 0.5 + 0.5 * max(0.0, math.sin(t * math.tau * 1.9)) ** 2
        for i in range(self.n):
            x = i / (self.n - 1)
            env = 0.50 + 0.50 * math.sin(math.pi * (0.10 + 0.78 * x))
            a = math.sin(t * 3.1 + i * 0.90) * 0.5 + 0.5
            b = math.sin(t * 5.3 + i * 1.70 + 1.3) * 0.5 + 0.5
            c = math.sin(t * 1.7 - i * 0.35) * 0.5 + 0.5
            out.append((0.40 * a + 0.35 * b + 0.25 * c) * env * beat)
        return out

    def stop(self):
        self._stop_ev.set()
        for proc, _t0, _cfg in list(self._procs.values()):
            try:
                proc.terminate()
            except Exception:
                pass


class State:
    playing = False


def main():
    spec = Spectrum(BARS)
    vol = Volume()

    def bye(*_):
        spec.stop()
        os._exit(0)
    signal.signal(signal.SIGTERM, bye)
    signal.signal(signal.SIGINT, bye)

    def bars_loop():
        last_zero = False
        t0 = time.monotonic()
        while True:
            tgt = spec.target(time.monotonic() - t0, State.playing)
            zero = max(tgt) < 0.005
            if not (zero and last_zero):
                emit({'t': 'bars', 'v': [round(x, 3) for x in tgt]})
            last_zero = zero
            time.sleep(1.0 / EMIT_FPS)
    threading.Thread(target=bars_loop, daemon=True).start()

    for line in sys.stdin:
        cmd, _, arg = line.strip().partition(' ')
        if cmd == 'art' and arg:
            threading.Thread(target=do_art, args=(arg,), daemon=True).start()
        elif cmd == 'playing':
            State.playing = (arg == '1')
        elif cmd == 'vol':
            try:
                vol.set(float(arg))
            except ValueError:
                pass
        elif cmd == 'quit':
            break
    bye()


if __name__ == '__main__':
    main()
