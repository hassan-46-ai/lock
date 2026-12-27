import 'dart:convert';

Map<String, dynamic> jsonDecodeMap(String s) =>
    jsonDecode(s) as Map<String, dynamic>;
String jsonEncodeMap(Map<String, dynamic> m) => jsonEncode(m);
