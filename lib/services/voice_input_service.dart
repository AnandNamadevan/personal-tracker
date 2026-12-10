import 'dart:async';

import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Why a voice listen attempt didn't produce a usable result — shown to the
/// user so "it just didn't work" always has an actionable next step.
enum VoiceListenFailure {
  /// No speech recognizer at all, or the mic permission was refused.
  unavailable,

  /// A recognizer exists, but not one that works fully on-device. This app
  /// never asks for the INTERNET permission, so it only ever asks for
  /// on-device recognition and refuses to fall back to the network.
  onDeviceUnsupported,

  /// Recognition ran but produced no words (silence, or too quiet).
  noSpeech,

  /// Some other platform error.
  error,
}

class VoiceListenResult {
  final String? text;
  final VoiceListenFailure? failure;
  const VoiceListenResult.success(this.text) : failure = null;
  const VoiceListenResult.failed(this.failure) : text = null;
  bool get isSuccess => failure == null;
}

/// Thin wrapper over `speech_to_text`, locked to on-device-only recognition
/// so voice input never leaves the phone — this app holds no INTERNET
/// permission and that's deliberate. Shared by every voice-input entry
/// point in the app (expense amounts, tracker column names, …).
class VoiceInputService {
  VoiceInputService._();
  static final VoiceInputService instance = VoiceInputService._();

  final SpeechToText _speech = SpeechToText();
  bool _initialized = false;

  Future<bool> _ensureInitialized() async {
    if (_initialized) return true;
    _initialized = await _speech.initialize(debugLogging: false);
    return _initialized;
  }

  bool get isListening => _speech.isListening;

  /// Listens for one utterance, calling [onPartial] with the live interim
  /// transcript as the user speaks. Completes once the recognizer reports a
  /// final result or the user calls [stop].
  Future<VoiceListenResult> listenOnce({
    required void Function(String partialText) onPartial,
    Duration listenFor = const Duration(seconds: 12),
    Duration pauseFor = const Duration(seconds: 3),
  }) async {
    if (!await _ensureInitialized()) {
      return const VoiceListenResult.failed(VoiceListenFailure.unavailable);
    }

    final completer = Completer<VoiceListenResult>();
    void finish(VoiceListenResult r) {
      if (!completer.isCompleted) completer.complete(r);
    }

    // A permanent error (e.g. no on-device model for this locale) surfaces
    // via the error listener, not onResult — attach it before starting.
    _speech.errorListener = (SpeechRecognitionError error) {
      if (completer.isCompleted) return;
      final failure = error.errorMsg.contains('device')
          ? VoiceListenFailure.onDeviceUnsupported
          : VoiceListenFailure.error;
      finish(VoiceListenResult.failed(failure));
    };

    await _speech.listen(
      onResult: (SpeechRecognitionResult result) {
        if (result.finalResult) {
          final text = result.recognizedWords.trim();
          finish(text.isEmpty
              ? const VoiceListenResult.failed(VoiceListenFailure.noSpeech)
              : VoiceListenResult.success(text));
        } else {
          onPartial(result.recognizedWords);
        }
      },
      onSoundLevelChange: (_) {},
      listenOptions: SpeechListenOptions(
        onDevice: true,
        partialResults: true,
        cancelOnError: true,
        listenMode: ListenMode.dictation,
        listenFor: listenFor,
        pauseFor: pauseFor,
      ),
    ).catchError((_) {
      finish(const VoiceListenResult.failed(
          VoiceListenFailure.onDeviceUnsupported));
    });

    return completer.future;
  }

  Future<void> stop() => _speech.stop();

  Future<void> cancel() => _speech.cancel();
}
