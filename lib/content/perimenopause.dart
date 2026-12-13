// Perimenopause content and the sources behind what the app says about it.

import 'package:lilith/content/symptom_advice.dart' show Source;

/// Menopause is a year without a period; symptoms of the years before.
const Source menopauseSource = Source(
  'NHS',
  'https://www.nhs.uk/conditions/menopause-and-perimenopause/symptoms/',
);

/// Bleeding after menopause needs a GP's check.
const Source bleedingCheckSource = Source(
  'NHS',
  'https://www.nhs.uk/symptoms/post-menopausal-bleeding/',
);

/// The stages of the menopausal transition (Harlow et al., 2012).
const Source strawSource = Source(
  'STRAW+10',
  'https://pmc.ncbi.nlm.nih.gov/articles/PMC3340903/',
);
