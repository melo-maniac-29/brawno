/// PRIVACY.md, packed into the app so that it can be read without internet.
library;

import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:material_ui/material_ui.dart';

class PrivacyPage extends StatelessWidget {
  const PrivacyPage({super.key});

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageHead(),
    child: Loader(
      load: () => DefaultAssetBundle.of(context).loadString('PRIVACY.md'),
      builder: (context, words) {
        final parts = _parts(words);
        return ListView.builder(
          padding: const EdgeInsets.only(bottom: 24),
          itemCount: parts.length,
          itemBuilder: (context, i) => parts[i],
        );
      },
    ),
  );
}

/// Only what the file uses: headings, paragraphs, lists, bold, code and links.
List<Widget> _parts(String text) {
  final found = <Widget>[];
  var open = '';
  void close() {
    if (open.isEmpty) return;
    final bullet = open.startsWith('- ');
    found.add(
      Padding(
        padding: EdgeInsets.fromLTRB(24, 0, 24, bullet ? 4 : 12),
        child: bullet
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  const ExcludeSemantics(child: Text('•')),
                  Expanded(child: _Words(open.substring(2))),
                ],
              )
            : _Words(open),
      ),
    );
    open = '';
  }

  for (final line in text.split('\n')) {
    final heading = RegExp(r'^(#+) (.*)').firstMatch(line);
    if (heading != null) {
      close();
      final words = heading[2]!;
      found.add(
        heading[1]!.length == 1
            ? PageTitle(words)
            : Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 8),
                child: Semantics(header: true, child: Text(words, style: AppType.weight(700, 17))),
              ),
      );
    } else if (line.trim().isEmpty) {
      close();
    } else if (line.startsWith('- ')) {
      close();
      open = line;
    } else {
      open = open.isEmpty ? line.trim() : '$open ${line.trim()}';
    }
  }
  close();
  return found;
}

class _Words extends StatelessWidget {
  const _Words(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    // A link says its own words: the address is of no use on a page that cannot open it.
    final plain = text.replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!).replaceAll('`', '');
    return Text.rich(
      TextSpan(
        children: [
          for (final (i, words) in plain.split('**').indexed)
            TextSpan(text: words, style: i.isOdd ? AppType.weight(700, 16) : null),
        ],
      ),
      style: AppType.text,
    );
  }
}
