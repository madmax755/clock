import 'dart:math';

enum Difficulty {
  hard('Hard', 8, 3, 10),
  expert('Expert', 10, 4, 15),
  extreme('Extreme', 12, 5, 20);

  const Difficulty(this.label, this.math, this.memory, this.taps);
  final String label;
  final int math, memory, taps;

  int rounds(String method) => switch (method) {
    'math' => math,
    'memory' => memory,
    'taps' => taps,
    _ => throw ArgumentError.value(method),
  };

  String description(String method) => switch (method) {
    'math' => '$math two-step problems',
    'memory' => '$memory sequences, 5–${4 + memory} digits',
    'taps' => '$taps shuffled targets',
    _ => throw ArgumentError.value(method),
  };
}

typedef Problem = ({String prompt, int answer});

class MathDeck {
  MathDeck(this.random);
  final Random random;
  final _kinds = <int>[];

  Problem next(Difficulty difficulty) {
    // Deal a balanced mix, including exact division and grouped expressions.
    if (_kinds.isEmpty) _kinds.addAll([0, 1, 2, 3]..shuffle(random));
    final a = switch (difficulty) {
      Difficulty.hard => 13 + random.nextInt(17),
      Difficulty.expert => 31 + random.nextInt(49),
      Difficulty.extreme => 43 + random.nextInt(55),
    };
    final b = switch (difficulty) {
      Difficulty.hard => 4 + random.nextInt(6),
      Difficulty.expert => 7 + random.nextInt(8),
      Difficulty.extreme => 13 + random.nextInt(17),
    };
    final c = 17 + random.nextInt(65);
    return switch (_kinds.removeLast()) {
      0 => (prompt: '$a × $b + $c', answer: a * b + c),
      1 => (prompt: '${a * b} ÷ $b + $c', answer: a + c),
      2 => (prompt: '($a + $c) × $b', answer: (a + c) * b),
      _ => (prompt: '${a * b + c} − ($a × $b)', answer: c),
    };
  }

  // Escape has its own time limit and stays single-operation.
  Problem escape(int step) {
    final a = 42 + random.nextInt(58);
    final b = 13 + random.nextInt(26);
    final factor = 4 + random.nextInt(6);
    return switch (step % 3) {
      0 => (prompt: '$a − $b', answer: a - b),
      1 => (prompt: '$b × $factor', answer: b * factor),
      _ => (prompt: '$a + $b', answer: a + b),
    };
  }
}
