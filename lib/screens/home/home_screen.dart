import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:oxford/data/daily_tasks_data.dart';
import 'package:oxford/data/task_lessons.dart';
import 'package:oxford/models/daily_task.dart';
import 'package:oxford/models/task_reaction.dart';
import 'package:oxford/screens/daily_tasks/daily_tasks_screen.dart';
import 'package:oxford/screens/skills/skills_screen.dart';
import 'package:oxford/screens/task_reader/task_reader_screen.dart';
import 'package:oxford/screens/trainers/trainers_screen.dart';
import 'package:oxford/theme/oxford_colors.dart';
import 'package:oxford/widgets/icons/chrome_icons.dart';
import 'package:oxford/widgets/oxford_bottom_bar.dart';
import 'package:oxford/widgets/oxford_dialog.dart';
import 'package:oxford/widgets/oxford_header.dart';

/// Корневой экран: вкладки «Задания» и «Тренажеры».
///
/// Шапка и нижняя панель закреплены, содержимое вкладки прокручивается.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late final PageController _pages;
  OxfordTab _tab = OxfordTab.tasks;
  bool _skills = false;
  final Map<int, TaskReaction> _taskReactions = {};

  @override
  void initState() {
    super.initState();
    _pages = PageController();
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  static const _overlay = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: OxfordColors.bottomBar,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
  );

  void _selectTab(OxfordTab tab) {
    if (tab == OxfordTab.bookmarks || tab == OxfordTab.premium) return;
    final page = tab == OxfordTab.tasks ? 0 : 1;
    if (tab == OxfordTab.tasks && _skills) {
      setState(() => _skills = false);
    }
    if (_pages.hasClients) {
      _pages.animateToPage(
        page,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _onPageChanged(int index) {
    setState(() {
      _tab = index == 0 ? OxfordTab.tasks : OxfordTab.trainers;
      if (index == 0) _skills = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final trainers = _tab == OxfordTab.trainers;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: _overlay,
      child: Scaffold(
        backgroundColor: trainers
            ? OxfordColors.trainersBackground
            : OxfordColors.background,
        body: Column(
          children: [
            ColoredBox(
              color: OxfordColors.header,
              child: SafeArea(
                bottom: false,
                child: OxfordHeader(
                  title: _skills
                      ? 'Навыки'
                      : (trainers ? 'Тренажеры' : 'Задания'),
                  onBack: _skills
                      ? () => setState(() => _skills = false)
                      : null,
                ),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: _onPageChanged,
                children: [
                  DailyTasksScreen(
                    onTaskTap: (task) => _openTask(context, task),
                  ),
                  _skills
                      ? const SkillsScreen()
                      : TrainersScreen(
                          onSkills: () => setState(() => _skills = true),
                        ),
                ],
              ),
            ),
            ColoredBox(
              color: OxfordColors.bottomBar,
              child: SafeArea(
                top: false,
                child: OxfordBottomBar(selected: _tab, onSelected: _selectTab),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openTask(BuildContext context, DailyTask task) async {
    if (task.kind == DailyTaskKind.tipOfDay) {
      await showOxfordChoice(
        context,
        title: 'Премиум раздел',
        message: 'Хотите попробовать премиум подписку?',
      );
      return;
    }
    final dailyIndex = dailyTasks.indexWhere((item) => item.kind == task.kind);
    if (!context.mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => TaskReaderScreen(
          initialIndex: readableLessonIndex(dailyIndex),
          reactions: _taskReactions,
        ),
      ),
    );
  }
}
