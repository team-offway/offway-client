import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/tokens/tokens.dart';
import '../../../core/utils/leave_format.dart';
import '../../../core/widgets/app_bottom_sheet.dart';
import '../../../core/widgets/app_circular_loading.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_error_view.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/async_retry.dart';
import '../../course/application/pending_trip_provider.dart';
import '../../course/data/course_repository.dart';
import '../data/leave_usages_provider.dart';
import '../domain/leave_usage.dart';
import '../../onboarding/data/leave_repository.dart';
import '../../../core/utils/bottom_inset.dart';
import 'my_leave_screen.dart' show reasonOf, memoOf, CourseDetailButton;
import 'widgets/leave_empty_view.dart';
import 'widgets/leave_new_chip.dart';
import '../../course/application/course_providers.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/widgets/app_title_bar.dart';

/// O-13 · 연차 사용 내역 전체.
///
/// 코스에서 차감된 건은 눌러 펼치면 '코스 자세히 보기'가 나온다 —
/// 어떤 여행 때문에 줄었는지 되짚어볼 수 있게.
class LeaveUsagesScreen extends ConsumerStatefulWidget {
  const LeaveUsagesScreen({super.key});

  @override
  ConsumerState<LeaveUsagesScreen> createState() => _LeaveUsagesScreenState();
}

class _LeaveUsagesScreenState extends ConsumerState<LeaveUsagesScreen> {
  /// 펼쳐 둔 카드의 인덱스 — 한 번에 하나만 펼친다
  int? _expanded;

  /// 체크박스를 띄운 삭제 모드인지
  bool _selecting = false;

  /// 삭제 모드에서 고른 카드들
  final _selected = <int>{};

  void _enterSelecting() {
    setState(() {
      _selecting = true;
      _selected.clear();
      // 펼친 카드는 접어 체크박스가 잘 보이게 한다
      _expanded = null;
    });
  }

  void _exitSelecting() {
    setState(() {
      _selecting = false;
      _selected.clear();
    });
  }

  void _toggle(int i) {
    setState(() {
      if (!_selected.remove(i)) _selected.add(i);
    });
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(leaveUsagesProvider);
    // 다시 시도가 또 실패하면 알린다. 다시 읽는 동안은 isLoading 분기가
    // 먼저라 로딩이 보인다
    ref.listen(leaveUsagesProvider, retryFailureToast(context));
    final usages = async.value ?? const <LeaveUsage>[];
    // 'New'는 가장 최근 등록 하나에만 — 내 연차 화면과 같은 규칙
    final newest = LeaveUsage.newest(usages, DateTime.now());

    return Scaffold(
      backgroundColor: AppColors.backgroundNormal,
      // 내용이 홈 인디케이터 아래로 흐르게 두고, 끝 여백에만 그만큼 더한다(#300)
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildTopBar(context),
            Expanded(
              // 로딩·오류를 '내역 없음'으로 보여주면 재시도할 길이 사라진다
              child: async.isLoading
                  ? const AppCircularLoadingView()
                  : async.hasError
                  ? AppErrorView(onRetry: () => ref.invalidate(myLeaveProvider))
                  : usages.isEmpty
                  ? const Center(child: LeaveEmptyView())
                  : ListView.separated(
                      // 시안 실측: 헤더에서 첫 카드까지 24
                      padding: EdgeInsets.fromLTRB(
                        20,
                        24,
                        20,
                        32 + context.bottomInset,
                      ),
                      itemCount: usages.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, i) => _UsageCard(
                        usage: usages[i],
                        isNew: identical(usages[i], newest),
                        expanded: _expanded == i,
                        selecting: _selecting,
                        checked: _selected.contains(i),
                        // 삭제 모드에서는 어느 카드든 골라진다 — 옛 상쇄 행(음수)도
                        // 지워 장부를 정리할 수 있어야 한다. 못 지우는 건(코스 확정)은
                        // 서버가 이유와 함께 막는다.
                        // 평소에는 코스 건만 펼쳐진다 — 직접 등록한 건은 더 볼 게 없다
                        onTap: _selecting
                            ? () => _toggle(i)
                            : usages[i].courseName == null
                            ? null
                            : () => setState(
                                () => _expanded = _expanded == i ? null : i,
                              ),
                      ),
                    ),
            ),
            if (_selecting) _buildDeleteActions(usages),
          ],
        ),
      ),
    );
  }

  /// '...' 메뉴 — 지금은 삭제만 있다
  Future<void> _showMenu() async {
    final action = await showAppBottomSheet<String>(
      context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          // 제목 바가 시트 전체 폭을 차지해야 닫기 버튼이 오른쪽 끝에 붙는다
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppSheetTitleBar(title: '삭제'),
            // 시안 실측: 상단바 56 + 이 블록 76 = 132, 남는 34는 하단 SafeArea.
            // 항목은 이 76 안에서 수직 중앙에 놓인다
            SizedBox(
              height: 76,
              child: GestureDetector(
                onTap: () => Navigator.of(sheetContext).pop('delete'),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: AppColors.staticBlack.withValues(
                            alpha: AppOpacity.o5,
                          ),
                          shape: BoxShape.circle,
                        ),
                        child: Center(
                          child: Opacity(
                            opacity: AppOpacity.o61,
                            child: SvgPicture.asset(
                              'assets/icons/ic_trash.svg',
                              width: 20,
                              height: 20,
                            ),
                          ),
                        ),
                      ),
                      // 시안 실측: 원 우측 끝에서 글자까지 16
                      const SizedBox(width: 16),
                      Text(
                        '사용 내역 삭제',
                        style: AppTypography.body1NormalMedium.copyWith(
                          color: AppColors.labelNeutral,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action != 'delete') return;
    _enterSelecting();
  }

  /// 삭제 모드 하단 — 취소와 삭제하기
  Widget _buildDeleteActions(List<LeaveUsage> usages) {
    return Padding(
      // 삭제 선택 중에는 이 줄이 화면 끝이다 — 인디케이터만큼 더 띄운다
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + context.bottomInset),
      child: Row(
        children: [
          Expanded(
            child: FilledButton(
              onPressed: _exitSelecting,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.backgroundElevatedAlternative,
                foregroundColor: AppColors.labelNeutral,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text('취소', style: AppTypography.body1NormalBold),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              // 하나도 안 골랐으면 지울 게 없다
              onPressed: _selected.isEmpty
                  ? null
                  : () => _confirmDelete(usages),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.primaryNormal,
                disabledBackgroundColor: AppColors.interactionDisable,
                foregroundColor: AppColors.staticWhite,
                disabledForegroundColor: AppColors.labelAssistive,
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: Text('삭제하기', style: AppTypography.body1NormalBold),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(List<LeaveUsage> usages) async {
    // 회원탈퇴·로그아웃과 같은 DS 모달을 쓴다. Material AlertDialog는 폭·여백·
    // 버튼 배치가 시안과 달라 이 화면만 다르게 보였다
    final picked = [
      for (final i in _selected)
        if (i < usages.length) usages[i],
    ];
    final hasCourseUsage = picked.any((u) => u.fromCourse);
    final confirmed = await showAppConfirmDialog(
      context,
      title: '사용 내역을 삭제할까요?',
      // 코스 건은 코스의 차감 자체를 되돌리므로 그 코스가 '미방문'으로 바뀐다
      // — 연차만 돌아오는 게 아니라는 걸 미리 말해 준다
      message: hasCourseUsage
          ? '삭제하면 차감된 연차가 복구되고, 연결된 코스는 미방문으로 바뀌어요.'
          : '삭제하면 차감된 연차가 복구돼요.',
      confirmLabel: '삭제하기',
    );
    if (!mounted || confirmed != true) return;
    _exitSelecting();

    // 한 건이 막혀도 나머지는 지운다 —
    // 중간에 멈추면 사용자는 무엇이 지워졌는지 알 수 없다.
    //
    // **한꺼번에 보낸다**(#397). 차례로 기다리면 N건에 N번 왕복이다. 서버는
    // 남은 연차를 저장하지 않고 사용 내역에서 매번 셈하므로(core
    // `MyLeaveService`) 서로 다른 행을 동시에 지워도 어긋나지 않는다.
    // 같은 코스에 묶인 내역은 차감 취소 한 번이 함께 지우므로 코스당 한 번만
    // 부른다 — 같은 취소를 겹쳐 보내지 않는다
    final repo = ref.read(leaveRepositoryProvider);
    final courseRepo = ref.read(courseRepositoryProvider);
    final seenCourses = <int>{};
    final jobs = <Future<({int deleted, int? courseId, String? failure})>>[];
    for (final usage in picked) {
      final courseId = usage.courseId;
      if (courseId != null && !seenCourses.add(courseId)) continue;
      final count = courseId == null
          ? 1
          : picked.where((u) => u.courseId == courseId).length;
      jobs.add(() async {
        try {
          if (courseId != null) {
            // 코스 건은 내역 삭제 API가 409로 막는다(코스 확정으로 생긴 행).
            // 대신 코스의 차감 취소를 불러 같은 결과를 낸다 — 서버가 이 행을
            // 지우고 잔여 연차를 되돌리며, 코스는 '미방문'으로 돌아간다
            await courseRepo.cancelLeaveDeduction(courseId);
          } else {
            await repo.deleteUsage(usage.id);
          }
          return (deleted: count, courseId: courseId, failure: null);
        } on ApiException catch (e) {
          return (
            deleted: 0,
            courseId: null,
            failure: e.detail.isEmpty ? '삭제하지 못했어요' : e.detail,
          );
        }
      }());
    }
    // 화면이 닫혀도 지운 결과는 반영해야 한다 — 잔여 연차·코스 칩이 옛
    // 값으로 남는다. 닫힌 뒤에는 `ref` 를 쓸 수 없어 컨테이너를 쥐어 둔다
    final container = ProviderScope.containerOf(context, listen: false);
    final results = await Future.wait(jobs);
    final deleted = results.fold(0, (sum, r) => sum + r.deleted);
    final cancelledCourseIds = [
      for (final r in results)
        if (r.courseId case final int id) id,
    ];
    // 막힌 게 여럿이면 고른 순서에서 첫 번째 이유를 알린다 — 전과 같다
    final failure = results.map((r) => r.failure).nonNulls.firstOrNull;
    // 지운 만큼 잔여 연차가 늘었다 — 홈도 함께 다시 읽는다
    if (deleted > 0) invalidateLeaveDataIn(container);
    // 차감을 되돌린 코스는 카드 칩(여행완료 → 미방문)이 바뀐다
    if (cancelledCourseIds.isNotEmpty) {
      container.invalidate(savedCoursesProvider);
      for (final id in cancelledCourseIds) {
        container.invalidate(savedCourseDetailProvider('$id'));
      }
      // 서버가 취소 시 답변 기록까지 지우면(core #327) 그 코스가 다시
      // '물어볼 여행'이 된다 — 홈이 캐시를 들고 있지 않게 미리 비운다
      container.invalidate(pendingTripProvider);
    }
    if (!mounted) return;
    // 막힌 게 있으면 그 이유를 알려준다 — 코스 화면으로 갈 수 있게
    if (failure case final String message) {
      showAppToast(context, message);
    } else {
      showAppToast(context, '연차 사용 내역이 삭제됐어요.', kind: AppToastKind.success);
    }
  }

  Widget _buildTopBar(BuildContext context) {
    return AppTitleBar(
      title: '연차 사용 내역',
      onBack: () =>
          context.canPop() ? context.pop() : context.go(AppRoutes.myLeave),
      trailing: [
        if (!_selecting)
          Positioned(
            right: 6,
            child: IconButton(
              onPressed: _showMenu,
              tooltip: '더 보기',
              // 에셋이 Label/Alternative(61%)를 이미 품고 있어 색을 덧입히지 않는다
              icon: SvgPicture.asset(
                'assets/icons/ic_more_horizontal.svg',
                width: 24,
                height: 24,
              ),
            ),
          ),
      ],
    );
  }
}

/// 삭제 모드에서 카드 왼쪽 위에 뜨는 체크박스.
///
/// 시안 실측: 18×18, 반경 6. 끈 상태는 **속을 비워** 카드 배경이 그대로
/// 비쳐야 한다 — 흰색으로 칠하면 코스 건의 하늘색 카드 위에서 흰 사각형이
/// 도드라진다.
class _SelectBox extends StatelessWidget {
  const _SelectBox({required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 18,
      height: 18,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: checked ? AppColors.primaryNormal : null,
          borderRadius: BorderRadius.circular(6),
          border: checked
              ? null
              : Border.all(color: AppColors.lineNormalNeutral, width: 1.5),
        ),
        child: checked ? const Center(child: _CheckGlyph(size: 11)) : null,
      ),
    );
  }
}

/// 체크 표시. Material [Icons.check]는 시안보다 획이 얇고 꼬리가 길어
/// 18px 박스 안에서 비뚤어 보이므로 직접 그린다.
class _CheckGlyph extends StatelessWidget {
  const _CheckGlyph({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size.square(size), painter: _CheckPainter());
  }
}

class _CheckPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path()
      ..moveTo(w * 0.08, h * 0.52)
      ..lineTo(w * 0.38, h * 0.82)
      ..lineTo(w * 0.94, h * 0.18);
    canvas.drawPath(
      path,
      Paint()
        ..color = AppColors.staticWhite
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.18
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter oldDelegate) => false;
}

/// 내역 카드 한 장 — 코스 건은 펼치면 상세로 가는 버튼이 붙는다
class _UsageCard extends StatelessWidget {
  const _UsageCard({
    required this.usage,
    required this.expanded,
    required this.onTap,
    this.isNew = false,
    this.selecting = false,
    this.checked = false,
  });

  final LeaveUsage usage;
  final bool expanded;
  final VoidCallback? onTap;

  /// 'New' 칩을 붙이는지 — 목록에서 하나만 고르므로 카드가 판단하지 않는다
  final bool isNew;

  /// 삭제 모드라 체크박스를 띄우는지
  final bool selecting;
  final bool checked;

  @override
  Widget build(BuildContext context) {
    final fromCourse = usage.fromCourse;
    final d = usage.usedOn;
    final dateLabel = fullDateWithWeekday(d);

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        decoration: BoxDecoration(
          color: fromCourse
              ? AppPalette.lightBlue95
              : AppColors.backgroundElevatedAlternative,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (selecting) ...[
              _SelectBox(checked: checked),
              const SizedBox(height: 10),
            ],
            Row(
              // 펼쳐도 -N일이 아래로 내려가지 않게 위쪽 줄에 맞춘다
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 내 연차 화면과 같은 카드다 — 거기서 New인 것은 여기서도
                      if (isNew) ...[
                        const LeaveNewChip(),
                        const SizedBox(height: 4),
                      ],
                      Text(
                        dateLabel,
                        style: AppTypography.body1NormalBold.copyWith(
                          color: AppColors.labelNeutral,
                        ),
                      ),
                      const SizedBox(height: 2),
                      if (fromCourse)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // 펼침 상태를 쉐브론 방향으로 알린다
                            RotatedBox(
                              quarterTurns: expanded ? 2 : 0,
                              child: SvgPicture.asset(
                                'assets/icons/ic_chevron_down.svg',
                                width: 16,
                                height: 16,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Flexible(
                              child: Text(
                                usage.courseName ?? '코스 차감',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: AppTypography.label1NormalMedium
                                    .copyWith(color: AppColors.primaryNormal),
                              ),
                            ),
                          ],
                        )
                      else ...[
                        if (reasonOf(usage.reason) case final String reason)
                          Text(
                            reason,
                            style: AppTypography.label1NormalMedium.copyWith(
                              color: AppColors.labelNeutral,
                            ),
                          ),
                        if (memoOf(usage) case final String memo) ...[
                          const SizedBox(height: 2),
                          Text(
                            memo,
                            style: AppTypography.label1ReadingRegular.copyWith(
                              color: AppColors.labelAlternative,
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text(
                    formatLeaveDelta(usage.days),
                    style: AppTypography.body1NormalBold.copyWith(
                      color: AppColors.primaryNormal,
                    ),
                  ),
                ),
              ],
            ),
            if (expanded) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: CourseDetailButton(courseId: usage.courseId),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
