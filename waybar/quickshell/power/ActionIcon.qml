import QtQuick

// Векторные иконки меню питания (порт из Cairo). Рисуются вокруг центра, «размер» ≈ 24 px.
Canvas {
    id: cv

    property string kind: "power"      // lock | moon | logout | reboot | power
    property color col: "white"
    property real hover: 0
    property real tt: 0                // время для мерцания звёзд
    property real alpha: 0.95

    width: 40
    height: 40

    onHoverChanged: requestPaint()
    onColChanged: requestPaint()
    onKindChanged: requestPaint()
    onTtChanged: if (kind === "moon") requestPaint()
    onWidthChanged: requestPaint()

    function rgba(c, a) {
        return "rgba(" + Math.round(c.r * 255) + "," + Math.round(c.g * 255) + ","
               + Math.round(c.b * 255) + "," + a + ")";
    }

    onPaint: {
        var ctx = getContext("2d");
        ctx.clearRect(0, 0, width, height);
        ctx.save();
        ctx.translate(width / 2, height / 2);

        var hv = Math.max(0, Math.min(1, hover));
        var c = rgba(col, alpha);

        function strokeSetup(w) {
            ctx.strokeStyle = c;
            ctx.lineWidth = w;
            ctx.lineCap = "round";
            ctx.lineJoin = "round";
        }

        if (kind === "lock") {
            var lift = 2.8 * hv;
            ctx.translate(0, -0.6);
            strokeSetup(2.0);
            ctx.beginPath();
            ctx.moveTo(-4.2, -0.5);
            ctx.lineTo(-4.2, -4.6 - lift);
            ctx.arc(0, -4.6 - lift, 4.2, Math.PI, 2 * Math.PI, false);
            ctx.lineTo(4.2, -0.5 - lift);
            ctx.stroke();
            ctx.fillStyle = c;
            ctx.beginPath();
            ctx.roundedRect(-6.6, -0.4, 13.2, 10.6, 3, 3);
            ctx.fill();
            ctx.fillStyle = "rgba(23,23,38," + (0.92 * alpha) + ")";   // замочная скважина
            ctx.beginPath();
            ctx.arc(0, 4.0, 1.6, 0, 2 * Math.PI, false);
            ctx.fill();
            ctx.fillRect(-0.75, 4.2, 1.5, 3.2);

        } else if (kind === "moon") {
            ctx.save();
            ctx.rotate(-0.25 * hv);
            ctx.fillStyle = c;
            ctx.beginPath();
            ctx.arc(-0.8, 0.8, 8.6, 0, 2 * Math.PI, false);
            ctx.fill();
            ctx.globalCompositeOperation = "destination-out";
            ctx.beginPath();
            ctx.arc(3.4, -2.6, 7.0, 0, 2 * Math.PI, false);
            ctx.fill();
            ctx.globalCompositeOperation = "source-over";
            ctx.restore();
            var stars = [[6.0, -6.4, 0.0, 1.15], [9.4, -1.0, 1.7, 0.85]];
            for (var i = 0; i < stars.length; i++) {
                var s = stars[i];
                var tw = 0.55 + 0.45 * Math.sin(tt * 2.4 + s[2]);
                ctx.fillStyle = rgba(col, alpha * (0.45 + 0.55 * tw));
                ctx.beginPath();
                ctx.arc(s[0], s[1], s[3] * (1.0 + 0.35 * hv * tw), 0, 2 * Math.PI, false);
                ctx.fill();
            }

        } else if (kind === "logout") {
            ctx.translate(-0.8, 0);
            strokeSetup(2.0);
            ctx.beginPath();
            ctx.moveTo(-0.5, -8);
            ctx.lineTo(-6.8, -8);
            ctx.lineTo(-6.8, 8);
            ctx.lineTo(-0.5, 8);
            ctx.stroke();
            var nx = 2.0 * hv;
            ctx.beginPath();
            ctx.moveTo(-2.8 + nx, 0);
            ctx.lineTo(8.2 + nx, 0);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(4.8 + nx, -3.6);
            ctx.lineTo(8.2 + nx, 0);
            ctx.lineTo(4.8 + nx, 3.6);
            ctx.stroke();

        } else if (kind === "reboot") {
            ctx.rotate(Math.max(0, Math.min(1.2, hover)) * 0.9);
            strokeSetup(2.1);
            var a0 = -35 * Math.PI / 180, a1 = 255 * Math.PI / 180, r = 7.2;
            ctx.beginPath();
            ctx.arc(0, 0, r, a0, a1, false);
            ctx.stroke();
            var ex = r * Math.cos(a1), ey = r * Math.sin(a1);
            var tx = -Math.sin(a1), ty = Math.cos(a1);      // касательная по часовой
            var nx2 = -ty, ny2 = tx;
            var tipx = ex + tx * 2.6, tipy = ey + ty * 2.6;
            var bkx = ex - tx * 1.6, bky = ey - ty * 1.6;
            ctx.beginPath();
            ctx.moveTo(bkx + nx2 * 3.6, bky + ny2 * 3.6);
            ctx.lineTo(tipx, tipy);
            ctx.lineTo(bkx - nx2 * 3.6, bky - ny2 * 3.6);
            ctx.stroke();

        } else {   // power
            var sc = 1.0 + 0.10 * hv;
            ctx.scale(sc, sc);
            if (hv > 0.02) {
                var rg = ctx.createRadialGradient(0, 0, 3, 0, 0, 12);
                rg.addColorStop(0, rgba(col, 0));
                rg.addColorStop(0.7, rgba(col, 0.16 * hv * alpha));
                rg.addColorStop(1, rgba(col, 0));
                ctx.fillStyle = rg;
                ctx.beginPath();
                ctx.arc(0, 0, 12, 0, 2 * Math.PI, false);
                ctx.fill();
            }
            strokeSetup(2.1);
            ctx.beginPath();
            ctx.arc(0, 0, 7.4, -50 * Math.PI / 180, 230 * Math.PI / 180, false);
            ctx.stroke();
            ctx.beginPath();
            ctx.moveTo(0, -9.2);
            ctx.lineTo(0, -1.4);
            ctx.stroke();
        }

        ctx.restore();
    }
}
