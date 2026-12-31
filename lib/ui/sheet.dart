/// The sheets of the design: a leaning title, and rows on the margin.
library;

import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

class SheetPage extends StatelessWidget {
  const SheetPage(this.title, this.children, {super.key});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.only(top: 24, bottom: 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Headline(title, AppType.sheet, header: true)),
        ...children,
      ],
    ),
  );
}

/// A row of a sheet: at least 56 high, on the margin.
class SheetRow extends StatelessWidget {
  const SheetRow({super.key, required this.onTap, required this.child, this.minHeight = 56});
  final VoidCallback? onTap;
  final Widget child;
  final double minHeight;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: minHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
            child: Align(alignment: Alignment.centerLeft, heightFactor: 1, child: child),
          ),
        ),
      ),
    ),
  );
}
