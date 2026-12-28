import 'dart:math';

import 'package:daybreak/challenges/exercises.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final level in Difficulty.values) {
    test('${level.label} keeps every four problems varied and keypad-safe', () {
      final deck = MathDeck(Random(42));
      for (var i = 0; i < 100; i++) {
        final operations = <String>{};
        for (var j = 0; j < 4; j++) {
          final problem = deck.next(level);
          expect(problem.answer, inInclusiveRange(1, 9999));
          operations.add(problem.prompt.replaceAll(RegExp('[^×÷+−]'), ''));
          if (problem.prompt.contains('÷')) {
            final parts = problem.prompt.split(' ');
            expect(int.parse(parts.first) % int.parse(parts[2]), 0);
          }
        }
        expect(operations, {'×+', '÷+', '+×', '−×'});
      }
    });
  }
}
