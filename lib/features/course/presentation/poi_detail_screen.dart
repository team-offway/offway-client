import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/widgets/app_circular_loading.dart';
import '../../../core/widgets/app_error_view.dart';
import '../../../core/network/api_envelope.dart';
import '../../../core/widgets/data_source_note.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/tokens/tokens.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/app_back_button.dart';
import '../../../core/widgets/place_thumbnail.dart';
import '../../../core/widgets/async_retry.dart';
import '../../policy/domain/region_benefit.dart';
import '../../policy/presentation/benefit_badge.dart';
import '../data/course_repository.dart';
import '../../../core/utils/bottom_inset.dart';
import 'widgets/course_map.dart';
import 'widgets/expandable_description.dart';
import '../application/course_providers.dart';

/// 장소 하나의 상세 — 대표 이미지·소개·기본정보·위치와 지도 열기.
///
/// [name]은 목록에서 넘어온 장소명 그대로 본문 제목에 쓴다.
/// [regionName]이 있으면 상단바에 지역명을 띄운다 — 지역 상세에서 들어온
/// 경로라 "어느 지역을 보고 있었는지"를 유지해 줘야 한다. 코스에서 들어올
/// 때는 이미 알고 있어 비운다.
class PoiDetailScreen extends ConsumerWidget {
  const PoiDetailScreen({
    super.key,
    required this.contentId,
    required this.name,
    this.regionName,
  });

  final String contentId;
  final String name;
  final String? regionName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(poiDetailProvider(contentId));
    // 다시 시도가 또 실패하면 알린다 — 오류 화면이 그대로면 눌린 줄 모른다
    ref.listen(poiDetailProvider(contentId), retryFailureToast(context));

    return Scaffold(
      backgroundColor: AppColors.backgroundNormal,
      // 내용이 홈 인디케이터 아래로 흐르게 두고, 목록 끝에만 그만큼 더한다(#300)
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildHeader(context),
            Expanded(
              child: detail.whenRetryable(
                loading: () => const AppCircularLoadingView(),
                // 서버 detail이 사용자 문구면 그대로, 그 외에는 기본 안내로
                error: (e, _) => AppErrorView(
                  description: e is ApiException ? e.detail : '잠시 후 다시 시도해 주세요',
                  onRetry: () => ref.invalidate(poiDetailProvider(contentId)),
                ),
                data: (poi) => _Body(name: name, poi: poi),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return SizedBox(
      height: 44,
      child: Stack(
        alignment: Alignment.center,
        // 없으면 Stack이 자식 크기로 줄어 Positioned의 left가 화면이 아니라
        // 제목 기준이 된다 — 뒤로가기가 제목 옆에 붙어버린다
        fit: StackFit.expand,
        children: [
          // 장소명은 본문에서 크게 보여주므로 상단바에는 넣지 않는다.
          // 지역에서 들어왔을 때만 지역명을 띄운다
          if (regionName != null && regionName!.isNotEmpty)
            Center(
              child: Padding(
                // 뒤로가기 버튼과 겹치지 않게 양옆을 비운다
                padding: const EdgeInsets.symmetric(horizontal: 50),
                child: Text(
                  regionName!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.headline2Bold.copyWith(
                    color: AppColors.labelStrong,
                  ),
                ),
              ),
            ),
          Positioned(
            // 다른 화면과 같은 위치 — 버튼이 아이콘보다 넓어 여백을 줄여 맞춘다
            left: 6,
            child: AppBackButton(
              // 딥링크로 바로 들어오면 스택이 비어 pop이 안 된다 — 홈으로 보낸다
              onTap: () =>
                  context.canPop() ? context.pop() : context.go(AppRoutes.home),
              color: AppColors.labelAlternative,
            ),
          ),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({required this.name, required this.poi});

  final String name;
  final Map<String, dynamic> poi;

  @override
  Widget build(BuildContext context) {
    final imageUrl = poi['imageUrl'] as String?;
    // 빈 문자열은 없는 것으로 친다 — TourAPI 원문 정리 뒤 ''가 남을 수 있고,
    // 그대로 그리면 자리만 차지하는 빈 줄이 된다
    final catchphraseRaw = poi['catchphrase'] as String?;
    final catchphrase = (catchphraseRaw?.trim().isEmpty ?? true)
        ? null
        : catchphraseRaw;
    // 지자체 혜택 — 있는 장소가 드물어 없으면 뱃지를 그리지 않는다.
    // 서버가 문자열에서 객체로 바꿨다(core #418) — `as String?`으로 읽으면
    // 혜택이 붙은 장소에서만 상세가 통째로 터진다
    final benefit = RegionBenefit.tryParse(poi['benefit']);
    final overviewRaw = poi['overview'] as String?;
    final overview = (overviewRaw?.trim().isEmpty ?? true) ? null : overviewRaw;
    final lat = (poi['lat'] as num?)?.toDouble();
    final lng = (poi['lng'] as num?)?.toDouble();

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 32 + context.bottomInset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 대표 이미지 — TourAPI 이미지가 없거나 죽어 있으면 옅은 자리로 대체
              PlaceThumbnail(
                imageUrl: imageUrl,
                width: double.infinity,
                // 시안 썸네일 높이
                height: 226,
                iconSize: 48,
              ),
              const SizedBox(height: 16),
              // 지자체가 이 장소에 붙인 혜택. 없는 장소가 더 많아 있을 때만
              // 그린다. 이제 policyId가 함께 와 눌러서 상세를 볼 수 있다
              if (benefit != null) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: BenefitBadge(benefit: benefit),
                ),
                // 시안 실측: 혜택 뱃지에서 장소명까지 12
                const SizedBox(height: 12),
              ],
              Text(
                name,
                style: AppTypography.heading1Bold.copyWith(
                  color: AppColors.labelStrong,
                ),
              ),
              if (catchphrase != null) ...[
                const SizedBox(height: 4),
                Text(
                  catchphrase,
                  style: AppTypography.headline2Bold.copyWith(
                    color: AppColors.labelStrong,
                  ),
                ),
              ],
              if (overview != null) ...[
                const SizedBox(height: 12),
                // 시안: 3줄까지만 보이고 넘치면 말줄임표 + 펼침 아이콘
                ExpandableDescription(text: overview),
              ],
              const SizedBox(height: 28),
              Text(
                '기본정보',
                style: AppTypography.headline1Bold.copyWith(
                  color: AppColors.labelNormal,
                ),
              ),
              const SizedBox(height: 12),
              _buildInfoCard(),
              if (lat != null && lng != null) ...[
                // 시안 실측: 기본정보 카드에서 지도까지 12
                const SizedBox(height: 12),
                // 이 스팟 위치만 표시하는 정적 지도 (코스 전체 동선 아님)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(
                    height: 198,
                    child: AbsorbPointer(
                      child: CourseMap(
                        places: [
                          {'name': name, 'mapx': lng, 'mapy': lat},
                        ],
                        dayKey: 0,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: lat == null || lng == null
                      ? null
                      : () => _openPlaceOnMap(context, lat, lng),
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
                  child: Text('지도에서 보기', style: AppTypography.body1NormalBold),
                ),
              ),
              // 공공데이터 출처 (core #417) — 장소마다 갈린다. 인허가 장소는
              // 지방행정인허가데이터개방이고, 사진이 있으면 공사가 함께 온다.
              // 서버가 이 응답에 실제로 쓴 기관만 주므로 앱은 그대로 적는다
              DataSourceNote(
                sources:
                    (poi['_sources'] as List?)?.cast<DataSource>() ??
                    const <DataSource>[],
                padding: const EdgeInsets.only(top: 24),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInfoCard() {
    // 서버는 운영 정보를 타입별 블록에 담는다 — 최상위만 읽으면 늘 비어 있다.
    // 코스의 장소 모달과 같은 규칙을 쓴다
    final schedule = poiScheduleOf(poi);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.backgroundNormalAlternative,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildInfoRow('주소', poi['address'] as String?),
          const SizedBox(height: 12),
          _buildInfoRow('운영시간', schedule.useTime),
          const SizedBox(height: 12),
          _buildInfoRow('휴무일', schedule.restDate),
        ],
      ),
    );
  }

  Widget _buildInfoRow(String label, String? rawValue) {
    // 서버가 빈 문자열을 보내기도 한다 — null과 같이 '정보없음'으로 다룬다
    final value = (rawValue == null || rawValue.trim().isEmpty)
        ? null
        : rawValue;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 시안은 라벨 폭을 고정하지 않고 글자만큼만 차지한다
        Text(
          label,
          style: AppTypography.label1NormalBold.copyWith(
            color: AppColors.labelAlternative,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value ?? '정보없음',
            style: AppTypography.label1NormalMedium.copyWith(
              // 값이 없을 때는 실제 정보와 구분되게 한 단계 옅힌다
              color: value == null
                  ? AppColors.labelAssistive
                  : AppColors.labelNeutral,
            ),
          ),
        ),
      ],
    );
  }

  /// 외부 지도 앱에서 **그 장소를 바로 연다**.
  ///
  /// 길찾기로 열면 지도 앱이 경로부터 잡아 보여, 어디인지 확인하려던
  /// 사용자가 한 번 더 빠져나와야 했다. 좌표에 핀만 찍어 준다.
  /// 네이버지도가 없으면 OS 기본 지도로 넘어간다
  /// (iOS 애플 지도 · Android 지도 인텐트).
  Future<void> _openPlaceOnMap(
    BuildContext context,
    double lat,
    double lng,
  ) async {
    final naver = Uri.parse(
      'nmap://place?lat=$lat&lng=$lng'
      '&name=${Uri.encodeComponent(name)}&appname=com.nth.offway',
    );
    final fallback = Theme.of(context).platform == TargetPlatform.android
        ? Uri.parse('geo:$lat,$lng?q=$lat,$lng(${Uri.encodeComponent(name)})')
        : Uri.parse(
            'https://maps.apple.com/?ll=$lat,$lng'
            '&q=${Uri.encodeComponent(name)}',
          );
    try {
      // launchUrl은 실패해도 예외 대신 false를 줄 수 있어 반환값까지 본다
      if (await canLaunchUrl(naver) && await launchUrl(naver)) return;
      final opened = await launchUrl(
        fallback,
        mode: LaunchMode.externalApplication,
      );
      if (!opened && context.mounted) {
        showAppToast(context, '지도 앱을 열지 못했어요');
      }
    } catch (_) {
      if (context.mounted) showAppToast(context, '지도 앱을 열지 못했어요');
    }
  }
}
