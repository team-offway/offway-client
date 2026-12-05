import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/tokens/tokens.dart';
import '../../../core/utils/leave_format.dart';
import '../../../core/widgets/app_back_button.dart';
import '../../../core/widgets/app_circular_loading.dart';
import '../../../core/widgets/app_error_view.dart';
import '../../../core/widgets/async_retry.dart';
import 'my_courses_screen.dart' show tripDDayLabel;
import '../../../core/utils/bottom_inset.dart';
import 'widgets/course_day_tabs.dart';
import 'widgets/course_info_badge.dart';
import 'widgets/course_map.dart';
import 'widgets/course_place_list.dart';
import '../application/course_providers.dart';
import '../../leave/data/consumed_leave_provider.dart';
import '../../../core/utils/date_format.dart';

/// 남이 공유한 코스 — 카카오톡 '앱으로 보기'로 들어온다.
///
/// 내 코스가 아니므로 편집·삭제·다시 공유는 없다. 대신 마음에 들면
/// 내 코스로 담을 수 있게 한다.
class SharedCourseScreen extends ConsumerStatefulWidget {
  const SharedCourseScreen({super.key, required this.shareToken, this.kind});

  final String shareToken;

  /// 'saved'면 내 코스 형태(날짜·연차 뱃지), 그 외에는 추천코스 형태.
  /// 웹 공유 페이지(/m, /r)와 같은 분기다.
  final String? kind;

  @override
  ConsumerState<SharedCourseScreen> createState() => _SharedCourseScreenState();
}

class _SharedCourseScreenState extends ConsumerState<SharedCourseScreen> {
  int _selectedDay = 1;

  @override
  Widget build(BuildContext context) {
    final course = ref.watch(sharedCourseProvider(widget.shareToken));
    // 다시 시도가 또 실패하면 알린다
    ref.listen(
      sharedCourseProvider(widget.shareToken),
      retryFailureToast(context),
    );

    return Scaffold(
      backgroundColor: AppColors.backgroundNormal,
      // 히어로가 상태바까지 올라오도록 위쪽 SafeArea는 쓰지 않는다
      // 내용이 홈 인디케이터 아래로 흐르게 두고, 목록 끝에만 그만큼 더한다(#300)
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: course.whenRetryable(
                loading: () => const AppCircularLoadingView(),
                error: (e, _) => AppErrorView(
                  description: switch (e) {
                    ApiException(status: 404) => '링크가 잘못되었거나 삭제된 코스예요',
                    ApiException(status: 410) => '만료된 링크예요',
                    ApiException(:final detail) when detail.isNotEmpty =>
                      detail,
                    _ => '잠시 후 다시 시도해 주세요',
                  },
                  onRetry: () =>
                      ref.invalidate(sharedCourseProvider(widget.shareToken)),
                ),
                data: _buildBody,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(Map<String, dynamic> course) {
    final days = (course['days'] as List).cast<Map<String, dynamic>>();
    final durationDays = course['durationDays'] as int;
    final day = days.firstWhere(
      (d) => d['day'] == _selectedDay,
      orElse: () => days.first,
    );
    final places = (day['places'] as List).cast<Map<String, dynamic>>();
    // 리포지토리가 코스 상위에 지역명을 넣어 준다
    final regionName = course['regionName'] as String? ?? '';

    return ListView(
      padding: EdgeInsets.only(bottom: 40 + context.bottomInset),
      children: [
        // 웹 공유 페이지와 같은 히어로
        Image.asset(
          'assets/images/share_hero.png',
          width: double.infinity,
          fit: BoxFit.fitWidth,
        ),
        // 시안: 뒤로가기는 사진 위가 아니라 그 아래 줄에 놓인다
        Padding(
          padding: const EdgeInsets.only(left: 6, top: 2),
          child: Align(
            alignment: Alignment.centerLeft,
            child: AppBackButton(
              // 링크로 바로 들어오면 되돌아갈 화면이 없다 — 홈으로 보낸다
              onTap: () =>
                  context.canPop() ? context.pop() : context.go(AppRoutes.home),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Column(
            children: [
              _buildTitle(regionName, durationDays),
              const SizedBox(height: 8),
              _buildSubtitle(days),
              if (_isSaved) _buildBadges(days),
              const SizedBox(height: 28),
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  height: 198,
                  child: CourseMap(places: places, dayKey: _selectedDay),
                ),
              ),
            ],
          ),
        ),
        // 하루짜리 코스에는 고를 것이 없어 탭을 그리지 않는다
        if (durationDays > 1) ...[
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: CourseDayTabs(
              durationDays: durationDays,
              selectedDay: _selectedDay,
              onSelect: (d) => setState(() => _selectedDay = d),
            ),
          ),
        ],
        const SizedBox(height: 20),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: _buildDayHeader(day),
        ),
        const SizedBox(height: 12),
        // 코스 확정 화면과 같은 목록 — 점선·거리·썸네일이 함께 온다
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: CoursePlaceList(
            places: places,
            regionName: regionName,
            // 거리는 내 코스에만 — 추천 코스 시안에는 없다
            showDistance: _isSaved,
          ),
        ),
        const SizedBox(height: 46),
        _buildFooter(),
      ],
    );
  }

  /// 'Day 1  7.26 월' — 날짜는 내 코스에서 공유된 경우에만 붙는다
  Widget _buildDayHeader(Map<String, dynamic> day) {
    final date = DateTime.tryParse(day['date'] as String? ?? '');
    return Row(
      children: [
        Text(
          'Day ${day['day']}',
          style: AppTypography.headline2Bold.copyWith(
            color: AppColors.labelNormal,
          ),
        ),
        if (_isSaved && date != null) ...[
          const SizedBox(width: 12),
          Text(
            monthDaySpacedWeekday(date),
            style: AppTypography.headline2Bold.copyWith(
              color: AppColors.labelAlternative,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildFooter() {
    return Column(
      children: [
        Text(
          '연차로 떠나는 로컬 여행',
          style: AppTypography.label1NormalMedium.copyWith(
            color: AppColors.labelAlternative,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          'offway',
          style: AppTypography.title3Bold.copyWith(
            color: AppColors.primaryNormal,
          ),
        ),
      ],
    );
  }

  /// 내 코스에서 공유된 것인지 — 웹 /m 과 같은 화면을 띄운다
  bool get _isSaved => widget.kind == 'saved';

  /// 시안: 내 코스는 '정선여행, 1박2일', 추천은 '정선, 1박2일 추천코스입니다.'
  Widget _buildTitle(String regionName, int durationDays) {
    final duration = tripDurationLabel(durationDays);
    // 내 코스 상세 제목과 같은 크기를 쓴다 — 같은 성격의 제목이다
    final base = AppTypography.title3Bold.copyWith(
      color: AppColors.labelNormal,
    );
    return Text.rich(
      TextSpan(
        style: base,
        children: _isSaved
            ? [
                TextSpan(text: '$regionName여행, '),
                TextSpan(
                  text: duration,
                  style: base.copyWith(color: AppColors.primaryNormal),
                ),
              ]
            : [
                TextSpan(text: '$regionName, '),
                TextSpan(
                  text: duration,
                  style: base.copyWith(color: AppColors.primaryNormal),
                ),
                const TextSpan(text: '\n추천코스입니다.'),
              ],
      ),
      // 추천코스 제목은 두 줄이라 정렬을 지정하지 않으면 왼쪽으로 붙는다
      textAlign: TextAlign.center,
    );
  }

  /// 내 코스는 여행 날짜를, 추천코스는 안내 문구를 낸다
  Widget _buildSubtitle(List<Map<String, dynamic>> days) {
    final style = AppTypography.body1NormalMedium.copyWith(
      color: AppColors.labelAlternative,
    );
    if (!_isSaved) {
      return Text('맞춤코스로 연차 여행을 떠나보세요.', style: style);
    }
    final start = DateTime.tryParse(days.first['date'] as String? ?? '');
    final end = DateTime.tryParse(days.last['date'] as String? ?? '');
    if (start == null) return Text('공유받은 코스예요', style: style);
    return Text(tripDateRangeLabel(start, end), style: style);
  }

  /// 사용 연차·D-DAY — 내 코스에서 공유된 경우에만.
  ///
  /// 연차는 응답에 없어 여행 날짜로 서버에 계산을 맡긴다(웹 공유 페이지와 같다).
  Widget _buildBadges(List<Map<String, dynamic>> days) {
    final start = DateTime.tryParse(days.first['date'] as String? ?? '');
    final end = DateTime.tryParse(days.last['date'] as String? ?? '');
    if (start == null || end == null) return const SizedBox.shrink();

    final consumedAsync = ref.watch(
      tripConsumedLeaveProvider((start: start, end: end)),
    );
    final consumed = consumedAsync.value;
    // 끝난 여행엔 뱃지를 달지 않는다 — 받은 사람은 다녀왔는지(visited)를
    // 몰라 '여행완료'·'미방문'을 가를 수 없다. 웹 공유 페이지와 같다
    final dDay = tripDDayLabel(
      start,
      end,
      today: DateUtils.dateOnly(DateTime.now()),
    );

    // 끝난 여행은 D-day 뱃지가 없어 연차 뱃지 하나만 남는다. 연차를 못
    // 받았으면 줄째 접는다 — 빈 줄이 여백(16)만큼 자리를 차지하면 안 된다
    if (consumed == null && dDay == null && !consumedAsync.isLoading) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          if (consumed != null)
            CourseInfoBadge(
              textStyle: AppTypography.label1NormalBold,
              // 내 코스 배지와 같은 것 — 시계는 글자와 같은 농도다
              iconAsset: 'assets/icons/ic_clock_filled.svg',
              label: '사용 연차 일수 ${formatLeaveDays(consumed)}일',
            )
          else if (dDay == null)
            // 연차 값이 오는 동안 자리를 잡아 둔다 — 비워 두면 값이 올 때
            // 아래 지도·목록이 뱃지 높이만큼 한 번 밀린다
            const Opacity(
              opacity: 0,
              child: CourseInfoBadge(
                textStyle: AppTypography.label1NormalBold,
                iconAsset: 'assets/icons/ic_clock_filled.svg',
                label: '사용 연차 일수 0일',
              ),
            ),
          if (dDay != null)
            CourseInfoBadge(
              label: dDay,
              textStyle: AppTypography.label1NormalBold,
            ),
        ],
      ),
    );
  }
}
