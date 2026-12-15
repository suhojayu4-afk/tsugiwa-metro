import 'dart:convert';
import 'dart:io';

import 'package:tsugiwa_metro/data/models/city.dart';

CityData loadRegion(String id) {
  dynamic read(String f) =>
      jsonDecode(File('assets/cities/$id/$f.json').readAsStringSync());
  return CityData.fromJson(
    city: read('city'),
    stations: read('stations'),
    lines: read('lines'),
    timetables: read('timetables'),
  );
}
