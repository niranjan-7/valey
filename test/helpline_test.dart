import 'package:flutter_test/flutter_test.dart';
import 'package:valey/features/banks/widgets/helpline_dialog.dart';

void main() {
  test('helpline accepts phone numbers and empty, rejects other text', () {
    expect(helplineProblem(''), isNull);
    expect(helplineProblem('1800 202 6161'), isNull);
    expect(helplineProblem('+91 (22) 6160-6161'), isNull);
    expect(helplineProblem('abc'), isNotNull);
    expect(helplineProblem('12'), isNotNull);
  });
}
