import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../models/recipe_model.dart';
import '../services/analytics_service.dart';
import '../services/recipe_text.dart';
import '../services/timer_notification_service.dart';
import '../services/voice_commands.dart';
import '../services/voice_listener.dart';
import '../services/voice_settings_service.dart';
import '../widgets/pass_style.dart';
import 'recipe_detail_screen.dart' show ingredientSpan, stepSpan;

/// One page of Cook Mode: a step, or the "Part 2 of 3" page that opens a new
/// part. Without those pages, going from the last step of a sauce straight into
/// the next part looks like any other "next", and a cook who isn't reading
/// every header can land there without noticing.
class _CookStep {
  final RecipePart part;
  final int partIndex;

  /// Null on the page that opens a part.
  final StepItem? step;
  final int number;

  _CookStep.opening(this.part, this.partIndex)
      : step = null,
        number = 0;
  _CookStep(this.part, this.partIndex, this.number)
      : step = part.steps[number - 1];

  bool get isOpening => step == null;

  late final List<StepTimer> timers = step == null
      ? const []
      : [
          if (step!.durationSeconds != null)
            StepTimer(Duration(seconds: step!.durationSeconds!),
                prettyTime((step!.durationSeconds! / 60).ceil())),
          if (step!.durationSeconds == null) ...timersIn(step!.instruction),
        ];
  late final List<Ingredient> uses =
      step == null ? part.ingredients : usedIn(part.ingredients, step!.instruction);
}

List<_CookStep> _flattenSteps(List<RecipePart> parts) => [
      for (var p = 0; p < parts.length; p++) ...[
        if (parts.length > 1) _CookStep.opening(parts[p], p),
        for (var n = 1; n <= parts[p].steps.length; n++)
          _CookStep(parts[p], p, n),
      ],
    ];

/// A running timer. Several can run at once: one for the bake, one for the
/// sauce. Each belongs to the step it was started on.
class _CookTimer {
  final int id;
  final int stepIndex;
  final String label;
  DateTime? endsAt;
  Duration? paused;
  bool rang = false;

  _CookTimer(
      {required this.id,
      required this.stepIndex,
      required this.label,
      required Duration length})
      : endsAt = DateTime.now().add(length);

  Duration get remaining {
    final p = paused;
    if (p != null) return p;
    final left = endsAt!.difference(DateTime.now());
    return left.isNegative ? Duration.zero : left;
  }

  bool get done => paused == null && remaining == Duration.zero;
}

/// Full-screen, one-step-at-a-time cooking view covering every part of the
/// recipe in cooking order, each step on a ticket hanging from the rail. PageView is the
/// single source of truth for "which step is current" — timer, TTS, and
/// voice commands all hook into onPageChanged so every entry point (swipe,
/// tap, voice) drives the same "arrived at step N" behavior instead of
/// duplicating it per input method.
class CookModeScreen extends StatefulWidget {
  final Recipe recipe;

  /// Called once, when three steps are done (or the recipe is finished): the
  /// point where someone is cooking and no longer just looking.
  final VoidCallback? onUnderWay;

  /// The page to open on, for someone picking up where they left off.
  final int startAt;

  /// Called with the page number each time it changes.
  final ValueChanged<int>? onStep;

  const CookModeScreen({
    super.key,
    required this.recipe,
    this.onUnderWay,
    this.startAt = 0,
    this.onStep,
  });

  @override
  State<CookModeScreen> createState() => _CookModeScreenState();
}

class _CookModeScreenState extends State<CookModeScreen> {
  late final List<RecipePart> _parts;
  late final List<_CookStep> _steps;
  late final PageController _pageController;
  final GlobalKey _pagesKey = GlobalKey();
  int _currentIndex = 0;

  static const int _underWayAfter = 3;
  bool _underWay = false;

  // Timers run on their own, whatever step is showing.
  static const int _firstTimerId = 9001;
  int _nextTimerId = _firstTimerId;
  final List<_CookTimer> _timers = [];
  Timer? _uiTickTimer;
  bool _requestedNotificationPermission = false;

  // Text-to-speech — speaks each step on arrival; "repeat" re-speaks the
  // current step. The microphone is off while it talks, so the app never
  // hears itself.
  final FlutterTts _tts = FlutterTts();
  bool _ttsEnabled = true;
  bool _isSpeaking = false;
  Timer? _speechDebounce;
  // In case the phone never says that it has finished speaking. The
  // microphone would stay off.
  Timer? _speechTimeout;

  // Voice commands. The first listen asks for permission, so that prompt
  // comes in Cook Mode and not at launch.
  late final VoiceListener _voice = VoiceListener(
    onHeard: _onHeard,
    onChanged: () {
      if (mounted) setState(() {});
    },
    onRefused: _sayVoiceIsOff,
  );
  // Waits for the rest of "timer for 1... hour 30 minutes".
  Timer? _timerCommandDebounce;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _parts = partsOf(widget.recipe).where((p) => p.steps.isNotEmpty).toList();
    _steps = _flattenSteps(_parts);
    _currentIndex = widget.startAt.clamp(0, _steps.length - 1).toInt();
    _pageController = PageController(initialPage: _currentIndex);
    WakelockPlus.enable();
    // Await init before the first speak() so the completion handler (which
    // is what kicks off continuous listening) is registered in time —
    // otherwise the very first utterance can finish before anything is
    // listening for its completion.
    _voice.hold(); // until the first step has been read out
    // The phone takes the microphone away in the background
    _lifecycle = AppLifecycleListener(
      onHide: _voice.hold,
      onShow: () {
        if (!_isSpeaking) _voice.release();
      },
    );
    _initTts().catchError((_) {}).then((_) {
      if (mounted) _speakCurrentStep();
    });
  }

  Future<void> _initTts() async {
    await _tts.setIosAudioCategory(
      IosTextToSpeechAudioCategory.playback,
      [IosTextToSpeechAudioCategoryOptions.mixWithOthers],
    );

    final savedVoice = await VoiceSettingsService.getSavedVoice();
    if (savedVoice != null) {
      try {
        await _tts.setVoice(savedVoice);
      } catch (e) {
        // Saved voice no longer exists on this device/OS update — fall
        // back to the platform default rather than failing to speak at all.
      }
    }

    _tts.setStartHandler(_beginSpeaking);
    _tts.setCompletionHandler(_doneSpeaking);
    // Muting or moving on in the middle of a step
    _tts.setCancelHandler(_doneSpeaking);
    _tts.setErrorHandler((_) => _doneSpeaking());
  }

  void _beginSpeaking() {
    if (!mounted) return;
    setState(() => _isSpeaking = true);
    _voice.hold();
    _limitSpeaking();
  }

  void _doneSpeaking() {
    _speechTimeout?.cancel();
    if (!mounted) return;
    setState(() => _isSpeaking = false);
    _voice.release();
  }

  void _limitSpeaking() {
    _speechTimeout?.cancel();
    _speechTimeout = Timer(
        Duration(milliseconds: 5000 + 150 * _currentSpokenText.length),
        _doneSpeaking);
  }

  /// Makes hyphenated number ranges ("10-15", "8–10") readable — TTS
  /// engines otherwise pronounce the hyphen literally as "dash".
  String _ttsFriendly(String text) {
    return text.replaceAllMapped(
      RegExp(r'(\d+)\s*[-–]\s*(\d+)'),
      (m) => '${m.group(1)} to ${m.group(2)}',
    );
  }

  String get _currentSpokenText {
    final entry = _steps[_currentIndex];
    if (entry.isOpening) {
      return 'Part ${entry.partIndex + 1} of ${_parts.length}: ${entry.part.title}';
    }
    return entry.step!.instruction;
  }

  Future<void> _speakCurrentStep() async {
    if (!_ttsEnabled) {
      _doneSpeaking();
      return;
    }
    try {
      _voice.hold();
      await _tts.stop();
      if (!mounted) return;
      _limitSpeaking();
      await _tts.speak(_ttsFriendly(_currentSpokenText));
    } catch (e) {
      // Some devices (mostly certain Android OEM builds) ship with no TTS
      // engine installed. Degrade silently rather than repeatedly throwing.
      if (mounted) setState(() => _ttsEnabled = false);
      _doneSpeaking();
    }
  }

  void _toggleMute() {
    setState(() => _ttsEnabled = !_ttsEnabled);
    if (!_ttsEnabled) {
      _tts.stop();
      _doneSpeaking();
    }
  }

  Future<void> _showVoicePicker() async {
    List<dynamic> raw;
    try {
      raw = (await _tts.getVoices) as List<dynamic>;
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't load voices on this device.")),
      );
      return;
    }

    final voices = raw
        .map((v) => Map<String, String>.from(
            (v as Map).map((k, val) => MapEntry(k.toString(), val.toString()))))
        .where((v) => (v['locale'] ?? '').toLowerCase().startsWith('en'))
        .toList();

    if (!mounted) return;
    if (voices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No English voices found on this device.')),
      );
      return;
    }

    // iOS voices include a 'gender' field (Android's don't); where it's
    // available, only show voices identified as Man/Woman — iOS also ships
    // a long tail of novelty voices (Bells, Bubbles, etc.) with no gender
    // set, which is exactly the "gimmicky" set to hide. If nothing on this
    // device reports a gender at all (Android), fall back to the full list
    // rather than filtering everything away.
    String? genderGroupOf(Map<String, String> v) {
      final g = (v['gender'] ?? '').toLowerCase();
      if (g == 'male') return 'Man';
      if (g == 'female') return 'Woman';
      return null;
    }

    final hasAnyGenderData = voices.any((v) => genderGroupOf(v) != null);
    final displayVoices =
        hasAnyGenderData ? voices.where((v) => genderGroupOf(v) != null).toList() : voices;

    // Higher-quality (less robotic) voices first within each group. iOS
    // ships "default" quality on-device but "enhanced"/"premium" versions
    // of the same voices are a free download in iOS Settings.
    const qualityRank = {'premium': 0, 'enhanced': 1, 'default': 2};
    int qualityOf(Map<String, String> v) =>
        qualityRank[(v['quality'] ?? '').toLowerCase()] ?? 3;
    displayVoices.sort((a, b) => qualityOf(a).compareTo(qualityOf(b)));

    final groups = <String, List<Map<String, String>>>{};
    for (final v in displayVoices) {
      groups.putIfAbsent(genderGroupOf(v) ?? 'Voices', () => []).add(v);
    }
    const groupOrder = ['Woman', 'Man', 'Voices'];

    // If nothing better than "default" quality is installed, there's a free
    // fix: iOS ships higher-quality (Enhanced/Premium) versions of its
    // voices as an optional download, not on-device by default.
    final hasBetterThanDefault = displayVoices.any(
        (v) => (v['quality'] ?? '').toLowerCase() != 'default' && v['quality'] != null);
    final showQualityTip = displayVoices.any((v) => v['quality'] != null) && !hasBetterThanDefault;

    await showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        builder: (context, scrollController) => ListView(
          controller: scrollController,
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Choose a voice',
              style: TextStyle(
                  color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () async {
                await _tts.clearVoice();
                await VoiceSettingsService.clearVoice();
                if (sheetContext.mounted) Navigator.pop(sheetContext);
              },
              child: const Text('Reset to device default'),
            ),
            if (showQualityTip)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'These sound more robotic than they could — open your iPhone\'s '
                  'Settings app (not this app), search for "Voices" using the '
                  'search bar at the top, then download an "Enhanced" or "Premium" '
                  'voice for a much more natural sound. The exact menu location '
                  'varies by iOS version, which is why searching is the reliable '
                  'way to find it. Come back here afterward to pick it.',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 13),
                ),
              ),
            for (final groupName in groupOrder)
              if (groups[groupName]?.isNotEmpty ?? false) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 4),
                  child: Text(groupName,
                      style: const TextStyle(
                          color: Color(0xFFF58220), fontWeight: FontWeight.bold)),
                ),
                for (final v in groups[groupName]!)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(v['name'] ?? 'Unknown',
                        style: const TextStyle(color: Colors.white)),
                    subtitle: Text(
                      [
                        v['locale'] ?? '',
                        if ((v['quality'] ?? '').toLowerCase() == 'premium') 'Premium',
                        if ((v['quality'] ?? '').toLowerCase() == 'enhanced') 'Enhanced',
                      ].join(' · '),
                      style: const TextStyle(color: Colors.white54),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.play_arrow, color: Colors.white70),
                      tooltip: 'Preview',
                      onPressed: () async {
                        await _tts.setVoice(v);
                        await _tts.speak('Hello! This is how I sound.');
                      },
                    ),
                    onTap: () async {
                      await _tts.setVoice(v);
                      await VoiceSettingsService.saveVoice(
                          v['name'] ?? '', v['locale'] ?? '');
                      if (sheetContext.mounted) Navigator.pop(sheetContext);
                    },
                  ),
              ],
          ],
        ),
      ),
    );
  }

  // ── Voice commands ─────────────────────────────────────────────────────────

  void _onHeard(String all, String recent) {
    _timerCommandDebounce?.cancel();
    final command = readCommand(all,
        recent: recent, stepHasTimer: _steps[_currentIndex].timers.isNotEmpty);
    if (command == null) return;
    if (command.wait == Duration.zero) {
      _obey(command);
    } else {
      _timerCommandDebounce = Timer(command.wait, () => _obey(command));
    }
  }

  void _obey(VoiceCommand command) {
    if (!mounted) return;
    // Forget these words, or the next ones would set the command off again
    _voice.restart();
    switch (command.action) {
      case VoiceAction.next:
        _goNext();
      case VoiceAction.back:
        _goBack();
      case VoiceAction.repeat:
        _speakCurrentStep();
      case VoiceAction.stopTimer:
        _removeNearestTimer();
      case VoiceAction.startTimer:
        final length = command.length;
        if (length != null) {
          _startTimer(length);
        } else {
          // Just "start the timer": use the time this step names
          final timers = _steps[_currentIndex].timers;
          if (timers.isNotEmpty && _timerFor(_currentIndex) == null) {
            _startTimer(timers.first.duration);
          }
        }
    }
  }

  void _sayVoiceIsOff() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
            "Voice control is off. To enable it, allow Microphone and Speech "
            "Recognition for Yes Chef in your phone's Settings. You can still "
            "swipe or tap to move between steps."),
        duration: Duration(seconds: 8),
      ),
    );
  }

  void _toggleVoice() => _voice.isOn ? _voice.turnOff() : _voice.turnOn();

  @override
  void dispose() {
    // Only the local UI tick is cancelled here — the scheduled OS
    // notification is the source of truth for "did the timer finish"
    // and stays scheduled even if this screen goes away.
    _uiTickTimer?.cancel();
    _speechDebounce?.cancel();
    _speechTimeout?.cancel();
    _timerCommandDebounce?.cancel();
    _lifecycle.dispose();
    _voice.dispose();
    _tts.stop();
    WakelockPlus.disable();
    AnalyticsService.cookModeClosed(widget.recipe.name,
        step: _currentIndex + 1, of: _steps.length);
    _pageController.dispose();
    super.dispose();
  }

  void _onPageChanged(int index) {
    setState(() => _currentIndex = index);
    widget.onStep?.call(index);
    if (_steps.take(index).where((s) => !s.isOpening).length >= _underWayAfter) {
      _markUnderWay();
    }
    // Debounced so a fast multi-swipe only speaks the step actually landed on.
    _speechDebounce?.cancel();
    _speechDebounce = Timer(const Duration(milliseconds: 250), _speakCurrentStep);
  }

  void _markUnderWay() {
    if (_underWay) return;
    _underWay = true;
    widget.onUnderWay?.call();
  }

  void _goNext() {
    if (_currentIndex >= _steps.length - 1) {
      _markUnderWay();
      // true = finished the recipe (vs. backing out early, which pops null).
      Navigator.pop(context, true);
      return;
    }
    _pageController.nextPage(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  void _goBack() {
    if (_currentIndex == 0) return;
    _pageController.previousPage(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    );
  }

  // ── Timer ──────────────────────────────────────────────────────────────

  _CookTimer? _timerFor(int stepIndex) {
    for (final t in _timers) {
      if (t.stepIndex == stepIndex) return t;
    }
    return null;
  }

  String _formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    // Timers aren't capped at an hour (slow braises/roasts need longer),
    // but inMinutes.remainder(60) alone silently drops the hour digit —
    // a 90-minute timer would render as "30:00", making it look like it
    // reset or maxed out at 60 minutes instead of just continuing to count
    // down correctly underneath.
    if (h > 0) return '$h:$m:$s';
    return '$m:$s';
  }

  Future<void> _startTimer(Duration duration) async {
    final stepIndex = _currentIndex;
    final entry = _steps[stepIndex];
    if (!_requestedNotificationPermission) {
      _requestedNotificationPermission = true;
      await TimerNotificationService.requestPermission();
      if (!mounted) return;
    }
    // One timer to a step: starting another replaces it
    final old = _timerFor(stepIndex);
    if (old != null) await _removeTimer(old);
    if (!mounted) return;

    final timer = _CookTimer(
      id: _nextTimerId++,
      stepIndex: stepIndex,
      label: entry.isOpening ? entry.part.title : _shortLabel(entry),
      length: duration,
    );
    setState(() => _timers.add(timer));
    _startTicking();
    await _scheduleAlert(timer);
  }

  /// What a timer is called while another step is showing.
  String _shortLabel(_CookStep entry) => _parts.length > 1
      ? entry.part.title
      : 'Step ${entry.number}';

  Future<void> _scheduleAlert(_CookTimer timer) {
    final entry = _steps[timer.stepIndex];
    return TimerNotificationService.scheduleTimerComplete(
      id: timer.id,
      stepLabel:
          '${widget.recipe.name}: ${entry.step?.instruction ?? entry.part.title}',
      remaining: timer.remaining,
    );
  }

  void _startTicking() {
    if (_uiTickTimer?.isActive ?? false) return;
    _uiTickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      for (final t in _timers) {
        if (t.done && !t.rang) {
          t.rang = true;
          HapticFeedback.heavyImpact();
        }
      }
      if (_timers.every((t) => t.done || t.paused != null)) {
        _uiTickTimer?.cancel();
      }
      setState(() {});
    });
  }

  Future<void> _togglePause(_CookTimer timer) async {
    if (timer.done) return;
    final paused = timer.paused;
    if (paused == null) {
      setState(() {
        timer.paused = timer.remaining;
        timer.endsAt = null;
      });
      await TimerNotificationService.cancel(timer.id);
    } else {
      setState(() {
        timer.endsAt = DateTime.now().add(paused);
        timer.paused = null;
      });
      _startTicking();
      await _scheduleAlert(timer);
    }
  }

  Future<void> _removeTimer(_CookTimer timer) async {
    setState(() => _timers.remove(timer));
    await TimerNotificationService.cancel(timer.id);
  }

  /// "Cancel the timer" means this step's, or else the newest one.
  void _removeNearestTimer() {
    final timer =
        _timerFor(_currentIndex) ?? (_timers.isEmpty ? null : _timers.last);
    if (timer != null) _removeTimer(timer);
  }

  Future<void> _showTimerPicker() async {
    const presets = [1, 3, 5, 10, 15, 20, 30];
    final customController = TextEditingController();
    await showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1E1E1E),
      isScrollControlled: true, // room for the keyboard with the phone on its side
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SingleChildScrollView(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 20,
          bottom: MediaQuery.of(sheetContext).viewInsets.bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Start a timer',
              style: TextStyle(
                  color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ...presets.map((m) => ActionChip(
                      label: Text('$m min'),
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        _startTimer(Duration(minutes: m));
                      },
                    )),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: customController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(hintText: 'Custom minutes'),
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton(
                  onPressed: () {
                    final minutes = int.tryParse(customController.text.trim());
                    if (minutes == null || minutes <= 0) return;
                    Navigator.pop(sheetContext);
                    _startTimer(Duration(minutes: minutes));
                  },
                  child: const Text('Start'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ── Screen ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final entry = _steps[_currentIndex];
    final isLast = _currentIndex == _steps.length - 1;
    final size = MediaQuery.sizeOf(context);
    // A phone on its side, or an unfolded iPhone Duo: the step fills the left,
    // and everything you tap is on the right
    final side = size.width > size.height && size.height < 700;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: const Color(0xFF14110F),
        // Only the timer sheet has a keyboard, and it makes its own room
        resizeToAvoidBottomInset: false,
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: [0, .14, .28, .58, 1],
              colors: [
                Pass.flame,
                Color(0xFFE8741A),
                Color(0xFF7A3A12),
                Color(0xFF2A1A10),
                Color(0xFF14110F),
              ],
            ),
          ),
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 980),
                child: side
                    ? _sideBySide(entry, isLast, size.width)
                    : Column(
                        children: [
                          _topBar(),
                          _progress(),
                          _otherTimers(),
                          const SizedBox(height: 12),
                          Expanded(child: _pages(entry)),
                          const SizedBox(height: 8),
                          _voiceLine(entry),
                          _buttons(entry, isLast),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The step on the left; its timer, its ingredients and the controls on the
  /// right, so none of them has to be scrolled to.
  Widget _sideBySide(_CookStep entry, bool isLast, double screenWidth) {
    final width = (screenWidth * .33).clamp(244.0, 300.0).toDouble();
    final busy = _timers.any((t) => t.stepIndex != _currentIndex);
    // The controls have a fixed amount of room, so their type stops growing
    // before the ticket's does
    Widget steady(Widget child) =>
        MediaQuery.withClampedTextScaling(maxScaleFactor: 1.2, child: child);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: Column(
            children: [
              steady(_otherTimers()),
              SizedBox(height: busy ? 12 : 14),
              Expanded(child: _pages(entry, side: true)),
              const SizedBox(height: 10),
            ],
          ),
        ),
        SizedBox(
          width: width,
          child: Column(
            children: [
              steady(_topBar(side: true)),
              _progress(),
              const SizedBox(height: 10),
              Expanded(child: _panel(entry, width - 14)),
              steady(_voiceLine(entry, side: true)),
              steady(_buttons(entry, isLast, side: true)),
            ],
          ),
        ),
      ],
    );
  }

  /// This step's timer, its ingredients and what comes next, on paper
  /// that matches its ticket.
  Widget _panel(_CookStep entry, double width) {
    final timer = _timerFor(_currentIndex);
    final items = entry.isOpening ? entry.part.ingredients : entry.uses;
    final isLast = _currentIndex == _steps.length - 1;
    if (entry.isOpening && items.isEmpty) return const SizedBox.expand();
    return Padding(
      padding: const EdgeInsets.only(right: 14),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: ColoredBox(
          color: Pass.ticket(entry.partIndex, _parts.length),
          child: SizedBox.expand(
            child: SingleChildScrollView(
              key: ValueKey(_currentIndex), // each step starts at the top
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!entry.isOpening) ...[
                    if (timer != null)
                      _bigTimer(timer, width, edge: 14)
                    else
                      _timerButtons(entry),
                    if (items.isNotEmpty) const SizedBox(height: 12),
                  ],
                  if (items.isNotEmpty) _ingredientList(items, 0),
                  if (!entry.isOpening && !isLast) ...[
                    const SizedBox(height: 14),
                    _nextUp(_steps[_currentIndex + 1]),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The tickets, one page each, hanging from the rail.
  Widget _pages(_CookStep entry, {bool side = false}) => Stack(
        clipBehavior: Clip.none,
        children: [
          // The next part's ticket peeks out from behind
          if (entry.partIndex < _parts.length - 1)
            Positioned.fill(
              left: 26,
              right: 12,
              top: 6,
              bottom: -8,
              child: Transform.rotate(
                angle: .024,
                alignment: Alignment.topCenter,
                child: ClipPath(
                  clipper: const TornEdge(),
                  child: ColoredBox(
                    color: Color.lerp(
                        Pass.ticket(entry.partIndex + 1, _parts.length),
                        Colors.black,
                        .16)!,
                  ),
                ),
              ),
            ),
          PageView.builder(
            // Keeps the page when the screen turns, folds or unfolds
            key: _pagesKey,
            controller: _pageController,
            onPageChanged: _onPageChanged,
            itemCount: _steps.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 18),
              child: ClipPath(
                clipper: const TornEdge(),
                child: ColoredBox(
                  color: Pass.ticket(_steps[index].partIndex, _parts.length),
                  child: _ticket(index, side),
                ),
              ),
            ),
          ),
          const Positioned(top: -7, left: 0, right: 0, child: _SteelRail()),
        ],
      );

  Widget _topBar({bool side = false}) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 2, 4, 4),
        child: IconTheme(
          data: const IconThemeData(color: Pass.ink),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.close, color: Pass.ink),
                tooltip: 'Close Cook Mode',
                onPressed: () => Navigator.maybePop(context),
              ),
              Expanded(
                child: side
                    ? const SizedBox.shrink()
                    : Text(
                        splitName(widget.recipe.name).$1,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        semanticsLabel: widget.recipe.name,
                        style: Pass.text(16, weight: FontWeight.w700),
                      ),
              ),
              // A visible label, not just an icon behind a tooltip: tooltips
              // only show on a long press, so almost nobody found this.
              TextButton(
                onPressed: _showVoicePicker,
                style: TextButton.styleFrom(
                  foregroundColor: Pass.ink,
                  textStyle: Pass.text(15, weight: FontWeight.w700),
                ),
                child: const Text('Voice'),
              ),
              IconButton(
                icon: Icon(
                    _isSpeaking
                        ? Icons.volume_up
                        : (_ttsEnabled
                            ? Icons.volume_up_outlined
                            : Icons.volume_off),
                    color: Pass.ink),
                tooltip: _ttsEnabled ? 'Mute narration' : 'Unmute narration',
                onPressed: _toggleMute,
              ),
              IconButton(
                icon: const Icon(Icons.replay, color: Pass.ink),
                tooltip: 'Repeat step',
                onPressed: _speakCurrentStep,
              ),
            ],
          ),
        ),
      );

  /// One bar for each part, filling as its steps get done.
  Widget _progress() {
    return Semantics(
      label: 'Step ${_currentIndex + 1} of ${_steps.length}',
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            for (var p = 0; p < _parts.length; p++) ...[
              if (p > 0) const SizedBox(width: 4),
              Expanded(
                flex: _steps.where((s) => s.partIndex == p).length,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    minHeight: 7,
                    value: _steps
                            .take(_currentIndex + 1)
                            .where((s) => s.partIndex == p)
                            .length /
                        _steps.where((s) => s.partIndex == p).length,
                    color: Pass.ink,
                    backgroundColor: const Color(0x3817130F),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Timers started on other steps. Tapping one goes back to its step.
  Widget _otherTimers() {
    final others = _timers.where((t) => t.stepIndex != _currentIndex).toList();
    if (others.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 56,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
        children: [
          for (final t in others)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Material(
                color: t.done ? Colors.white : Pass.ink,
                borderRadius: BorderRadius.circular(23),
                child: InkWell(
                  borderRadius: BorderRadius.circular(23),
                  onTap: () => _pageController.jumpToPage(t.stepIndex),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: Row(
                      children: [
                        Text(
                          t.done ? 'Done' : _formatDuration(t.remaining),
                          style: _digits(19,
                              t.done ? Pass.ink : Pass.ember),
                        ),
                        const SizedBox(width: 8),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 150),
                          child: Text(
                            t.paused == null ? t.label : '${t.label}, paused',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Pass.text(14,
                                weight: FontWeight.w500,
                                color: t.done ? Pass.ink : Colors.white),
                          ),
                        ),
                        IconButton(
                          icon: Icon(Icons.close,
                              size: 20,
                              color: t.done ? Pass.ink : Colors.white),
                          tooltip: 'Stop this timer',
                          onPressed: () => _removeTimer(t),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  static TextStyle _digits(double size, Color color) =>
      Pass.text(size, weight: FontWeight.w800, color: color, height: 1)
          .copyWith(fontFeatures: const [FontFeature.tabularFigures()]);

  // ── A ticket ───────────────────────────────────────────────────────────────

  /// The ticket scrolls when a step is long or the phone's text is large;
  /// otherwise the line about the next step sits at its bottom.
  Widget _ticket(int index, bool side) {
    final entry = _steps[index];
    return Padding(
      // Words stop above the torn edge
      padding: const EdgeInsets.only(bottom: 12),
      child: LayoutBuilder(
        builder: (context, constraints) => ShaderMask(
          // and fade out when there is more to scroll to. At the end the fade
          // falls on the empty space below the last line.
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [math.max(0, 1 - 18 / bounds.height), 1],
            colors: const [Colors.black, Colors.transparent],
          ).createShader(bounds),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 18),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  minHeight: math.max(0, constraints.maxHeight - 46)),
              child: IntrinsicHeight(
                child: entry.isOpening
                    ? _openingPage(entry, constraints.maxWidth, side)
                    : _stepPage(index, entry, constraints.maxWidth,
                        side ? constraints.maxHeight - 46 : null),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _openingPage(_CookStep entry, double width, bool side) {
    final items = entry.part.ingredients;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text('Part ${entry.partIndex + 1} of ${_parts.length}',
            style: Pass.text(17, weight: FontWeight.w600)),
        const SizedBox(height: 10),
        Text(entry.part.title,
            style: Pass.heading((width * .13).clamp(38, 72).toDouble())),
        const SizedBox(height: 18),
        if (items.isNotEmpty && !side)
          _ingredientList(items.take(8).toList(), items.length - 8),
      ],
    );
  }

  /// With a [room] in height, the ticket holds the step alone, sized to fill it.
  Widget _stepPage(int index, _CookStep entry, double width, double? room) {
    final step = entry.step!;
    final side = room != null;
    final timer = _timerFor(index);
    final next = index + 1 < _steps.length ? _steps[index + 1] : null;
    // Short steps get bigger type: they are read from across the kitchen
    final length = step.instruction.length;
    final share = length < 60 ? .096 : (length < 110 ? .08 : .07);
    final size = room != null
        ? _sizeToFit(step, width - 40, room)
        : (width * share).clamp(26, 46).toDouble();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
                child: Text(entry.part.title,
                    maxLines: side ? 1 : null,
                    overflow: side ? TextOverflow.ellipsis : null,
                    style:
                        Pass.text(16, weight: FontWeight.w600, height: 1.25))),
            const SizedBox(width: 12),
            Text('Step ${entry.number} of ${entry.part.steps.length}',
                style: Pass.text(16, weight: FontWeight.w600, height: 1.25)),
          ],
        ),
        const SizedBox(height: 18),
        Text.rich(stepSpan(step.instruction, _stepType(size))),
        if (step.note.isNotEmpty)
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(step.note, style: Pass.text(17))),
        if (!side) ...[
          const SizedBox(height: 14),
          if (timer != null)
            _KeepInView(child: _bigTimer(timer, width))
          else
            _timerButtons(entry),
          if (entry.uses.isNotEmpty) ...[
            const SizedBox(height: 18),
            _ingredientList(entry.uses, 0),
          ],
        ],
        if (next != null && !side) ...[
          const Spacer(),
          const SizedBox(height: 18),
          _nextUp(next),
        ],
      ],
    );
  }

  Widget _nextUp(_CookStep next) => Text.rich(
        TextSpan(children: [
          TextSpan(
              text: 'Next: ', style: Pass.text(15, weight: FontWeight.w700)),
          TextSpan(text: next.step?.instruction ?? next.part.title),
        ]),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Pass.text(15),
      );

  static TextStyle _stepType(double size) =>
      Pass.text(size, weight: FontWeight.w600, height: 1.3)
          .copyWith(letterSpacing: -.3);

  /// The biggest type that shows the whole step without scrolling. Only the
  /// very longest steps still scroll, at 24.
  double _sizeToFit(StepItem step, double width, double room) {
    final scaler = MediaQuery.textScalerOf(context);
    double heightOf(InlineSpan text) {
      final painter = TextPainter(
          text: text, textDirection: TextDirection.ltr, textScaler: scaler)
        ..layout(maxWidth: width);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    var left = room -
        18 -
        heightOf(TextSpan(
            text: 'Step', style: Pass.text(16, height: 1.25)));
    if (step.note.isNotEmpty) {
      left -= 8 + heightOf(TextSpan(text: step.note, style: Pass.text(17)));
    }
    for (var size = room > 400 ? 52.0 : 40.0; size > 24; size -= 2) {
      if (heightOf(stepSpan(step.instruction, _stepType(size))) <= left) {
        return size;
      }
    }
    return 24;
  }

  Widget _ingredientList(List<Ingredient> items, int more) => Container(
        width: double.infinity,
        padding: const EdgeInsets.only(top: 10),
        decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: Pass.ink, width: 2))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final ing in items)
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text.rich(ingredientSpan(ing, Pass.text(17)))),
            if (more > 0) Text('and $more more', style: Pass.text(17)),
          ],
        ),
      );

  /// One tap for each time the step names, and any other time by hand.
  Widget _timerButtons(_CookStep entry) => Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final t in entry.timers)
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: Pass.ink,
                foregroundColor: const Color(0xFFFFB066),
                minimumSize: const Size(0, 56),
                padding: const EdgeInsets.symmetric(horizontal: 20),
                textStyle: Pass.text(18, weight: FontWeight.w700),
              ),
              icon: const Icon(Icons.timer_outlined, size: 20),
              label: Text('Start ${t.label}'),
              onPressed: () => _startTimer(t.duration),
            ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Pass.ink,
              minimumSize: const Size(0, 56),
              textStyle: Pass.text(16, weight: FontWeight.w700),
            ),
            onPressed: _showTimerPicker,
            child: Text(entry.timers.isEmpty ? 'Set a timer' : 'Other time'),
          ),
        ],
      );

  /// The countdown on the step it belongs to, big enough to read from the sink.
  /// [edge] is the paper's own padding, which it reaches back over.
  Widget _bigTimer(_CookTimer timer, double width, {double edge = 20}) {
    final long = timer.remaining >= const Duration(hours: 1);
    final size = (width * (long ? .15 : .21)).clamp(44, 110).toDouble();
    return Transform.translate(
      offset: Offset(-edge, 0), // starts at the paper's own edge
      child: Container(
        padding: EdgeInsets.fromLTRB(edge, 8, 6, 8),
        decoration: const BoxDecoration(
          color: Pass.ink,
          borderRadius: BorderRadius.horizontal(right: Radius.circular(60)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  timer.done ? 'Done' : _formatDuration(timer.remaining),
                  textScaler: TextScaler.noScaling,
                  style: _digits(size, Pass.ember)
                      .copyWith(letterSpacing: -size * .05),
                ),
              ),
            ),
            const SizedBox(width: 4),
            if (!timer.done)
              IconButton(
                icon: Icon(timer.paused == null ? Icons.pause : Icons.play_arrow,
                    color: Colors.white),
                tooltip:
                    timer.paused == null ? 'Pause timer' : 'Carry on timing',
                onPressed: () => _togglePause(timer),
              ),
            IconButton(
              icon: const Icon(Icons.close, color: Colors.white),
              tooltip: 'Stop timer',
              onPressed: () => _removeTimer(timer),
            ),
          ],
        ),
      ),
    );
  }

  // ── Bottom of the screen ───────────────────────────────────────────────────

  /// Says what to say. Tapping it turns the microphone on or off. The icon is
  /// filled in only while the phone really listens.
  Widget _voiceLine(_CookStep entry, {bool side = false}) {
    final text = !_voice.isOn
        ? 'Voice control is off. Tap to turn it on'
        : _voice.isStruggling
        ? 'The microphone isn’t ready. Trying again'
        : (entry.timers.isNotEmpty && _timerFor(_currentIndex) == null)
            ? 'Say “next”, “back” or “start the timer”'
            : 'Say “next”, “back” or “repeat”';
    return Semantics(
      button: true,
      toggled: _voice.isOn,
      child: InkWell(
        onTap: _toggleVoice,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding:
              EdgeInsets.symmetric(horizontal: 14, vertical: side ? 6 : 11),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                _voice.isOn
                    ? (_voice.isListening ? Icons.mic : Icons.mic_none)
                    : Icons.mic_off,
                size: 22,
                color: _voice.isListening ? Pass.ember : Colors.white,
              ),
              const SizedBox(width: 8),
              Flexible(
                  child: Text(text,
                      style: Pass.text(15,
                          weight: FontWeight.w500, color: Colors.white))),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buttons(_CookStep entry, bool isLast, {bool side = false}) {
    final height = side ? 56.0 : 74.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 12),
      child: Row(
        children: [
          IconButton.filled(
            style: IconButton.styleFrom(
              backgroundColor: const Color(0x24FFFFFF),
              foregroundColor: Colors.white,
              disabledBackgroundColor: const Color(0x12FFFFFF),
              disabledForegroundColor: const Color(0x55FFFFFF),
              fixedSize: Size.square(height),
            ),
            icon: const Icon(Icons.arrow_back_ios_new),
            tooltip: 'Back',
            onPressed: _currentIndex == 0 ? null : _goBack,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Pass.flame,
                foregroundColor: Pass.ink,
                minimumSize: Size(0, height),
                textStyle: Pass.text(24, weight: FontWeight.w800),
              ),
              onPressed: _goNext,
              child: Text(isLast
                  ? 'Finish'
                  : (entry.isOpening ? 'Start' : 'Next')),
            ),
          ),
        ],
      ),
    );
  }
}

/// The steel rail the tickets hang from.
class _SteelRail extends StatelessWidget {
  const _SteelRail();

  @override
  Widget build(BuildContext context) => Container(
        height: 14,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(7),
          gradient: const LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: [0, .45, 1],
            colors: [Color(0xFFFDFAF6), Color(0xFFA79C92), Color(0xFF6B615A)],
          ),
        ),
      );
}

/// Scrolls a long step far enough to show all of its running timer, when the
/// timer starts, when the step is turned back to, and when the screen changes
/// shape. It leaves the cook's own scrolling alone otherwise.
class _KeepInView extends StatefulWidget {
  final Widget child;

  const _KeepInView({required this.child});

  @override
  State<_KeepInView> createState() => _KeepInViewState();
}

class _KeepInViewState extends State<_KeepInView> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    MediaQuery.sizeOf(context); // called again when this changes
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  // Only the ticket scrolls: moving the pages would change the step
  void _reveal() {
    if (!mounted) return;
    final box = context.findRenderObject();
    final position = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (box == null || position == null) return;
    // The extra room clears the fade at the bottom of the ticket
    final target =
        RenderAbstractViewport.of(box).getOffsetToReveal(box, 1).offset + 24;
    if (target > position.pixels) {
      position.jumpTo(math.min(target, position.maxScrollExtent));
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
