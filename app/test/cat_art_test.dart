// The desk pet's drawing: every pose x expression and the animation flags paint without
// throwing at several clock times. `CAT_SHEET=/path/sheet.png flutter test test/cat_art_test.dart`
// also writes a contact sheet for eyeballing against the concept.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:deskpanel/ui/pet/cat_art.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _moods = ['happy', 'playful', 'content', 'hungry', 'sleepy', 'sad', 'angry'];
const _flagSets = <Set<String>>[
  {}, {'walk'}, {'run'}, {'air'}, {'vert', 'climb'}, {'vert', 'held'}, {'crouch'}, {'knead'}, {'puff'},
  {'stretch'}, {'eat'}, {'beg'}, {'groom'}, {'bop'}, {'breathe'}, {'away'},
];

void _paint(CatPainter p, Size s) {
  final rec = ui.PictureRecorder();
  p.paint(Canvas(rec), s);
  rec.endRecording().dispose();
}

void main() {
  test('every pose, expression, mood and flag paints', () {
    for (final pose in CatPose.values) {
      for (final expr in CatExpr.values) {
        for (final mood in _moods) {
          for (final t in [0.0, .37, 1.9, 6.6]) {
            _paint(CatPainter(look: CatLook(pose: pose, expr: expr, mood: mood), t: t, eye: const Offset(1.5, -1)), const Size(140, 110));
          }
        }
      }
    }
    for (final flags in _flagSets) {
      for (final pose in CatPose.values) {
        for (final t in [0.0, .2, .8, 1.7]) {
          _paint(CatPainter(look: CatLook(pose: pose, flags: flags), t: t, since: t, tilt: -20), const Size(70, 55));
        }
      }
    }
  });

  test('props paint', () {
    final rec = ui.PictureRecorder(), c = Canvas(rec);
    for (final f in [0.0, .3, .7, 1.0]) {
      paintBowl(c, const Size(44, 22), f);
    }
    paintTreat(c, const Size(18, 12));
    paintHeart(c, const Size(24, 24), const Color(0xFFFF7A9C));
    paintAnger(c, const Size(24, 24));
    paintNote(c, const Size(24, 24));
    rec.endRecording().dispose();
  });

  test('looks compare by value', () {
    expect(const CatLook(flags: {'walk', 'run'}), const CatLook(flags: {'run', 'walk'}));
    expect(const CatLook(pose: CatPose.stand) == const CatLook(), isFalse);
  });

  final sheet = Platform.environment['CAT_SHEET'];
  test('contact sheet', () async {
    // Rows: stand / sit / loaf x every expression; then flags (stand + sit); then props.
    const cw = 210.0, ch = 165.0;
    final cells = <(CatLook, double, double)>[
      for (final pose in CatPose.values)
        for (final expr in CatExpr.values) (CatLook(pose: pose, expr: expr), .1, .1),
      for (final f in _flagSets) (CatLook(pose: CatPose.stand, flags: f), .25, .75),
      for (final f in [{'beg'}, {'groom'}, {'bop'}, {'away'}]) (CatLook(flags: f), .25, .3),
      (const CatLook(pose: CatPose.loaf, expr: CatExpr.sleep, flags: {'breathe'}), 1.2, 1),
      (const CatLook(pose: CatPose.stand, mood: 'angry', expr: CatExpr.angry), .4, 0),
      (const CatLook(pose: CatPose.stand, mood: 'happy', expr: CatExpr.happy), .4, 0),
      (const CatLook(pose: CatPose.stand, mood: 'sad', expr: CatExpr.sad), .4, 0),
    ];
    const cols = 7;
    final rows = (cells.length / cols).ceil() + 1;
    final rec = ui.PictureRecorder(), c = Canvas(rec);
    c.drawRect(Rect.fromLTWH(0, 0, cw * cols, ch * rows), Paint()..color = const Color(0xFF5B6CFF));
    final tt = double.tryParse(Platform.environment['CAT_T'] ?? '');
    for (final (i, (look, t0, since0)) in cells.indexed) {
      final t = tt ?? t0, since = tt ?? since0;
      c.save();
      c.translate((i % cols) * cw + 15, (i ~/ cols) * ch + 15);
      CatPainter(look: look, t: t, since: since).paint(c, const Size(180, 141));
      c.restore();
    }
    final py = (rows - 1) * ch + 30;
    c.save();
    c.translate(20, py);
    paintBowl(c, const Size(88, 44), 1);
    c.translate(110, 0);
    paintBowl(c, const Size(88, 44), .4);
    c.translate(110, 0);
    paintTreat(c, const Size(54, 36));
    c.translate(80, 0);
    paintHeart(c, const Size(48, 48), const Color(0xFFFF7A9C));
    c.translate(70, 0);
    paintAnger(c, const Size(48, 48));
    c.translate(70, 0);
    paintNote(c, const Size(48, 48));
    c.restore();
    final img = await rec.endRecording().toImage((cw * cols).round(), (ch * rows).round());
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File(sheet!).writeAsBytesSync(png!.buffer.asUint8List());
  }, skip: sheet == null ? 'set CAT_SHEET to write the contact sheet' : false);
}
