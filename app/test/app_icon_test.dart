// APP_ICON=<android res dir>: renders the launcher icon (the desk cat sitting on a glass panel over
// the Liquid wall) into the mipmap folders: adaptive layers (foreground, background, monochrome)
// at every density plus the legacy square icon. APP_ICON_PREVIEW=<png> also writes a preview sheet.
// Skipped unless APP_ICON is set.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:deskpanel/ui/pet/cat_art.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Adaptive icons are drawn on a 108x108 grid; the launcher's mask shows the middle 72, and only
/// the middle 66 (a circle of radius 33) is safe in every mask shape.
const _grid = 108.0;

void paintBackground(Canvas c) {
  c.drawRect(const Rect.fromLTWH(0, 0, _grid, _grid), Paint()..color = const Color(0xFF1B1640));
  void blob(Offset at, double r, Color col) => c.drawCircle(
      at,
      r,
      Paint()
        ..shader = ui.Gradient.radial(at, r, [col, col.withValues(alpha: 0)]));
  blob(const Offset(30, 28), 52, const Color(0xFF5B6CFF));
  blob(const Offset(88, 84), 50, const Color(0xFFFF6FB5));
  blob(const Offset(22, 96), 34, const Color(0xCC2FD3C5));
  blob(const Offset(92, 18), 26, const Color(0x997C5CFF));
}

/// The glass panel (a little DeskPanel card with three widget bars) and the cat sitting on it.
void paintForeground(Canvas c, {bool mono = false}) {
  // the group (ears to panel bottom) is drawn at 80% around the middle so it sits inside the
  // 66-unit safe circle in every launcher mask
  c.save();
  c.translate(54, 54);
  c.scale(.8);
  c.translate(-54, -52);
  _foreground(c, mono);
  c.restore();
}

void _foreground(Canvas c, bool mono) {
  const card = Rect.fromLTWH(31, 63, 46, 21);
  final rr = RRect.fromRectAndRadius(card, const Radius.circular(6.5));
  if (mono) {
    c.drawRRect(rr, Paint()..color = const Color(0xFFFFFFFF));
  } else {
    c.drawRRect(rr.shift(const Offset(0, 2)), Paint()
      ..color = const Color(0x40100828)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5));
    c.drawRRect(
        rr,
        Paint()
          ..shader = ui.Gradient.linear(card.topLeft, card.bottomRight, const [Color(0x66FFFFFF), Color(0x2EFFFFFF)]));
    c.drawRRect(rr.deflate(.4), Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .9
      ..shader = ui.Gradient.linear(card.topLeft, card.bottomLeft, const [Color(0xCCFFFFFF), Color(0x33FFFFFF)]));
  }
  // three "widgets" on the panel: small rounded bars
  const bars = [(0.0, .55, Color(0xFF2FD3C5)), (1.0, .85, Color(0xFFFFC371)), (2.0, .4, Color(0xFFFF6FB5))];
  for (final (i, h, col) in bars) {
    final x = card.left + 9 + i * 10.5, bottom = card.bottom - 5.5, top = bottom - 10 * h;
    c.drawRRect(RRect.fromLTRBR(x, top, x + 6, bottom, const Radius.circular(2)),
        Paint()..color = mono ? const Color(0xFF000000) : col);
  }
  // the cat, sitting on the panel's top edge
  c.save();
  if (mono) c.saveLayer(null, Paint()..colorFilter = const ColorFilter.mode(Color(0xFFFFFFFF), BlendMode.srcIn));
  c.translate(54 - 34, 18);
  CatPainter(look: const CatLook(pose: CatPose.sit, expr: CatExpr.happy), t: 0, shadow: false)
      .paint(c, const Size(68, 68 * 110 / 140));
  if (mono) c.restore();
  c.restore();
  if (mono) {
    // cut the bars out of the white silhouette
    c.saveLayer(null, Paint()..blendMode = BlendMode.dstOut);
    for (final (i, h, _) in bars) {
      final x = card.left + 9 + i * 10.5, bottom = card.bottom - 5.5, top = bottom - 10 * h;
      c.drawRRect(RRect.fromLTRBR(x, top, x + 6, bottom, const Radius.circular(2)), Paint());
    }
    c.restore();
  }
}

Future<void> _png(String path, int px, void Function(Canvas c) draw) async {
  final rec = ui.PictureRecorder(), c = Canvas(rec);
  c.scale(px / _grid);
  draw(c);
  final img = await rec.endRecording().toImage(px, px);
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(png!.buffer.asUint8List());
}

void main() {
  final res = Platform.environment['APP_ICON'];
  final preview = Platform.environment['APP_ICON_PREVIEW'];
  test('render the launcher icon', () async {
    const dens = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0};
    for (final MapEntry(key: d, value: k) in dens.entries) {
      final layer = (108 * k).round(), legacy = (48 * k).round();
      await _png('$res/mipmap-$d/ic_launcher_foreground.png', layer, paintForeground);
      await _png('$res/mipmap-$d/ic_launcher_background.png', layer, paintBackground);
      await _png('$res/mipmap-$d/ic_launcher_monochrome.png', layer, (c) => paintForeground(c, mono: true));
      await _png('$res/mipmap-$d/ic_launcher.png', legacy, (c) {
        // the legacy (pre-Android 8) icon: the visible middle 72 of the grid in a rounded square
        c.scale(_grid / 72);
        c.translate(-18, -18);
        c.clipRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(18, 18, 72, 72), const Radius.circular(16)));
        paintBackground(c);
        paintForeground(c);
      });
    }
    if (preview != null) {
      // launcher-sized previews in three mask shapes, a themed (monochrome) one, and a big one
      const s = 180.0, gap = 30.0;
      final rec = ui.PictureRecorder(), c = Canvas(rec);
      const w = gap + 5 * (s + gap), h = s + 2 * gap + 300;
      c.drawRect(const Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF2A2833));
      Path circle(Rect r) => Path()..addOval(r);
      Path squircle(Rect r) => Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(r.width * .3)));
      Path square(Rect r) => Path()..addRRect(RRect.fromRectAndRadius(r, Radius.circular(r.width * .12)));
      for (final (i, mask) in [circle, squircle, square].indexed) {
        final r = Rect.fromLTWH(gap + i * (s + gap), gap, s, s);
        c.save();
        c.clipPath(mask(r));
        c.translate(r.left - s * 18 / 72, r.top - s * 18 / 72);
        c.scale(s / 72);
        paintBackground(c);
        paintForeground(c);
        c.restore();
      }
      // themed icon (Android 13+): monochrome layer tinted on a pale circle
      final r = Rect.fromLTWH(gap + 3 * (s + gap), gap, s, s);
      c.save();
      c.clipPath(circle(r));
      c.drawRect(r, Paint()..color = const Color(0xFFDCE3F5));
      c.translate(r.left - s * 18 / 72, r.top - s * 18 / 72);
      c.scale(s / 72);
      c.saveLayer(null, Paint()..colorFilter = const ColorFilter.mode(Color(0xFF2B3A67), BlendMode.srcIn));
      paintForeground(c, mono: true);
      c.restore();
      c.restore();
      // the full 108 grid with the safe-zone circle
      final g = Rect.fromLTWH(gap + 4 * (s + gap), gap, s, s);
      c.save();
      c.clipRect(g);
      c.translate(g.left, g.top);
      c.scale(s / _grid);
      paintBackground(c);
      paintForeground(c);
      c.drawCircle(const Offset(54, 54), 33, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .5
        ..color = const Color(0xFFFFFFFF));
      c.restore();
      // a big one
      c.save();
      c.translate(gap, s + 2 * gap);
      c.clipPath(squircle(const Rect.fromLTWH(0, 0, 280, 280)));
      c.translate(-280 * 18 / 72, -280 * 18 / 72);
      c.scale(280 / 72);
      paintBackground(c);
      paintForeground(c);
      c.restore();
      // small, launcher-like sizes
      for (final (i, px) in [48.0, 72.0, 96.0].indexed) {
        c.save();
        c.translate(gap + 320 + i * 130, s + 2 * gap + 60);
        c.clipPath(circle(Rect.fromLTWH(0, 0, px, px)));
        c.translate(-px * 18 / 72, -px * 18 / 72);
        c.scale(px / 72);
        paintBackground(c);
        paintForeground(c);
        c.restore();
      }
      final img = await rec.endRecording().toImage(w.round(), h.round());
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File(preview).writeAsBytesSync(png!.buffer.asUint8List());
    }
  }, skip: res == null);
}
