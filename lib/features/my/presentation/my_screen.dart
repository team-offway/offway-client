import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../application/app_version_provider.dart';
import '../../../core/config/app_config.dart';
import '../../../core/network/image_cache.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/tokens/tokens.dart';
import '../../../core/widgets/app_confirm_dialog.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/place_thumbnail.dart' show PlaceThumbnail;
import '../../auth/data/auth_repository.dart';
import '../../../core/utils/nickname.dart';
import '../../notification/application/app_icon_badge.dart';
import '../../notification/application/push_registration.dart';
import '../../trip_activity/application/trip_activity_controller.dart';
import '../../auth/application/current_user_provider.dart';
import 'widget_guide_sheet.dart';
import '../../home/application/home_providers.dart';
import '../../course/application/course_providers.dart';

/// 마이 — 프로필과 계정 관리 메뉴
class MyScreen extends ConsumerWidget {
  const MyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider);

    return Scaffold(
      backgroundColor: Colors.white,
      extendBody: true,
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 120),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              // 시안 Bar는 높이 44 — 위아래 10을 뺀 24가 제목 몫이다.
              // 24pt 글자를 줄높이 1.334로 그리면 32가 되어 8이 더 밀린다
              child: SizedBox(
                height: 24,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '마이',
                    style: AppTypography.title3Bold.copyWith(
                      color: AppColors.labelStrong,
                      height: 1,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 32),
            _buildProfile(user),
            // 시안: 인사말 끝에서 메뉴 첫 행까지 82.
            // 행 간격 26은 _MenuRow가 아래쪽에만 달고 있어 여기서 겹치지 않는다
            // 시안 실측: 인사말 끝에서 카드까지 32
            const SizedBox(height: 32),
            // 총 연차일수를 고치러 가는 자리 — 아래 목록과 달리 카드로 둔다.
            // 이 앱에서 가장 자주 고치는 값이라 시안이 위계를 올려 뒀다
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: _LeaveCard(
                onTap: () => context.push(AppRoutes.totalLeave),
              ),
            ),
            // 시안 실측: 카드~첫 메뉴 32
            const SizedBox(height: 32),
            // 위젯은 사용자가 직접 붙여야 한다 — 어디서 넣는지 알려주는 자리
            _MenuRow(
              label: '여행 일정 위젯 설정',
              onTap: () => showWidgetGuideSheet(context),
            ),
            // 로그인 화면의 동의 문구와 같은 순서로 둔다
            _MenuRow(
              label: '이용약관',
              onTap: () => _openDocument(context, AppConfig.termsOfServiceUrl),
            ),
            _MenuRow(
              label: '개인정보처리방침',
              onTap: () => _openDocument(context, AppConfig.privacyPolicyUrl),
            ),
            _MenuRow(label: '로그아웃', onTap: () => _confirmSignOut(context, ref)),
            _MenuRow(
              label: '회원탈퇴',
              onTap: () => context.push(AppRoutes.withdraw),
            ),
            // 앱 버전 — 테스터가 어느 빌드인지 바로 말할 수 있게 맨 아래에 작게.
            // 메뉴가 아니라 정보라 쉐브론 없이, 못 읽으면 줄을 지운다
            _AppVersionLine(),
          ],
        ),
      ),
    );
  }

  /// 프로필 사진이 없거나 못 불러왔을 때 쓰는 아이콘.
  /// 에셋이 Light Blue/80을 이미 품고 있어 색을 덧입히지 않는다
  static Widget get _defaultAvatar =>
      SvgPicture.asset('assets/icons/ic_person.svg', width: 49, height: 49);

  /// 하늘색 원 안의 프로필 사진(없으면 아이콘)과 인사말 —
  /// 시안은 가운데 정렬 한 덩어리다. 이메일과 프로필 수정은 시안에서 빠졌다.
  Widget _buildProfile(AsyncValue<Map<String, dynamic>> user) {
    final nickname = user.value?['nickname'] as String?;
    final photoUrl = user.value?['profileImageUrl'] as String?;
    return Column(
      children: [
        Container(
          // 시안 75.838 — 아이콘은 그 안에서 49.192
          width: 76,
          height: 76,
          decoration: const BoxDecoration(
            color: AppPalette.lightBlue95,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          clipBehavior: Clip.antiAlias,
          // 소셜 프로필 사진이 있으면 그걸, 없으면 기본 아이콘을 쓴다.
          // 사진 주소가 죽어 있을 수도 있어 실패하면 아이콘으로 되돌린다
          child: photoUrl == null || photoUrl.isEmpty
              ? _defaultAvatar
              : Builder(
                  builder: (context) => CachedNetworkImage(
                    imageUrl: photoUrl,
                    cacheManager: appImageCacheManager,
                    width: 76,
                    height: 76,
                    fit: BoxFit.cover,
                    // 소셜 프로필 원본은 크다 — 76pt 원에 맞춰 디코드
                    memCacheWidth: PlaceThumbnail.decodeWidthFor(context, 76),
                    // 페이드 없이 즉시 — PlaceThumbnail과 같은 이유
                    fadeInDuration: Duration.zero,
                    fadeOutDuration: Duration.zero,
                    placeholderFadeInDuration: Duration.zero,
                    errorWidget: (_, _, _) => _defaultAvatar,
                    placeholder: (_, _) => _defaultAvatar,
                  ),
                ),
        ),
        const SizedBox(height: 16),
        Text(
          nickname == null ? '반가워요!' : '${displayName(nickname)}님, 반가워요!',
          textAlign: TextAlign.center,
          style: AppTypography.heading2Bold.copyWith(
            color: AppColors.labelNeutral,
          ),
        ),
      ],
    );
  }

  /// 약관·방침 문서를 앱 안에서 띄운다.
  ///
  /// iOS는 SFSafariViewController로 열려 상단에 주소가 그대로 보이고,
  /// 닫으면 이 화면으로 돌아온다 — 읽으려고 앱을 떠날 이유가 없다.
  Future<void> _openDocument(BuildContext context, String url) async {
    final uri = Uri.parse(url);
    // launchUrl은 실패해도 예외 대신 false를 줄 수 있어 반환값까지 본다
    final opened = await launchUrl(uri, mode: LaunchMode.inAppBrowserView);
    if (!opened && context.mounted) {
      // 문서를 못 연 것은 되돌릴 수 있는 일이라 주의(삼각형)로 알린다 —
      // 시안도 Triangle Exclamation이다
      showAppToast(context, '페이지를 열지 못했어요.', kind: AppToastKind.cautionary);
    }
  }

  Future<void> _confirmSignOut(BuildContext context, WidgetRef ref) async {
    final confirmed = await showAppConfirmDialog(
      context,
      title: '로그아웃',
      message: '정말 로그아웃 할까요?',
    );
    if (confirmed != true || !context.mounted) return;
    // 잠금화면을 내리지 못했으면 알린다 — 로그아웃은 그대로 진행한다.
    // 여기서 막으면 사용자가 나갈 길을 잃는다
    var lockScreenCleared = true;
    // 토큰이 남은 채 로그인 화면으로 보내면 로그아웃된 줄 알고 넘어가므로,
    // Keychain 삭제가 실패하면 세션을 유지한 채 실패를 알린다
    try {
      // 이 기기로 더는 알림이 가지 않게 한다 — 로그아웃했는데 푸시가
      // 계속 오면 계정이 남아 있는 것처럼 보인다
      await ref.read(pushRegistrationProvider).stop();
      // 잠금화면에 떠 있던 여행도 내린다 — Live Activity 는 앱을 꺼도 남아,
      // 로그아웃한 뒤에도 앞사람의 여행지·날짜가 잠금화면에 보인다
      // 옵저버도 함께 뗀다 — 내리기만 하면 앱을 다시 앞으로 낼 때
      // 앞사람의 코스로 되살아난다
      lockScreenCleared = await ref.read(tripActivityControllerProvider).stop();
      await ref.read(authRepositoryProvider).logout();
      // 남의 숫자가 아이콘에 남지 않게 — 다음 사람이 로그인하면 자기 값으로 다시 선다
      await clearAppIconBadge();
    } catch (_) {
      // 로그아웃이 안 됐으니 아직 이 사람이다 — 방금 비운 잠금화면·위젯을
      // 되살린다. 안 그러면 앱을 다시 켤 때까지 위젯이 "로그인하세요" 다
      ref.read(tripActivityControllerProvider).start();
      if (!context.mounted) return;
      showAppToast(context, '로그아웃에 실패했어요. 잠시 후 다시 시도해 주세요');
      return;
    }
    // 다음 사람이 옛 이름으로 인사받지 않게 비운다 — autoDispose가 아니라
    // 두면 그대로 남는다
    ref
      ..invalidate(currentUserProvider)
      ..invalidate(homeSnapshotProvider)
      // 내 코스 목록은 세션 동안 들고 있다 — 계정이 바뀌면 비운다
      ..invalidate(savedCoursesProvider, asReload: true);

    if (!context.mounted) return;
    context.go(AppRoutes.login);
    if (!lockScreenCleared) {
      showAppToast(context, '잠금화면의 여행 정보를 지우지 못했어요');
    }
  }
}

/// 마이 > 내 연차 관리 — 홈의 연차 카드와 같은 결(패딩 16·아이콘 박스 36).
///
/// 아래 메뉴 목록과 달리 카드로 두는 것은 시안의 위계다. 약관·탈퇴는 한 번
/// 보고 마는 것이지만, 연차는 해마다 갱신되고 잘못 넣으면 고쳐야 한다
class _LeaveCard extends StatelessWidget {
  const _LeaveCard({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.backgroundNormalAlternative,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: AppColors.backgroundNormal,
                borderRadius: BorderRadius.circular(14),
              ),
              alignment: Alignment.center,
              child: SvgPicture.asset(
                'assets/icons/ic_timer.svg',
                width: 26,
                height: 26,
              ),
            ),
            const SizedBox(width: 10),
            Text(
              '내 연차 관리',
              style: AppTypography.body1NormalBold.copyWith(
                color: AppColors.labelNeutral,
              ),
            ),
            const Spacer(),
            SvgPicture.asset(
              'assets/icons/ic_chevron_right_16.svg',
              width: 16,
              height: 16,
              colorFilter: const ColorFilter.mode(
                AppColors.labelAlternative,
                BlendMode.srcIn,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        // 시안: 좌우 20 · 행 높이 26 · 행 사이 26.
        // 간격을 아래에만 두어 첫 행이 프로필과의 82를 밀어내지 않게 한다
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 26),
        // Pretendard 글리프가 줄높이 26보다 조금 커서 그냥 두면 행마다
        // 1pt 남짓 새고, 네 행을 지나며 시안과 눈에 띄게 벌어진다
        child: SizedBox(
          height: 26,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: AppTypography.headline2Medium.copyWith(
                    color: AppColors.labelNeutral,
                  ),
                ),
              ),
              // 에셋이 Label/Alternative를 품고 있어 색을 덧입히지 않는다
              SvgPicture.asset(
                'assets/icons/ic_chevron_right_16.svg',
                width: 16,
                height: 16,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// `v1.0.4 (32)` — 메뉴 아래 작은 회색 한 줄.
class _AppVersionLine extends ConsumerWidget {
  const _AppVersionLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final version = ref.watch(appVersionProvider).value ?? '';
    if (version.isEmpty) return const SizedBox.shrink();
    return Padding(
      // 메뉴 행과 같은 좌우 20. 마지막 행이 아래 26을 이미 달고 있다
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Text(
        'v$version',
        // Assistive(28%)는 너무 연해 안 읽힌다 — 한 단계 진한 Alternative
        style: AppTypography.caption1Regular.copyWith(
          color: AppColors.labelAlternative,
        ),
      ),
    );
  }
}
