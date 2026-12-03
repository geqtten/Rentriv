import 'json.dart';

Json immutableJson(Json value) =>
    Map.unmodifiable(value.map((key, item) => MapEntry(key, _freeze(item))));

Object? _freeze(Object? value) => switch (value) {
  final Json object => immutableJson(object),
  final List values => List<Object?>.unmodifiable(values.map(_freeze)),
  _ => value,
};
