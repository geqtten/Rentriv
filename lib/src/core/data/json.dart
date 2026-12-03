typedef Json = Map<String, dynamic>;

List<Json> rows(Object? value) => (value as List? ?? const []).cast<Json>();

List<String> strings(Object? value) => (value as List? ?? const []).cast<String>();

Json object(Object? value) => (value as Json?) ?? <String, dynamic>{};
