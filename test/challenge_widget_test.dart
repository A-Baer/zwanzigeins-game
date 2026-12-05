import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zwanzigeins_game/app/app_theme.dart';
import 'package:zwanzigeins_game/app/challenge_state.dart';
import 'package:zwanzigeins_game/app/zwanzigeins_app.dart';
import 'package:zwanzigeins_game/data/challenge_store.dart';
import 'package:zwanzigeins_game/domain/challenges/challenge.dart';
import 'package:zwanzigeins_game/domain/number_words.dart';
import 'package:zwanzigeins_game/services/speech_service.dart';
import 'package:zwanzigeins_game/ui/challenges/challenge_round_screen.dart';
import 'package:zwanzigeins_game/ui/widgets/common.dart';
import 'package:zwanzigeins_game/ui/widgets/digit_pad.dart';

import 'widget_test.dart'
    show MemoryProgressStore, FakeSpeechService, UnavailableSpeechService;

Future<void> reveal(WidgetTester tester, Finder finder) async {
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      250,
      scrollable: find.byType(Scrollable).last,
    );
  }
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await reveal(tester, finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> typeAnswer(WidgetTester tester, String digits) async {
  for (final digit in digits.split('')) {
    await tap(tester, find.byKey(Key('digit-$digit')));
  }
  await tap(tester, find.byKey(const Key('digit-submit')));
}

Future<void> solve(
  WidgetTester tester,
  ChallengeRound round,
  SpeechMode mode,
) async {
  await tap(tester, find.byKey(const Key('begin-challenge')));
  for (final q in round.questions) {
    if (q.category == ChallengeCategory.listen ||
        q.category == ChallengeCategory.addition) {
      await tap(tester, find.byKey(const Key('challenge-speak')));
    }
    if (q.category == ChallengeCategory.addition) {
      await typeAnswer(tester, q.answer(mode));
    } else if (q.category == ChallengeCategory.build) {
      final tokens = mode == SpeechMode.placeValue
          ? NumberWords.placeValueParts(q.number)
          : [
              q.number % 10 == 1
                  ? 'ein'
                  : NumberWords.traditional(q.number % 10),
              'und',
              NumberWords.traditional(q.number ~/ 10 * 10),
            ];
      for (final token in tokens) {
        await tap(tester, find.byKey(Key('token-$token')));
      }
      await tap(tester, find.byKey(const Key('check-build')));
    } else {
      await tap(tester, find.byKey(Key('challenge-answer-${q.answer(mode)}')));
    }
    final next = find.byKey(const Key('challenge-next'));
    if (q == round.questions.last) {
      await reveal(tester, next);
      await tester.tap(next);
      await tester.tap(next);
      await tester.pumpAndSettle();
    } else {
      await tap(tester, next);
    }
  }
}

class RecordingSpeechService implements SpeechService {
  final List<String> spoken = [];

  @override
  Future<bool> speak(String text) async {
    spoken.add(text);
    return true;
  }

  @override
  Future<void> stop() async {}
}

void main() {
  testWidgets('complete mixed round saves a Zwanzigeins result', (
    tester,
  ) async {
    final state = await ChallengeState.load(MemoryChallengeStore());
    final round = ChallengeFactory(random: Random(4))
        .create(ChallengeCategory.mixed);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ChallengeRoundScreen(
          round: round,
          modes: const [SpeechMode.placeValue],
          state: state,
          speechService: FakeSpeechService(),
        ),
      ),
    );
    await solve(tester, round, SpeechMode.placeValue);
    expect(find.text('Runde geschafft!'), findsOneWidget);
    expect(state.results.single.correct, 10);
    expect(state.bests.single.mode, SpeechMode.placeValue);
  });
  testWidgets('duel uses fixed speech roles and creates no personal record', (
    tester,
  ) async {
    final state = await ChallengeState.load(MemoryChallengeStore());
    final round = ChallengeFactory(random: Random(2)).createDuel();
    final speech = RecordingSpeechService();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ChallengeRoundScreen(
          round: round,
          modes: const [SpeechMode.traditional, SpeechMode.placeValue],
          state: state,
          speechService: speech,
        ),
      ),
    );
    await solve(tester, round, SpeechMode.traditional);
    expect(find.text('Spieler 2, bist du bereit?'), findsOneWidget);
    expect(find.text('10 / 10 richtig'), findsNothing);
    await solve(tester, round, SpeechMode.placeValue);
    expect(find.text('10 / 10 richtig'), findsNWidgets(2));
    // Each player hears the listening tasks in their own number words.
    expect(speech.spoken, [
      for (final mode in [SpeechMode.traditional, SpeechMode.placeValue])
        for (final q in round.questions)
          if (q.category == ChallengeCategory.listen)
            NumberWords.speakable(q.number, mode),
    ]);
    expect(state.results, isEmpty);
    expect(state.bests, isEmpty);
  });
  testWidgets('audio fallback completes as practice without best', (
    tester,
  ) async {
    final state = await ChallengeState.load(MemoryChallengeStore());
    final round = ChallengeFactory(random: Random(1))
        .create(ChallengeCategory.listen);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ChallengeRoundScreen(
          round: round,
          modes: const [SpeechMode.placeValue],
          state: state,
          speechService: UnavailableSpeechService(),
        ),
      ),
    );
    await solve(tester, round, SpeechMode.placeValue);
    expect(state.results.single.eligible, isFalse);
    expect(state.bests, isEmpty);
  });
  testWidgets('app backgrounding makes round ineligible', (tester) async {
    final state = await ChallengeState.load(MemoryChallengeStore());
    final round = ChallengeFactory(random: Random(1))
        .create(ChallengeCategory.match);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ChallengeRoundScreen(
          round: round,
          modes: const [SpeechMode.placeValue],
          state: state,
          speechService: FakeSpeechService(),
        ),
      ),
    );
    await tap(tester, find.byKey(const Key('begin-challenge')));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    for (final q in round.questions) {
      await tap(
        tester,
        find.byKey(Key('challenge-answer-${q.answer(SpeechMode.placeValue)}')),
      );
      await tap(tester, find.byKey(const Key('challenge-next')));
    }
    expect(state.results.single.eligible, isFalse);
  });
  testWidgets('addition is heard, typed and explained tens first', (
    tester,
  ) async {
    final state = await ChallengeState.load(MemoryChallengeStore());
    final round = ChallengeFactory(random: Random(8))
        .create(ChallengeCategory.addition);
    final speech = RecordingSpeechService();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ChallengeRoundScreen(
          round: round,
          modes: const [SpeechMode.placeValue],
          state: state,
          speechService: speech,
        ),
      ),
    );

    await tap(tester, find.byKey(const Key('begin-challenge')));
    final first = round.questions.first;
    // The task is not readable before it was heard, and the pad stays locked.
    expect(find.text(first.additionExpression), findsNothing);
    expect(find.byKey(const Key('addition-expression')), findsNothing);
    await tester.tap(find.byKey(const Key('digit-1')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('digit-slot-0')),
        matching: find.text('1'),
      ),
      findsNothing,
    );

    await tap(tester, find.byKey(const Key('challenge-speak')));
    expect(speech.spoken.single, first.additionSpeech(SpeechMode.placeValue));

    // Backspace corrects the entry before it is checked.
    await tap(tester, find.byKey(const Key('digit-1')));
    await tap(tester, find.byKey(const Key('digit-back')));
    final reversed = '${first.number}'.split('').reversed.join();
    final wrong = reversed == '${first.number}' ? '10' : reversed;
    await typeAnswer(tester, wrong);
    if (wrong == reversed) {
      expect(find.textContaining('Zahlendreher'), findsOneWidget);
    } else {
      expect(find.text('Fast. Schau dir den Rechenweg an.'), findsOneWidget);
    }
    expect(
      find.text('${first.additionExpression} = ${first.number}'),
      findsOneWidget,
    );
    expect(
      find.text('Zehner zuerst: ${first.additionSteps.first}'),
      findsOneWidget,
    );
    expect(
      find.textContaining(NumberWords.placeValue(first.number)),
      findsOneWidget,
    );
    // The keys make room for the worked solution.
    expect(find.byKey(const Key('digit-1')), findsNothing);
    await tap(tester, find.byKey(const Key('challenge-next')));

    for (final q in round.questions.skip(1)) {
      await tap(tester, find.byKey(const Key('challenge-speak')));
      await typeAnswer(tester, q.answer(SpeechMode.placeValue));
      await tap(tester, find.byKey(const Key('challenge-next')));
    }
    expect(state.results.single.category, ChallengeCategory.addition);
    expect(state.results.single.correct, 9);
    expect(state.results.single.rules, 'local-v2');
    expect(state.results.single.eligible, isTrue);
    expect(state.bests.single.id, state.results.single.id);
  });
  testWidgets('addition without audio is read and counts as practice', (
    tester,
  ) async {
    final state = await ChallengeState.load(MemoryChallengeStore());
    final round = ChallengeFactory(random: Random(3))
        .create(ChallengeCategory.addition);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ChallengeRoundScreen(
          round: round,
          modes: const [SpeechMode.placeValue],
          state: state,
          speechService: UnavailableSpeechService(),
        ),
      ),
    );
    await tap(tester, find.byKey(const Key('begin-challenge')));
    await tap(tester, find.byKey(const Key('challenge-speak')));
    expect(
      find.text(round.questions.first.additionSpeech(SpeechMode.placeValue)),
      findsOneWidget,
    );
    await typeAnswer(
      tester,
      round.questions.first.answer(SpeechMode.placeValue),
    );
    await tap(tester, find.byKey(const Key('challenge-next')));
    for (final q in round.questions.skip(1)) {
      await tap(tester, find.byKey(const Key('challenge-speak')));
      await typeAnswer(tester, q.answer(SpeechMode.placeValue));
      await tap(tester, find.byKey(const Key('challenge-next')));
    }
    expect(state.results.single.eligible, isFalse);
    expect(state.bests, isEmpty);
  });
  testWidgets('a hardware keyboard drives the addition pad', (tester) async {
    final state = await ChallengeState.load(MemoryChallengeStore());
    final round = ChallengeFactory(random: Random(6))
        .create(ChallengeCategory.addition);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ChallengeRoundScreen(
          round: round,
          modes: const [SpeechMode.placeValue],
          state: state,
          speechService: FakeSpeechService(),
        ),
      ),
    );
    await tap(tester, find.byKey(const Key('begin-challenge')));
    final first = round.questions.first;
    final digits = '${first.number}'.split('');
    Finder slot(int index, String digit) => find.descendant(
      of: find.byKey(Key('digit-slot-$index')),
      matching: find.text(digit),
    );

    // Keys are ignored until the task was heard.
    await tester.sendKeyEvent(LogicalKeyboardKey.digit7, character: '7');
    await tester.pumpAndSettle();
    expect(slot(0, '7'), findsNothing);

    await tap(tester, find.byKey(const Key('challenge-speak')));
    await tester.sendKeyEvent(LogicalKeyboardKey.digit0, character: '0');
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    for (final digit in digits) {
      await tester.sendKeyEvent(
        LogicalKeyboardKey(0x30 + int.parse(digit)),
        character: digit,
      );
    }
    await tester.pumpAndSettle();
    expect(slot(0, digits[0]), findsOneWidget);
    expect(slot(1, digits[1]), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('Richtig – genau so!'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('2/10'), findsOneWidget);
    expect(find.text('Richtig – genau so!'), findsNothing);
  });
  testWidgets('reading an addition task instead makes the round practice', (
    tester,
  ) async {
    final state = await ChallengeState.load(MemoryChallengeStore());
    final round = ChallengeFactory(random: Random(9))
        .create(ChallengeCategory.addition);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ChallengeRoundScreen(
          round: round,
          modes: const [SpeechMode.placeValue],
          state: state,
          speechService: FakeSpeechService(),
        ),
      ),
    );
    await tap(tester, find.byKey(const Key('begin-challenge')));
    final first = round.questions.first;
    await tap(tester, find.text('Stattdessen lesen (ohne Bestwert)'));
    expect(
      find.text(first.additionSpeech(SpeechMode.placeValue)),
      findsOneWidget,
    );
    // An incomplete entry cannot be checked, by key or by keyboard.
    await tap(tester, find.byKey(Key('digit-${'${first.number}'[0]}')));
    await tester.tap(find.byKey(const Key('digit-submit')));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('challenge-next')), findsNothing);
    await tap(tester, find.byKey(Key('digit-${'${first.number}'[1]}')));
    await tap(tester, find.byKey(const Key('digit-submit')));
    expect(find.text('Richtig – genau so!'), findsOneWidget);
    await tap(tester, find.byKey(const Key('challenge-next')));
    for (final q in round.questions.skip(1)) {
      await tap(tester, find.byKey(const Key('challenge-speak')));
      await typeAnswer(tester, q.answer(SpeechMode.placeValue));
      await tap(tester, find.byKey(const Key('challenge-next')));
    }
    expect(state.results.single.correct, 10);
    expect(state.results.single.eligible, isFalse);
    expect(state.bests, isEmpty);
  });
  // Viewport, top inset and bottom inset of common phones and of a mobile
  // browser with its toolbars shown.
  for (final (size, top, bottom) in [
    (const Size(390, 844), 47.0, 34.0),
    (const Size(360, 800), 24.0, 16.0),
    (const Size(375, 667), 20.0, 0.0),
    (const Size(390, 664), 0.0, 0.0),
    (const Size(320, 568), 20.0, 0.0),
  ]) {
    testWidgets('addition pad stays on screen at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = FakeViewPadding(top: top, bottom: bottom);
      tester.view.viewPadding = FakeViewPadding(top: top, bottom: bottom);
      addTearDown(tester.view.reset);
      final state = await ChallengeState.load(MemoryChallengeStore());
      final round = ChallengeFactory(random: Random(7))
          .create(ChallengeCategory.addition);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ChallengeRoundScreen(
            round: round,
            modes: const [SpeechMode.placeValue],
            state: state,
            speechService: FakeSpeechService(),
          ),
        ),
      );
      await tap(tester, find.byKey(const Key('begin-challenge')));
      expect(tester.takeException(), isNull);

      // Without any scrolling: the whole pad is above the bottom inset and
      // the listen button is fully visible above it.
      final usableBottom = size.height - bottom;
      final keys = tester.getRect(find.byType(DigitKeys));
      final speak = tester.getRect(find.byKey(const Key('challenge-speak')));
      expect(keys.bottom, lessThanOrEqualTo(usableBottom));
      expect(speak.bottom, lessThanOrEqualTo(keys.top));
      expect(find.byKey(const Key('challenge-speak')).hitTestable(), findsOne);
      if (size.height >= 660) {
        // On these screens the slots sit above the pad as well.
        final slots = tester.getRect(find.byType(DigitSlots));
        expect(slots.bottom, lessThanOrEqualTo(keys.top));
      }

      await tester.tap(find.byKey(const Key('challenge-speak')));
      await tester.pumpAndSettle();
      for (final digit in '${round.questions.first.number}'.split('')) {
        await tester.tap(find.byKey(Key('digit-$digit')));
        await tester.pump();
      }
      await tester.tap(find.byKey(const Key('digit-submit')));
      await tester.pumpAndSettle();
      expect(find.text('Richtig – genau so!'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
    for (final unavailable in [true, false]) {
      testWidgets('a read addition task is visible above the pad at $size '
          '(${unavailable ? 'no speech' : 'read instead'})', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.view.padding = FakeViewPadding(top: top, bottom: bottom);
        tester.view.viewPadding = FakeViewPadding(top: top, bottom: bottom);
        addTearDown(tester.view.reset);
        final state = await ChallengeState.load(MemoryChallengeStore());
        final round = ChallengeFactory(random: Random(7))
            .create(ChallengeCategory.addition);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: ChallengeRoundScreen(
              round: round,
              modes: const [SpeechMode.placeValue],
              state: state,
              speechService: unavailable
                  ? UnavailableSpeechService()
                  : FakeSpeechService(),
            ),
          ),
        );
        await tap(tester, find.byKey(const Key('begin-challenge')));
        // No scrolling from here on: plain taps at what is on screen.
        await tester.tap(
          unavailable
              ? find.byKey(const Key('challenge-speak'))
              : find.text('Stattdessen lesen (ohne Bestwert)'),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final keys = tester.getRect(find.byType(DigitKeys));
        final task = find.byKey(const Key('challenge-fallback'));
        expect(task.hitTestable(), findsOne);
        expect(tester.getRect(task).bottom, lessThanOrEqualTo(keys.top));
        expect(
          find.text(
            round.questions.first.additionSpeech(SpeechMode.placeValue),
          ),
          findsOneWidget,
        );
        expect(
          tester.getRect(find.byKey(const Key('challenge-speak'))).bottom,
          lessThanOrEqualTo(keys.top),
        );
        expect(keys.bottom, lessThanOrEqualTo(size.height - bottom));
        expect(find.text('Stattdessen lesen (ohne Bestwert)'), findsNothing);
      });
    }
  }
  // Phones with large accessibility text and a short phone with system bars.
  for (final (size, top, bottom, scale) in [
    (const Size(375, 667), 20.0, 0.0, 1.5),
    (const Size(390, 844), 47.0, 34.0, 1.3),
    (const Size(390, 844), 47.0, 34.0, 2.0),
    (const Size(360, 640), 24.0, 48.0, 1.0),
  ]) {
    testWidgets('listen button stays above the pad at $size, text x$scale', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.view.padding = FakeViewPadding(top: top, bottom: bottom);
      tester.view.viewPadding = FakeViewPadding(top: top, bottom: bottom);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final state = await ChallengeState.load(MemoryChallengeStore());
      final round = ChallengeFactory(random: Random(7))
          .create(ChallengeCategory.addition);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: ChallengeRoundScreen(
            round: round,
            modes: const [SpeechMode.placeValue],
            state: state,
            speechService: FakeSpeechService(),
          ),
        ),
      );
      await tap(tester, find.byKey(const Key('begin-challenge')));
      expect(tester.takeException(), isNull);
      final keys = tester.getRect(find.byType(DigitKeys));
      final speak = find.byKey(const Key('challenge-speak'));
      expect(speak.hitTestable(), findsOne);
      expect(tester.getRect(speak).bottom, lessThanOrEqualTo(keys.top));
      expect(keys.bottom, lessThanOrEqualTo(size.height - bottom));
    });
  }
  testWidgets('addition task has no overflow at double text size', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final state = await ChallengeState.load(MemoryChallengeStore());
    final round = ChallengeFactory(random: Random(7))
        .create(ChallengeCategory.addition);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ChallengeRoundScreen(
          round: round,
          modes: const [SpeechMode.placeValue],
          state: state,
          speechService: FakeSpeechService(),
        ),
      ),
    );
    await tap(tester, find.byKey(const Key('begin-challenge')));
    expect(tester.takeException(), isNull);
    await tap(tester, find.byKey(const Key('challenge-speak')));
    await typeAnswer(tester, '${round.questions.first.number}');
    expect(tester.takeException(), isNull);
  });
  testWidgets('boards and hub ignore bests kept under earlier rules', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1300, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ChallengeResult best(String id, String rules, int correct) =>
        ChallengeResult(
          id: id,
          category: ChallengeCategory.addition,
          mode: SpeechMode.placeValue,
          correct: correct,
          total: 10,
          elapsedMs: 42000,
          playedAt: DateTime.utc(2026, 9, 13),
          eligible: true,
          rules: rules,
        );
    final store = MemoryChallengeStore();
    final seed = await ChallengeState.load(store);
    await seed.record(best('old', 'local-v1', 10));
    await tester.pumpWidget(
      ZwanzigeinsApp(
        progressStore: MemoryProgressStore(),
        challengeStore: store,
        speechService: FakeSpeechService(),
      ),
    );
    await tester.pumpAndSettle();
    // One stored round, but no best that still counts.
    final pill = tester.widget<MetricPill>(
      find.byWidgetPredicate(
        (widget) => widget is MetricPill && widget.label == 'Bestwerte',
      ),
    );
    expect(pill.value, '0');

    await tap(tester, find.text('Ranglisten'));
    await tap(tester, find.widgetWithText(ChoiceChip, 'Kopfrechnen'));
    expect(
      find.text('Hier ist noch Platz für deinen ersten Versuch.'),
      findsOneWidget,
    );
    expect(find.text('10 / 10 richtig'), findsNothing);
  });
  testWidgets(
    'challenge rules are fixed and shared play precedes disciplines',
    (tester) async {
      tester.view.physicalSize = const Size(1300, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ZwanzigeinsApp(
          progressStore: MemoryProgressStore(),
          challengeStore: MemoryChallengeStore(),
          speechService: FakeSpeechService(),
        ),
      );
      await tester.pumpAndSettle();

      final shared = find.byKey(const Key('shared-play-heading'));
      final disciplines = find.byKey(const Key('discipline-heading'));
      expect(
        tester.getTopLeft(shared).dy,
        lessThan(tester.getTopLeft(disciplines).dy),
      );
      expect(find.text('Kopfrechnen'), findsOneWidget);

      await tap(tester, find.text('Duell vorbereiten'));
      expect(find.text('Spieler 1'), findsOneWidget);
      expect(find.text('Traditionell'), findsOneWidget);
      expect(find.text('Spieler 2'), findsOneWidget);
      expect(find.text('Zwanzigeins'), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
    },
  );

  testWidgets('rankings and profile offer no speech-mode selection', (
    tester,
  ) async {
    await tester.pumpWidget(
      ZwanzigeinsApp(
        progressStore: MemoryProgressStore(),
        challengeStore: MemoryChallengeStore(),
        speechService: FakeSpeechService(),
      ),
    );
    await tester.pumpAndSettle();

    await tap(tester, find.text('Ranglisten'));
    expect(find.textContaining('ausschließlich'), findsOneWidget);
    expect(find.text('Traditionell'), findsNothing);

    await tap(tester, find.text('Profil'));
    expect(find.text('Bevorzugte Sprechweise'), findsNothing);
  });
  testWidgets('a duel started from the hub has no mental arithmetic', (
    tester,
  ) async {
    await tester.pumpWidget(
      ZwanzigeinsApp(
        progressStore: MemoryProgressStore(),
        challengeStore: MemoryChallengeStore(),
        speechService: FakeSpeechService(),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Duell vorbereiten'));
    final rules = tester.widget<Text>(
      find.byKey(const Key('challenge-setup-rules')),
    );
    expect(rules.data, isNot(contains('Kopfrechnen')));
    await tap(tester, find.byKey(const Key('start-configured-challenge')));
    final screen = tester.widget<ChallengeRoundScreen>(
      find.byType(ChallengeRoundScreen),
    );
    expect(screen.modes, [SpeechMode.traditional, SpeechMode.placeValue]);
    expect(screen.round.questions.length, 10);
    expect(
      screen.round.questions.map((q) => q.category),
      isNot(contains(ChallengeCategory.addition)),
    );
  });
  testWidgets('single rounds keep mental arithmetic in the mix', (
    tester,
  ) async {
    await tester.pumpWidget(
      ZwanzigeinsApp(
        progressStore: MemoryProgressStore(),
        challengeStore: MemoryChallengeStore(),
        speechService: FakeSpeechService(),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('start-mixed')));
    final rules = tester.widget<Text>(
      find.byKey(const Key('challenge-setup-rules')),
    );
    expect(rules.data, contains('Kopfrechnen'));
    await tap(tester, find.byKey(const Key('start-configured-challenge')));
    final screen = tester.widget<ChallengeRoundScreen>(
      find.byType(ChallengeRoundScreen),
    );
    expect(screen.modes, [SpeechMode.placeValue]);
    expect(
      screen.round.questions.map((q) => q.category),
      contains(ChallengeCategory.addition),
    );
  });
  for (final size in [
    const Size(320, 700),
    const Size(390, 844),
    const Size(1300, 900),
  ]) {
    testWidgets('challenge navigation and setup fit $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ZwanzigeinsApp(
          progressStore: MemoryProgressStore(),
          challengeStore: MemoryChallengeStore(),
          speechService: FakeSpeechService(),
        ),
      );
      await tester.pumpAndSettle();
      for (final label in ['Ranglisten', 'Profil', 'Lernen', 'Challenges']) {
        await tap(tester, find.text(label).last);
        expect(tester.takeException(), isNull);
      }
      await tap(tester, find.byKey(const Key('start-mixed')));
      expect(find.text('Deine Zahl. Deine Richtung.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tap(tester, find.byKey(const Key('start-configured-challenge')));
      await tap(tester, find.byKey(const Key('begin-challenge')));
      expect(tester.takeException(), isNull);
    });
  }
}
