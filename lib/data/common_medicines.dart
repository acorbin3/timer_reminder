/// Common medicine names offered as suggestions while typing. Brand and
/// generic names, as people say them. Suggestions only: anything can be typed.
const List<String> commonMedicines = [
  // Pain and fever
  'Acetaminophen', 'Tylenol', 'Paracetamol', 'Ibuprofen', 'Advil', 'Motrin',
  'Naproxen', 'Aleve', 'Aspirin', 'Excedrin', 'Celecoxib', 'Celebrex',
  'Meloxicam', 'Diclofenac', 'Tramadol', 'Oxycodone', 'Hydrocodone',
  'Percocet', 'Norco', 'Codeine', 'Morphine', 'Ketorolac', 'Lidocaine',
  // Antibiotics and antivirals
  'Amoxicillin', 'Augmentin', 'Azithromycin', 'Cephalexin', 'Cefdinir',
  'Ciprofloxacin', 'Clindamycin', 'Doxycycline', 'Levofloxacin',
  'Metronidazole', 'Nitrofurantoin', 'Penicillin', 'Bactrim', 'Acyclovir',
  'Valacyclovir', 'Tamiflu', 'Paxlovid', 'Fluconazole', 'Nystatin',
  // Allergy, cold and cough
  'Cetirizine', 'Zyrtec', 'Loratadine', 'Claritin', 'Fexofenadine', 'Allegra',
  'Diphenhydramine', 'Benadryl', 'Montelukast', 'Singulair', 'Flonase',
  'Fluticasone', 'Sudafed', 'Pseudoephedrine', 'Mucinex', 'Guaifenesin',
  'Dextromethorphan', 'Robitussin', 'DayQuil', 'NyQuil', 'Benzonatate',
  // Stomach
  'Omeprazole', 'Prilosec', 'Pantoprazole', 'Esomeprazole', 'Nexium',
  'Famotidine', 'Pepcid', 'Tums', 'Pepto-Bismol', 'Ondansetron', 'Zofran',
  'Loperamide', 'Imodium', 'MiraLAX', 'Docusate', 'Colace', 'Senna',
  'Simethicone', 'Metoclopramide', 'Sucralfate',
  // Heart and blood pressure
  'Lisinopril', 'Losartan', 'Amlodipine', 'Metoprolol', 'Atenolol',
  'Carvedilol', 'Valsartan', 'Hydrochlorothiazide', 'Furosemide', 'Lasix',
  'Spironolactone', 'Atorvastatin', 'Lipitor', 'Rosuvastatin', 'Crestor',
  'Simvastatin', 'Pravastatin', 'Clopidogrel', 'Plavix', 'Warfarin',
  'Eliquis', 'Apixaban', 'Xarelto', 'Rivaroxaban', 'Nitroglycerin',
  // Diabetes and thyroid
  'Metformin', 'Insulin', 'Lantus', 'Humalog', 'Novolog', 'Glipizide',
  'Jardiance', 'Farxiga', 'Januvia', 'Ozempic', 'Mounjaro', 'Trulicity',
  'Levothyroxine', 'Synthroid',
  // Breathing
  'Albuterol', 'Ventolin', 'ProAir', 'Symbicort', 'Advair', 'Budesonide',
  'Prednisone', 'Prednisolone', 'Dexamethasone', 'Methylprednisolone',
  // Mental health and sleep
  'Sertraline', 'Zoloft', 'Escitalopram', 'Lexapro', 'Fluoxetine', 'Prozac',
  'Citalopram', 'Bupropion', 'Wellbutrin', 'Venlafaxine', 'Duloxetine',
  'Cymbalta', 'Trazodone', 'Mirtazapine', 'Buspirone', 'Lorazepam', 'Ativan',
  'Alprazolam', 'Xanax', 'Clonazepam', 'Hydroxyzine', 'Quetiapine',
  'Aripiprazole', 'Lamotrigine', 'Lithium', 'Adderall', 'Vyvanse',
  'Methylphenidate', 'Ritalin', 'Concerta', 'Melatonin', 'Zolpidem', 'Ambien',
  // Nerves and muscles
  'Gabapentin', 'Pregabalin', 'Lyrica', 'Cyclobenzaprine', 'Methocarbamol',
  'Baclofen', 'Tizanidine', 'Sumatriptan', 'Topiramate', 'Levetiracetam',
  // Other common ones
  'Tamsulosin', 'Finasteride', 'Allopurinol', 'Colchicine', 'Alendronate',
  'Birth control', 'Estradiol', 'Progesterone', 'Hydrocortisone',
  'Mupirocin', 'Eye drops', 'Ear drops', 'Nasal spray', 'Throat spray',
  'Throat lozenge', 'Probiotic',
  // Vitamins and supplements
  'Multivitamin', 'Vitamin B12', 'Vitamin C', 'Vitamin D', 'Iron',
  'Calcium', 'Magnesium', 'Zinc', 'Folic acid', 'Fish oil', 'Potassium',
  'Prenatal vitamin', 'Fiber',
];

/// The part of [text] being typed: all of it, or what follows the last comma
/// when [commaSeparated].
String medicineQuery(String text, {required bool commaSeparated}) {
  if (!commaSeparated) return text.trim();
  return text.substring(text.lastIndexOf(',') + 1).trim();
}

/// [text] with the part being typed replaced by [medicine].
String applyMedicine(
  String text,
  String medicine, {
  required bool commaSeparated,
}) {
  if (!commaSeparated) return medicine;
  final comma = text.lastIndexOf(',');
  if (comma < 0) return medicine;
  return '${text.substring(0, comma + 1)} $medicine';
}

/// Up to [limit] medicines matching what is being typed in [text]. Names that
/// start with the typed letters come first, then names with a later word that
/// does ("b12" finds "Vitamin B12").
List<String> suggestMedicines(
  String text, {
  required bool commaSeparated,
  int limit = 5,
}) {
  final query = medicineQuery(text, commaSeparated: commaSeparated).toLowerCase();
  if (query.isEmpty) return const [];

  final already = commaSeparated
      ? text
          .substring(0, text.lastIndexOf(',') + 1)
          .split(',')
          .map((e) => e.trim().toLowerCase())
          .toSet()
      : const <String>{};

  final starts = <String>[];
  final contains = <String>[];
  for (final medicine in commonMedicines) {
    final lower = medicine.toLowerCase();
    // Nothing to offer once the name is fully typed.
    if (lower == query || already.contains(lower)) continue;
    if (lower.startsWith(query)) {
      starts.add(medicine);
    } else if (lower.contains(' $query') || lower.contains('-$query')) {
      contains.add(medicine);
    }
  }
  starts.sort();
  contains.sort();
  return [...starts, ...contains].take(limit).toList();
}
