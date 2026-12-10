import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../services/voice_recording_service.dart';

/// What the user left the voice control in when the sheet was saved.
class VoiceClipResult {
  /// Path to the clip to use — a freshly recorded draft file when [isNew],
  /// otherwise the untouched existing clip. Null when there is no clip.
  final String? path;
  final bool isNew;

  /// The user deleted a clip that existed when the sheet opened.
  final bool removed;

  const VoiceClipResult({this.path, this.isNew = false, this.removed = false});
}

/// Record / preview / re-record / delete a short voice clip that will play
/// (looping, on the alarm stream) when the reminder fires, instead of a
/// ringtone. Recording is fully on-device.
class VoiceRecorderField extends StatefulWidget {
  final String? initialClipPath;
  final ValueChanged<VoiceClipResult> onChanged;

  const VoiceRecorderField({
    super.key,
    required this.initialClipPath,
    required this.onChanged,
  });

  @override
  State<VoiceRecorderField> createState() => _VoiceRecorderFieldState();
}

class _VoiceRecorderFieldState extends State<VoiceRecorderField> {
  final _voice = VoiceRecordingService.instance;
  final _player = AudioPlayer();

  String? _clipPath;
  bool _isNew = false;
  bool _hadInitial = false;

  bool _recording = false;
  Duration _elapsed = Duration.zero;
  Timer? _timer;

  bool _playing = false;
  StreamSubscription<void>? _playerDone;

  static const _maxRecording = Duration(seconds: 30);

  @override
  void initState() {
    super.initState();
    _clipPath = widget.initialClipPath;
    _hadInitial = widget.initialClipPath != null;
    _playerDone = _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _playerDone?.cancel();
    _player.dispose();
    if (_recording) _voice.cancel();
    super.dispose();
  }

  void _emit() {
    if (_clipPath == null) {
      widget.onChanged(VoiceClipResult(removed: _hadInitial));
    } else {
      widget.onChanged(VoiceClipResult(path: _clipPath, isNew: _isNew));
    }
  }

  Future<void> _startRecording() async {
    if (!await _voice.hasMicPermission()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Microphone access is needed to record a voice clip'),
          ),
        );
      }
      return;
    }
    await _stopPreview();
    final path = await _voice.draftClipPath();
    await _voice.start(path);
    if (!mounted) return;
    setState(() {
      _recording = true;
      _elapsed = Duration.zero;
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _elapsed += const Duration(seconds: 1));
      if (_elapsed >= _maxRecording) _stopRecording();
    });
  }

  Future<void> _stopRecording() async {
    _timer?.cancel();
    final path = await _voice.stop();
    if (!mounted) return;
    setState(() {
      _recording = false;
      if (path != null) {
        _clipPath = path;
        _isNew = true;
      }
    });
    _emit();
  }

  Future<void> _cancelRecording() async {
    _timer?.cancel();
    await _voice.cancel();
    if (!mounted) return;
    setState(() => _recording = false);
  }

  Future<void> _togglePreview() async {
    if (_playing) {
      await _stopPreview();
      return;
    }
    final path = _clipPath;
    if (path == null || !File(path).existsSync()) return;
    await _player.play(DeviceFileSource(path));
    if (mounted) setState(() => _playing = true);
  }

  Future<void> _stopPreview() async {
    await _player.stop();
    if (mounted) setState(() => _playing = false);
  }

  Future<void> _delete() async {
    await _stopPreview();
    setState(() {
      _clipPath = null;
      _isNew = false;
    });
    _emit();
  }

  String _fmt(Duration d) {
    final s = d.inSeconds;
    return '0:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    if (_recording) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: scheme.errorContainer.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.fiber_manual_record, color: scheme.error, size: 16),
            const SizedBox(width: 8),
            Text('Recording  ${_fmt(_elapsed)}',
                style: Theme.of(context).textTheme.bodyMedium),
            const Spacer(),
            TextButton(
                onPressed: _cancelRecording, child: const Text('Cancel')),
            FilledButton(onPressed: _stopRecording, child: const Text('Stop')),
          ],
        ),
      );
    }

    if (_clipPath != null) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            IconButton(
              icon: Icon(_playing ? Icons.stop : Icons.play_arrow),
              tooltip: _playing ? 'Stop' : 'Play',
              onPressed: _togglePreview,
            ),
            const Expanded(child: Text('Voice clip')),
            IconButton(
              icon: const Icon(Icons.mic),
              tooltip: 'Record again',
              onPressed: _startRecording,
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Remove clip',
              onPressed: _delete,
            ),
          ],
        ),
      );
    }

    return Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton.icon(
        onPressed: _startRecording,
        icon: const Icon(Icons.mic),
        label: const Text('Record a voice clip'),
      ),
    );
  }
}
