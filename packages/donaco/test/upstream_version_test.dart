import 'package:donaco/donaco.dart';
import 'package:test/test.dart';

void main() {
  test('names a full VS Code release', () {
    expect(kUpstreamVersion, matches(RegExp(r'^\d+\.\d+\.\d+$')));
  });
}
