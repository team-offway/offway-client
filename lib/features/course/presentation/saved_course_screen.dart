import 'package:material_ui/material_ui.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../core/widgets/app_bottom_sheet.dart';
import '../../../core/widgets/app_circular_loading.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_error_view.dart';
import '../../../core/config/app_config.dart';
import '../../../core/constants/trip_constants.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/tokens/tokens.dart';
import '../../../core/widgets/app_tooltip_bubble.dart';
import '../../../core/widgets/data_source_note.dart';
import '../../../core/utils/leave_format.dart';
import '../../../core/widgets/app_icon_button.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/place_thumbnail.dart';
import '../../../core/widgets/app_back_button.dart';
import '../../../core/widgets/async_retry.dart';
import '../data/course_repository.dart';
import '../data/course_tooltip_storage.dart';
import 'widgets/distance_chip.dart';
import 'widgets/place_info_sheet.dart';
import '../domain/transit_access.dart';
import '../data/kakao_share.dart';
import '../domain/share_link.dart';
import '../../../core/utils/bottom_inset.dart';
import 'my_courses_screen.dart';
import 'widgets/course_day_tabs.dart';
import 'widgets/course_map.dart';
import 'widgets/transit_access_card.dart';
import 'widgets/course_share_image.dart';
import 'widgets/course_image_saver.dart';
import 'widgets/course_info_badge.dart';
import '../../../core/widgets/app_svg_icon_button.dart';
import 'widgets/course_share_sheet.dart';
import 'widgets/dotted_line.dart';
import '../../../core/utils/log.dart';
import '../../home/application/home_providers.dart';
import '../application/course_providers.dart';
import '../../leave/data/consumed_leave_provider.dart';
import '../../../core/utils/date_format.dart';

/// 내 코스에서 선택해 들어온 코스 상세.
///
/// 여행일까지 남은 날에 따라 보여주는 정보가 달라진다 — 멀면 거리만,
/// 가까우면 날씨가 붙고, 당일에는 기온까지 보여준다. 지도는 탭하면 크게
/// 펼쳐지고 ▲로 되돌린다.
class SavedCourseScreen extends ConsumerStatefulWidget {
  const SavedCourseScreen({super.key, required this.savedId, this.initialDay});

  final String savedId;

  /// 열자마자 선택해 둘 일자 — 위젯·잠금화면이 '2일차'를 보여 주고 있었으면
  /// 눌렀을 때도 2일차다(#338). 없으면 첫날.
  ///
  /// **코스 길이를 넘는 값은 첫날로 되돌린다.** 코스를 받아야 길이를 알므로
  /// 여기서 막지 않고, 일자를 고르는 자리에서 거른다
  final int? initialDay;

  @override
  ConsumerState<SavedCourseScreen> createState() => _SavedCourseScreenState();
}

class _SavedCourseScreenState extends ConsumerState<SavedCourseScreen> {
  late int _selectedDay = widget.initialDay ?? 1;

  /// 지도를 크게 펼친 상태(지도뷰)인지
  bool _mapExpanded = false;

  /// 본문 스크롤 — 공유 툴팁을 언제 감출지 이 값이 정한다
  final _scroll = ScrollController();

  /// 공유 버튼을 가리키는 툴팁이 보이는가 (시안 18860:76589).
  ///
  /// **한 번 사라지면 다시 안 뜬다.** 신규 기능의 위치를 알리는 자리라
  /// (DS Tooltip 사용 예시) 코스를 읽기 시작하면 할 일을 다 한 셈이다 —
  /// 맨 위로 돌아올 때마다 다시 뜨면 그때부터는 잔소리가 된다
  bool _shareTipVisible = true;

  /// '눌러서 자세히 보기'를 띄울 차례인가 (시안 1505:56078).
  ///
  /// **담고 나서 처음 열었을 때만** 나온다. 목록이 그냥 글줄처럼 보여 눌러
  /// 볼 생각을 못 하는 자리라, 한 번은 알려 줘야 한다. 상세로 들어가 보면
  /// 알게 된 것이므로 그 코스에는 다시 안 띄운다.
  ///
  /// 이 값이 참인 동안에는 공유 툴팁을 접는다 — 둘이 같이 뜨면 무엇을
  /// 보라는 말인지 알 수 없다.
  bool _detailHintPending = false;

  /// 스크롤을 내려 장소 목록에 닿았는가.
  ///
  /// 시안 노트가 "스크롤링 이후" 노출이라고 못박는다. 맨 위에서 띄우면
  /// 가리키는 카드가 화면 밖에 있어 무엇을 누르라는 것인지 안 보인다
  bool _scrolledToPlaces = false;

  /// 노출 이력을 읽었는가 — 빌드가 여러 번 돌아도 한 번만 읽는다
  bool _tooltipStateLoaded = false;

  /// 읽는 중인가 — 빌드가 여러 번 도는 동안 중복 호출을 막는다
  bool _tooltipStateLoading = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  /// 보고 있는 화면에 **다른 일자**가 오면 따라간다.
  ///
  /// 코스 상세를 열어 둔 채 위젯을 누르면 `go` 로 같은 경로에 쿼리만 바뀌어
  /// 들어온다. go_router 는 그때 화면을 새로 만들지 않고 이 State 를 그대로
  /// 쓰므로, 여기서 받지 않으면 2일차를 눌러도 1일차가 남는다(#338).
  ///
  /// **사용자가 탭으로 고른 값은 건드리지 않는다** — 링크가 실제로 바뀐
  /// 때만 맞춘다
  @override
  void didUpdateWidget(covariant SavedCourseScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialDay != widget.initialDay) {
      _selectedDay = widget.initialDay ?? 1;
    }
  }

  /// 이 코스에 어떤 안내가 남았는지 읽는다.
  ///
  /// 담고 처음 열면 '눌러서 자세히 보기', 그 다음부터는 공유 안내다(시안
  /// 메모의 화면별 역할 분리). 공유 안내를 이미 닫았다면 그것도 안 뜬다
  Future<void> _loadTooltipState({required bool hasHintTarget}) async {
    final storage = ref.read(courseTooltipStorageProvider);
    // 읽기가 실패해도(Keychain 접근 불가 등) 안내는 나와야 한다 — 못 읽으면
    // '아직 안 봤다'로 친다. 여기서 멈추면 툴팁이 영영 안 뜬다
    var detailDone = false;
    var shareClosed = false;
    try {
      detailDone = await storage.isDetailHintDone(widget.savedId);
      shareClosed = await storage.isSharePromptClosed();
    } on Object catch (e) {
      logDebug('툴팁 이력 읽기 실패: $e');
    }
    if (!mounted) return;
    setState(() {
      // 가리킬 카드가 없으면(장소 한 곳짜리 코스) 상세 안내는 그려질 자리가
      // 없다. 대기로 두면 공유 안내까지 막혀 **둘 다 안 뜬다**
      _detailHintPending = !detailDone && hasHintTarget;
      if (shareClosed) _shareTipVisible = false;
    });
    _tooltipStateLoaded = true;
  }

  /// 장소 시트를 띄웠다 — 이 코스의 '눌러서 자세히 보기'는 할 일을 마쳤다
  void _markDetailHintDone() {
    if (!_detailHintPending) return;
    setState(() => _detailHintPending = false);
    ref.read(courseTooltipStorageProvider).markDetailHintDone(widget.savedId);
  }

  /// 닫기(X) — 이 화면에서 감추고, 다음부터도 안 뜨게 남긴다
  void _closeShareTip() {
    setState(() => _shareTipVisible = false);
    ref.read(courseTooltipStorageProvider).closeSharePrompt();
  }

  /// 말풍선 오른쪽 끝이 썸네일 오른쪽 끝과 만난다. 화살표는 위를 향하고,
  /// 말풍선이 **둘째 장소 아래**에 놓여 그 카드를 짚는다
  Widget _buildDetailHint() => const AppTooltipBubble(text: '눌러서 자세히 보기');

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    // 손가락이 살짝 스친 정도로는 안 사라진다
    if (_shareTipVisible && _scroll.offset > 24) {
      setState(() => _shareTipVisible = false);
    }
    // 한 번이라도 손으로 내렸는가 — 시안이 '스크롤링 이후'로 잡은 자리다.
    //
    // **거리로 재지 않는다.** 코스가 짧으면 끝까지 내려도 몇 px 밖에 안
    // 움직여, 문턱을 두면 그런 코스에서는 영영 안 뜬다. 목록을 보러 내린
    // 것 자체가 신호다
    if (_detailHintPending && !_scrolledToPlaces && _scroll.offset > 0) {
      setState(() => _scrolledToPlaces = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(savedCourseDetailProvider(widget.savedId));
    // 다시 시도가 또 실패하면 알린다
    ref.listen(
      savedCourseDetailProvider(widget.savedId),
      retryFailureToast(context),
    );

    return Scaffold(
      backgroundColor: AppColors.backgroundNormal,
      // 내용이 홈 인디케이터 아래로 흐르게 두고, 목록 끝에만 그만큼 더한다(#300)
      body: SafeArea(
        bottom: false,
        child: detail.whenRetryable(
          loading: () => const AppCircularLoadingView(),
          error: (e, _) => AppErrorView(
            description: e is ApiException ? e.detail : '잠시 후 다시 시도해 주세요',
            onRetry: () =>
                ref.invalidate(savedCourseDetailProvider(widget.savedId)),
          ),
          data: (data) => data == null
              ? const Center(child: Text('저장한 코스를 찾을 수 없어요'))
              : _buildBody(data.saved, data.course),
        ),
      ),
    );
  }

  Widget _buildBody(Map<String, dynamic> saved, Map<String, dynamic> course) {
    final days = (course['days'] as List).cast<Map<String, dynamic>>();
    final durationDays = course['durationDays'] as int;
    final day = days.firstWhere(
      (d) => d['day'] == _selectedDay,
      orElse: () => days.first,
    );
    final places = (day['places'] as List).cast<Map<String, dynamic>>();
    // 노출 이력은 장소 수를 알아야 정해진다 — 가리킬 카드가 없으면 상세
    // 안내를 걸지 않는다. 코스가 오는 시점이 그것을 아는 첫 순간이라
    // `initState`가 아니라 여기서 한 번 부른다
    if (!_tooltipStateLoaded && !_tooltipStateLoading) {
      _tooltipStateLoading = true;
      _loadTooltipState(
        hasHintTarget: places.length > _SavedPlaceList.hintTargetIndex,
      );
    }
    final regionName = saved['regionName'] as String? ?? '';
    final start = DateTime.tryParse(saved['startDate'] as String? ?? '');
    final end = DateTime.tryParse(saved['endDate'] as String? ?? '');
    // 오늘 기준 남은 날 — 표시 밀도(날씨·기온 노출)를 이 값이 정한다
    final dDay = start == null
        ? null
        : calendarDaysBetween(DateUtils.dateOnly(DateTime.now()), start);

    // 이미 다녀온 여행 — 내 코스 목록의 '지난 여행' 탭과 같은 기준이다.
    // 서버는 **종료일이 오늘보다 이전**인 코스를 그렇게 본다(findPastByEndDate).
    // 시작일이나 차감 여부로 가르면 목록과 상세가 어긋난다
    final today = DateUtils.dateOnly(DateTime.now());
    final past = end != null && DateUtils.dateOnly(end).isBefore(today);

    // **보고 있는 날이 오늘인가** — 운영 안내(휴무일·운영시간 확인)를 띄울지
    // 이 값이 정한다.
    //
    // 코스 기간이 아니라 **탭으로 고른 날**을 본다. 기간으로 보면 2박3일의
    // 3일차가 오늘일 때 1일차 탭에도 오늘 기준 안내가 붙어, 이미 지나간 날의
    // 장소에 '오늘은 휴무일이에요' 가 뜬다.
    //
    // 예전에는 출발일 하루만 봐서(`dDay == 0`) 2·3일차가 오늘이어도 안내가
    // 아예 없었다 — 정작 오늘 갈 곳인데 휴무인지 몰랐다. 그 반대쪽으로
    // 기울지 않게 **고른 날 하나**로 가른다
    final selectedDate = DateTime.tryParse(day['date'] as String? ?? '');
    final isTodaySelected =
        selectedDate != null && DateUtils.dateOnly(selectedDate) == today;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildTopBar(saved, course),
        // 공유 버튼을 가리키는 안내 — 상단바 바로 아래에 겹치지 않게 둔다.
        // 목록 위에 띄우지 않고 자리를 차지하게 하는 이유는, 사라질 때
        // 위 내용이 밀리지 않도록 높이를 애니메이션으로 줄이기 때문이다
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          // 안내가 겹치지 않게 한 번에 하나만 — '눌러서 자세히 보기'가
          // 남아 있으면 공유 안내는 그 다음 차례다
          child:
              _tooltipStateLoaded &&
                  _shareTipVisible &&
                  !past &&
                  !_detailHintPending
              ? Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    // 화살표 가운데가 공유 아이콘 가운데와 만나게 한다.
                    // 버튼(44) 중심은 화면 오른쪽에서 28, 화살표는 말풍선
                    // 오른쪽에서 18이라 그 차 10을 오른쪽 여백으로 둔다
                    padding: const EdgeInsets.only(right: 10, bottom: 4),
                    child: AppTooltipBubble(
                      text: '코스를 공유해보세요',
                      onClose: _closeShareTip,
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
        Expanded(
          child: ListView(
            controller: _scroll,
            padding: EdgeInsets.only(top: 12, bottom: 32 + context.bottomInset),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildTitle(regionName, saved['durationLabel'] as String?),
                    const SizedBox(height: 8),
                    if (start == null || end == null)
                      // 날짜가 없으면 정하러 가는 링크가 날짜 자리를 대신한다
                      GestureDetector(
                        onTap: () async {
                          // **여기서 다시 읽지 않는다.** 날짜를 실제로 바꾼
                          // 경우에만 일정 화면이 스스로 무효화한다 — 이 화면은
                          // push 중에도 살아 있어 그 무효화가 바로 먹는다.
                          // 양쪽이 하면 같은 `GET /courses/{id}` 가 두 번 나가고,
                          // 날짜를 안 바꾸고 뒤로만 나와도 한 번 나갔다(#316)
                          await context.push(
                            AppRoutes.courseSchedulePath(widget.savedId),
                          );
                        },
                        behavior: HitTestBehavior.opaque,
                        child: Text(
                          '여행 일정 정하기',
                          style: AppTypography.body1NormalMedium.copyWith(
                            color: AppColors.labelAlternative,
                            decoration: TextDecoration.underline,
                            decorationColor: AppColors.labelAlternative,
                          ),
                        ),
                      )
                    else
                      Text(
                        tripDateRangeLabel(start, end),
                        style: AppTypography.body1NormalMedium.copyWith(
                          color: AppColors.labelAlternative,
                        ),
                      ),
                    if (start != null && end != null && dDay != null) ...[
                      const SizedBox(height: 16),
                      _buildBadges(
                        start,
                        end,
                        visited: saved['leaveDeducted'] as bool? ?? false,
                        // 차감한 코스면 서버가 확정한 값이 상세에 실려 온다 —
                        // 그때는 available-time 을 다시 부르지 않는다
                        consumedLeaveDays:
                            saved['consumedLeaveDays'] as double?,
                      ),
                    ],
                    const SizedBox(height: 28),
                    // 무엇을 타고 어디에 내리는지 (core #97).
                    //
                    // 서버 Schema 설명은 "저장 코스는 null"이라고 적혀 있지만
                    // 실제로는 상세 조회도 같은 조립을 타 값이 온다
                    // (CourseStorageService.get → withBenefits(course, true)).
                    // 설명이 낡은 것으로 보고 값이 있으면 그린다
                    if (course['transitAccess']
                        case final TransitAccess access) ...[
                      TransitAccessCard(
                        access: access,
                        onModeSelected: _changeTransitMode,
                      ),
                      const SizedBox(height: 14),
                    ],
                    _buildMap(places),
                  ],
                ),
              ),
              // 시안 실측: 지도 끝에서 칩까지 22. DS Category가 칩(40) 위아래로
              // 10씩 두르고 프레임 간격이 12라, 잉크 기준으로는 22가 된다
              const SizedBox(height: 22),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: CourseDayTabs(
                  durationDays: durationDays,
                  // 고른 값이 아니라 **실제로 펴 놓은 일자**를 가리킨다 —
                  // 딥링크로 코스 길이를 넘는 값이 와도 본문(첫날)과
                  // 탭이 어긋나지 않는다
                  selectedDay: day['day'] as int,
                  onSelect: (d) => setState(() => _selectedDay = d),
                ),
              ),
              // 되돌아가는 화살표는 **펼친 상태에만** 둔다(시안 Note).
              // 접혀 있을 때는 지도를 눌러 펼치므로 버튼이 필요 없다
              if (_mapExpanded) ...[
                const SizedBox(height: 16),
                Center(
                  child: AppIconButton(
                    icon: Icons.keyboard_arrow_up,
                    // 가이드 아이콘 32
                    size: 32,
                    onTap: () => setState(() => _mapExpanded = false),
                    semanticLabel: '지도 접기',
                    color: AppColors.labelAlternative,
                  ),
                ),
                const SizedBox(height: 16),
              ],
              // 시안 실측: 칩 아래에서 구분선까지 26 (Category 아래 여백 10 포함)
              const SizedBox(height: 26),
              // 시안이 여기를 **선에서 면으로** 바꿨다. 위(코스 요약·지도)와
              // 아래(하루 일정)를 다른 덩어리로 읽히게 하는 자리라, 실선
              // 한 줄보다 두께 있는 면이 경계를 분명히 한다
              const Divider(
                height: 12,
                thickness: 12,
                color: AppColors.lineNormalAlternative,
              ),
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _buildDayHeader(day, dDay),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: _SavedPlaceList(
                  places: places,
                  // **탭으로 고른 날이 오늘일 때만** 알린다 — 지나간 날의
                  // 장소에 오늘 기준 안내가 붙지 않게
                  showOpeningWarnings: isTodaySelected,
                  onTapPlace: (place) =>
                      _showPlaceSheet(place, isToday: isTodaySelected),
                  // 담고 처음 열었을 때, 목록까지 내려온 뒤에만 나온다
                  detailHint: _detailHintPending && _scrolledToPlaces
                      ? _buildDetailHint()
                      : null,
                ),
              ),
              // 공공데이터 출처 (core #417) — 코스가 장소·날씨를 빌려 온다
              DataSourceNote(
                sources:
                    (course['_sources'] as List?)?.cast<DataSource>() ??
                    const <DataSource>[],
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTopBar(Map<String, dynamic> saved, Map<String, dynamic> course) {
    return Padding(
      // 버튼이 아이콘보다 넓으므로 좌우 여백을 줄여 아이콘 위치를 맞춘다
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          AppBackButton(
            // 위젯·공유 링크로 바로 들어오면 스택이 비어 pop 이 안 된다 —
            // 내 코스 목록으로 보낸다(#304 에서 딥링크를 go 로 바꾸며 드러났다)
            onTap: () => context.canPop()
                ? context.pop()
                : context.go(AppRoutes.myCourses),
            // 편집·공유 아이콘과 같은 위계 — 기본 검정은 혼자 진하다
            color: AppColors.labelAlternative,
          ),
          const Spacer(),
          AppSvgIconButton(
            asset: 'assets/icons/ic_write.svg',
            semanticLabel: '코스 편집',
            onTap: _showEditSheet,
          ),
          AppSvgIconButton(
            asset: 'assets/icons/ic_share_ios.svg',
            semanticLabel: '공유하기',
            onTap: () => CourseShareSheets.showEntry(
              context,
              dayCount: course['durationDays'] as int,
              onKakaoShare: () => _shareToKakao(saved),
              onCopyLink: () => _copyLink(saved),
              onSaveImage: (day) => _saveImage(saved, course, day),
            ),
          ),
        ],
      ),
    );
  }

  /// 카카오톡으로 코스 링크 보내기 — 링크 복사와 같은 토큰을 쓴다
  Future<void> _shareToKakao(Map<String, dynamic> saved) async {
    final shareToken = saved['shareToken'] as String?;
    if (shareToken == null || shareToken.isEmpty) {
      showAppToast(context, '링크를 만들지 못했어요. 잠시 후 다시 시도해 주세요');
      return;
    }

    final regionName = saved['regionName'] as String? ?? '여행';
    final duration = saved['durationLabel'] as String? ?? '';
    final sent = await KakaoShare.sendCourse(
      // 링크 미리보기(og)와 같은 말을 쓴다 — 공유 버튼으로 보낸 카드와
      // 링크만 붙인 미리보기가 다른 소리를 하면 같은 코스로 안 읽힌다
      title: '$regionName 추천코스${duration.isEmpty ? '' : ', $duration'}',
      description: '연차로 떠나기 좋은 로컬 여행지를 만나보세요.',
      linkUrl: ShareLink.of(shareToken, kind: SharedCourseKind.saved),
      shareToken: shareToken,
      kind: SharedCourseKind.saved,
      imageUrl: AppConfig.shareCardImageUrl,
    );
    if (!mounted || sent) return;
    showAppToast(context, '카카오톡을 열지 못했어요');
  }

  /// 공유 링크 복사.
  ///
  /// 서버가 준 토큰으로 만든 주소를 넣는다 — 받은 사람은 계정이 없어도
  /// 이 링크로 코스를 볼 수 있다. 보기 전용 웹페이지는 offway.cloud에 있다.
  Future<void> _copyLink(Map<String, dynamic> saved) async {
    final shareToken = saved['shareToken'] as String?;
    if (shareToken == null || shareToken.isEmpty) {
      showAppToast(context, '링크를 만들지 못했어요. 잠시 후 다시 시도해 주세요');
      return;
    }
    await Clipboard.setData(
      ClipboardData(
        text: ShareLink.of(shareToken, kind: SharedCourseKind.saved),
      ),
    );
    if (mounted) {
      showAppToast(context, '링크를 복사했어요.', kind: AppToastKind.success);
    }
  }

  /// 이미지에 넣을 사용 연차 — 날짜가 없으면 계산할 수 없다
  double? _consumedLeave(Map<String, dynamic> saved) {
    // 차감한 코스면 서버가 확정한 실제 차감량이 상세에 실려 온다(core #322)
    if (saved['consumedLeaveDays'] case final double days) return days;
    final start = DateTime.tryParse(saved['startDate'] as String? ?? '');
    final end = DateTime.tryParse(saved['endDate'] as String? ?? '');
    if (start == null || end == null) return null;
    // 미방문 여행은 '미방문' 옆에 연차를 달지 않는다 — 화면과 같은 규칙
    final visited = saved['leaveDeducted'] as bool? ?? false;
    if (!visited &&
        DateUtils.dateOnly(end).isBefore(DateUtils.dateOnly(DateTime.now()))) {
      return null;
    }
    return ref.read(tripConsumedLeaveProvider((start: start, end: end))).value;
  }

  /// 일정 이미지를 만들어 사진첩에 저장한다. [day]가 null이면 전체 일정
  Future<void> _saveImage(
    Map<String, dynamic> saved,
    Map<String, dynamic> course,
    int? day,
  ) => saveCourseImage(
    context,
    image: CourseShareImage(
      saved: saved,
      course: course,
      day: day,
      consumedLeaveDays: _consumedLeave(saved),
    ),
    fileName: 'offway_course_${widget.savedId}${day == null ? '' : '_day$day'}',
  );

  /// `정선 여행, 2박3일` — 기간만 파란색으로 강조한다
  Widget _buildTitle(String regionName, String? durationLabel) {
    final base = AppTypography.title3Bold.copyWith(
      color: AppColors.labelNormal,
    );
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          TextSpan(text: '$regionName 여행, '),
          TextSpan(
            // 카드는 '2박 3일'로 띄지만 이 화면 디자인은 붙여 쓴다
            text: (durationLabel ?? '').replaceAll(' ', ''),
            style: base.copyWith(color: AppColors.primaryNormal),
          ),
        ],
      ),
    );
  }

  Widget _buildBadges(
    DateTime start,
    DateTime end, {
    required bool visited,
    double? consumedLeaveDays,
  }) {
    // **상세에 실려 온 값이 먼저다**(core #322). 차감한 코스면 서버가 확정한
    // 실제 차감량이 이미 와 있어, 그걸 두고 다시 물으면 `POST /leaves/
    // available-time` 이 화면에 들어올 때마다 한 번씩 더 나간다(#314).
    // 공유 이미지 경로(`_consumedLeave`)가 쓰는 규칙과 같다.
    //
    // 없을 때만 서버가 평일−공휴일로 계산 (실패 시 provider 가 로컬 근사로 폴백)
    //
    // **미방문 여행에는 붙이지 않는다.** 날짜는 지났는데 다녀왔다고 답하지
    // 않아 연차를 깎지 않은 여행이다 — '미방문' 옆에 '사용 연차 N일' 이 뜨면
    // 연차를 쓴 것처럼 읽힌다
    final unvisited =
        !visited &&
        DateUtils.dateOnly(end).isBefore(DateUtils.dateOnly(DateTime.now()));
    final consumed = unvisited
        ? null
        : consumedLeaveDays ??
              ref
                  .watch(tripConsumedLeaveProvider((start: start, end: end)))
                  .value;
    return Row(
      children: [
        if (consumed != null) ...[
          CourseInfoBadge(
            // 시안(1545:46487)은 시계가 글자와 같은 #3DC2FF **100%**다.
            // ic_clock 은 fill-opacity 0.61 이 박혀 있어 불투명 색을
            // srcIn 으로 씌워도 61%로 나갔다 — 글자보다 옅었다.
            //
            // 그 에셋은 기간 스타일 카드가 61%인 채로 쓰므로 건드리지 않고,
            // 불투명 사본을 따로 둔다
            iconAsset: 'assets/icons/ic_clock_filled.svg',
            label: '사용 연차 일수 ${formatLeaveDays(consumed)}일',
          ),
          const SizedBox(width: 8),
        ],
        CourseInfoBadge(
          // 목록 카드와 같은 규칙 — 날짜가 지났다고 '여행완료'가 아니라,
          // 모달에서 다녀왔다고 답해 차감된 여행만 완료다. 아니면 '미방문'.
          //
          // 지난 여행인지는 **종료일**로 가른다([tripDDayLabel] — 목록 카드·
          // 공유 코스와 같은 규칙). 출발일로 가르면 2·3일차에 '미방문'이 찍힌다
          label:
              tripDDayLabel(
                start,
                end,
                today: DateUtils.dateOnly(DateTime.now()),
              ) ??
              (visited ? '여행완료' : '미방문'),
        ),
      ],
    );
  }

  Widget _buildMap(List<Map<String, dynamic>> places) {
    final map = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        // 가이드: 접힘 198 · 펼침 452
        height: _mapExpanded ? 452 : 198,
        child: CourseMap(
          places: places,
          dayKey: _selectedDay,
          // 펼친 지도는 한 번 눌러 접는다 — ▲ 버튼까지 내려가지 않아도 된다.
          // 끌기·확대는 탭이 아니라 그대로 지도를 움직인다
          onTap: _mapExpanded
              ? () => setState(() => _mapExpanded = false)
              : null,
        ),
      ),
    );
    // 펼친 상태에서는 지도를 마음껏 옮기고 확대한다 — 그러라고 펼친 것이다.
    //
    // 접힌 상태는 **미리보기**다. 지도 제스처를 막고 탭을 '펼치기'로 받는다
    // (시안 Note: 지도 영역을 탭하면 확장되며 지도뷰로 전환).
    //
    // 조작을 열어 두면 지도를 옮기려는 손짓과 펼치려는 탭이 구분되지 않는다 —
    // 그래서 예전에 화살표 버튼을 따로 뒀는데, 접힌 자리에 늘 떠 있어
    // 시안에 없는 버튼이 됐다. 미리보기에서는 조작을 포기하는 편이 맞다.
    //
    // **감싸는 구조는 두 상태가 같아야 한다**(#363). 펼칠 때만 껍데기를 벗기면
    // 위젯 타입이 바뀌어 아래 트리가 통째로 버려지고, 네이버 지도가 새로
    // 만들어져 마커를 다시 그린다 — 탭할 때마다 깜빡였다. 값만 바꾼다
    return Semantics(
      button: !_mapExpanded,
      label: _mapExpanded ? null : '지도 펼치기',
      excludeSemantics: !_mapExpanded,
      child: GestureDetector(
        onTap: _mapExpanded ? null : () => setState(() => _mapExpanded = true),
        behavior: HitTestBehavior.opaque,
        // 지도가 제스처를 먼저 채가지 않도록 위에 덮는다
        child: IgnorePointer(ignoring: !_mapExpanded, child: map),
      ),
    );
  }

  /// `여행 1일차 7.26 월` + 날씨 — 가까운 여행만 날씨가 붙고 당일엔 기온까지.
  ///
  /// **그 일차의 날짜로 가른다.** 예전에는 출발일까지 남은 날(`dDay`)로만
  /// 봐서, 여행 둘째 날부터는 "다녀온 여행" 으로 보고 오늘 탭의 날씨까지
  /// 뺐다(#388) — 정작 여행지에 있을 때 날씨가 없었다. 지난 일차만 뺀다
  /// (서버도 지난 날짜에는 날씨를 싣지 않는다). 기온은 **그 일차가 오늘**일
  /// 때 붙인다. 먼 여행을 거르는 기준(출발 15일 이내)은 그대로다
  Widget _buildDayHeader(Map<String, dynamic> day, int? dDay) {
    final date = DateTime.tryParse(day['date'] as String? ?? '');
    final weather = day['weather'] as Map<String, dynamic>?;
    final daysFromToday = date == null
        ? null
        : calendarDaysBetween(DateUtils.dateOnly(DateTime.now()), date);
    final showWeather =
        weather != null &&
        dDay != null &&
        dDay <= 15 &&
        daysFromToday != null &&
        daysFromToday >= 0;

    return Row(
      children: [
        Text(
          '여행 ${day['day']}일차',
          style: AppTypography.headline2Bold.copyWith(
            color: AppColors.labelNeutral,
          ),
        ),
        if (date != null) ...[
          const SizedBox(width: 8),
          Text(
            monthDaySpacedWeekday(date),
            style: AppTypography.headline2Bold.copyWith(
              color: AppColors.labelAlternative,
            ),
          ),
        ],
        if (showWeather) ...[
          const SizedBox(width: 8),
          _WeatherChip(
            weather: weather,
            // 그 일차가 오늘일 때만 기온까지 — 멀수록 정보를 줄인다
            showTemp: daysFromToday == 0,
          ),
        ],
      ],
    );
  }

  /// 장소를 누르면 운영 정보 시트를 띄운다
  void _showPlaceSheet(Map<String, dynamic> place, {required bool isToday}) {
    // **시트가 올라온 순간** 안내는 할 일을 마쳤다. 누르면 무언가 열린다는
    // 것을 이미 본 것이라, 상세까지 들어가야 끝내면 시트만 보고 닫은
    // 사람에게 같은 말풍선이 계속 따라붙는다.
    //
    // 상세로 못 가는 장소(poiContentId 없음)에서도 끝난다 — 시트를 띄우는
    // 이 자리에서 처리하므로 그 갈림길을 타지 않는다
    _markDetailHintDone();
    showPlaceInfoSheet(
      context,
      place: place,
      isToday: isToday,
      onOpenDetail: () {
        final contentId = place['poiContentId'] as String?;
        if (contentId == null) return;
        context.push(
          AppRoutes.poiDetailPath(contentId, name: place['name'] as String),
        );
      },
    );
  }

  /// 편집 시트 — 여행날짜 수정 · 코스 삭제
  Future<void> _showEditSheet() async {
    final action = await showAppBottomSheet<String>(
      context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          // 제목 바가 시트 전체 폭을 차지해야 닫기 버튼이 오른쪽 끝에 붙는다
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppSheetTitleBar(title: '편집'),
            // 시안 실측: 상단바 끝에서 첫 항목까지 19
            const SizedBox(height: 19),
            _EditSheetRow(
              iconAsset: 'assets/icons/ic_calendar_20.svg',
              label: '여행날짜 수정',
              onTap: () => Navigator.of(sheetContext).pop('reschedule'),
            ),
            // 시안 실측: 두 항목 상단 간격 52 = 아이콘 32 + 이 여백 20
            const SizedBox(height: 20),
            _EditSheetRow(
              iconAsset: 'assets/icons/ic_trash.svg',
              label: '코스 삭제',
              onTap: () => Navigator.of(sheetContext).pop('delete'),
            ),
            const SizedBox(height: 40),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'reschedule':
        // 날짜를 바꾼 경우에만 일정 화면이 스스로 무효화한다 — 위 '날짜 변경'
        // 진입점과 같다(#316)
        await context.push(AppRoutes.courseSchedulePath(widget.savedId));
      case 'delete':
        await _confirmDelete();
    }
  }

  /// 교통 카드의 '기차로 보기' — 서버에 보내고 새 코스를 받는다 (core #458).
  ///
  /// 카드와 도착·출발 칸이 함께 바뀌므로 카드 안에서 갈아끼우지 않고 상세를
  /// 통째로 다시 읽는다. **새 값이 올 때까지 기다린다** — 카드가 그동안
  /// 버튼을 잠가 두어 같은 요청이 두 번 가지 않는다.
  Future<void> _changeTransitMode(TransitOption option) async {
    try {
      await ref
          .read(courseRepositoryProvider)
          .changeTransitMode(
            courseId: widget.savedId,
            // 카드가 수단 코드 없는 대안에는 버튼을 안 두므로 여기선 있다
            transitMode: option.mode!,
          );
    } on ApiException catch (e) {
      if (mounted) showAppToast(context, e.detail);
      return;
    }
    ref.invalidate(savedCourseDetailProvider(widget.savedId));
    try {
      await ref.read(savedCourseDetailProvider(widget.savedId).future);
    } on ApiException {
      // 바뀌긴 했는데 다시 읽기만 실패한 것 — 화면이 에러 뷰와 재시도로 알린다
    }
  }

  Future<void> _confirmDelete() async {
    // 회원탈퇴·연차 내역 삭제와 같은 DS 모달을 쓴다
    final confirmed = await showAppConfirmDialog(
      context,
      title: '코스를 삭제할까요?',
      message: '삭제한 코스는 다시 볼 수 없어요.',
      confirmLabel: '삭제하기',
    );
    if (confirmed != true || !mounted) return;
    try {
      await ref.read(courseRepositoryProvider).delete(widget.savedId);
      // 목록이 지워진 코스를 계속 보여주지 않도록 다시 불러오게 한다 —
      // 옛 목록을 보이지 않고(asReload). 목록은 세션 동안 남아(#402) 기본
      // 무효화면 지운 카드가 새 응답이 올 때까지 잠깐 보였다
      ref.invalidate(savedCoursesProvider, asReload: true);
      // 삭제하면 서버가 차감한 연차를 되돌린다 — 홈의 잔여 연차도 갱신
      ref.invalidate(homeSnapshotProvider);
      if (!mounted) return;
      showAppToast(context, '코스가 삭제됐어요.', kind: AppToastKind.success);
      // 지운 코스 화면에 머물 수 없다 — 돌아갈 곳이 없으면 목록으로
      context.canPop() ? context.pop() : context.go(AppRoutes.myCourses);
    } on ApiException catch (e) {
      // 지워지지 않았는데 화면을 닫으면 지워진 줄 안다 — 머물러 알린다
      if (mounted) showAppToast(context, e.detail);
    }
  }
}

/// 편집 시트의 액션 한 줄 — 옅은 원 배경 아이콘 + 라벨
class _EditSheetRow extends StatelessWidget {
  const _EditSheetRow({
    required this.iconAsset,
    required this.label,
    required this.onTap,
  });

  final String iconAsset;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppColors.staticBlack.withValues(alpha: AppOpacity.o5),
                shape: BoxShape.circle,
              ),
              child: Center(
                // 시안: 배경 32 안에 아이콘 20, 61% 투명도로 옅게.
                //
                // 농도는 **여기서만** 만든다 — 쓰는 에셋
                // (ic_calendar_20·ic_trash)에는 fill-opacity 가 없다.
                // 박힌 값이 있는 에셋을 넘기면 여기 61%와 곱해지므로,
                // 새 아이콘을 붙일 때 그 에셋부터 확인한다
                child: Opacity(
                  opacity: AppOpacity.o61,
                  child: SvgPicture.asset(
                    iconAsset,
                    width: 20,
                    height: 20,
                    colorFilter: const ColorFilter.mode(
                      AppColors.staticBlack,
                      BlendMode.srcIn,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 20),
            Text(
              label,
              style: AppTypography.body1NormalMedium.copyWith(
                color: AppColors.labelNeutral,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 날씨 표시 — 아이콘만, 당일엔 기온까지
class _WeatherChip extends StatelessWidget {
  const _WeatherChip({required this.weather, required this.showTemp});

  final Map<String, dynamic> weather;
  final bool showTemp;

  /// 서버 sky 값(한글) → 아이콘. 모르는 값은 맑음으로 둔다
  static const _skyIcons = {
    '맑음': 'ic_weather_sunny',
    '구름많음': 'ic_weather_cloudy_partly',
    '흐림': 'ic_weather_overcast',
    '비': 'ic_weather_rain',
    '눈': 'ic_weather_snow',
    '비눈': 'ic_weather_rain_snow',
  };

  @override
  Widget build(BuildContext context) {
    final maxTemp = weather['maxTemp'] as int?;
    final icon = _skyIcons[weather['sky'] as String?] ?? 'ic_weather_sunny';
    final withTemp = showTemp && maxTemp != null;
    return Container(
      // 시안 버튼: 좌우 14 · 상하 7 (아이콘 16 기준 높이 38).
      // 기온 없이 아이콘만 있을 때도 같은 높이를 지킨다
      padding: withTemp
          ? const EdgeInsets.symmetric(horizontal: 14, vertical: 7)
          : const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.lineNormalNeutral),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SvgPicture.asset(
            'assets/icons/$icon.svg',
            // 시안 Leading Icon 16 — 기온이 붙어도 같은 크기다
            width: 16,
            height: 16,
          ),
          if (withTemp) ...[
            const SizedBox(width: 4),
            Text(
              '$maxTemp°',
              style: AppTypography.label2Medium.copyWith(
                color: AppColors.labelAlternative,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 자리를 차지하지 않고 **아래로 늘어뜨리는** 말풍선 자리.
///
/// 툴팁이 목록 흐름에 끼면 그만큼 아래가 밀려 카드 사이가 벌어진다. 높이를
/// 0으로 두고 자식을 그 지점부터 아래로 그려, 바로 위 카드에 화살표가 닿게
/// 한다.
///
/// `OverflowBox`의 정렬은 부모 중심을 기준으로 하므로 높이 0에서는 자식이
/// 위아래로 반씩 걸친다 — 기준점을 눈으로 좇기 어렵다. 대신 `Stack`으로
/// 위쪽에 못 박는다.
class _OverlapHint extends StatelessWidget {
  const _OverlapHint({required this.child});

  final Widget child;

  /// 카드 끝에서 말풍선까지 — 음수로 끌어올린다.
  ///
  /// **사진 밑단 바로 아래에 화살표를 둔다.** 화살표가 위를 향하므로 그
  /// 위의 사진을 짚는다.
  ///
  /// 시안 실측(1545:46475) — 사진이 828.0에서 끝나고 화살표가 829.7에서
  /// 시작한다(**+1.7**). 예전 -15는 사진 안으로 3.3만큼 파고들어 화살표
  /// 끝이 사진에 묻혔다.
  ///
  /// 붙는 자리(카드 아래 끝)에서 사진 밑단까지는 **12**다 — 사진이
  /// 위아래 12를 두르고 거리 칩이 2를 더 밀어내지만, 글줄 쪽이 3·3으로
  /// 좁아지며(QA 9/13) 카드가 2 낮아져 상쇄됐다. 그래서
  /// `-12 + 1.7 = -10.3`이다.
  ///
  /// **글줄 간격을 건드리면 이 값도 함께 본다** — 사진이 아니라 카드
  /// 아래 끝을 기준으로 잡으므로 카드 높이가 바뀌면 같이 밀린다
  static const _gap = -10.3;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 0,
      width: double.infinity,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topRight,
        children: [Positioned(top: _gap, right: 0, child: child)],
      ),
    );
  }
}

/// 저장 코스 전용 장소 목록 — 색 번호·이동거리 칩이 붙는 타임라인.
///
/// 코스확정 화면의 목록과 달리 장소 사이 이동거리를 보여주고, 숙소는 번호
/// 색으로 구분한다.
class _SavedPlaceList extends StatelessWidget {
  const _SavedPlaceList({
    required this.places,
    required this.showOpeningWarnings,
    required this.onTapPlace,
    this.detailHint,
  });

  final List<Map<String, dynamic>> places;

  /// 여행 당일에만 참 — 장소별 휴무일·운영시간 확인 문구가 붙는다
  final bool showOpeningWarnings;

  final ValueChanged<Map<String, dynamic>> onTapPlace;

  /// '눌러서 자세히 보기' 말풍선 — 없으면 안 그린다.
  ///
  /// **두 번째 장소를 가리키며 첫 장소 카드 위에 겹친다**(시안 1505:56078).
  /// 자리를 차지하지 않으므로 목록이 밀리지 않는다
  final Widget? detailHint;

  /// 툴팁이 가리키는 장소 — 둘째 칸이다(시안).
  ///
  /// 첫 장소는 역·터미널인 경우가 많아(도착 안내) 눌러도 열 것이 없다.
  /// 시안이 둘째를 가리키는 이유이고, 장소가 하나뿐이면 띄우지 않는다
  static const hintTargetIndex = 1;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // 번호들을 관통하는 세로 점선 — 거리 칩이 흰 배경으로 선을 가리며 얹힌다
        const Positioned(
          left: 11.4,
          top: 12,
          bottom: 12,
          child: DottedVerticalLine(),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < places.length; i++) ...[
              if (i > 0) _buildDistanceChip(places[i]),
              _PlaceRow(
                index: i + 1,
                place: places[i],
                showOpeningWarning: showOpeningWarnings,
                onTap: () => onTapPlace(places[i]),
              ),
              // 가리킬 카드의 **사진 바로 아래**에 겹쳐 띄운다. 화살표가
              // 위를 향하므로 그 사진을 짚는다. 자리를 차지하면 목록이
              // 밀려 시안과 어긋나므로 높이는 0이다
              if (i == hintTargetIndex && detailHint != null)
                _OverlapHint(child: detailHint!),
            ],
          ],
        ),
      ],
    );
  }

  /// 앞 장소에서의 이동거리. 서버가 안 주면(첫 장소 등) 자리 없이 넘어간다
  Widget _buildDistanceChip(Map<String, dynamic> place) {
    final meters = place['distanceFromPrevMeters'] as int?;
    if (meters == null) return const SizedBox(height: 16);
    // 시안 실측(18991:85115) — 칩은 앞 장소 블록에 바로 붙고 아래로만 2를
    // 띄운다. 장소 줄이 위아래 12씩 갖고 있어 눈에 보이는 간격은 12·14다
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: DistanceChip(meters: meters),
    );
  }
}

class _PlaceRow extends ConsumerWidget {
  const _PlaceRow({
    required this.index,
    required this.place,
    required this.showOpeningWarning,
    required this.onTap,
  });

  final int index;
  final Map<String, dynamic> place;
  final bool showOpeningWarning;
  final VoidCallback onTap;

  /// 당일 안내 문구를 고른다 — **서버 판정이 먼저**(#331).
  ///
  /// 이 함수를 부르는 것 자체가 **여행 당일**일 때뿐이다
  /// (`showOpeningWarnings: dDay == 0`). 그 위에 두 규칙이 얹힌다.
  ///
  /// **지금 못 들어가는 때만 알린다.** 영업 중이면 아무것도 띄우지 않는다 —
  /// 여는 시간이 적혀 있다는 이유만으로 뜨던 예전 규칙은 문 연 곳까지 붉게
  /// 표시해, 무엇을 확인하라는 것인지 알 수 없었다.
  ///
  /// **배지는 두 마디만 쓴다.** 아직 안 열었든 이미 닫혔든 '운영시간 확인'
  /// 이다 — 시안에 없는 문구를 배지에 늘리지 않는다. 그 구분은 눌러서 여는
  /// 시트가 문장으로 말한다.
  ///
  /// [status]가 없으면(서버가 판정 못 한 장소) 예전처럼 원문을 본다 —
  /// 지우면 그런 장소에서 안내가 통째로 사라진다
  static String? openingWarning({
    String? useTime,
    String? restDate,
    TodayOpening? status,
  }) {
    if (status != null) {
      // **지금 못 들어가는 때만 알린다.** 영업 중이면 배지를 띄우지 않는다 —
      // 여는 시간이 적혀 있다는 이유만으로 뜨던 예전 규칙은, 문 연 곳까지
      // 붉게 표시해 무엇을 확인하라는 것인지 알 수 없었다
      return switch (status) {
        TodayOpening.closedToday => '휴무일',
        TodayOpening.closedNow || TodayOpening.beforeOpen => '운영시간 확인',
        TodayOpening.open => null,
      };
    }
    final today = weekdayLabel(DateTime.now());
    if (restDate != null && restDate.contains('$today요일')) return '휴무일';
    if (useTime != null && useTime.isNotEmpty && !useTime.contains('상시')) {
      return '운영시간 확인';
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final imageUrl = place['imageUrl'] as String?;
    final catchphrase = place['catchphrase'] as String?;
    final isStay = place['kind'] == 'STAY';
    // 대중교통 코스의 첫·끝 칸 — 역·터미널이다(core #431). 장소 풀에서 온
    // 칸이 아니라 상세도 운영시간도 없다. 사진만은 서버가 지점 이름으로
    // 따로 받아 둔 것이 있으면 실린다(core #466)
    final isTransitPoint =
        place['kind'] == 'ARRIVAL' || place['kind'] == 'DEPARTURE';
    final contentId = place['poiContentId'] as String?;
    // **코스 응답에 이미 실려 온 값을 먼저 쓴다**(core CourseResponse).
    // 예전에는 이걸 두고 장소마다 상세를 따로 받아, 여행 당일 화면이 열릴
    // 때마다 하루 장소 수만큼 요청이 나갔다(#326)
    //
    // 고르는 규칙은 시트와 **같은 함수**가 쥔다 — 따로 두면 같은 장소인데
    // 배지와 시트가 다른 문구를 보인다(#330)
    final served = servedScheduleOf(place);

    // 코스 응답에 없는 장소만 상세로 물러난다 — 옛 응답, 서버가 아직
    // 운영시간을 못 받은 장소, 그리고 체크인·체크아웃을 합성해야 하는 숙소다
    final schedule =
        served ??
        (showOpeningWarning && contentId != null
            ? ref.watch(poiScheduleProvider(contentId)).value
            : null);

    // 서버가 판정했으면 원문이 없어도 배지를 띄운다 — 판정이 곧 근거다.
    // 고른 날이 오늘이 아니면 읽지 않는다(시트와 같은 규칙) — 판정은 장소
    // 단위로 실려 와 어느 날 탭에서든 같은 값이다
    final status = showOpeningWarning ? todayOpeningOf(place) : null;
    final warning = !showOpeningWarning || (schedule == null && status == null)
        ? null
        : openingWarning(
            useTime: schedule?.useTime,
            restDate: schedule?.restDate,
            status: status,
          );

    final row = _buildRow(
      imageUrl,
      catchphrase,
      isStay,
      warning,
      isTransitPoint,
    );
    // 역·터미널은 열 시트가 없다 — 운영시간도 상세도 없는 칸이라, 눌러서
    // 빈 시트를 띄우면 무엇을 보라는 것인지 알 수 없다
    if (isTransitPoint) return row;
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: row,
    );
  }

  Widget _buildRow(
    String? imageUrl,
    String? catchphrase,
    bool isStay,
    String? warning,
    bool isTransitPoint,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              // 숙소만 색을 달리해 하루의 마침표가 한눈에 보이게 한다
              color: isStay
                  ? AppAccentColors.backgroundPink
                  : AppColors.primaryNormal,
              shape: BoxShape.circle,
            ),
            child: Text(
              '$index',
              style: AppTypography.label1NormalBold.copyWith(
                color: AppColors.staticWhite,
              ),
            ),
          ),
        ),
        const SizedBox(width: 18),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  place['name'] as String,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.body1NormalBold.copyWith(
                    color: AppColors.labelNormal,
                  ),
                ),
                if (catchphrase != null) ...[
                  // 장소명·설명·분류 사이는 3이다(QA 9/13). 세 줄이 한 덩이로
                  // 읽히게 붙인다 — 4면 줄마다 따로 떨어져 보였다
                  const SizedBox(height: 3),
                  // 앞에 붙던 '추천 '을 뺐다(QA 9/11) — 코스에 실린 장소는
                  // 전부 추천이라 줄마다 되뇌는 말이 됐다
                  Text(
                    catchphrase,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.label1ReadingMedium.copyWith(
                      color: AppColors.labelNeutral,
                    ),
                  ),
                ],
                const SizedBox(height: 3),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        (place['category'] as String?) ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.label2Regular.copyWith(
                          color: AppColors.labelAlternative,
                        ),
                      ),
                    ),
                    if (warning != null) ...[
                      const SizedBox(width: 6),
                      Text(
                        warning,
                        style: AppTypography.label2Regular.copyWith(
                          color: AppColors.statusNegative,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
        // 역·터미널은 사진이 없을 수 있다. 빈 회색 자리를 남기면 '못 불러온
        // 사진'으로 읽혀, 없으면 아예 접고 글이 그 폭을 쓴다. 서버가 받아 둔
        // 사진이 오면(core #466) 다른 칸과 같이 그린다
        if (!isTransitPoint || (imageUrl != null && imageUrl.isNotEmpty)) ...[
          const SizedBox(width: 17),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: PlaceThumbnail(imageUrl: imageUrl),
          ),
        ],
      ],
    );
  }
}
