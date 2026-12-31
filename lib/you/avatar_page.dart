/// Making the avatar: every tap shows at once, and only "Use this" keeps it.
library;

import 'dart:math';

import 'package:fit_app/ui/face.dart';
import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/shapes.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/words.dart';
import 'package:material_ui/material_ui.dart';

/// What the six words hold: colours to pick from, kinds to pick from, and one more choice of kinds.
const _tabs = [
  (name: 'Skin', colour: FacePart.skin, kind: FacePart.shape, more: null),
  (name: 'Hair', colour: FacePart.hairColour, kind: FacePart.hair, more: null),
  (name: 'Beard', colour: FacePart.hairColour, kind: FacePart.beard, more: null),
  (name: 'Head', colour: FacePart.coveringColour, kind: FacePart.covering, more: null),
  (name: 'Glasses', colour: null, kind: FacePart.glasses, more: FacePart.aid),
  (name: 'Top', colour: FacePart.topColour, kind: FacePart.top, more: null),
];

/// What "Surprise me" draws anew. The rest says who somebody is, or what they wear for a reason.
const _surprises = [FacePart.hair, FacePart.hairColour, FacePart.glasses, FacePart.top, FacePart.topColour];

/// Pops the code on "Use this", and nothing when left without it.
class AvatarPage extends StatefulWidget {
  const AvatarPage(this.code, {super.key});

  /// The one in use, or empty.
  final String code;

  @override
  State<AvatarPage> createState() => _AvatarPageState();
}

class _AvatarPageState extends State<AvatarPage> {
  // Without one yet, a skin from the middle of the row: nobody starts as the first of them.
  late var _face = widget.code.isEmpty ? const Face().pick(FacePart.skin, 4) : Face.parse(widget.code);
  var _tab = 0;
  final _random = Random();

  void _pick(FacePart part, int choice) => setState(() => _face = _face.pick(part, choice));

  void _surprise() => setState(() {
    for (final part in _surprises) {
      // Red and white hair are chosen, not drawn.
      final from = part == FacePart.hairColour ? 6 : part.names.length;
      _face = _face.pick(part, _random.nextInt(from));
    }
  });

  @override
  Widget build(BuildContext context) {
    final tab = _tabs[_tab];
    return SubPage(
      top: PageHead(action: QuietAction('Surprise me', _surprise)),
      foot: BigButton('Use this', () => Navigator.pop(context, _face.code)),
      child: ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 10),
            child: Semantics(
              image: true,
              label: 'Your avatar',
              child: Wrap(
                spacing: 14,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  AnimatedSwitcher(
                    duration: motion(context, 120),
                    child: FacePicture(_face.code, key: ValueKey(_face), size: 184),
                  ),
                  // As small as it stands beside a name.
                  FacePicture(_face.code, size: 32),
                ],
              ),
            ),
          ),
          ChosenWords({for (final (i, tab) in _tabs.indexed) i: tab.name}, _tab, (tab) => setState(() => _tab = tab)),
          if (tab.colour case final part?) _colours(part),
          _kinds(tab.kind),
          if (tab.more case final part?) _kinds(part),
        ],
      ),
    );
  }

  Widget _colours(FacePart part) {
    final ink = context.colors.ink;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
      child: Wrap(
        children: [
          for (final (i, colour) in part.colours!.indexed)
            _choice(
              part,
              i,
              SizedBox.square(
                dimension: 48,
                child: Center(
                  child: Container(
                    width: 34,
                    height: 22,
                    decoration: ShapeDecoration(
                      color: colour,
                      shape: SlantBorder(
                        side: _face.of(part) == i
                            ? BorderSide(color: ink, width: 2)
                            // White on a light page would have no edge.
                            : Theme.of(context).brightness == Brightness.light && colour.computeLuminance() > 0.7
                            ? BorderSide(color: context.colors.dim)
                            : BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Four to a row, each shown on one's own face.
  Widget _kinds(FacePart part) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 10, 24, 0),
    child: LayoutBuilder(
      builder: (context, size) {
        final wide = (size.maxWidth - 3 * 8) / 4;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < part.names.length; i++)
              _choice(
                part,
                i,
                Container(
                  width: wide,
                  height: wide,
                  padding: const EdgeInsets.all(2),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(3),
                    border: Border.all(color: _face.of(part) == i ? context.colors.ink : Colors.transparent, width: 2),
                  ),
                  child: FacePicture(_face.pick(part, i).code, size: wide - 8),
                ),
              ),
          ],
        );
      },
    ),
  );

  Widget _choice(FacePart part, int i, Widget child) {
    final chosen = _face.of(part) == i;
    return Semantics(
      container: true,
      button: true,
      inMutuallyExclusiveGroup: true,
      label: chosen ? '${part.names[i]}, chosen' : part.names[i],
      excludeSemantics: true,
      onTap: () => _pick(part, i),
      child: InkWell(onTap: () => _pick(part, i), child: child),
    );
  }
}
