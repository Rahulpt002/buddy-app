// The desk pet's drawing: every pose x expression and the animation flags paint without
// throwing at several clock times. `CAT_SHEET=/path/sheet.png flutter test test/cat_art_test.dart`
// also writes a contact sheet for eyeballing against the concept.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:deskpanel/ui/pet/cat_art.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _moods = ['happy', 'playful', 'content', 'hungry', 'sleepy', 'sad', 'angry'];
const _flagSets = <Set<String>>[
  {}, {'walk'}, {'run'}, {'air'}, {'vert', 'climb'}, {'vert', 'held'}, {'crouch'}, {'knead'}, {'puff'},
  {'stretch'}, {'eat'}, {'beg'}, {'groom'}, {'bop'}, {'breathe'}, {'away'},
  {'scratch'}, {'spin'}, {'paw'}, {'highfive'}, {'carry'}, {'spin', 'carry'},
];

/// The game contact sheet's cells (the desk page's sheet in the scratchpad uses the same list):
/// (pose, expr, flags, wear, t / since).
const _gameCells = <(CatPose, CatExpr, Set<String>, String?, double)>[
  (CatPose.stand, CatExpr.neutral, {}, 'collar', .1), (CatPose.sit, CatExpr.neutral, {}, 'collar', .1),
  (CatPose.loaf, CatExpr.neutral, {}, 'collar', .1), (CatPose.stand, CatExpr.wide, {'vert', 'held'}, 'collar', .3),
  (CatPose.stand, CatExpr.wide, {'vert', 'climb'}, 'collar', .1), (CatPose.stand, CatExpr.neutral, {}, 'bowtie', .1),
  (CatPose.sit, CatExpr.neutral, {}, 'bowtie', .1),
  (CatPose.loaf, CatExpr.neutral, {}, 'bowtie', .1), (CatPose.stand, CatExpr.wide, {'vert', 'held'}, 'bowtie', .3),
  (CatPose.stand, CatExpr.wide, {'vert', 'climb'}, 'bowtie', .1), (CatPose.stand, CatExpr.neutral, {}, 'hat', .1),
  (CatPose.sit, CatExpr.neutral, {}, 'hat', .1), (CatPose.loaf, CatExpr.neutral, {}, 'hat', .1),
  (CatPose.stand, CatExpr.wide, {'vert', 'held'}, 'hat', .3),
  (CatPose.stand, CatExpr.wide, {'vert', 'climb'}, 'hat', .1), (CatPose.sit, CatExpr.blink, {}, null, .2),
  (CatPose.sit, CatExpr.blink, {}, null, 1.2), (CatPose.stand, CatExpr.wide, {'scratch'}, null, .1),
  (CatPose.stand, CatExpr.wide, {'scratch'}, null, .28), (CatPose.stand, CatExpr.wide, {'spin'}, null, .5),
  (CatPose.stand, CatExpr.wide, {'spin'}, null, .9),
  (CatPose.sit, CatExpr.wide, {'paw'}, null, .1), (CatPose.sit, CatExpr.happy, {'highfive'}, null, .1),
  (CatPose.sit, CatExpr.neutral, {'carry'}, null, .1), (CatPose.stand, CatExpr.neutral, {'walk', 'carry'}, 'hat', .1),
  (CatPose.stand, CatExpr.happy, {}, 'collar', .1), (CatPose.sit, CatExpr.happy, {}, 'hat', .1),
  (CatPose.loaf, CatExpr.sleep, {'breathe'}, 'hat', .1),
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

  test('accessories paint in every pose and flag', () {
    for (final wear in ['collar', 'bowtie', 'hat']) {
      for (final pose in CatPose.values) {
        for (final expr in CatExpr.values) {
          _paint(CatPainter(look: CatLook(pose: pose, expr: expr, wear: wear), t: .7), const Size(140, 110));
        }
        for (final flags in _flagSets) {
          _paint(CatPainter(look: CatLook(pose: pose, flags: flags, wear: wear), t: .4, since: .4), const Size(70, 55));
        }
      }
    }
    expect(const CatLook(wear: 'hat') == const CatLook(wear: 'collar'), isFalse);
    expect(const CatLook(wear: 'hat'), const CatLook(wear: 'hat'));
  });

  test('game props paint', () {
    final rec = ui.PictureRecorder(), c = Canvas(rec);
    for (final food in ['kibble', 'tuna', 'chicken', 'unknown']) {
      for (final f in [0.0, .3, .7, 1.0]) {
        paintBowl(c, propSizes['bowl']!, f, food: food);
      }
    }
    paintCoin(c, propSizes['coin']!);
    paintCoin(c, const Size(16, 16));
    for (final a in [0.0, 1.0, 7.5]) {
      paintYarn(c, propSizes['yarn']!, angle: a);
    }
    paintToyMouse(c, propSizes['mouse']!);
    for (final front in [false, true]) {
      paintBox(c, propSizes['box']!, front: front);
      paintBed(c, propSizes['bed']!, front: front);
    }
    paintPost(c, propSizes['post']!);
    paintPerch(c, propSizes['perch']!);
    rec.endRecording().dispose();
    expect(propSizes.keys, containsAll(['bowl', 'coin', 'yarn', 'mouse', 'box', 'bed', 'post', 'perch']));
    expect(propSeats.keys, containsAll(['box', 'bed', 'post', 'perch']));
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

  final gameSheet = Platform.environment['GAME_SHEET'];
  test('game contact sheet', () async {
    const cw = 210.0, ch = 165.0, cols = 7, k = 180 / 140;
    final catRows = (_gameCells.length / cols).ceil();
    const propsH = 130.0, sceneH = 330.0;
    final h = catRows * ch + propsH + sceneH;
    final rec = ui.PictureRecorder(), c = Canvas(rec);
    c.drawRect(Rect.fromLTWH(0, 0, cw * cols, h), Paint()..color = const Color(0xFF5B6CFF));
    for (final (i, (pose, expr, flags, wear, t)) in _gameCells.indexed) {
      c.save();
      c.translate((i % cols) * cw + 15, (i ~/ cols) * ch + 15);
      CatPainter(look: CatLook(pose: pose, expr: expr, flags: flags, wear: wear), t: t, since: t).paint(c, const Size(180, 141));
      c.restore();
    }
    final line = Paint()
      ..color = const Color(0x80FFFFFF)
      ..strokeWidth = 1;
    // props on a baseline (their bottom edge must sit on it)
    var base = catRows * ch + propsH - 20;
    c.drawLine(Offset(0, base), Offset(cw * cols, base), line);
    var x = 20.0;
    void prop(String name, void Function(Canvas, Size) paint, {double gap = 24}) {
      final sz = propSizes[name]! * k;
      c.save();
      c.translate(x, base - sz.height);
      paint(c, sz);
      c.restore();
      x += sz.width + gap;
    }

    for (final food in ['kibble', 'tuna', 'chicken']) {
      prop('bowl', (c, s) => paintBowl(c, s, 1, food: food));
    }
    prop('bowl', (c, s) => paintBowl(c, s, .4, food: 'tuna'));
    prop('coin', paintCoin);
    prop('yarn', paintYarn);
    prop('yarn', (c, s) => paintYarn(c, s, angle: 1.2));
    prop('mouse', paintToyMouse);
    c.save();
    c.translate(x, base - 16);
    paintCoin(c, const Size(16, 16)); // the top-bar icon size
    c.restore();
    // scenes: the cat in the box, in the bed, on the post, on the perch
    base = h - 20;
    c.drawLine(Offset(0, base), Offset(cw * cols, base), line);
    x = 20;
    void cat(double cx, double seat, CatLook look) {
      c.save();
      c.translate(cx - 70 * k, base - (seat + 104) * k);
      CatPainter(look: look, t: .4).paint(c, const Size(180, 141));
      c.restore();
    }

    void scene(String name, CatLook look, {bool layered = false, double gap = 40}) {
      final sz = propSizes[name]! * k, cx = x + sz.width / 2;
      c.save();
      c.translate(x, base - sz.height);
      if (name == 'box') paintBox(c, sz, front: false);
      if (name == 'bed') paintBed(c, sz, front: false);
      if (name == 'post') paintPost(c, sz);
      if (name == 'perch') paintPerch(c, sz);
      c.restore();
      cat(name == 'post' ? cx : cx + 4 * k, propSeats[name]!, look);
      if (layered) {
        c.save();
        c.translate(x, base - sz.height);
        if (name == 'box') paintBox(c, sz, front: true);
        if (name == 'bed') paintBed(c, sz, front: true);
        c.restore();
      }
      x += sz.width + gap;
    }

    scene('box', const CatLook(pose: CatPose.loaf, expr: CatExpr.happy), layered: true);
    scene('bed', const CatLook(pose: CatPose.loaf, expr: CatExpr.sleep, flags: {'breathe'}, wear: 'hat'), layered: true);
    scene('post', const CatLook(pose: CatPose.sit, wear: 'bowtie'));
    scene('perch', const CatLook(pose: CatPose.sit, expr: CatExpr.blink, wear: 'collar'));
    // scratching next to a post
    final psz = propSizes['post']! * k;
    c.save();
    c.translate(x + 60, base - psz.height);
    paintPost(c, psz);
    c.restore();
    cat(x + 20, 0, const CatLook(pose: CatPose.stand, expr: CatExpr.wide, flags: {'scratch'}));
    final img = await rec.endRecording().toImage((cw * cols).round(), h.round());
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File(gameSheet!).writeAsBytesSync(png!.buffer.asUint8List());
  }, skip: gameSheet == null ? 'set GAME_SHEET to write the game contact sheet' : false);

  final danceSheet = Platform.environment['DANCE_SHEET'];
  test('dance contact sheet', () async {
    // each move at 4 points of its beat cycle (on a beat, a quarter, half, the next beat), then the
    // upright stance with every accessory, then a row at the phone's real size (~78 px wide)
    const cw = 190.0, ch = 160.0, beats = [0.0, .25, .5, 1.0, 1.5];
    const wears = [null, 'collar', 'bowtie', 'hat', 'bandana', 'scarf', 'crown', 'flowers', 'sunglasses', 'partyhat', 'hairbow', 'wizard', 'headphones'];
    final cols = math.max(beats.length + 1, 7);
    final h = (_danceRows.length + 2) * ch + 120;
    final w = cw * cols;
    final rec = ui.PictureRecorder(), c = Canvas(rec);
    c.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF5A3FC0));
    final line = Paint()
      ..color = const Color(0x80FFFFFF)
      ..strokeWidth = 1;
    void label(String s, double x, double y) {
      final tp = TextPainter(text: TextSpan(text: s, style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 18)),
          textDirection: TextDirection.ltr)
        ..layout();
      tp.paint(c, Offset(x, y));
    }

    void cat(double x, double y, CatLook look, double b, {double size = 150}) {
      c.save();
      c.translate(x, y);
      CatPainter(look: look, t: b / 2, since: (b % 4) / 2, beat: b, groove: .9, shadow: false)
          .paint(c, Size(size, size * 110 / 140));
      c.restore();
    }

    for (final (r, (name, pose, flags)) in _danceRows.indexed) {
      final y = r * ch;
      label(name, 8, y + 8);
      c.drawLine(Offset(0, y + 20 + 150 * 110 / 140 * (104 / 110)), Offset(w, y + 20 + 150 * 110 / 140 * (104 / 110)), line);
      for (final (i, b) in beats.indexed) {
        cat(cw * (i + 1) + 10, y + 20, CatLook(pose: pose, expr: CatExpr.happy, flags: flags.split(' ').toSet(), wear: 'collar'), b);
      }
    }
    var y = _danceRows.length * ch;
    label('upright + each accessory', 8, y + 2);
    for (final (i, wear) in wears.indexed) {
      cat(10 + i * (w - 20) / wears.length, y + 30, CatLook(pose: CatPose.stand, expr: CatExpr.happy, flags: const {'dance', 'up', 'mv-air'}, wear: wear), .5,
          size: (w - 20) / wears.length);
    }
    y += ch;
    label('1x (phone size)', 8, y + 2);
    for (final (i, (_, pose, flags)) in _danceRows.indexed) {
      cat(10 + i * 90.0, y + 40, CatLook(pose: pose, expr: CatExpr.happy, flags: flags.split(' ').toSet()), .25, size: 78);
    }
    final img = await rec.endRecording().toImage(w.round(), h.round());
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File(danceSheet!).writeAsBytesSync(png!.buffer.asUint8List());
  }, skip: danceSheet == null ? 'set DANCE_SHEET to write the dance contact sheet' : false);

  test('every shop item paints (both layers, rolling, animated)', () {
    final pet = jsonDecode(File('../shared/fixtures/pet.json').readAsStringSync()) as Map<String, dynamic>;
    final cat = pet['catalog'] as Map<String, dynamic>;
    final rec = ui.PictureRecorder(), c = Canvas(rec);
    for (final f in cat['food'] as List) {
      for (final fill in const [1.0, .5, .1]) {
        paintBowl(c, const Size(44, 22), fill, food: f['id'] as String);
      }
    }
    for (final g in const ['toys', 'furniture']) {
      for (final it in cat[g] as List) {
        final id = it['id'] as String;
        expect(propSizes, contains(id), reason: '$id needs a size');
        for (final front in const [false, true]) {
          for (final t in const [0.0, 1.7, 9.3]) {
            paintProp(c, propSizes[id]!, id, front: front, angle: t, t: t);
          }
        }
      }
    }
    for (final it in cat['accessories'] as List) {
      for (final pose in CatPose.values) {
        for (final flags in const <Set<String>>[{}, {'vert', 'held'}, {'away'}, {'spin'}]) {
          _paint(CatPainter(look: CatLook(pose: pose, flags: flags, wear: it['id'] as String), t: .4, since: .4),
              const Size(140, 110));
        }
      }
    }
    rec.endRecording().dispose();
  });

  final shopSheet = Platform.environment['SHOP_SHEET'];
  test('shop contact sheet', () async {
    const k = 1.15, cw = 150.0, ch = 128.0;
    const wear = ['bandana', 'scarf', 'crown', 'flowers', 'partyhat', 'hairbow', 'wizard', 'headphones', 'sunglasses'];
    const poses = <(CatPose, CatExpr, Set<String>)>[
      (CatPose.sit, CatExpr.neutral, {}), (CatPose.stand, CatExpr.happy, {}), (CatPose.loaf, CatExpr.sleep, {}),
      (CatPose.stand, CatExpr.wide, {'vert', 'held'}),
    ];
    final w = cw * wear.length + 700, h = ch * poses.length + 120 + 120 + 300;
    final rec = ui.PictureRecorder(), c = Canvas(rec);
    c.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF5B6CFF));
    for (final (col, item) in wear.indexed) {
      for (final (row, (pose, expr, flags)) in poses.indexed) {
        c.save();
        c.translate(col * cw + 4, row * ch + 4);
        CatPainter(look: CatLook(pose: pose, expr: expr, flags: flags, wear: item), t: .4).paint(c, const Size(140, 110));
        c.restore();
      }
    }
    final line = Paint()..color = const Color(0x80FFFFFF);
    var base = ch * poses.length + 100;
    c.drawLine(Offset(0, base), Offset(w, base), line);
    var x = 16.0;
    for (final food in ['kibble', 'milk', 'tuna', 'cheese', 'sardines', 'chicken', 'salmon', 'turkey', 'shrimp', 'beef', 'crab', 'sushi']) {
      c.save();
      c.translate(x, base - 22 * 2);
      paintBowl(c, const Size(88, 44), 1, food: food);
      c.restore();
      x += 108;
    }
    base += 120;
    c.drawLine(Offset(0, base), Offset(w, base), line);
    x = 16;
    for (final id in ['spring', 'crinkle', 'bellball', 'yarn', 'wand', 'fish', 'mouse', 'treatball', 'catnip', 'bag', 'box', 'tunnel']) {
      final sz = propSizes[id]! * k;
      c.save();
      c.translate(x, base - sz.height);
      paintProp(c, sz, id, angle: .6);
      paintProp(c, sz, id, front: true);
      c.restore();
      x += sz.width + 18;
    }
    // furniture scenes, with the cat using each one
    base = h - 16;
    c.drawLine(Offset(0, base), Offset(w, base), line);
    x = 16;
    void cat(double cx, double seat, CatLook look) {
      c.save();
      c.translate(cx - 70 * k, base - (seat + 104) * k);
      CatPainter(look: look, t: .4).paint(c, const Size(140, 110) * k);
      c.restore();
    }

    void scene(String id, CatLook? look, {double dx = 0, double gap = 26, bool beside = false}) {
      final sz = propSizes[id]! * k, cx = x + sz.width / 2;
      if (beside) x += 90 * k;
      final px = x;
      c.save();
      c.translate(px, base - sz.height);
      paintProp(c, sz, id, t: 2);
      c.restore();
      if (look != null) cat(beside ? px - 40 * k : cx + dx * k, beside ? 0 : (propSeats[id] ?? 0), look);
      c.save();
      c.translate(px, base - sz.height);
      paintProp(c, sz, id, front: true, t: 2);
      c.restore();
      x = px + sz.width + gap;
    }

    const sleep = CatLook(pose: CatPose.loaf, expr: CatExpr.sleep, flags: {'breathe'});
    scene('scratcher', const CatLook(pose: CatPose.stand, flags: {'knead'}));
    scene('cushion', sleep);
    scene('heatpad', sleep);
    scene('hammock', sleep);
    scene('igloo', sleep, dx: propCatDx['igloo']!);
    scene('tree', const CatLook(pose: CatPose.sit, wear: 'crown'));
    scene('shelf', const CatLook(pose: CatPose.sit, expr: CatExpr.blink));
    scene('grass', const CatLook(pose: CatPose.stand, flags: {'eat'}), beside: true);
    scene('aquarium', const CatLook(pose: CatPose.sit, expr: CatExpr.wide), beside: true);
    scene('bag', const CatLook(pose: CatPose.loaf, expr: CatExpr.happy));
    scene('tunnel', const CatLook(pose: CatPose.loaf, expr: CatExpr.wide), dx: propCatDx['tunnel']!);
    final img = await rec.endRecording().toImage(w.round(), h.round());
    final png = await img.toByteData(format: ui.ImageByteFormat.png);
    File(shopSheet!).writeAsBytesSync(png!.buffer.asUint8List());
  }, skip: shopSheet == null ? 'set SHOP_SHEET to write the shop contact sheet' : false);
}

/// Dance moves for the sheet: (label, pose, flags) — upright moves carry `up`.
const _danceRows = <(String, CatPose, String)>[
  ('bounce', CatPose.stand, 'dance'),
  ('hop2', CatPose.stand, 'dance up mv-hop2'),
  ('disco', CatPose.stand, 'dance up mv-disco'),
  ('air', CatPose.stand, 'dance up mv-air'),
  ('clap', CatPose.stand, 'dance up mv-clap'),
  ('robot', CatPose.stand, 'dance up mv-robot'),
  ('floss', CatPose.stand, 'dance up mv-floss'),
  ('twist', CatPose.stand, 'dance up mv-twist'),
  ('shimmy', CatPose.stand, 'dance up mv-shimmy'),
  ('jazz', CatPose.stand, 'dance up mv-jazz'),
  ('bang', CatPose.stand, 'dance mv-bang'),
  ('moon', CatPose.stand, 'dance mv-moon'),
  ('paw', CatPose.sit, 'dance paw'),
];

