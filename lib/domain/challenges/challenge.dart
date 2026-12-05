import 'dart:math';

import '../number_words.dart';

enum ChallengeCategory { mixed, listen, match, build, addition }

extension CategoryLabel on ChallengeCategory {
  String get label => switch (this) {
    ChallengeCategory.mixed => 'Zahlenmix',
    ChallengeCategory.listen => 'Hörspur',
    ChallengeCategory.match => 'Zahlwort finden',
    ChallengeCategory.build => 'Bausteine ordnen',
    ChallengeCategory.addition => 'Kopfrechnen',
  };
  String get description => switch (this) {
    ChallengeCategory.mixed =>
      'Zehn Aufgaben. Vier Spielarten. Dein Zahlengefühl zählt.',
    ChallengeCategory.listen =>
      'Höre die Zahl und wähle die richtigen Ziffern.',
    ChallengeCategory.match => 'Finde zu den Ziffern das passende Zahlwort.',
    ChallengeCategory.build =>
      'Setze die Wortbausteine in die richtige Reihenfolge.',
    ChallengeCategory.addition =>
      'Höre die Aufgabe und tippe das Ergebnis ein.',
  };
}

extension ModeLabel on SpeechMode {
  String get label =>
      this == SpeechMode.traditional ? 'Traditionell' : 'Zwanzigeins';
  String get example =>
      this == SpeechMode.traditional ? 'einundzwanzig' : 'zwanzigeins';
  String word(int number) => this == SpeechMode.traditional
      ? NumberWords.traditional(number)
      : NumberWords.placeValue(number);
}

/// Local practice rules only. Online tasks must be supplied by the server.
class ChallengeQuestion {
  ChallengeQuestion({
    required this.number,
    required this.category,
    required List<int> choices,
    required this.shuffleSeed,
    this.leftOperand,
  }) : assert(
         category != ChallengeCategory.addition || leftOperand != null,
         'Addition questions require a left operand.',
       ),
       choices = List.unmodifiable(choices);
  final int number;
  final ChallengeCategory category;
  final List<int> choices;
  final int shuffleSeed;
  final int? leftOperand;

  int get rightOperand => number - leftOperand!;
  String get additionExpression => '$leftOperand + $rightOperand';

  /// True when the ones of both operands add up to ten or more.
  bool get crossesTen => leftOperand! % 10 + rightOperand % 10 >= 10;

  /// The task as it is read aloud, and shown as the reading fallback.
  String additionSpeech(SpeechMode mode) =>
      '${NumberWords.speakable(leftOperand!, mode)} plus '
      '${NumberWords.speakable(rightOperand, mode)}';

  /// Tens first, then ones, then both together: the order the digits are
  /// written in.
  List<String> get additionSteps {
    final left = leftOperand!;
    final right = rightOperand;
    final tens = left ~/ 10 * 10 + right ~/ 10 * 10;
    final ones = left % 10 + right % 10;
    return <String>[
      '${left ~/ 10 * 10} + ${right ~/ 10 * 10} = $tens',
      '${left % 10} + ${right % 10} = $ones',
      '$tens + $ones = $number',
    ];
  }

  /// True when [typed] is the answer with tens and ones swapped.
  bool isTransposition(String typed) =>
      typed.length == 2 &&
      typed != '$number' &&
      typed.split('').reversed.join() == '$number';

  String answer(SpeechMode mode) =>
      category == ChallengeCategory.listen ||
          category == ChallengeCategory.addition
      ? '$number'
      : mode.word(number);
  List<String> options(SpeechMode mode) => choices
      .map(
        (n) =>
            category == ChallengeCategory.listen ||
                category == ChallengeCategory.addition
            ? '$n'
            : mode.word(n),
      )
      .toList();
  List<String> tokens(SpeechMode mode) {
    final direct = NumberWords.placeValueParts(number);
    final parts = mode == SpeechMode.placeValue
        ? direct
        : <String>[
            number % 10 == 1 ? 'ein' : NumberWords.traditional(number % 10),
            'und',
            NumberWords.traditional(number ~/ 10 * 10),
          ];
    return List<String>.from(parts)..shuffle(Random(shuffleSeed));
  }
}

class ChallengeRound {
  ChallengeRound({
    required this.id,
    required this.category,
    required List<ChallengeQuestion> questions,
  }) : questions = List.unmodifiable(questions);

  /// Listening addition with typed answers and fixed difficulty steps is not
  /// comparable with the earlier multiple-choice rounds, so every category
  /// that contains addition tasks keeps its bests under a new rule version.
  static String rulesFor(ChallengeCategory category) =>
      category == ChallengeCategory.addition ||
          category == ChallengeCategory.mixed
      ? 'local-v2'
      : 'local-v1';
  final String id;
  final ChallengeCategory category;
  final List<ChallengeQuestion> questions;
}

class ChallengeFactory {
  ChallengeFactory({Random? random}) : random = random ?? Random();
  final Random random;

  /// Two two-digit operands without full tens whose sum stays below 100,
  /// split by whether the ones cross the ten.
  static final List<(int, int)> _plainPairs = _additionPairs(crossesTen: false);
  static final List<(int, int)> _carryPairs = _additionPairs(crossesTen: true);

  static List<(int, int)> _additionPairs({required bool crossesTen}) => [
    for (var left = 11; left <= 88; left++)
      for (var right = 11; left + right <= 99; right++)
        if (left % 10 != 0 &&
            right % 10 != 0 &&
            (left % 10 + right % 10 >= 10) == crossesTen)
          (left, right),
  ];

  static const List<ChallengeCategory> _mixKinds = [
    ChallengeCategory.listen,
    ChallengeCategory.match,
    ChallengeCategory.build,
    ChallengeCategory.addition,
  ];

  /// A duel has no mental arithmetic: it mixes the other three kinds.
  static const List<ChallengeCategory> _duelKinds = [
    ChallengeCategory.listen,
    ChallengeCategory.match,
    ChallengeCategory.build,
  ];

  ChallengeRound create(ChallengeCategory category) => _create(
    category,
    category == ChallengeCategory.mixed ? _mixKinds : [category],
  );

  /// The task mix both players of a duel solve.
  ChallengeRound createDuel() => _create(ChallengeCategory.mixed, _duelKinds);

  ChallengeRound _create(
    ChallengeCategory category,
    List<ChallengeCategory> mix,
  ) {
    final kinds = List.generate(10, (i) => mix[i % mix.length])
      ..shuffle(random);
    // Fixed difficulty profile: two fifths of the addition tasks stay within
    // the ten, the rest cross it. Only the order is random.
    final additions = kinds
        .where((kind) => kind == ChallengeCategory.addition)
        .length;
    final plain = (additions * 2 / 5).ceil();
    final carries = [for (var i = 0; i < additions; i++) i >= plain]
      ..shuffle(random);
    final usedPairs = <(int, int)>{};
    var additionIndex = 0;
    final questions = kinds.map((kind) {
      if (kind == ChallengeCategory.addition) {
        final pairs = carries[additionIndex++] ? _carryPairs : _plainPairs;
        // A round never repeats a task, not even with swapped operands.
        var pair = pairs[random.nextInt(pairs.length)];
        while (usedPairs.contains(pair) ||
            usedPairs.contains((pair.$2, pair.$1))) {
          pair = pairs[random.nextInt(pairs.length)];
        }
        usedPairs.add(pair);
        return ChallengeQuestion(
          number: pair.$1 + pair.$2,
          category: kind,
          choices: const [],
          shuffleSeed: random.nextInt(1 << 30),
          leftOperand: pair.$1,
        );
      }
      final pool = [
        for (int n = 11; n <= 99; n++)
          if (kind != ChallengeCategory.build || (n >= 21 && n % 10 != 0)) n,
      ]..shuffle(random);
      final number = pool.first;
      final distractors = pool.skip(1).take(3);
      final choices = [number, ...distractors]..shuffle(random);
      return ChallengeQuestion(
        number: number,
        category: kind,
        choices: choices,
        shuffleSeed: random.nextInt(1 << 30),
      );
    }).toList();
    return ChallengeRound(
      id: '${DateTime.now().microsecondsSinceEpoch}-${random.nextInt(1 << 30)}',
      category: category,
      questions: questions,
    );
  }
}

class ChallengeResult {
  ChallengeResult({
    required this.id,
    required this.category,
    required this.mode,
    required this.correct,
    required this.total,
    required this.elapsedMs,
    required this.playedAt,
    required this.eligible,
    String? rules,
  }) : rules = rules ?? ChallengeRound.rulesFor(category);
  final String id;
  final ChallengeCategory category;
  final SpeechMode mode;
  final int correct;
  final int total;
  final int elapsedMs;
  final DateTime playedAt;
  final bool eligible;
  final String rules;
  String get boardKey => '${category.name}/${mode.name}/$rules/$total';
  String get timeLabel => '${(elapsedMs / 1000).toStringAsFixed(1)} s';
  int compareScore(ChallengeResult other) {
    final accuracy = other.correct.compareTo(correct);
    return accuracy != 0 ? accuracy : elapsedMs.compareTo(other.elapsedMs);
  }

  Map<String, Object> toJson() => {
    'id': id,
    'category': category.name,
    'mode': mode.name,
    'correct': correct,
    'total': total,
    'elapsedMs': elapsedMs,
    'playedAt': playedAt.toIso8601String(),
    'eligible': eligible,
    'rules': rules,
  };
  factory ChallengeResult.fromJson(Map<String, dynamic> json) {
    final result = ChallengeResult(
      id: json['id'] as String,
      category: ChallengeCategory.values.byName(json['category'] as String),
      mode: SpeechMode.values.byName(json['mode'] as String),
      correct: json['correct'] as int,
      total: json['total'] as int,
      elapsedMs: json['elapsedMs'] as int,
      playedAt: DateTime.parse(json['playedAt'] as String),
      eligible: json['eligible'] as bool,
      rules: json['rules'] as String,
    );
    if (result.total <= 0 ||
        result.correct < 0 ||
        result.correct > result.total ||
        result.elapsedMs < 0) {
      throw const FormatException('Invalid local result');
    }
    return result;
  }
}
