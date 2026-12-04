import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

abstract interface class SpeechService {
  Future<bool> speak(String text);
  Future<void> stop();
}

class FlutterSpeechService implements SpeechService {
  FlutterSpeechService({FlutterTts? engine, this.isWeb = kIsWeb})
    : _engine = engine ?? FlutterTts();

  final FlutterTts _engine;

  /// Whether the web implementation of the speech plugin is in use.
  final bool isWeb;
  bool _initialized = false;
  bool _webSpeechSupported = false;

  /// Open while the browser may still be speaking; completes once it reports
  /// that the utterance ended, failed or was cancelled.
  Completer<void>? _webUtterance;

  void _webUtteranceDone() {
    _webUtterance?.complete();
    _webUtterance = null;
  }

  Future<void> _initialize() async {
    if (_initialized) return;
    await _engine.setLanguage('de-DE');
    await _engine.setSpeechRate(0.42);
    await _engine.setVolume(1);
    if (isWeb) {
      // The web plugin answers its calls only when the browser offers speech
      // synthesis, and its speak() returns nothing either way. Asking for the
      // default (not waiting for the end of speech) tells the two cases apart.
      _webSpeechSupported = await _engine.awaitSpeakCompletion(false) == 1;
      _engine.setCompletionHandler(_webUtteranceDone);
      _engine.setCancelHandler(_webUtteranceDone);
      _engine.setErrorHandler((dynamic _) => _webUtteranceDone());
    }
    _initialized = true;
  }

  @override
  Future<bool> speak(String text) async {
    try {
      await _initialize();
      await _engine.stop();
      // The web plugin ignores speak() until the browser has reported the
      // end of the cancelled utterance, which would leave a replay silent.
      final running = _webUtterance;
      if (running != null) {
        await running.future.timeout(
          const Duration(milliseconds: 400),
          onTimeout: _webUtteranceDone,
        );
      }
      final dynamic result = await _engine.speak(text);
      final started =
          result == 1 ||
          result == true ||
          (_webSpeechSupported && result == null);
      if (isWeb && started) _webUtterance = Completer<void>();
      return started;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _engine.stop();
    } catch (_) {
      // Some desktop targets have no TTS implementation. Stopping is optional.
    }
  }
}
