// The prediction for a person's whole health document, with every setting
// from their profile applied, so each screen predicts alike.

import 'package:lilith/domain/cycle_predictor.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/health_profile.dart';
import 'package:lilith/domain/perimenopause.dart';

extension HealthPrediction on CyclePredictor {
  /// The prediction for [data] on [today].
  CyclePrediction forData(HealthData data, {required DateTime today}) {
    final profile = data.profile;
    return predict(
      readings: data.readings,
      periods: data.periods,
      today: today,
      nights: data.wearableNights,
      usualCycleLength: profile.usualCycleLength,
      suppressShift: profile.usesHormonalContraception,
      maxConfidence: confidenceCapFor(profile.regularity),
      factors: profile.lifeFactors,
      perimenopause: profile.hasPerimenopause,
      lastBleeding: lastBleedingDay(data.periods, data.dailyLogs, today: today),
      bledAfterYear: bleedingAfterYear(
        data.periods,
        data.dailyLogs,
        today: today,
      ),
    );
  }
}

/// Irregular cycles cap how sure a prediction may claim to be.
PredictionConfidence? confidenceCapFor(CycleRegularity? regularity) =>
    switch (regularity) {
      CycleRegularity.irregular => PredictionConfidence.low,
      CycleRegularity.somewhatIrregular => PredictionConfidence.medium,
      CycleRegularity.regular || null => null,
    };
