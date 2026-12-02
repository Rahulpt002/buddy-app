// NEWDANCE_SHEET=<png>: a contact sheet of the newer dance moves over 8 beats (labels included),
// plus a row at the phone's real size. Skipped unless the variable is set.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:deskpanel/ui/pet/cat_art.dart';
import 'package:deskpanel/ui/pet/pet_engine.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens_test.dart' show loadFonts;

const _moves = ['ymca', 'sprinkler', 'chicken', 'guitar', 'cancan', 'breaking', 'heli', 'wave', 'salsa', 'dab', 'bow', 'slip'];

void main() {
  final out = Platform.environment['NEWDANCE_SHEET'];
  test('new dance moves contact sheet', () async {
    await loadFonts();
    const beats = [0.0, .5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5];
    const cw = 150.0, rh = 130.0, lw = 110.0;
    final w = lw + cw * beats.length, h = rh * (_moves.length + 1) + 30;
    final rec = ui.PictureRecorder(), c = Canvas(rec);
    c.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF5A3FC0));
    void label(String s, double x, double y, {double size = 17}) {
      (TextPainter(
              text: TextSpan(text: s, style: TextStyle(fontFamily: 'Inter', color: const Color(0xFFFFFFFF), fontSize: size)),
              textDirection: TextDirection.ltr)
            ..layout())
          .paint(c, Offset(x, y));
    }

    for (final (i, b) in beats.indexed) {
      label('beat $b', lw + i * cw + 40, 4, size: 13);
    }
    for (final (r, move) in _moves.indexed) {
      final y = 24 + r * rh;
      label(move, 8, y + 50);
      final (pose, flags) = DanceChoreo.look(move, 0);
      for (final (i, b) in beats.indexed) {
        final (_, fl) = DanceChoreo.look(move, b.floor());
        c.save();
        c.translate(lw + i * cw, y);
        CatPainter(
          look: CatLook(pose: pose, expr: move == 'slip' ? CatExpr.wide : CatExpr.happy, flags: {...fl.split(' ')}, wear: r % 3 == 0 ? 'sunglasses' : null),
          t: b / 2,
          since: (b % 4) / 2,
          beat: b,
          groove: .9,
          shadow: false,
        ).paint(c, const Size(140, 110));
        c.restore();
      }
      c.drawLine(Offset(lw, y + 104), Offset(w, y + 104), Paint()..color = const Color(0x55FFFFFF));
      flags.length; // (the first beat's look is on the row label's pose)
    }
    // the phone's real size: one cat per move at beat 0.5
    final y = 24 + _moves.length * rh;
    label('1x', 8, y + 20);
    for (final (i, move) in _moves.indexed) {
      final (pose, fl) = DanceChoreo.look(move, 0);
      c.save();
      c.translate(lw + i * 82, y + 10);
      CatPainter(look: CatLook(pose: pose, expr: CatExpr.happy, flags: {...fl.split(' ')}), t: .3, beat: .5, groove: .9, shadow: false)
          .paint(c, const Size(78, 62));
      c.restore();
    }
    final img = await rec.endRecording().toImage(w.ceil(), h.ceil());
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File(out!).writeAsBytesSync(png!.buffer.asUint8List());
  }, skip: out == null);
}
