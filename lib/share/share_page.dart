/// One page to share a picture: the picture above, what one can change below, "Share".
library;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:fit_app/share/card.dart';
import 'package:fit_app/share/choices.dart';
import 'package:fit_app/team/words.dart';
import 'package:fit_app/ui/dialogs.dart';
import 'package:fit_app/ui/files.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/painted_body.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Seams for tests: nothing leaves the test and no file is picked there.
Future<void> Function(String name, Uint8List png) sendPicture = sharePicture;
Future<Uint8List?> Function() choosePhoto = pickPhoto;

/// The picture as a PNG, three times what is on the screen: 1080 wide.
Future<Uint8List> pictureOf(RenderRepaintBoundary boundary) async {
  final image = await boundary.toImage(pixelRatio: 3);
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return bytes!.buffer.asUint8List();
}

Future<void> openShare(BuildContext context, Future<Shared> Function() load, {Future<Company?> Function()? company}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SharePage(load, company: company)));

const _ground = {Ground.dark: 'Dark', Ground.light: 'Light', Ground.none: 'None', Ground.photo: 'Your photo'};
const _shape = {Shape.tall: 'Tall', Shape.post: 'Post', Shape.square: 'Square'};

class SharePage extends StatefulWidget {
  const SharePage(this.load, {super.key, this.company});

  /// What the picture is of.
  final Future<Shared> Function() load;

  /// Who it was with, where the picture can say so.
  final Future<Company?> Function()? company;

  @override
  State<SharePage> createState() => _SharePageState();
}

class _SharePageState extends State<SharePage> {
  Choices? _chosen;
  Shared? _shared;
  MemoryImage? _photo;
  var _photoAt = Alignment.center;
  final _picture = GlobalKey();
  var _busy = false;

  /// Nothing of this is kept: names are off again on the next picture.
  Company? _company;
  var _names = <String>[];
  final _named = <int>{};
  var _withCompany = true;

  Future<Shared> _load() async {
    _chosen ??= await loadChoices();
    final shared = await widget.load();
    if (mounted) setState(() => _shared = shared);
    if (widget.company != null) unawaited(_askWho());
    return shared;
  }

  Future<void> _askWho() async {
    try {
      final company = await widget.company!();
      if (company == null || !mounted) return;
      setState(() => _company = company);
      final names = await company.names;
      if (mounted) setState(() => _names = names);
    } on Object catch (e) {
      // The picture is as good without it.
      debugPrint('share: who it was with not read: $e');
    }
  }

  /// "with 2 friends", "with Ayla and 1 friend" or "Most often with Ayla".
  String? get _companyWords {
    final company = _company;
    if (company == null) return null;
    String first(String name) => name.split(' ').first;
    final named = [
      for (final (i, name) in _names.indexed)
        if (_named.contains(i)) _names.where((n) => first(n) == first(name)).length > 1 ? name : first(name),
    ];
    if (company.most) return named.isEmpty ? null : 'Most often with ${named.single}';
    if (!_withCompany) return null;
    final others = company.count - named.length;
    return 'with ${together([...named, if (others > 0) plural(others, 'friend')])}';
  }

  void _choose({Look? look, Ground? ground, Shape? shape, OnIt? on}) {
    final c = _chosen!;
    setState(
      () => _chosen = (look: look ?? c.look, ground: ground ?? c.ground, shape: shape ?? c.shape, on: on ?? c.on),
    );
    keepChoices(_chosen!);
  }

  /// The looks there are for this, the chosen one if it is among them.
  static List<Look> _looks(Shared shared, Choices c) => shared is! SharedWorkout || c.ground == Ground.photo
      ? const []
      : [Look.words, if (shared.best != null && c.on.best) Look.best, if (shared.red.isNotEmpty) Look.body];

  Look _look(Shared shared) => _looks(shared, _chosen!).contains(_chosen!.look) ? _chosen!.look : Look.words;

  ShareCard _card(Shared shared) => ShareCard(
    shared,
    look: _look(shared),
    ground: _chosen!.ground,
    shape: _chosen!.shape,
    on: _chosen!.on,
    photo: _photo,
    photoAt: _photoAt,
    company: _companyWords,
  );

  String _says(Shared shared) => [
    cardSays(
      shared,
      _look(shared),
      _chosen!.on,
      shape: _chosen!.shape,
      photo: _chosen!.ground == Ground.photo && _photo != null,
    ),
    ?_companyWords,
  ].join(', ');

  @override
  void dispose() {
    _photo?.evict();
    super.dispose();
  }

  Future<void> _share() async {
    final shared = _shared;
    if (shared == null || _busy) return;
    _busy = true;
    await attempt(context, () async {
      // What is taken is what is on the screen, so everything on it is there first.
      if (shared case SharedWorkout(:final red, :final female)) await loadBodies(context, red, female: female);
      if (_photo case final photo? when mounted) await precacheImage(photo, context);
      await WidgetsBinding.instance.endOfFrame;
      final png = await pictureOf(_picture.currentContext!.findRenderObject()! as RenderRepaintBoundary);
      await sendPicture('picture.png', png);
    });
    _busy = false;
  }

  Future<void> _chooseGround(Shared shared) async {
    final chosen = await chooseOption<Ground>(
      context,
      title: 'Background',
      current: _chosen!.ground,
      options: [
        (Ground.dark, null, 'Dark', null),
        (Ground.light, null, 'Light', null),
        (Ground.none, null, 'None', 'To lay over a photo or film in another app'),
        if (shared is SharedWorkout) (Ground.photo, null, 'A photo of yours', 'It becomes part of the picture'),
      ],
    );
    if (chosen == null || !mounted) return;
    if (chosen == Ground.photo) {
      Uint8List? bytes;
      if (!await attempt(context, () async => bytes = await choosePhoto()) || bytes == null || !mounted) return;
      // A picture that cannot be shown says so here, not as a grey box.
      final photo = MemoryImage(bytes!);
      var broken = false;
      await precacheImage(photo, context, onError: (_, _) => broken = true);
      if (!mounted) return;
      if (broken) {
        showNote(ScaffoldMessenger.of(context), 'That picture could not be opened');
        return;
      }
      _photo?.evict();
      _photo = photo;
      _photoAt = Alignment.center;
    }
    _choose(ground: chosen);
  }

  Future<void> _chooseShape() async {
    final chosen = await chooseOption<Shape>(
      context,
      title: 'Shape',
      current: _chosen!.shape,
      options: [
        (Shape.tall, null, 'Tall', 'For a story'),
        (Shape.post, null, 'Post', null),
        (Shape.square, null, 'Square', null),
      ],
    );
    if (chosen != null && mounted) _choose(shape: chosen);
  }

  /// What can be taken off this picture, and whether it is on it now.
  List<(String, bool, void Function(bool))> _things(Shared shared) {
    final on = _chosen!.on;
    final company = _company;
    final weights = switch (shared) {
      final SharedWorkout w => w.best?.weight != null || w.rows.any((r) => r.weight != null),
      final SharedYear y => y.lift != null,
      SharedLift() => true,
      SharedWeek() => false,
    };
    return [
      if (weights)
        ('Weights', on.weights, (v) => _choose(on: (weights: v, best: on.best, date: on.date, name: on.name))),
      if (shared case SharedWorkout(best: _?))
        ('A new best', on.best, (v) => _choose(on: (weights: on.weights, best: v, date: on.date, name: on.name))),
      if (shared is SharedWorkout || shared is SharedWeek)
        ('Date', on.date, (v) => _choose(on: (weights: on.weights, best: on.best, date: v, name: on.name))),
      ('The name brawno', on.name, (v) => _choose(on: (weights: on.weights, best: on.best, date: on.date, name: v))),
      if (company != null && !company.most)
        ('With ${plural(company.count, 'friend')}', _withCompany, (v) => setState(() => _withCompany = v)),
      for (final (i, name) in _names.indexed)
        ('Name $name', _named.contains(i), (v) => setState(() => v ? _named.add(i) : _named.remove(i))),
    ];
  }

  Future<void> _chooseThings(Shared shared) => openSheet<void>(
    context,
    (context) => StatefulBuilder(
      builder: (context, redraw) => SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetTitle('On the picture'),
            for (final (name, on, set) in _things(shared))
              SwitchRow(
                name,
                value: on,
                onChanged: (v) {
                  set(v);
                  redraw(() {});
                },
              ),
          ],
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageHead(),
    foot: _shared == null ? null : BigButton('Share', _share),
    child: Loader(load: _load, builder: _body),
  );

  Widget _body(BuildContext context, Shared shared) {
    final c = _chosen!;
    final looks = _looks(shared, c);
    final count = _things(shared).where((t) => t.$2).length;
    // Not a lazy list: the picture must be there, also when scrolled out of sight.
    return SingleChildScrollView(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _preview(context, shared),
          if (looks.length > 1) _lookTabs(context, shared, looks),
          ValueRow('Background', value: _ground[c.ground], onTap: () => _chooseGround(shared)),
          ValueRow('Shape', value: _shape[c.shape], onTap: _chooseShape),
          ValueRow('On it', value: plural(count, 'thing'), onTap: () => _chooseThings(shared)),
        ],
      ),
    );
  }

  Widget _preview(BuildContext context, Shared shared) {
    final colors = context.colors;
    final small = MediaQuery.sizeOf(context).height <= 600;
    final area = small ? 230.0 : 372.0;
    final scale = small ? 0.33 : 0.54;
    final card = _card(shared);
    Widget picture = SizedBox(
      width: ShareCard.width * scale,
      height: card.shape.height * scale,
      child: FittedBox(
        child: RepaintBoundary(key: _picture, child: card),
      ),
    );
    // A line round it, outside it, so that it is not in the file.
    picture = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border.all(color: colors.up2, width: 2, strokeAlign: BorderSide.strokeAlignOutside),
      ),
      child: picture,
    );
    final photo = card.ground == Ground.photo;
    void move(double x, double y) =>
        setState(() => _photoAt = Alignment((_photoAt.x + x).clamp(-1, 1), (_photoAt.y + y).clamp(-1, 1)));
    return Container(
      height: area,
      alignment: Alignment.center,
      // Words with no ground of their own are white, so what is behind them here is dark in both themes.
      color: card.ground == Ground.none ? AppColors.dark.up2 : colors.up,
      child: Semantics(
        container: true,
        image: true,
        label: 'The picture: ${_says(shared)}',
        customSemanticsActions: photo
            ? {
                const CustomSemanticsAction(label: 'Move the photo up'): () => move(0, 0.25),
                const CustomSemanticsAction(label: 'Move the photo down'): () => move(0, -0.25),
                const CustomSemanticsAction(label: 'Move the photo left'): () => move(0.25, 0),
                const CustomSemanticsAction(label: 'Move the photo right'): () => move(-0.25, 0),
              }
            : null,
        excludeSemantics: true,
        child: photo
            ? GestureDetector(
                // The photo follows the finger.
                onPanUpdate: (d) => move(-d.delta.dx / 60, -d.delta.dy / 60),
                child: picture,
              )
            : picture,
      ),
    );
  }

  /// "Words, New best, Body", with a line under the chosen one.
  Widget _lookTabs(BuildContext context, Shared shared, List<Look> looks) {
    const names = {Look.words: 'Words', Look.best: 'New best', Look.body: 'Body'};
    final chosen = _look(shared);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Wrap(
        spacing: 24,
        children: [
          for (final look in looks)
            Semantics(
              button: true,
              selected: look == chosen,
              inMutuallyExclusiveGroup: true,
              child: InkWell(
                onTap: () => _choose(look: look),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(width: 3, color: look == chosen ? context.colors.ink : Colors.transparent),
                    ),
                  ),
                  // As wide as its word, so that the three stand side by side.
                  child: Center(
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Text(
                      names[look]!,
                      style: AppType.weight(
                        look == chosen ? 700 : 400,
                        16,
                      ).copyWith(color: look == chosen ? null : context.colors.dim),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
