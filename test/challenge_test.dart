import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:zwanzigeins_game/app/challenge_state.dart';
import 'package:zwanzigeins_game/data/challenge_store.dart';
import 'package:zwanzigeins_game/domain/challenges/challenge.dart';
import 'package:zwanzigeins_game/domain/number_words.dart';

ChallengeResult result(
  String id, {
  int correct = 8,
  int ms = 2000,
  SpeechMode mode = SpeechMode.placeValue,
  ChallengeCategory category = ChallengeCategory.match,
  bool eligible = true,
}) => ChallengeResult(
  id: id,
  category: category,
  mode: mode,
  correct: correct,
  total: 10,
  elapsedMs: ms,
  playedAt: DateTime.utc(2026, 9, 13),
  eligible: eligible,
);

void main() {
  test('all categories have ten solvable tasks over many seeds', () {
    for (var seed = 0; seed < 100; seed++) {
      for (final category in ChallengeCategory.values) {
        final round = ChallengeFactory(random: Random(seed)).create(category);
        expect(round.questions.length, 10);
        if (category == ChallengeCategory.mixed) {
          expect(round.questions.map((q) => q.category).toSet().length, 4);
        }
        for (final q in round.questions) {
          expect(q.number, inInclusiveRange(11, 99));
          for (final mode in SpeechMode.values) {
            if (q.category != ChallengeCategory.addition) {
              expect(q.options(mode).toSet().length, 4);
              expect(q.options(mode), contains(q.answer(mode)));
            }
            if (q.category == ChallengeCategory.build) {
              final tokens = q.tokens(mode);
              final expected = mode == SpeechMode.placeValue
                  ? NumberWords.placeValueParts(q.number)
                  : [
                      q.number % 10 == 1
                          ? 'ein'
                          : NumberWords.traditional(q.number % 10),
                      'und',
                      NumberWords.traditional(q.number ~/ 10 * 10),
                    ];
              expect(tokens.toSet(), expected.toSet());
              expect(expected.join(), q.answer(mode));
              expect(q.tokens(mode), tokens);
            }
            if (q.category == ChallengeCategory.addition) {
              expect(q.leftOperand, isNotNull);
              for (final operand in [q.leftOperand!, q.rightOperand]) {
                expect(operand, inInclusiveRange(11, 88));
                expect(operand % 10, isNot(0));
              }
              expect(q.leftOperand! + q.rightOperand, q.number);
              expect(q.answer(mode), '${q.number}');
              expect(q.options(mode), isEmpty);
            }
          }
        }
      }
    }
  });
  test('addition rounds follow a fixed difficulty profile', () {
    for (var seed = 0; seed < 100; seed++) {
      final factory = ChallengeFactory(random: Random(seed));
      final addition = factory.create(ChallengeCategory.addition).questions;
      expect(addition.where((q) => q.crossesTen).length, 6);
      expect(addition.where((q) => !q.crossesTen).length, 4);
      // No task repeats, not even with swapped operands.
      expect(
        addition
            .map((q) => ([q.leftOperand!, q.rightOperand]..sort()).join('+'))
            .toSet()
            .length,
        10,
      );

      final mixed = factory
          .create(ChallengeCategory.mixed)
          .questions
          .where((q) => q.category == ChallengeCategory.addition)
          .toList();
      expect(mixed.map((q) => q.crossesTen).toSet(), {true, false});
    }
  });
  test('a duel mixes three kinds and has no mental arithmetic', () {
    for (var seed = 0; seed < 100; seed++) {
      final round = ChallengeFactory(random: Random(seed)).createDuel();
      expect(round.category, ChallengeCategory.mixed);
      expect(round.questions.length, 10);
      final kinds = [for (final q in round.questions) q.category];
      expect(kinds.toSet(), {
        ChallengeCategory.listen,
        ChallengeCategory.match,
        ChallengeCategory.build,
      });
      for (final kind in kinds.toSet()) {
        expect(kinds.where((k) => k == kind).length, greaterThanOrEqualTo(3));
      }
      for (final q in round.questions) {
        expect(q.leftOperand, isNull);
        for (final mode in SpeechMode.values) {
          expect(q.options(mode), contains(q.answer(mode)));
        }
      }
    }
  });
  test('addition is spoken per mode and explained tens first', () {
    final plain = ChallengeQuestion(
      number: 78,
      category: ChallengeCategory.addition,
      choices: const [],
      shuffleSeed: 0,
      leftOperand: 46,
    );
    expect(
      plain.additionSpeech(SpeechMode.placeValue),
      'vierzig sechs plus dreißig zwei',
    );
    expect(
      plain.additionSpeech(SpeechMode.traditional),
      'sechsundvierzig plus zweiunddreißig',
    );
    expect(plain.crossesTen, isFalse);
    expect(plain.additionSteps, ['40 + 30 = 70', '6 + 2 = 8', '70 + 8 = 78']);
    expect(plain.isTransposition('87'), isTrue);
    expect(plain.isTransposition('78'), isFalse);
    expect(plain.isTransposition('8'), isFalse);

    final carry = ChallengeQuestion(
      number: 85,
      category: ChallengeCategory.addition,
      choices: const [],
      shuffleSeed: 0,
      leftOperand: 38,
    );
    expect(carry.crossesTen, isTrue);
    expect(carry.additionSteps, ['30 + 40 = 70', '8 + 7 = 15', '70 + 15 = 85']);
  });
  test(
    'categories with addition keep bests under a new rule version',
    () async {
      expect(ChallengeRound.rulesFor(ChallengeCategory.addition), 'local-v2');
      expect(ChallengeRound.rulesFor(ChallengeCategory.mixed), 'local-v2');
      expect(ChallengeRound.rulesFor(ChallengeCategory.listen), 'local-v1');
      expect(
        result('x', category: ChallengeCategory.addition).rules,
        'local-v2',
      );

      final state = await ChallengeState.load(MemoryChallengeStore());
      final old = ChallengeResult(
        id: 'old',
        category: ChallengeCategory.addition,
        mode: SpeechMode.placeValue,
        correct: 10,
        total: 10,
        elapsedMs: 1000,
        playedAt: DateTime.utc(2026, 9, 13),
        eligible: true,
        rules: 'local-v1',
      );
      await state.record(old);
      await state.record(
        result('new', category: ChallengeCategory.addition, correct: 7),
      );
      // The old best stays stored but is neither shown nor counted.
      expect(state.bests.map((r) => r.id), ['old', 'new']);
      expect(state.currentBests.map((r) => r.id), ['new']);
      expect(
        ChallengeResult.fromJson(
          jsonDecode(jsonEncode(old.toJson())) as Map<String, dynamic>,
        ).rules,
        'local-v1',
      );
    },
  );
  test(
    'accuracy beats speed and only Zwanzigeins results create records',
    () async {
      final store = MemoryChallengeStore();
      var state = await ChallengeState.load(store);
      await state.record(result('a', correct: 9, ms: 9000));
      await state.record(result('b', correct: 8, ms: 100));
      await state.record(result('c', correct: 9, ms: 8000));
      await state.record(result('d', mode: SpeechMode.traditional));
      await state.record(result('e', category: ChallengeCategory.listen));
      await state.record(result('f', correct: 10, eligible: false));
      await state.record(result('f', correct: 10, eligible: false));
      state = await ChallengeState.load(store);
      expect(state.results.length, 6);
      expect(state.bests.map((r) => r.id), ['c', 'e']);
      await state.setMode(SpeechMode.placeValue);
      final encoded = jsonEncode(store.snapshot.toJson());
      final decoded = ChallengeSnapshot.fromJson(
        jsonDecode(encoded) as Map<String, dynamic>,
      );
      expect(decoded.preferredMode, SpeechMode.placeValue);
      expect(decoded.bests.map((r) => r.id), ['c', 'e']);
      await state.clearResults();
      expect(state.results, isEmpty);
      expect(state.bests, isEmpty);
      expect(state.preferredMode, SpeechMode.placeValue);
    },
  );
  test('best survives bounded history and writes serialize', () async {
    final state = await ChallengeState.load(MemoryChallengeStore());
    await state.record(result('best', correct: 10));
    await Future.wait([
      for (var i = 0; i < 55; i++) state.record(result('r$i')),
    ]);
    expect(state.results.length, 50);
    expect(state.bests.single.id, 'best');
  });
  test('failed save does not claim persistence and can be retried', () async {
    final store = FailingStore();
    final state = await ChallengeState.load(store);
    await expectLater(state.record(result('retry')), throwsStateError);
    expect(state.results, isEmpty);
    store.fail = false;
    await state.record(result('retry'));
    expect(state.results.single.id, 'retry');
  });
}

class FailingStore extends MemoryChallengeStore {
  bool fail = true;
  @override
  Future<void> save(ChallengeSnapshot snapshot) async {
    if (fail) throw StateError('disk unavailable');
    await super.save(snapshot);
  }
}
