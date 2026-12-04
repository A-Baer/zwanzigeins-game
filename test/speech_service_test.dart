import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:zwanzigeins_game/services/speech_service.dart';

/// Answers like a platform implementation of the speech plugin.
class FakeTts extends FlutterTts {
  FakeTts({required this.speakResult, this.supported = true});

  final Object? speakResult;

  /// The web plugin answers nothing at all without speech synthesis.
  final bool supported;
  final List<String> spoken = [];

  /// Calls and browser events in the order they happened.
  final List<String> log = [];

  /// How the browser reports a cancelled utterance, if it does at all.
  void Function(FakeTts engine)? onCancel;

  @override
  Future<dynamic> speak(String text, {bool focus = false}) async {
    spoken.add(text);
    log.add('speak $text');
    return supported ? speakResult : null;
  }

  @override
  Future<dynamic> stop() async {
    log.add('stop');
    final report = onCancel;
    if (report != null) {
      Timer(const Duration(milliseconds: 20), () {
        log.add('cancelled');
        report(this);
      });
    }
    return supported ? 1 : null;
  }

  @override
  Future<dynamic> setLanguage(String language) async => supported ? 1 : null;

  @override
  Future<dynamic> setSpeechRate(double rate) async => supported ? 1 : null;

  @override
  Future<dynamic> setVolume(double volume) async => supported ? 1 : null;

  @override
  Future<dynamic> awaitSpeakCompletion(bool awaitCompletion) async =>
      supported ? 1 : null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a native engine reports speech by its result', () async {
    expect(
      await FlutterSpeechService(
        engine: FakeTts(speakResult: 1),
        isWeb: false,
      ).speak('zwanzig eins'),
      isTrue,
    );
    expect(
      await FlutterSpeechService(
        engine: FakeTts(speakResult: 0),
        isWeb: false,
      ).speak('zwanzig eins'),
      isFalse,
    );
    // Nothing came back from a native engine: not treated as spoken.
    expect(
      await FlutterSpeechService(
        engine: FakeTts(speakResult: null),
        isWeb: false,
      ).speak('zwanzig eins'),
      isFalse,
    );
  });

  test('the web engine returns nothing from speak and still counts', () async {
    final engine = FakeTts(speakResult: null);
    final service = FlutterSpeechService(engine: engine, isWeb: true);
    expect(await service.speak('vierzig sechs plus dreißig zwei'), isTrue);
    expect(await service.speak('zehn eins'), isTrue);
    expect(engine.spoken, ['vierzig sechs plus dreißig zwei', 'zehn eins']);
  });

  test('a replay on web waits until the cancelled speech has ended', () async {
    // The web plugin drops speak() while it still believes it is speaking.
    final engine = FakeTts(speakResult: null);
    final service = FlutterSpeechService(engine: engine, isWeb: true);
    expect(await service.speak('eins'), isTrue);
    engine.onCancel = (tts) => tts.errorHandler?.call('interrupted');
    expect(await service.speak('zwei'), isTrue);
    engine.onCancel = (tts) => tts.completionHandler?.call();
    expect(await service.speak('drei'), isTrue);
    expect(engine.log, [
      'stop',
      'speak eins',
      'stop',
      'cancelled',
      'speak zwei',
      'stop',
      'cancelled',
      'speak drei',
    ]);
  });

  test('a replay on web does not hang when the browser stays silent', () async {
    final engine = FakeTts(speakResult: null);
    final service = FlutterSpeechService(engine: engine, isWeb: true);
    expect(await service.speak('eins'), isTrue);
    final watch = Stopwatch()..start();
    expect(await service.speak('zwei'), isTrue);
    expect(watch.elapsedMilliseconds, lessThan(2000));
    expect(await service.speak('drei'), isTrue);
    expect(engine.spoken, ['eins', 'zwei', 'drei']);
  });

  test(
    'a browser without speech synthesis is reported as unavailable',
    () async {
      final service = FlutterSpeechService(
        engine: FakeTts(speakResult: null, supported: false),
        isWeb: true,
      );
      expect(await service.speak('zwanzig eins'), isFalse);
    },
  );
}
