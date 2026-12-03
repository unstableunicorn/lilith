import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/export/csv_export.dart';
import 'package:lilith/domain/body_signs.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/export_rows.dart';

/// Menopause signs in the CSV.
void main() {
  final day = DateTime(2026, 6, 2);
  const csv = CsvExport();

  test('a menopause column comes last, after the columns there were', () {
    expect(CsvExport.header.last, 'menopause');
    expect(CsvExport.header.indexOf('miscarriage'), 22);
  });

  test('writes the stored names, joined like symptoms', () {
    final log = DailyLog(
      date: day,
      signs: BodySigns(
        menopause: const {MenopauseSign.nightSweats, MenopauseSign.hotFlushes},
      ),
    );
    final line = csv.text([ExportRow(date: day, log: log)]).split('\r\n')[1];
    expect(line.split(',').last, 'hotFlushes; nightSweats');
  });
}
