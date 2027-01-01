import 'package:fit_app/ui/page.dart';
import 'package:material_ui/material_ui.dart';

/// A page that scrolls, with [foot] at the bottom of the screen where all of it fits and after [children]
/// where it does not: nothing is ever half hidden behind it.
class FootScroll extends StatelessWidget {
  const FootScroll({super.key, required this.children, required this.foot});
  final List<Widget> children;
  final Widget foot;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    slivers: [
      SliverList.list(children: children),
      SliverFillRemaining(
        hasScrollBody: false,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.end,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [pageFoot(foot)],
        ),
      ),
    ],
  );
}
