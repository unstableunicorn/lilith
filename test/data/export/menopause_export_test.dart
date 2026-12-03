import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lilith/data/export/csv_export.dart';
import 'package:lilith/data/export/pdf_report.dart';
import 'package:lilith/domain/body_signs.dart';
import 'package:lilith/domain/daily_log.dart';
import 'package:lilith/domain/export_rows.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/health_profile.dart';
import 'package:lilith/domain/period_event.dart';

/// Perimenopause in the exports: the signs in the CSV, the window and a
/// year without bleeding in the PDF's summary.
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

  group('the PDF summary, with the Perimenopause chip', () {
    String? row(HealthData data, String label, DateTime today) => reportContent(
      data,
      range: ExportRange.all,
      today: today,
    ).summary.where((r) => r.$1 == label).map((r) => r.$2).firstOrNull;

    /// Cycles of 26, 40 and 31 days from [year]; in 2026 the window is
    /// 7 to 21 Jun.
    HealthData ticked(int year, {DateTime? lastEnd}) {
      var d = HealthData.empty.withProfile(
        HealthProfile(conditions: const {ReproductiveCondition.perimenopause}),
      );
      for (final (m, start) in [(2, 4), (3, 2), (4, 11), (5, 12)]) {
        d = d.withPeriod(
          PeriodEvent(
            startDate: DateTime(year, m, start),
            endDate: m == 5 ? lastEnd : null,
          ),
        );
      }
      return d;
    }

    test('gives the window', () {
      expect(
        row(ticked(2026), 'Next period window', DateTime(2026, 6)),
        '2026-06-07 to 2026-06-21',
      );
    });

    test('a year on, says predictions stopped and since when', () {
      expect(
        row(
          ticked(2025, lastEnd: DateTime(2025, 5, 16)),
          'Predictions',
          DateTime(2026, 6),
        ),
        contains('2025-05-16'),
      );
    });
  });
}
