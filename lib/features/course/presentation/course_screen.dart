import 'package:material_ui/material_ui.dart';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/constants/trip_constants.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/tokens/tokens.dart';
import '../../../core/widgets/data_source_note.dart';
import '../../region/domain/region_visit_metrics.dart';
import '../../region/presentation/widgets/quietest_day_banner.dart';
import '../../../core/utils/date_format.dart';
import '../../../core/widgets/app_icon_button.dart';
import '../../../core/widgets/app_tooltip_bubble.dart';
import '../../../core/widgets/app_loading_indicator.dart';
import '../../../core/widgets/app_toast.dart';
import '../../course_wizard/application/available_time_provider.dart';
import '../../course_wizard/application/course_wizard_provider.dart';
import '../../policy/domain/region_benefit.dart';
import '../data/course_repository.dart';
import '../data/course_tooltip_storage.dart';
import 'widgets/course_benefit_section.dart';
import 'widgets/place_info_sheet.dart';
import '../data/kakao_share.dart';
import '../domain/share_link.dart';
import '../../../core/utils/bottom_inset.dart';
import 'widgets/course_day_tabs.dart';
import 'widgets/course_map.dart';
import 'widgets/course_place_list.dart';
import 'widgets/course_share_image.dart';
import 'widgets/course_image_saver.dart';
import '../../../core/widgets/app_svg_icon_button.dart';
import 'widgets/course_share_sheet.dart';
import '../../../core/utils/log.dart';
import '../application/course_providers.dart';
import '../../../core/widgets/app_error_view.dart';
import '../../../core/widgets/async_retry.dart';

/// O-09 · 코스확정 (당일치기 / 1박 이상)
class CourseScreen extends ConsumerStatefulWidget {
  const CourseScreen({
    super.key,
    required this.regionId,
    required this.desiredDays,
    this.regionName,
  });

  final String regionId;
  final int desiredDays;

  /// 로딩 문구에 쓸 지역 이름 — 후보·랜덤 화면이 넘겨준다. 없으면 이름 없이
  final String? regionName;

  @override
  ConsumerState<CourseScreen> createState() => _CourseScreenState();
}

class _CourseScreenState extends ConsumerState<CourseScreen> {
  int _selectedDay = 1;

  void _exitToHome() {
    ref.read(courseWizardProvider.notifier).reset();
    context.go(AppRoutes.home);
  }

  /// 저장 요청 중 — 중복 탭과 이중 저장을 막는다
  bool _saving = false;

  /// 공유 링크 발급 중 — 연속으로 누르면 토큰이 여러 개 발급된다.
  /// 서버가 동시성은 막아도 순차로 들어온 요청은 각각 새 링크가 된다
  bool _sharing = false;

  /// '새로운 추천 받기'로 다시 뽑은 코스. provider 결과보다 우선한다
  Map<String, dynamic>? _regenerated;

  /// 직전 재생성의 씨앗 — 다음 재생성에 넘겨야 다른 조합이 나온다
  int? _lastSeed;

  bool _regenerating = false;

  /// 본문 스크롤 — 하단 담기 버튼을 언제 감출지 이 값이 정한다
  final _scroll = ScrollController();

  /// 하단에 떠 있는 '내 코스에 담기'가 보이는가 (시안 18860:77008).
  ///
  /// **최초 진입에는 떠 있고, 스크롤을 내리면 사라진다.** 코스를 훑는 동안
  /// 화면 아래를 가리지 않게 하려는 것이고, 맨 위로 돌아오면 다시 나온다.
  /// 목록 끝의 버튼과 같은 동작을 부르므로 여기서 담아도 결과가 같다
  bool _hoverVisible = true;

  /// 공유 버튼을 가리키는 툴팁이 보이는가.
  ///
  /// **이 화면 안에서 한 번 사라지면 다시 안 뜬다.** 코스를 읽기 시작하면
  /// 위치를 알린 셈이라 그때부터는 잔소리가 된다.
  ///
  /// 닫기(X)를 누르면 여기서 그치지 않고 **다음부터 아예 안 뜬다**(시안
  /// 1505:55696) — 직접 지운 것은 "봤고 알았다"는 뜻이라, 다른 코스를 볼
  /// 때마다 되풀이할 이유가 없다. 스크롤로 감춘 것은 그와 다르다
  bool _shareTipVisible = true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _loadSharePromptState();
  }

  /// 예전에 닫기를 누른 적이 있으면 아예 띄우지 않는다
  Future<void> _loadSharePromptState() async {
    // 읽기가 실패해도(Keychain 접근 불가 등) 안내는 나와야 한다 — 못 읽으면
    // '아직 안 닫았다'로 친다. 여기서 멈추면 툴팁이 영영 안 뜬다
    var closed = false;
    try {
      closed = await ref
          .read(courseTooltipStorageProvider)
          .isSharePromptClosed();
    } on Object catch (e) {
      logDebug('툴팁 이력 읽기 실패: $e');
    }
    if (!mounted) return;
    if (!closed) return;
    setState(() => _shareTipVisible = false);
  }

  /// 닫기(X) — 이 화면에서 감추고, 다음부터도 안 뜨게 남긴다
  void _closeShareTip() {
    setState(() => _shareTipVisible = false);
    ref.read(courseTooltipStorageProvider).closeSharePrompt();
  }

  @override
  void dispose() {
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  /// 맨 위에서만 보인다.
  ///
  /// **떨어진 거리로 판단한다.** 스크롤 방향으로 가르면 위로 조금만 올려도
  /// 도로 뜨는데, 시안 노트는 "최상단으로 다시 스크롤하면 재노출"이라
  /// 방향이 아니라 위치가 기준이다
  void _onScroll() {
    if (!_scroll.hasClients) return;
    final atTop = _scroll.offset <= _hoverHideOffset;
    if (atTop != _hoverVisible) setState(() => _hoverVisible = atTop);
    if (_shareTipVisible && _scroll.offset > _hoverHideOffset) {
      setState(() => _shareTipVisible = false);
    }
  }

  /// 이만큼 내려가면 감춘다 — 손가락이 살짝 스친 정도로는 안 사라진다
  static const _hoverHideOffset = 24.0;

  /// 같은 지역에서 코스를 다시 뽑는다. 화면을 떠나지 않고 그 자리에서 바뀐다.
  Future<void> _regenerate() async {
    if (_regenerating) return;
    setState(() => _regenerating = true);
    try {
      final draft = ref.read(courseWizardProvider);
      final availableTime = await ref.read(availableTimeProvider.future);
      final result = await ref
          .read(courseRepositoryProvider)
          .regenerate(
            regionId: widget.regionId,
            travelDays: (availableTime?.travelDays ?? widget.desiredDays).clamp(
              1,
              kMaxTripSpanDays + 1,
            ),
            density: draft.densityServerValue,
            transport: draft.transportServerValue,
            originCode: draft.origin?.code,
            travelDate:
                availableTime?.startDate ??
                draft.travelStartDate(DateUtils.dateOnly(DateTime.now())),
            confirmedDate: draft.startDate,
            previousSeed: _lastSeed,
          );
      if (!mounted) return;
      setState(() {
        _regenerated = result.course;
        _lastSeed = result.seed;
        _selectedDay = 1; // 새 코스는 첫날부터 보여준다
      });
      if (!result.differentFromPrevious) {
        showAppToast(context, '이 지역은 장소가 많지 않아 비슷한 코스가 나올 수 있어요');
      }
    } on ApiException catch (e) {
      if (mounted) showAppToast(context, e.detail);
    } catch (_) {
      // 응답 형태가 어긋나는 등 예상 밖 실패 — 조용히 끝나면 고장으로 오해한다
      if (mounted) showAppToast(context, '코스를 다시 만들지 못했어요');
    } finally {
      if (mounted) setState(() => _regenerating = false);
    }
  }

  /// 코스를 서버에 저장하고 내 코스 탭으로 이동한다.
  /// 위저드는 여기서 끝나므로 조건을 초기화한다.
  ///
  /// 프리셋 경로(당일치기·주말포함·연차만)로 만든 코스는 날짜가 없어서 먼저
  /// 날짜 지정 화면을 거친다 — 날짜 없이 저장하면 날씨·휴무일 안내도 연차
  /// 차감도 못 한다. 캘린더에서 미리 날짜를 고른 코스는 바로 저장한다.
  Future<void> _saveToMyCourses(Map<String, dynamic> course) async {
    if (_saving) return;

    final savePayload = Map<String, dynamic>.from(
      course['_save'] as Map<String, dynamic>,
    );
    if (savePayload['travelDate'] == null) {
      final durationDays = course['durationDays'] as int? ?? 1;
      // '목금토'처럼 요일까지 정해 만든 코스는 그 요일 구간만 고르게 한다 —
      // 아무 요일에나 붙이면 그 조건으로 짠 일정과 날짜가 어긋난다
      final startWeekday = ref
          .read(courseWizardProvider)
          .weekendPattern
          ?.startWeekday;
      final picked = await context.push<DateTime>(
        AppRoutes.courseSaveDatePath(
          travelDays: durationDays,
          startWeekday: startWeekday,
        ),
      );
      if (picked == null) return; // 뒤로 가면 담기 취소 — 코스 화면에 그대로 머문다
      savePayload['travelDate'] = isoDate(picked);
    }

    setState(() => _saving = true);
    try {
      // 출발지 이름을 앱이 만들지 않는다 — 좌표를 더 이상 다루지 않으므로
      // 변환할 것이 없다. 서버가 `originCode` 로 이름을 알아 자차 도착
      // 안내의 `fromPlace` 를 채운다(core #591)
      // 담기만으로는 연차를 깎지 않는다 — 여행이 끝난 뒤 홈에서 다녀왔는지
      // 물어 그때 차감한다(안 간 여행까지 깎이지 않게). 미리 확정하고 싶으면
      // 내 코스 상세의 차감 액션을 쓴다
      await ref.read(courseRepositoryProvider).save(savePayload);
      // await 뒤라 화면이 이미 사라졌을 수 있다 — 그때 ref를 만지면 던진다
      if (!mounted) return;
      // 목록이 캐시를 들고 있으면 방금 담은 코스가 안 보인다 — 탭을 오갔다
      // 와야 뜨는데, 사용자는 담기가 실패한 줄 안다.
      //
      // **옛 목록을 보이지 않고** 다시 받는다(asReload). 목록은 세션 동안
      // 남으므로(#402) 기본 무효화는 옛 목록을 그린 채 새로 받아, 방금 담은
      // 카드가 한 박자 늦게 나타났다
      ref.invalidate(savedCoursesProvider, asReload: true);
      showAppToast(context, '내 코스에 담았어요', kind: AppToastKind.success);
      ref.read(courseWizardProvider.notifier).reset();
      context.go(AppRoutes.myCourses);
    } on ApiException catch (e) {
      // 담기지 않았는데 이동하면 담긴 줄 안다 — 머물러 알린다
      if (mounted) showAppToast(context, e.detail);
    } catch (_) {
      // '_save' 누락 등 예상 밖 실패도 사용자에게는 알려야 한다
      if (mounted) showAppToast(context, '코스를 담지 못했어요');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 담기 전 코스를 공유한다.
  ///
  /// 서버가 내 코스에 넣지 않고 링크만 발급해 준다 — 친구에게 보여주려고
  /// 굳이 담고 날짜까지 정할 필요가 없다.
  Future<void> _shareBeforeSaving(
    Map<String, dynamic> course, {
    required bool kakao,
  }) async {
    // 응답을 기다리는 동안 또 누르면 쓰지 않을 링크가 계속 발급된다
    if (_sharing) return;

    final payload = course['_save'] as Map<String, dynamic>?;
    if (payload == null) {
      showAppToast(context, '링크를 만들지 못했어요');
      return;
    }
    setState(() => _sharing = true);
    try {
      final token = await ref
          .read(courseRepositoryProvider)
          .shareWithoutSaving(payload);
      if (!mounted) return;

      final regionName = course['regionName'] as String? ?? '여행';
      final duration = tripDurationLabel(course['durationDays'] as int? ?? 1);
      final link = ShareLink.of(token, kind: SharedCourseKind.recommend);

      if (!kakao) {
        await Clipboard.setData(ClipboardData(text: link));
        if (mounted) {
          showAppToast(context, '링크를 복사했어요.', kind: AppToastKind.success);
        }
        return;
      }

      final sent = await KakaoShare.sendCourse(
        // 링크 미리보기(og)와 같은 말을 쓴다 — 공유 버튼으로 보낸 카드와
        // 링크만 붙인 미리보기가 다른 소리를 하면 같은 코스로 안 읽힌다
        title: '$regionName 추천코스, $duration',
        description: '연차로 떠나기 좋은 로컬 여행지를 만나보세요.',
        linkUrl: link,
        shareToken: token,
        kind: SharedCourseKind.recommend,
        imageUrl: AppConfig.shareCardImageUrl,
      );
      if (mounted && !sent) showAppToast(context, '카카오톡을 열지 못했어요');
    } on ApiException catch (e) {
      if (mounted) showAppToast(context, e.detail);
    } catch (_) {
      if (mounted) showAppToast(context, '링크를 만들지 못했어요');
    } finally {
      // 링크 복사 경로는 중간에 return한다 — finally라야 잠금이 반드시 풀린다
      if (mounted) setState(() => _sharing = false);
    }
  }

  /// 코스 일정을 이미지로 만들어 사진첩에 저장한다. [day]가 null이면 전체.
  ///
  /// 아직 담기 전이라 여행 날짜가 없다 — 이미지도 추천코스 형태로 그려진다
  /// (날짜·연차 뱃지 없이 안내 문구).
  Future<void> _saveImage(Map<String, dynamic> course, int? day) =>
      saveCourseImage(
        context,
        image: CourseShareImage(
          saved: {
            'regionName': course['regionName'],
            'durationLabel': tripDurationLabel(
              course['durationDays'] as int? ?? 1,
            ),
          },
          course: course,
          day: day,
        ),
        fileName:
            'offway_course_${widget.regionId}${day == null ? '' : '_day$day'}',
      );

  @override
  Widget build(BuildContext context) {
    final providerKey = (
      regionId: widget.regionId,
      desiredDays: widget.desiredDays,
    );
    // 조건이 바뀌어 provider가 새 코스를 만들면 이전 재추첨 결과는 버린다 —
    // 계속 들고 있으면 갱신된 조건의 코스가 화면에 나타나지 않는다
    ref.listen(courseProvider(providerKey), (previous, next) {
      final fresh = next.value;
      if (fresh != null && !identical(previous?.value, fresh)) {
        setState(() {
          _regenerated = null;
          _lastSeed = null;
        });
      }
    });
    final course = ref.watch(courseProvider(providerKey));
    // 다시 시도가 또 실패하면 알린다
    ref.listen(courseProvider(providerKey), retryFailureToast(context));

    return Scaffold(
      backgroundColor: AppColors.backgroundNormal,
      // 내용이 홈 인디케이터 아래로 흐르게 두고, 목록 끝에만 그만큼 더한다(#300)
      body: SafeArea(
        bottom: false,
        child: course.whenRetryable(
          // 실제 코스 생성이라 몇 초 걸릴 수 있다 — O-07 로딩 디자인을 쓴다
          // 시안(O-07): "{지역} 여행 코스를 만들고 있어요.."
          loading: () => AppLoadingView(
            title: widget.regionName == null
                ? '여행 코스를\n만들고 있어요..'
                : '${widget.regionName} 여행 코스를\n만들고 있어요..',
          ),
          // 서버 detail이 사용자 문구라 그대로 보여준다. 그 외에는 원인을 감춘다
          error: (e, _) => AppErrorView(
            description: e is ApiException ? e.detail : '코스를 불러오지 못했어요',
            onRetry: () => ref.invalidate(courseProvider(providerKey)),
          ),
          data: (data) {
            if (data == null) {
              return const Center(child: Text('해당 지역의 코스가 아직 없어요'));
            }
            // 재생성한 코스가 있으면 그걸 보여준다 (조건이 바뀌면 provider가 새로 만든다)
            return _buildBody(_regenerated ?? data);
          },
        ),
      ),
    );
  }

  /// 코스의 장소를 눌렀을 때 — 운영 정보 시트를 띄운다.
  ///
  /// 담은 뒤 화면(내 코스 상세)과 **같은 시트**다(QA 9/11). 예전에는 여기서
  /// 바로 장소 상세로 넘어갔는데, 같은 코스를 담기 전후로 다르게 동작해
  /// 고장처럼 읽혔다. 운영시간·휴무일은 여행 날짜와 무관하게 조회되므로
  /// 담기 전에도 보여 줄 것이 있다.
  ///
  /// **당일 경고는 여기서 뜨지 않는다** — 아직 여행 날짜가 없어 '오늘'을
  /// 말할 수 없다. 시트 안 제목을 누르면 장소 상세로 간다.
  ///
  /// 서버 코스에는 늘 [poiContentId]가 실린다. mock 코스에는 없어 개발 중에만
  /// 비는데, 조용히 넘어가면 왜 안 열리는지 알 수 없으므로 알려준다
  void _openPlaceDetail(Map<String, dynamic> place) {
    final contentId = place['poiContentId'] as String?;
    if (contentId == null || contentId.isEmpty) {
      showAppToast(context, '이 장소는 상세 정보가 아직 없어요');
      return;
    }
    showPlaceInfoSheet(
      context,
      place: place,
      // 담기 전이라 여행 날짜가 없다 — '오늘'을 판정할 수 없다
      isToday: false,
      onOpenDetail: () => context.push(
        AppRoutes.poiDetailPath(
          contentId,
          name: place['name'] as String? ?? '',
        ),
      ),
    );
  }

  /// 본문 + 하단에 떠 있는 담기 버튼.
  ///
  /// 버튼을 목록 안이 아니라 **화면에 띄운다** — 목록에 넣으면 끝까지
  /// 내려야 보이는데, 이 버튼은 코스를 다 보기 전에도 담을 수 있게 하려는
  /// 것이다. 목록 끝의 버튼은 그대로 두고 같은 동작을 부른다
  Widget _buildBody(Map<String, dynamic> course) {
    return Stack(
      children: [
        _buildScrollBody(course),
        Positioned(
          left: 0,
          right: 0,
          // 시안 실측: 화면 아래에서 36
          bottom: 36,
          child: IgnorePointer(
            ignoring: !_hoverVisible,
            child: AnimatedOpacity(
              opacity: _hoverVisible ? 1 : 0,
              duration: const Duration(milliseconds: 180),
              child: Center(child: _buildHoverSaveButton(course)),
            ),
          ),
        ),
      ],
    );
  }

  /// 시안 Button/Button — 151×48(좌우 16.5·상하 12), 아이콘 20·간격 6, 반경 12.
  /// 색은 Cool Neutral/60 — 브랜드색은 목록 끝의 주 버튼이 쓴다
  Widget _buildHoverSaveButton(Map<String, dynamic> course) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _saving ? null : () => _saveToMyCourses(course),
        borderRadius: BorderRadius.circular(12),
        child: Ink(
          decoration: BoxDecoration(
            color: AppPalette.coolNeutral60,
            borderRadius: BorderRadius.circular(12),
            // 목록 위에 떠 있어 글이 겹쳐 보이지 않게 그림자를 준다 —
            // 시안에는 없지만 시안은 흰 배경 위 정지 상태다
            boxShadow: [
              BoxShadow(
                color: AppColors.staticBlack.withValues(alpha: 0.12),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16.5, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SvgPicture.asset(
                'assets/icons/ic_save_course.svg',
                width: 20,
                height: 20,
              ),
              const SizedBox(width: 6),
              Text(
                '내 코스에 담기',
                style: AppTypography.body1NormalBold.copyWith(
                  color: AppColors.staticWhite,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildScrollBody(Map<String, dynamic> course) {
    final days = (course['days'] as List).cast<Map<String, dynamic>>();
    final durationDays = course['durationDays'] as int;
    final day = days.firstWhere(
      (d) => d['day'] == _selectedDay,
      orElse: () => days.first,
    );
    final places = (day['places'] as List).cast<Map<String, dynamic>>();

    return Column(
      children: [
        Padding(
          // 버튼이 아이콘보다 넓으므로 좌우 여백을 줄여 아이콘 위치를 맞춘다
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(
            children: [
              AppIconButton.close(onTap: _exitToHome),
              const Spacer(),
              // 내 코스 상세와 같은 DS 에셋을 쓴다 — Material 기본 아이콘은
              // 모양·굵기가 달라 두 화면의 공유 버튼이 서로 다르게 보였다
              AppSvgIconButton(
                asset: 'assets/icons/ic_share_ios.svg',
                semanticLabel: '공유하기',
                // 링크를 발급하는 중에는 시트를 다시 열지 않는다
                onTap: _sharing
                    ? null
                    : () => CourseShareSheets.showEntry(
                        context,
                        dayCount: durationDays,
                        // 담지 않아도 공유된다 — 서버가 링크만 따로 발급해 준다
                        onCopyLink: () =>
                            _shareBeforeSaving(course, kakao: false),
                        onKakaoShare: () =>
                            _shareBeforeSaving(course, kakao: true),
                        onSaveImage: (day) => _saveImage(course, day),
                      ),
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          alignment: Alignment.topCenter,
          child: _shareTipVisible
              ? Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    // 화살표 가운데가 공유 아이콘(44) 가운데와 만나게 한다.
                    // 상단바 좌우 여백이 10이라 내 코스 상세(12)와 값이 다르다
                    padding: const EdgeInsets.only(right: 14, bottom: 4),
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
            padding: EdgeInsets.fromLTRB(20, 18, 20, 24 + context.bottomInset),
            children: [
              Center(
                child: SvgPicture.asset(
                  'assets/icons/ic_pin_location.svg',
                  width: 48,
                  height: 48,
                ),
              ),
              // 시안: 핀(48) 끝에서 헤드라인까지 16
              const SizedBox(height: 16),
              _buildHeadline(course, durationDays),
              const SizedBox(height: 8),
              Text(
                '맞춤코스로 연차 여행을 떠나보세요.',
                textAlign: TextAlign.center,
                style: AppTypography.body1NormalMedium.copyWith(
                  color: AppColors.labelAlternative,
                ),
              ),
              const SizedBox(height: 32),
              // 언제 가면 덜 붐비는지 (core #438) — 시안이 지도 바로 위에
              // 둔다. 값이 없으면 위젯이 스스로 자리를 비운다
              if (course['visitMetrics'] case final RegionVisitMetrics m) ...[
                QuietestDayBanner(quietestDay: m.quietestDay),
                if (m.quietestDay != null) const SizedBox(height: 8),
              ],
              // 도착 안내(무엇을 타고 어디에 내리는지)는 **담은 뒤에** 보인다.
              // 여기는 아직 고르는 자리라 갈 방법보다 코스 자체를 봐야 한다
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  height: 198,
                  child: CourseMap(places: places, dayKey: _selectedDay),
                ),
              ),
              const SizedBox(height: 20),
              if (durationDays > 1) ...[
                CourseDayTabs(
                  durationDays: durationDays,
                  selectedDay: _selectedDay,
                  onSelect: (d) => setState(() => _selectedDay = d),
                ),
                const SizedBox(height: 12),
              ],
              CoursePlaceList(
                places: places,
                regionName: course['regionName'] as String? ?? widget.regionId,
                // 담은 뒤 화면과 같은 운영 정보 시트를 띄운다(QA 9/11)
                onTapPlace: _openPlaceDetail,
              ),
              // 이 지역에서 누릴 수 있는 혜택 (QA 9/11) — 담을지 정하기
              // 직전 자리라 "가면 뭘 받나"가 결정에 붙는다. 혜택이 없으면
              // 위젯이 스스로 자리를 비운다
              // 리포지토리가 이미 파싱해 넘긴다 — 여기서 또 `parseList`를
              // 부르면 `RegionBenefit`을 못 알아보고 전부 버린다
              if (course['benefits'] case final List<RegionBenefit> bs
                  when bs.isNotEmpty) ...[
                // 시안: 장소 목록 끝에서 구분 띠까지 36
                const SizedBox(height: 36),
                CourseBenefitSection(benefits: bs),
              ],
              // 안내 문구·버튼은 화면에 고정하지 않고 목록 끝에 따라온다 —
              // 고정하면 늘 떠 있어 코스를 보는 화면을 좁힌다
              // 시안: 장소 목록 끝에서 유도 블록까지 50
              const SizedBox(height: 50),
              _buildSavePrompt(),
              const SizedBox(height: 16),
              _buildActionArea(course),
              // 공공데이터 출처 (core #417) — 코스는 장소·날씨를 여러 기관에서
              // 빌려 오므로 목록 끝에 텍스트로 표기한다
              DataSourceNote(
                sources:
                    (course['_sources'] as List?)?.cast<DataSource>() ??
                    const <DataSource>[],
                padding: const EdgeInsets.only(top: 24),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 목록 끝에서 담기를 권하는 블록 (시안 O-09).
  ///
  /// 예전에는 버튼 바로 위에 한 줄 캡션만 뒀는데, 코스를 다 훑고 내려온
  /// 자리라 "그래서 뭘 하면 되나"가 약했다. 아이콘과 물음으로 한 번 끊는다
  Widget _buildSavePrompt() {
    return Column(
      children: [
        // 시안이 위치 핀에서 하트로 바꿨다 — '갈 수 있다'가 아니라
        // '마음에 들면 담아 둔다'는 말이라 결이 다르다
        SvgPicture.asset(
          'assets/icons/ic_heart_tick.svg',
          width: 48,
          height: 48,
        ),
        // 시안: 아이콘 끝에서 제목까지 24
        const SizedBox(height: 24),
        Text(
          '코스가 마음에 든다면?',
          textAlign: TextAlign.center,
          style: AppTypography.headline2Bold.copyWith(
            color: AppColors.labelStrong,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '내 코스에 담아 여행 계획을 이어가보세요',
          textAlign: TextAlign.center,
          style: AppTypography.body2NormalMedium.copyWith(
            color: AppColors.labelAlternative,
          ),
        ),
      ],
    );
  }

  /// "정선군, 2박3일 추천코스입니다." — 지역·기간만 브랜드색으로 짚는다
  Widget _buildHeadline(Map<String, dynamic> course, int durationDays) {
    // 라우트의 regionId는 숫자 문자열이라 표시용 이름은 응답에서 받는다
    final regionName = course['regionName'] as String? ?? widget.regionId;
    final base = AppTypography.title3Bold.copyWith(
      color: AppColors.labelNormal,
    );
    return Text.rich(
      textAlign: TextAlign.center,
      TextSpan(
        style: base,
        children: [
          TextSpan(text: '$regionName, '),
          TextSpan(
            text: tripDurationLabel(durationDays),
            style: base.copyWith(color: AppColors.primaryNormal),
          ),
          const TextSpan(text: '\n추천코스입니다.'),
        ],
      ),
    );
  }

  /// 목록 끝에 따라오는 액션 묶음 — 좌우 여백은 리스트가 이미 준다
  Widget _buildActionArea(Map<String, dynamic> course) {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _saving ? null : () => _saveToMyCourses(course),
            icon: const Icon(Icons.download, size: 20),
            label: Text('내 코스에 담기', style: AppTypography.body1NormalBold),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.primaryNormal,
              foregroundColor: AppColors.staticWhite,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _regenerating ? null : _regenerate,
            icon: const Icon(Icons.refresh, size: 20),
            label: Text('새로운 추천 받기', style: AppTypography.body1NormalBold),
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primaryNormal,
              side: const BorderSide(color: AppColors.primaryNormal),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        GestureDetector(
          onTap: _exitToHome,
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(
              '홈으로 가기',
              style: AppTypography.label1ReadingMedium.copyWith(
                color: AppColors.labelAlternative,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
