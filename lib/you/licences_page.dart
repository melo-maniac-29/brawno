/// Who made what the app is built with. Our own page over the registry: the ready one of the
/// toolkit cannot have our title, and breaks names in large words.
library;

import 'package:fit_app/ui/page.dart';
import 'package:fit_app/ui/parts.dart';
import 'package:fit_app/ui/type.dart';
import 'package:fit_app/you/licences.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// The names in order, each with the texts said of it.
Future<List<(String, List<LicenseEntry>)>> _licences() async {
  addLicences();
  final of = <String, List<LicenseEntry>>{};
  await for (final entry in LicenseRegistry.licenses) {
    for (final name in entry.packages) {
      (of[name] ??= []).add(entry);
    }
  }
  final names = of.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return [for (final name in names) (name, of[name]!)];
}

class LicencesPage extends StatelessWidget {
  const LicencesPage({super.key});

  @override
  Widget build(BuildContext context) => SubPage(
    top: const PageHead(),
    child: Loader(
      load: _licences,
      builder: (context, licences) => ListView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: licences.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) return const PageTitle('Licences');
          final (name, texts) = licences[i - 1];
          return MergeSemantics(
            child: Semantics(
              button: true,
              child: InkWell(
                onTap: () =>
                    Navigator.push(context, MaterialPageRoute<void>(builder: (_) => LicenceTextPage(name, texts))),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      heightFactor: 1,
                      child: Text(name, style: AppType.weight(650, 17)),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}

class LicenceTextPage extends StatelessWidget {
  const LicenceTextPage(this.name, this.texts, {super.key});
  final String name;
  final List<LicenseEntry> texts;

  @override
  Widget build(BuildContext context) {
    final paragraphs = [for (final text in texts) ...text.paragraphs];
    return SubPage(
      top: const PageHead(),
      child: ListView.builder(
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: paragraphs.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: Semantics(header: true, child: Text(name, style: AppType.weight(700, 20))),
            );
          }
          final paragraph = paragraphs[i - 1];
          final centred = paragraph.indent == LicenseParagraph.centeredIndent;
          return Padding(
            padding: EdgeInsets.fromLTRB(24 + (centred ? 0 : 16.0 * paragraph.indent), 0, 24, 12),
            child: Text(paragraph.text, style: AppType.text, textAlign: centred ? TextAlign.center : null),
          );
        },
      ),
    );
  }
}
