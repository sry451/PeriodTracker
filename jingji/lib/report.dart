import 'package:flutter/services.dart';
import 'package:pdf/widgets.dart' as pw;

import 'cycle.dart';

Future<Uint8List> report(
  List<Entry> entries,
  DateTime now,
  int months,
  bool notes,
  bool isDemo,
) async {
  final font = pw.Font.ttf(await rootBundle.load('assets/NotoSansSC.ttf'));
  final doc = pw.Document(
    theme: pw.ThemeData.withFont(base: font, bold: font),
  );
  final subset =
      entries
          .where(
            (e) =>
                e.date.isAfter(monthShift(now, -months)) &&
                !e.date.isAfter(now) &&
                e.kind != '待确认',
          )
          .toList()
        ..sort((a, b) => a.date.compareTo(b.date));
  final g = review(entries, now, months)..sort();
  doc.addPage(
    pw.MultiPage(
      maxPages: 200,
      build: (_) => [
        pw.Header(level: 0, text: '经期一记  /  就医摘要'),
        pw.Text(
          '${isDemo ? "示例数据  ·  " : ""}${iso(monthShift(now, -months))} 至 ${iso(now)}',
        ),
        pw.SizedBox(height: 12),
        pw.Text(
          '月经首日 ${subset.where((e) => e.kind == "月经开始").length} 次   完整间隔 ${g.length} 个',
        ),
        if (g.isNotEmpty)
          pw.Text('间隔范围 ${g.first}–${g.last} 天   中位数 ${median(g)} 天'),
        pw.Text('以下为本人记录。未填写的经量、疼痛及结束日均属未知。'),
        pw.Divider(),
        for (final e in subset) ...[
          pw.Text('${iso(e.date)}    ${e.kind}'),
          if (notes && e.note.isNotEmpty)
            for (final line in e.note.split('\n')) pw.Text(line),
          pw.SizedBox(height: 4),
        ],
      ],
    ),
  );
  return doc.save();
}
