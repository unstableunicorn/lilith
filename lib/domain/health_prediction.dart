// The prediction for a person's whole health document, with every setting
// from their profile applied, so each screen predicts alike.

import 'package:lilith/domain/cycle_predictor.dart';
import 'package:lilith/domain/health_data.dart';
import 'package:lilith/domain/health_profile.dart';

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
