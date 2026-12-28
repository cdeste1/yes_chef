import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:yes_chef/services/substitution_service.dart';

void main() {
  test('the list that ships with the app can be read', () {
    final body = File('assets/substitutions.json').readAsStringSync();
    expect(SubstitutionService.parse(body), isNotEmpty);
  });

  test('only a readable download is kept', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    Future<String?> after(String body, [int status = 200]) async {
      await SubstitutionService.refresh(prefs,
          client: MockClient((_) async => http.Response(body, status)));
      return prefs.getString('cached_substitutions');
    }

    const good = '{"substitutions": [{"id": "a", "match": ["chervil"], '
        '"options": [{"name": "Parsley"}]}]}';
    expect(await after('<html>not found</html>'), isNull);
    expect(await after(good, 404), isNull);
    expect(await after(good), good);
    expect(await after('{"substitutions": []}'), good);
  });
}
