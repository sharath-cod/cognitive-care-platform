// Regenerates backend/tests/fixtures/dart_language_registry.json:
//   cd mobile_app && dart run tool/emit_language_registry.dart > ../backend/tests/fixtures/dart_language_registry.json
import 'dart:convert';

import 'package:cognitive_care/language/language_registry.dart';

void main() => print(jsonEncode(languageRegistryJson()));
