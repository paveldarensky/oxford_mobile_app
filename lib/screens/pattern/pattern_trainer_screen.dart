import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:oxford/screens/statistics/statistics_screen.dart';
import 'package:oxford/theme/oxford_colors.dart';
import 'package:oxford/theme/oxford_text.dart';
import 'package:oxford/widgets/icons/reader_icons.dart';
import 'package:oxford/widgets/icons/tap_hand_icon.dart';

/// Средняя точность сессии «Паттерна» и число пройденных раундов.
class PatternResult {
  const PatternResult({
    required this.at,
    required this.percent,
    this.roundsCompleted = 10,
  });

  final DateTime at;
  final int percent;
  final int roundsCompleted;

  String get stamp {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${at.year}-${two(at.month)}-${two(at.day)} '
        '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
  }

  /// Строка для экрана статистики: «2026-09-27 13:30:21 80%».
  String get line => '$stamp $percent%';
}

/// Результаты «Паттерна» за текущий запуск приложения.
class PatternScore {
  static final List<PatternResult> rounds = [];

  static void add(
    int percent, {
    DateTime? at,
    int roundsCompleted = 10,
  }) {
    rounds.add(
      PatternResult(
        at: at ?? DateTime.now(),
        percent: percent,
        roundsCompleted: roundsCompleted,
      ),
    );
  }

  static void debugClear() => rounds.clear();
}

/// Тренажёр «Паттерн»: запомнить клетки и воспроизвести их.
class PatternTrainerScreen extends StatefulWidget {
  const PatternTrainerScreen({
    super.key,
    this.tick = const Duration(seconds: 1),
    this.prepareFrom = 3,
    this.memorizeFrom = 3,
    this.resultHold = const Duration(seconds: 2),
    this.random,
    this.columnPlan,
    this.patterns,
  });

  /// Шаг отсчёта «3, 2, 1» и «Осталось».
  final Duration tick;
  final int prepareFrom;
  final int memorizeFrom;

  /// Длительность разбора ответа с тремя плавными импульсами.
  final Duration resultHold;
  final Random? random;

  /// Ширина сетки по раундам для контролируемых сценариев: 3 или 4.
  final List<int>? columnPlan;

  /// Заданные паттерны. Длина 12 — поле 4×3, длина 16 — поле 4×4.
  final List<List<bool>>? patterns;

  @override
  State<PatternTrainerScreen> createState() => _PatternTrainerScreenState();
}

enum _Phase { ready, prepare, memorize, recall, result, sessionResult }
const _sessionRounds = 10;

class _PatternRoundResult {
  const _PatternRoundResult({
    required this.percent,
    required this.target,
    required this.correct,
    required this.missed,
    required this.extra,
  });

  final int percent;
  final int target;
  final int correct;
  final int missed;
  final int extra;
}

class _PatternTrainerScreenState extends State<PatternTrainerScreen>
    with SingleTickerProviderStateMixin {
  static const _rows = 4;

  static const _overlay = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: OxfordColors.readerBackground,
    systemNavigationBarIconBrightness: Brightness.dark,
    systemNavigationBarContrastEnforced: false,
  );

  late final Random _random = widget.random ?? Random();
  late final AnimationController _feedbackController;
  late final Animation<double> _feedbackPulse;
  Timer? _timer;
  _Phase _phase = _Phase.ready;
  int _round = 0;
  int _left = 3;
  int _percent = 0;
  final List<_PatternRoundResult> _session = [];
  bool _saved = false;
  int _columns = 3;
  int _roundCorrect = 0;
  int _roundTarget = 0;
  int _roundMissed = 0;
  int _roundExtra = 0;
  List<bool> _pattern = List.filled(12, false);
  List<bool> _input = List.filled(12, false);

  @override
  void initState() {
    super.initState();
    _feedbackController = AnimationController(
      vsync: this,
      duration: _feedbackDuration,
    );
    _feedbackPulse = TweenSequence<double>([
      for (var flash = 0; flash < 3; flash++) ...[
        TweenSequenceItem(
          tween: Tween(begin: 0.0, end: 1.0).chain(
            CurveTween(curve: Curves.easeInOut),
          ),
          weight: 1,
        ),
        TweenSequenceItem(
          tween: Tween(begin: 1.0, end: 0.0).chain(
            CurveTween(curve: Curves.easeInOut),
          ),
          weight: 1,
        ),
      ],
    ]).animate(_feedbackController);
  }

  Duration get _feedbackDuration {
    final milliseconds = widget.resultHold.inMilliseconds;
    if (milliseconds < 2) return const Duration(milliseconds: 1);
    return Duration(milliseconds: milliseconds * 9 ~/ 10);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _saveSession();
    _feedbackController.dispose();
    super.dispose();
  }

  void _stop() {
    _timer?.cancel();
    _timer = null;
  }

  void _exit() {
    _stop();
    _saveSession();
    Navigator.of(context).pop();
  }

  void _saveSession() {
    if (_saved || _session.isEmpty) return;
    _saved = true;
    PatternScore.add(
      _sessionAverage,
      roundsCompleted: _session.length,
    );
  }

  int get _sessionAverage {
    if (_session.isEmpty) return 0;
    final sum = _session.fold<int>(
      0,
      (total, result) => total + result.percent,
    );
    return (sum / _session.length).round();
  }

  void _start() {
    if (_phase != _Phase.ready) return;
    _beginPrepare();
  }

  void _beginPrepare() {
    _stop();
    _deal();
    _left = widget.prepareFrom;
    _phase = _Phase.prepare;
    _scheduleCountdown(_beginMemorize);
    if (mounted) setState(() {});
  }

  void _beginMemorize() {
    _stop();
    _left = widget.memorizeFrom;
    _phase = _Phase.memorize;
    _scheduleCountdown(_beginRecall);
    if (mounted) setState(() {});
  }

  void _beginRecall() {
    _stop();
    _input = List.filled(_pattern.length, false);
    _phase = _Phase.recall;
    if (mounted) setState(() {});
  }

  void _scheduleCountdown(void Function() next) {
    if (widget.tick == Duration.zero) {
      next();
      return;
    }
    _timer = Timer.periodic(widget.tick, (_) {
      if (!mounted) return;
      if (_left <= 1) {
        next();
        return;
      }
      setState(() => _left -= 1);
    });
  }

  void _deal() {
    final script = widget.patterns;
    if (script != null && script.isNotEmpty) {
      _apply(script[_round % script.length]);
    } else {
      _randomize(_plannedColumns());
    }
    _round += 1;
  }

  int _plannedColumns() {
    final plan = widget.columnPlan;
    if (plan != null && plan.isNotEmpty) return plan[_round % plan.length];
    return _round < 6 ? 3 : 4;
  }

  void _apply(List<bool> cells) {
    _pattern = List<bool>.of(cells);
    _columns = _pattern.length == 16 ? 4 : 3;
    _input = List.filled(_pattern.length, false);
  }

  void _randomize(int columns) {
    _columns = columns == 4 ? 4 : 3;
    final total = _rows * _columns;
    _pattern = List.filled(total, false);
    final count = _highlightCount(total);
    final order = List.generate(total, (index) => index)..shuffle(_random);
    for (final index in order.take(count)) {
      _pattern[index] = true;
    }
    _input = List.filled(total, false);
  }

  /// Количество целевых клеток растёт по мере прохождения сессии.
  int _highlightCount(int total) {
    final min = _round < 3 ? 3 : (_round < 6 ? 4 : 5);
    final max = _round < 3 ? 4 : (_round < 6 ? 5 : 7);
    return min + _random.nextInt(max - min + 1);
  }

  void _toggle(int index) {
    if (_phase != _Phase.recall) return;
    setState(() => _input[index] = !_input[index]);
  }

  void _submit() {
    if (_phase != _Phase.recall) return;
    var expected = 0;
    var correct = 0;
    var extra = 0;
    for (var index = 0; index < _pattern.length; index++) {
      if (_pattern[index]) {
        expected += 1;
        if (_input[index]) correct += 1;
      } else if (_input[index]) {
        extra += 1;
      }
    }
    final missed = expected - correct;
    final percent = expected + extra == 0
        ? 0
        : (correct * 100 / (expected + extra)).round();
    _session.add(
      _PatternRoundResult(
        percent: percent,
        target: expected,
        correct: correct,
        missed: missed,
        extra: extra,
      ),
    );
    _percent = percent;
    _roundCorrect = correct;
    _roundTarget = expected;
    _roundMissed = missed;
    _roundExtra = extra;
    _phase = _Phase.result;
    _stop();
    _feedbackController.duration = _feedbackDuration;
    _feedbackController.forward(from: 0);
    _timer = Timer(widget.resultHold, () {
      if (!mounted) return;
      if (_round >= _sessionRounds) {
        _finishSession();
      } else {
        _beginPrepare();
      }
    });
    setState(() {});
  }

  void _finishSession() {
    _stop();
    _saveSession();
    setState(() => _phase = _Phase.sessionResult);
  }

  void _restart() {
    _stop();
    _feedbackController.reset();
    setState(() {
      _phase = _Phase.ready;
      _round = 0;
      _percent = 0;
      _session.clear();
      _saved = false;
    });
  }

  bool _filled(int index) {
    return switch (_phase) {
      _Phase.memorize => _pattern[index],
      _Phase.recall => _input[index],
      _ => false,
    };
  }

  Color? _cellColor(int index, double pulse) {
    if (_phase != _Phase.result) return null;
    if (_pattern[index] && _input[index]) {
      return Color.lerp(Colors.white, OxfordColors.attentionCorrect, pulse);
    }
    if (_pattern[index]) return OxfordColors.attentionMiss;
    if (_input[index]) return OxfordColors.attentionWrong;
    return Colors.white;
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _overlay,
      child: Scaffold(
        backgroundColor: OxfordColors.readerBackground,
        body: Column(
          children: [
            _Header(onBack: _exit),
            Expanded(
              child: switch (_phase) {
                _Phase.ready => _ReadyView(onStart: _start),
                _Phase.sessionResult => _SessionSummary(
                  percent: _sessionAverage,
                  roundsCompleted: _session.length,
                  roundsTotal: _sessionRounds,
                  correct: _session.fold<int>(
                    0,
                    (total, result) => total + result.correct,
                  ),
                  target: _session.fold<int>(
                    0,
                    (total, result) => total + result.target,
                  ),
                  missed: _session.fold<int>(
                    0,
                    (total, result) => total + result.missed,
                  ),
                  extra: _session.fold<int>(
                    0,
                    (total, result) => total + result.extra,
                  ),
                  onAgain: _restart,
                  onExit: _exit,
                ),
                _ => AnimatedBuilder(
                  animation: _feedbackPulse,
                  builder: (context, _) => _Board(
                    title: switch (_phase) {
                      _Phase.prepare => 'Приготовьтесь',
                      _Phase.memorize => 'Запомните паттерн',
                      _Phase.recall => 'Воспроизведите паттерн',
                      _Phase.result => 'Точность: $_percent%',
                      _ => '',
                    },
                    progress: 'Раунд $_round из $_sessionRounds',
                    subtitle: switch (_phase) {
                      _Phase.prepare => '$_left',
                      _Phase.memorize => 'Осталось: $_left с',
                      _Phase.result =>
                        'Совпало $_roundCorrect/$_roundTarget · '
                        'пропущено $_roundMissed · лишних $_roundExtra',
                      _ => null,
                    },
                    feedbackLegend: _phase == _Phase.result
                        ? 'Зелёный — совпало · оранжевый — пропуск · '
                            'красный — лишнее'
                        : null,
                    rows: _rows,
                    columns: _columns,
                    filled: List.generate(_pattern.length, _filled),
                    cellColors: List.generate(
                      _pattern.length,
                      (index) => _cellColor(index, _feedbackPulse.value),
                    ),
                    onTap: _phase == _Phase.recall ? _toggle : null,
                    showDone: _phase == _Phase.recall,
                    onDone: _submit,
                  ),
                ),
              },
            ),
            if (_phase == _Phase.ready)
              const SafeArea(top: false, child: _ReadyFooter()),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: OxfordColors.header,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 56,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const Text('Паттерн', style: OxfordText.attentionHeader),
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  tooltip: 'Назад',
                  onPressed: onBack,
                  icon: const BackArrowIcon(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SessionSummary extends StatelessWidget {
  const _SessionSummary({
    required this.percent,
    required this.roundsCompleted,
    required this.roundsTotal,
    required this.correct,
    required this.target,
    required this.missed,
    required this.extra,
    required this.onAgain,
    required this.onExit,
  });

  final int percent;
  final int roundsCompleted;
  final int roundsTotal;
  final int correct;
  final int target;
  final int missed;
  final int extra;
  final VoidCallback onAgain;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text('Сессия завершена', style: OxfordText.attentionResultTitle),
          const SizedBox(height: 24),
          DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: const [OxfordColors.cardShadow],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
              child: Column(
                children: [
                  Text(
                    'Средняя точность: $percent%',
                    style: OxfordText.patternTitle,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Раундов пройдено: $roundsCompleted из $roundsTotal',
                    style: OxfordText.attentionResultLine,
                  ),
                  Text(
                    'Совпало: $correct из $target',
                    style: OxfordText.attentionResultLine,
                  ),
                  Text(
                    'Пропущено: $missed',
                    style: OxfordText.attentionResultLine,
                  ),
                  Text(
                    'Лишних: $extra',
                    style: OxfordText.attentionResultLine,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Row(
            children: [
              Expanded(
                child: _ActionButton(label: 'ЕЩЕ РАЗ', onPressed: onAgain),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: _ActionButton(label: 'ГОТОВО', onPressed: onExit),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReadyView extends StatelessWidget {
  const _ReadyView({required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          onTap: onStart,
          behavior: HitTestBehavior.opaque,
        ),
        Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StartPrompt(onTap: onStart),
              const SizedBox(height: 18),
              const _HowItWorks(),
            ],
          ),
        ),
      ],
    );
  }
}

class _StartPrompt extends StatelessWidget {
  const _StartPrompt({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: const Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TapHandIcon(),
            SizedBox(height: 28),
            Text(
              'Коснитесь, чтобы начать',
              style: OxfordText.attentionPrompt,
            ),
          ],
        ),
      ),
    );
  }
}

class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {},
      behavior: HitTestBehavior.opaque,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: const Color(0xFFD5DDE6)),
        ),
        child: const Padding(
          padding: EdgeInsets.fromLTRB(8, 6, 14, 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _HelpMark(),
              SizedBox(width: 8),
              Text('Как работает тренажёр', style: OxfordText.trainerSubtitle),
            ],
          ),
        ),
      ),
    );
  }
}

class _HelpMark extends StatelessWidget {
  const _HelpMark();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: const Color(0xFF3B6FDB), width: 1.4),
      ),
      child: const Text(
        '?',
        style: TextStyle(
          fontFamily: 'GolosText',
          fontFamilyFallback: ['GolosTextLatin'],
          color: Color(0xFF3B6FDB),
          fontSize: 13,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}

class _ReadyFooter extends StatelessWidget {
  const _ReadyFooter();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 8, 28, 18),
      child: Row(
        children: [
          Expanded(
            child: _ActionButton(
              label: 'СТАТИСТИКА',
              wide: true,
              onPressed: () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (context) => StatisticsScreen(
                      values: [
                        for (final round in PatternScore.rounds) round.percent,
                      ],
                      stamps: [
                        for (final round in PatternScore.rounds) round.stamp,
                      ],
                      percent: true,
                      details: [
                        for (final round in PatternScore.rounds)
                          'Раундов: ${round.roundsCompleted}/$_sessionRounds',
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 18),
          const Expanded(child: _ActionButton(label: 'НАСТРОЙКИ', wide: true)),
        ],
      ),
    );
  }
}

class _Board extends StatelessWidget {
  const _Board({
    required this.title,
    required this.progress,
    required this.subtitle,
    required this.feedbackLegend,
    required this.rows,
    required this.columns,
    required this.filled,
    required this.cellColors,
    required this.onTap,
    required this.showDone,
    required this.onDone,
  });

  final String title;
  final String progress;
  final String? subtitle;
  final String? feedbackLegend;
  final int rows;
  final int columns;
  final List<bool> filled;
  final List<Color?> cellColors;
  final ValueChanged<int>? onTap;
  final bool showDone;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const SizedBox(height: 28),
        Text(progress, style: OxfordText.patternStatus),
        const SizedBox(height: 8),
        Text(title, style: OxfordText.patternTitle),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Text(subtitle!, style: OxfordText.patternStatus),
        ],
        const SizedBox(height: 28),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22),
          child: _PatternGrid(
            rows: rows,
            columns: columns,
            filled: filled,
            cellColors: cellColors,
            onTap: onTap,
          ),
        ),
        if (feedbackLegend != null) ...[
          const SizedBox(height: 10),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              feedbackLegend!,
              textAlign: TextAlign.center,
              style: OxfordText.trainerSubtitle.copyWith(fontSize: 12),
            ),
          ),
        ],
        const Spacer(),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              height: 46,
              child: showDone
                  ? Center(
                      child: _ActionButton(label: 'ГОТОВО', onPressed: onDone),
                    )
                  : null,
            ),
          ),
        ),
      ],
    );
  }
}

class _PatternGrid extends StatelessWidget {
  const _PatternGrid({
    required this.rows,
    required this.columns,
    required this.filled,
    required this.cellColors,
    required this.onTap,
  });

  final int rows;
  final int columns;
  final List<bool> filled;
  final List<Color?> cellColors;
  final ValueChanged<int>? onTap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = 8.0;
        final size = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var row = 0; row < rows; row++) ...[
              if (row > 0) const SizedBox(height: gap),
              Row(
                children: [
                  for (var column = 0; column < columns; column++) ...[
                    if (column > 0) const SizedBox(width: gap),
                    SizedBox(
                      width: size,
                      height: size,
                      child: _Cell(
                        key: ValueKey('pattern-cell-${row * columns + column}'),
                        filled: filled[row * columns + column],
                        color: cellColors[row * columns + column],
                        onTap: onTap == null
                            ? null
                            : () => onTap!(row * columns + column),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell({
    super.key,
    required this.filled,
    required this.color,
    required this.onTap,
  });

  final bool filled;
  final Color? color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: const [OxfordColors.cardShadow],
      ),
      child: Material(
        color: color ?? (filled ? OxfordColors.header : Colors.white),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: const SizedBox.expand()),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({required this.label, this.onPressed, this.wide = false});

  final String label;
  final VoidCallback? onPressed;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: OxfordColors.header,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed ?? () {},
        child: SizedBox(
          height: wide ? 52 : 46,
          width: wide ? double.infinity : null,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: wide ? 8 : 18),
            child: Center(
              widthFactor: wide ? null : 1,
              child: Text(label, style: OxfordText.attentionButton),
            ),
          ),
        ),
      ),
    );
  }
}
