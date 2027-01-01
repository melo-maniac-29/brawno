/// The picture that is shared: one widget, 360 wide, that the page shows and the file is made of, so
/// nothing goes out that was not seen.
library;

import 'dart:math';

import 'package:fit_app/progress/graph.dart';
import 'package:fit_app/progress/series.dart' show Point;
import 'package:fit_app/progress/year_marks.dart';
import 'package:fit_app/ui/dates.dart';
import 'package:fit_app/ui/format.dart';
import 'package:fit_app/ui/painted_body.dart';
import 'package:fit_app/ui/scene.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

/// 1080 wide in the file, three times what is measured here.
enum Shape {
  tall(640),
  post(450),
  square(360);

  const Shape(this.height);
  final double height;
}

enum Ground { dark, light, none, photo }

enum Look { words, best, body }

/// What the person has left on the picture.
typedef OnIt = ({bool weights, bool best, bool date, bool name});

const everything = (weights: true, best: true, date: true, name: true);

/// A new best. Either a weight, with the reps it was done for, or [other] with its [unit].
typedef Best = ({String exercise, String? weight, String unit, int? reps, String? other, String? before});

/// An exercise of the workout and the heaviest weight of it, or "12 times" where it has none.
typedef CardRow = ({String exercise, String? weight, String? other});

/// Who a picture may say it was with: how many, or, with [most], the one trained with most often.
/// [names] are those who allow theirs, and take a moment to be known.
typedef Company = ({int count, bool most, Future<List<String>> names});

/// What a picture is of.
sealed class Shared {
  const Shared();
}

class SharedWorkout extends Shared {
  const SharedWorkout({
    required this.name,
    required this.day,
    required this.length,
    required this.sets,
    required this.rows,
    required this.best,
    required this.red,
    required this.female,
  });
  final String name, length;
  final DateTime day;
  final int sets;
  final List<CardRow> rows;
  final Best? best;
  final Map<String, double> red;
  final bool female;

  String get done => sets == 0 ? length : '$length, ${plural(sets, 'set')}';
}

class SharedWeek extends Shared {
  const SharedWeek(this.days, {required this.from, required this.to});

  /// The days of the week that were trained, with what was done.
  final List<({String day, String name})> days;
  final DateTime from, to;
}

class SharedYear extends Shared {
  const SharedYear({
    required this.title,
    required this.count,
    required this.weeksWith,
    required this.weeks,
    required this.current,
    this.lift,
  });

  /// "2026", or "The last 52 weeks".
  final String title;
  final int count, weeksWith, current;
  final List<int> weeks;

  /// "Barbell squat: 30 to 75 kg".
  final String? lift;
}

/// One lift of the year: what it is now and what it was.
class SharedLift extends Shared {
  const SharedLift({
    required this.exercise,
    required this.now,
    required this.unit,
    required this.then,
    required this.month,
    this.points = const [],
    this.step = 5000,
  });
  final String exercise, now, unit;

  /// The weights of the year, one for each workout, and the step the hill's ground is rounded to.
  final List<Point> points;
  final int step;

  /// When it was first done, for the picture without weights.
  final String month;

  /// "In January it was 30."
  final String then;

  String get stronger => 'Stronger than in $month.';
}

/// The words of a best without the exercise: "47.5 kg", or "10 times" with the weights left off.
String bestValue(Best best, {required bool weights}) {
  if (best.weight case final weight? when weights) return '$weight ${best.unit}';
  if (best.other case final other?) return '$other ${best.unit}'.trim();
  return best.reps == null ? '' : times(best.reps!);
}

/// How many exercises the words list in each shape.
int _room(Shape shape) => switch (shape) {
  Shape.tall => 5,
  Shape.post => 4,
  Shape.square => 3,
};

String times(int reps) => reps == 1 ? 'once' : '$reps times';

String _caption(Best best, {required bool weights}) =>
    '${best.exercise} ${bestValue(best, weights: weights)}, a new best';

/// Scripts our leaning letters do not have. They are set upright, in the phone's own.
final _theirs = RegExp(r'[\u0590-\u08ff\u0900-\u0fff\u3040-\u30ff\u3400-\u9fff\uac00-\ud7af]');

TextStyle _own(TextStyle style, String text) => _theirs.hasMatch(text)
    ? TextStyle(
        fontSize: style.fontSize,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: style.color,
        inherit: false,
        textBaseline: TextBaseline.alphabetic,
      )
    : style;

class ShareCard extends StatelessWidget {
  const ShareCard(
    this.shared, {
    super.key,
    this.look = Look.words,
    this.ground = Ground.dark,
    this.shape = Shape.tall,
    this.on = everything,
    this.photo,
    this.photoAt = Alignment.center,
    this.company,
  });
  final Shared shared;

  /// "with 2 others", over the date.
  final String? company;
  final Look look;
  final Ground ground;
  final Shape shape;
  final OnIt on;
  final ImageProvider? photo;
  final Alignment photoAt;

  static const width = 360.0;
  static const _inside = width - 56;

  @override
  Widget build(BuildContext context) {
    final light = ground == Ground.light;
    final colors = light ? AppColors.light : AppColors.dark;
    final withPhoto = ground == Ground.photo && photo != null && shared is SharedWorkout;
    return Theme(
      data: light ? AppTheme.light : AppTheme.dark,
      child: MediaQuery(
        // The picture is the same whatever the phone's text size.
        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling, boldText: false),
        child: DefaultTextStyle(
          style: AppType.text.copyWith(color: colors.ink, decoration: TextDecoration.none),
          child: SizedBox(
            width: width,
            height: shape.height,
            child: ColoredBox(
              color: ground == Ground.none ? Colors.transparent : colors.bg,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (withPhoto) _Photo(photo!, photoAt, height: shape.height - 200 + 19),
                  // On a ground of its own the picture ends in the sunset; over a photo or
                  // film only the words are wanted.
                  if (withPhoto || ground == Ground.none)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(28, withPhoto ? 0 : 36, 28, 26),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: _content(colors, withPhoto)),
                            const SizedBox(height: 10),
                            ..._end(colors),
                          ],
                        ),
                      ),
                    )
                  else ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(28, 36, 28, 0),
                      // What is written takes what it needs, and the sky has the rest.
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: shape.height - 36 - (company == null ? 58 : 108) - _sky),
                        child: _content(colors, false),
                      ),
                    ),
                    Expanded(
                      child: ClipRect(
                        child: CustomPaint(
                          painter: _Sun(light),
                          // The hills of the app, with no sky of their own.
                          foregroundPainter: ScenePainter(Time.day, (
                            sky: Colors.transparent,
                            sun: Colors.transparent,
                            inner: Colors.transparent,
                            outer: Colors.transparent,
                            far: Skies.day.far,
                            middle: Skies.day.middle,
                            near: colors.bg,
                          ), colors.bg),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(28, 8, 28, 22),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _end(colors)),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The least height of the sunset. The body is a picture itself and takes more of the room.
  double get _sky {
    final body = shared is SharedWorkout && look == Look.body;
    return switch (shape) {
      Shape.tall => body ? 110 : 170,
      Shape.post => body ? 70 : 100,
      Shape.square => body ? 40 : 64,
    };
  }

  /// Who it was with, the date and the name.
  List<Widget> _end(AppColors colors) => [
    if (company case final company?) ...[
      Text(
        company,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: _own(AppType.list.copyWith(color: colors.ink), company),
      ),
      const SizedBox(height: 8),
    ],
    _foot(colors),
  ];

  /// At their own sizes, and all of it smaller only where it would not fit.
  Widget _fitted(List<Widget> children) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: _inside,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: children),
    ),
  );

  Widget _content(AppColors colors, bool withPhoto) => switch (shared) {
    final SharedWorkout w when withPhoto => _fitted([
      _Big(w.name, 44),
      const SizedBox(height: 8),
      Text(w.done, style: AppType.text),
      if (w.best case final best? when on.best)
        Text(
          _caption(best, weights: on.weights),
          style: _own(AppType.text.copyWith(color: colors.ink), best.exercise),
        ),
    ]),
    final SharedWorkout w => switch (look) {
      Look.best when w.best != null && on.best => _best(w.best!, colors),
      Look.body => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The body needs its room below.
          _Big(w.name, 52, lines: shape == Shape.tall ? 3 : 2),
          const SizedBox(height: 8),
          Text(w.done, style: AppType.say),
          const SizedBox(height: 12),
          Expanded(child: _bodies(w)),
        ],
      ),
      _ => _words(w, colors),
    },
    final SharedWeek week => _fitted([
      Text(plural(week.days.length, 'day'), style: AppType.question.copyWith(fontSize: 64, color: colors.mark)),
      const SizedBox(height: 8),
      Text('My whole week', style: AppType.say),
      const SizedBox(height: 24),
      for (final (:day, :name) in week.days)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 10,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: SizedBox(
                  width: 10,
                  height: 10,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(color: colors.mark, shape: const CircleBorder()),
                  ),
                ),
              ),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(text: '$day ', style: AppType.weight(600, 17)),
                      TextSpan(text: name),
                    ],
                  ),
                  style: _own(AppType.list.copyWith(color: colors.ink), name),
                ),
              ),
            ],
          ),
        ),
    ]),
    final SharedYear year => _fitted([
      Text(year.title, style: AppType.say),
      const SizedBox(height: 20),
      Text('${year.count}', style: AppType.time.copyWith(color: colors.mark)),
      const SizedBox(height: 12),
      Text('${year.count == 1 ? 'workout' : 'workouts'}, in ${plural(year.weeksWith, 'week')}', style: AppType.say),
      const SizedBox(height: 32),
      YearMarks(year.weeks, current: year.current, height: 100),
      if (year.lift case final lift? when on.weights) ...[
        const SizedBox(height: 20),
        Text(lift, style: _own(AppType.list.copyWith(color: colors.ink), lift)),
      ],
    ]),
    final SharedLift lift => _fitted([
      const SizedBox(height: 48),
      _Big(lift.exercise, 44),
      const SizedBox(height: 12),
      if (on.weights) ...[
        Text(lift.now, style: AppType.time.copyWith(color: colors.mark)),
        const SizedBox(height: 12),
        Text('${lift.unit}. ${lift.then}', style: AppType.say),
        if (lift.points.length > 1) ...[
          const SizedBox(height: 28),
          CustomPaint(
            size: const Size(double.infinity, 120),
            painter: HillPainter(lift.points, colors, step: lift.step),
          ),
        ],
      ] else
        Text(lift.stronger, style: AppType.say),
    ]),
  };

  Widget _words(SharedWorkout w, AppColors colors) {
    final rows = w.rows.take(_room(shape));
    return _fitted([
      _Big(w.name, 64, lines: shape == Shape.tall ? 3 : 2),
      const SizedBox(height: 12),
      Text(w.done, style: AppType.say),
      const SizedBox(height: 24),
      for (final row in rows)
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Expanded(child: Text(row.exercise, style: _own(AppType.list.copyWith(fontSize: 19), row.exercise))),
              if (row.other ?? (on.weights ? row.weight : null) case final right?)
                Text(right, style: AppType.weight(600, 19).copyWith(height: 1.25, color: colors.mark)),
            ],
          ),
        ),
    ]);
  }

  Widget _best(Best best, AppColors colors) {
    final dim = AppType.say.copyWith(color: colors.dim);
    final weight = on.weights ? best.weight : null;
    final number = weight ?? best.other ?? '${best.reps ?? ''}';
    final under = weight != null
        ? [best.unit, if (best.reps != null) times(best.reps!)].join(', ')
        : best.other != null
        ? best.unit
        : best.reps == 1
        ? 'time'
        : 'times';
    // A weight from before is not said where the weights are off.
    final before = best.weight != null && !on.weights ? null : best.before;
    return _fitted([
      const SizedBox(height: 40),
      Text('A new best', style: AppType.weight(600, 22).copyWith(color: colors.mark)),
      const SizedBox(height: 8),
      _Big(best.exercise, 44),
      const SizedBox(height: 12),
      Text(number, style: AppType.time.copyWith(color: colors.mark)),
      const SizedBox(height: 12),
      if (under.isNotEmpty) Text(under, style: AppType.say.copyWith(fontSize: 22)),
      if (before != null) Text(before, style: dim),
    ]);
  }

  Widget _bodies(SharedWorkout w) {
    final back = backFirst(w.red);
    return LayoutBuilder(
      builder: (context, room) {
        final height = min(room.maxHeight, room.maxWidth / 2 / PaintedBody.ratio);
        return Row(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (final side in [back, !back]) PaintedBody(w.red, female: w.female, back: side, height: height),
          ],
        );
      },
    );
  }

  Widget _foot(AppColors colors) {
    final date = switch (shared) {
      final SharedWorkout w => '${w.day.day} ${monthName(w.day, DateTime.now())}',
      final SharedWeek w => '${w.from.day} ${monthName(w.from, w.from)} to ${w.to.day} ${monthName(w.to, w.to)}',
      SharedYear() || SharedLift() => null,
    };
    return Row(
      children: [
        Expanded(
          child: Text(on.date ? date ?? '' : '', style: AppType.small.copyWith(fontSize: 15, color: colors.dim)),
        ),
        if (on.name) ...[const Wordmark(height: 22)],
      ],
    );
  }
}

/// The low sun, behind where the hills are painted.
class _Sun extends CustomPainter {
  const _Sun(this.light);
  final bool light;

  @override
  void paint(Canvas canvas, Size size) {
    final high = min(size.height * 0.3, 96.0);
    final radius = max(0.0, min(84.0, (size.height - high * 0.7 - 4) / 1.5));
    final at = Offset(size.width * 0.68, size.height - high * 0.7);
    final paint = Paint();
    canvas
      ..drawCircle(at, radius * 1.5, paint..color = light ? Skies.done.inner : Skies.dusk.outer)
      ..drawCircle(at, radius * 1.25, paint..color = light ? Skies.done.outer : Skies.dusk.inner)
      ..drawCircle(at, radius, paint..color = Skies.done.sky);
  }

  @override
  bool shouldRepaint(_Sun old) => old.light != light;
}

/// Large leaning words that get smaller in steps of 4, not below 32, before they break inside a word.
class _Big extends StatelessWidget {
  const _Big(this.text, this.size, {this.lines = 3});
  final String text;
  final double size;

  /// A name longer than this ends in "…".
  final int lines;

  @override
  Widget build(BuildContext context) {
    TextStyle at(double size) => _own(
      AppType.question.copyWith(
        fontSize: size,
        letterSpacing: size * -0.035,
        height: 0.96,
        color: DefaultTextStyle.of(context).style.color,
      ),
      text,
    );
    // Every word within the width, and the whole within its lines.
    bool fits(double size) {
      final painter = TextPainter(textDirection: TextDirection.ltr, maxLines: lines);
      final words = text.split(RegExp(r'\s+')).every((word) {
        painter
          ..text = TextSpan(text: word, style: at(size))
          ..layout();
        return painter.width <= ShareCard._inside;
      });
      painter
        ..text = TextSpan(text: text, style: at(size))
        ..layout(maxWidth: ShareCard._inside);
      final whole = !painter.didExceedMaxLines;
      painter.dispose();
      return words && whole;
    }

    var chosen = size;
    while (chosen > 32 && !fits(chosen)) {
      chosen -= 4;
    }
    return Text(text, style: at(chosen), maxLines: lines, overflow: TextOverflow.ellipsis);
  }
}

/// The photo, cut off by an edge rising 6 degrees to the right.
class _Photo extends StatelessWidget {
  const _Photo(this.image, this.at, {required this.height});
  final ImageProvider image;
  final Alignment at;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height,
    // The lower edge is round, as of a great circle.
    child: ClipRRect(
      borderRadius: const BorderRadius.vertical(bottom: Radius.elliptical(ShareCard.width / 2, 36)),
      child: Image(image: image, fit: BoxFit.cover, alignment: at, gaplessPlayback: true),
    ),
  );
}

/// What the picture says, for someone who cannot see it: what is on it in this shape, and no more.
String cardSays(Shared shared, Look look, OnIt on, {Shape shape = Shape.tall, bool photo = false}) => switch (shared) {
  final SharedWorkout w when photo => [
    w.name,
    w.done,
    if (w.best case final best? when on.best) _caption(best, weights: on.weights),
  ].join(', '),
  final SharedWorkout w when look == Look.best && w.best != null && on.best =>
    'A new best, ${w.best!.exercise}, ${bestValue(w.best!, weights: on.weights)}',
  final SharedWorkout w when look == Look.body => '${w.name}, ${w.done}, the body with the muscles trained',
  final SharedWorkout w => [
    w.name,
    w.done,
    for (final row in w.rows.take(_room(shape)))
      '${row.exercise} ${row.other ?? (on.weights ? row.weight ?? '' : '')}'.trim(),
  ].join(', '),
  final SharedWeek week => [
    '${plural(week.days.length, 'day')}, my whole week',
    for (final (:day, :name) in week.days) '$day $name',
  ].join(', '),
  final SharedYear y => [
    y.title,
    '${plural(y.count, 'workout')} in ${plural(y.weeksWith, 'week')}',
    if (on.weights) ?y.lift,
  ].join(', '),
  final SharedLift l => on.weights ? '${l.exercise}, ${l.now} ${l.unit}. ${l.then}' : '${l.exercise}, ${l.stronger}',
};
