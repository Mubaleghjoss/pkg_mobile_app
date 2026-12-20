/// Presentation only: never use the result as evidence or a request field.
const followUpLabels = {
  'rotation': 'Rotasi',
  'remedial': 'Remedial',
  'murojaah': 'Deres hafalan',
  'hafalan_7': 'Deres hafalan (7 hari)',
  'hafalan_30': 'Deres hafalan (30 hari)',
  'hafalan_90': 'Deres hafalan (90 hari)',
};

final _review = RegExp(
  r"(?<![a-z0-9])(?:m[ou]r[oa]a?ja['’‘`ʼʻʿ-]?a?h?|deres\s+hafalan)(?:[ _\t]+hafalan)*(?![a-z0-9])",
  caseSensitive: false,
);
final _interval = RegExp(
  r'\b(?:deres\s+)?hafalan(?:_|\s+(?=(?:7|30|90)\s+hari\b))(7|30|90)(?:\s+hari)?\b',
  caseSensitive: false,
);

String displayText(String value) => value.replaceAll(_review, 'Deres hafalan')
    .replaceAllMapped(_interval, (m) => followUpLabels['hafalan_${m[1]}']!)
    .replaceAll(RegExp(r'(?:Deres hafalan[ \t]+)+Deres hafalan'), 'Deres hafalan');
