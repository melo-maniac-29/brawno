/// The sheets of the design: one heading, and rows on the margin.
///
/// [SheetPage] is the body of a sheet and [SheetRow] a choice in it. The corners (32) and the ground
/// come from the theme. A thing that deletes stands apart in space.
library;

import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/theme.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

class SheetPage extends StatelessWidget {
  const SheetPage(this.title, this.children, {super.key, this.foot});
  final String title;
  final List<Widget> children;

  /// A `sheetFoot`: the band, with nothing under it.
  final Widget? foot;

  @override
  Widget build(BuildContext context) {
    final all = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(24, 0, 24, 8), child: Headline(title, AppType.sheet, header: true)),
        ...children,
        ?foot,
      ],
    );
    return foot == null
        ? SingleChildScrollView(padding: const EdgeInsets.only(top: 24, bottom: 16), child: all)
        : SheetScroll(padding: const EdgeInsets.only(top: 24), child: all);
  }
}

/// A row of a sheet: at least 56 high, on the margin.
class SheetRow extends StatelessWidget {
  const SheetRow({super.key, required this.onTap, required this.child, this.minHeight = 56, this.ruled = false});

  /// A hairline over it, for a row after another.
  final bool ruled;
  final VoidCallback? onTap;
  final Widget child;
  final double minHeight;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 24),
          padding: const EdgeInsets.symmetric(vertical: 6),
          constraints: BoxConstraints(minHeight: minHeight),
          decoration: ruled
              ? BoxDecoration(
                  border: Border(top: BorderSide(color: context.colors.line)),
                )
              : null,
          child: Align(alignment: Alignment.centerLeft, heightFactor: 1, child: child),
        ),
      ),
    ),
  );
}
