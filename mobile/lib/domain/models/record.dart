typedef Json = Map<String, dynamic>;

class RecordData {
  const RecordData(this.fields);

  final Json fields;

  String text(String key) => fields[key]?.toString() ?? '';
  int number(String key) => (fields[key] as num?)?.toInt() ?? 0;
  double? decimal(String key) => (fields[key] as num?)?.toDouble();
  bool flag(String key) => fields[key] == 1 || fields[key] == true;
  bool has(String key) => fields[key] != null;
  int get id => number('id');
  List<String> strings(String key) =>
      ((fields[key] as List?) ?? const []).cast<String>();
  List<RecordData> records(String key) => recordsFrom(fields[key]);
}

List<RecordData> recordsFrom(Object? values) => ((values as List?) ?? const [])
    .map((value) => RecordData(Map<String, dynamic>.from(value as Map)))
    .toList(growable: false);
