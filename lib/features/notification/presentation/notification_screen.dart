import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/tokens/tokens.dart';
import '../../../core/widgets/app_circular_loading.dart';
import '../../../core/widgets/app_error_view.dart';
import '../../../core/widgets/app_toast.dart';
import '../../../core/widgets/async_retry.dart';
import '../application/notification_provider.dart';
import '../data/notification_repository.dart';
import '../domain/app_notification.dart';
import '../../../core/utils/bottom_inset.dart';
import '../../../core/utils/log.dart';
import '../application/notification_permission_provider.dart';
import '../../../core/widgets/app_title_bar.dart';

/// 알림 목록 — 홈 상단 종 아이콘에서 들어온다.
class NotificationScreen extends ConsumerStatefulWidget {
  const NotificationScreen({super.key});

  @override
  ConsumerState<NotificationScreen> createState() => _NotificationScreenState();
}

class _NotificationScreenState extends ConsumerState<NotificationScreen>
    with WidgetsBindingObserver {
  /// 모두 읽음을 보내는 중 — 연달아 눌러 같은 요청이 여러 번 나가지 않게
  bool _markingAll = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 설정에서 권한을 켜고 돌아왔을 수 있다 — 안내가 남아 있으면
    // 켰는데도 못 받는 줄 안다
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(notificationEnabledProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 아직 못 읽었으면 목록을 그린다 — 권한이 있는데 안내가 깜빡이면
    // 사용자를 설정으로 헛걸음시킨다
    final enabled = ref.watch(notificationEnabledProvider).value ?? true;
    final feed = ref.watch(notificationFeedProvider);
    // 다시 시도가 또 실패하면 알린다
    ref.listen(notificationFeedProvider, retryFailureToast(context));

    // 목록을 읽을 때마다 배지를 맞춘다 — 읽고 나왔는데 배지가 남아 있으면
    // 눌러도 새 알림이 없어 사용자를 속인다
    ref.listen(notificationFeedProvider, (_, next) {
      final count = next.value?.unreadCount;
      if (count != null) {
        ref.read(hasUnreadNotificationsProvider.notifier).setUnreadCount(count);
      }
    });

    return Scaffold(
      backgroundColor: AppColors.backgroundNormal,
      // 내용이 홈 인디케이터 아래로 흐르게 두고, 끝 여백에만 그만큼 더한다(#300)
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            _buildTopBar(context),
            Expanded(
              child: !enabled
                  ? const _PermissionOff()
                  : switch (feed) {
                      AsyncData(:final value)
                          when value.notifications.isEmpty =>
                        const _EmptyNotifications(),
                      AsyncData(:final value) => _buildList(
                        value.notifications,
                      ),
                      // 오류에서 다시 읽는 중은 AsyncError(isLoading: true)다 —
                      // 로딩 분기로 흘려보내야 '다시 시도'가 눌린 게 보인다
                      AsyncError() when !feed.isLoading => AppErrorView(
                        onRetry: () => ref.invalidate(notificationFeedProvider),
                      ),
                      _ => const Center(child: AppCircularLoading()),
                    },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList(List<AppNotification> items) {
    return CustomScrollView(
      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 24)),
        SliverList.builder(
          itemCount: items.length,
          itemBuilder: (context, i) => _NotificationCell(item: items[i]),
        ),
        // 보관 기간 안내는 목록이 짧아도 화면 아래쪽에 놓인다
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(10, 40, 10, 40 + context.bottomInset),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Text(
                '오래된 알림은 30일 후 자동 삭제돼요',
                style: AppTypography.label1NormalMedium.copyWith(
                  color: AppColors.labelAssistive,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTopBar(BuildContext context) {
    // 안 읽은 알림이 있을 때만 누를 수 있다. 목록이 비었거나 권한이 꺼져
    // 목록 대신 안내가 떠 있으면 버튼 자체를 두지 않는다
    final feedAsync = ref.watch(notificationFeedProvider);
    final feed = feedAsync.value;
    final enabled = ref.watch(notificationEnabledProvider).value ?? true;
    // 목록 대신 오류 화면이 떠 있으면 두지 않는다 — Riverpod 은 실패해도
    // 이전 값을 들고 있어, 두면 옛 안읽음 수로 버튼이 다시 켜진다
    final showMarkAll =
        enabled &&
        !feedAsync.hasError &&
        feed != null &&
        feed.notifications.isNotEmpty;
    final canMarkAll = showMarkAll && feed.unreadCount > 0 && !_markingAll;

    return AppTitleBar(
      title: '알림',
      onBack: () =>
          context.canPop() ? context.pop() : context.go(AppRoutes.home),
      trailing: [
        if (showMarkAll)
          Positioned(
            right: 8,
            top: 0,
            bottom: 0,
            child: Semantics(
              button: true,
              enabled: canMarkAll,
              child: GestureDetector(
                onTap: canMarkAll ? _markAllRead : null,
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  // 글자만 누르기엔 작다 — 좌우로 넉넉히 받는다
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Center(
                    child: Text(
                      '모두 읽음',
                      style: AppTypography.label1NormalMedium.copyWith(
                        color: canMarkAll
                            ? AppColors.labelNeutral
                            : AppColors.labelDisable,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// 안 읽은 알림을 한 번에 읽음으로 바꾼다 (`POST /notifications/read-all`).
  ///
  /// 목록을 다시 읽어 하늘색 바탕을 걷고, 홈 종 아이콘의 점도 함께 끈다
  Future<void> _markAllRead() async {
    setState(() => _markingAll = true);
    // 응답 전에 화면을 닫아도 홈 종 아이콘의 점은 꺼야 한다 — 닫힌 뒤에는
    // `ref`를 쓸 수 없으니 기다리기 전에 쥐어 둔다
    final repository = ref.read(notificationRepositoryProvider);
    final badge = ref.read(hasUnreadNotificationsProvider.notifier);
    try {
      final unread = await repository.markAllRead();
      badge.setUnreadCount(unread);
      if (!mounted) return;
      // 목록을 다시 읽을 때까지 버튼을 눌린 채로 둔다 — 먼저 풀면 옛 목록의
      // 안읽음 수로 버튼이 잠깐 다시 켜진다
      ref.invalidate(notificationFeedProvider);
      try {
        await ref.read(notificationFeedProvider.future);
      } catch (_) {
        // 읽음 처리는 이미 됐다 — 목록 조회 실패는 목록 화면이 알린다
      }
      if (mounted) {
        showAppToast(context, '모든 알림을 읽음 처리했어요.', kind: AppToastKind.success);
      }
    } on ApiException {
      if (mounted) {
        showAppToast(context, '읽음 처리하지 못했어요. 잠시 후 다시 시도해 주세요');
      }
    } finally {
      if (mounted) setState(() => _markingAll = false);
    }
  }
}

/// 알림 한 줄 — 안 읽은 건 옅은 하늘색으로 깔린다.
///
/// 누르면 읽음으로 바꾸고 종류에 맞는 화면으로 보낸다.
class _NotificationCell extends ConsumerWidget {
  const _NotificationCell({required this.item});

  final AppNotification item;

  /// 알림을 눌렀을 때 — 읽음 처리하고 갈 곳으로 보낸다.
  ///
  /// **읽음 처리를 기다리지 않고 이동한다.** 서버가 느리다고 화면이 멈춰
  /// 있으면 누른 보람이 없고, 실패해도 다음 조회에서 다시 안 읽음으로
  /// 보일 뿐이라 잃는 게 없다.
  Future<void> _onTap(BuildContext context, WidgetRef ref) async {
    // 목록에서 누르든 푸시 배너에서 누르든 같은 곳으로 간다 (도메인이 정한다)
    final destination = item.destination;
    if (destination != null) context.push(destination);

    if (item.read) return;
    try {
      final unread = await ref
          .read(notificationRepositoryProvider)
          .markRead(item.id);
      ref.read(hasUnreadNotificationsProvider.notifier).setUnreadCount(unread);
      ref.invalidate(notificationFeedProvider);
    } on ApiException {
      // 읽음 표시가 안 남는 것뿐이다 — 알릴 만한 실패가 아니다.
      // 비로그인은 여기서 403(COMMON-403)이 온다 — 서버가 쓰기에 JWT를
      // 요구한다. 이동은 이미 했으므로 화면 흐름은 끊기지 않는다
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return GestureDetector(
      onTap: () => _onTap(context, ref),
      behavior: HitTestBehavior.opaque,
      child: Container(
        color: item.read ? AppColors.backgroundNormal : AppPalette.lightBlue95,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              // 아이콘이 첫 줄(라벨) 높이에 맞게 앉도록 살짝 내린다
              padding: const EdgeInsets.only(top: 2),
              child: SvgPicture.asset(
                'assets/icons/ic_bell_fill.svg',
                width: 16,
                height: 16,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: AppTypography.label1NormalMedium.copyWith(
                      color: AppColors.labelAlternative,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    item.body,
                    style: AppTypography.body1NormalMedium.copyWith(
                      color: AppColors.labelNeutral,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              item.timeLabel(),
              style: AppTypography.label1NormalMedium.copyWith(
                color: AppColors.labelAssistive,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 빈 상태 묶음의 **중심**을 상단바 아래 영역의 위에서 34% 지점에 둔다.
///
/// 시안은 가운데보다 위에 놓고, '알림 없음'·'알림 꺼짐' 두 상태의 중심선을
/// 같은 높이로 맞췄다(상단바 아래 775 중 262). 가운데 정렬(`Center`)이면
/// 16 Pro Max 에서 시안보다 130px 가까이 내려앉는다
class _EmptyStateSlot extends StatelessWidget {
  const _EmptyStateSlot({required this.child});

  final Widget child;

  static const _centerFraction = 262 / 775.5;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: box.maxHeight * _centerFraction,
            child: FractionalTranslation(
              translation: const Offset(0, -0.5),
              child: Center(child: child),
            ),
          ),
        ],
      ),
    );
  }
}

/// 받은 알림이 하나도 없을 때 — 말풍선 위에 벨을 얹는다
class _EmptyNotifications extends StatelessWidget {
  const _EmptyNotifications();

  @override
  Widget build(BuildContext context) {
    return _EmptyStateSlot(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 말풍선이 벨 위에 3px 겹쳐 얹힌다
          SvgPicture.asset(
            'assets/icons/ic_empty_course_bubble.svg',
            width: 29,
            height: 29,
          ),
          Transform.translate(
            offset: const Offset(0, -3),
            child: SvgPicture.asset(
              'assets/icons/ic_empty_bell.svg',
              width: 48,
              height: 48,
            ),
          ),
          const SizedBox(height: 14),
          Text(
            '알림이 없어요',
            style: AppTypography.heading2Bold.copyWith(
              color: AppColors.labelStrong,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '새로운 소식이 오면 알려드릴게요',
            style: AppTypography.body1NormalMedium.copyWith(
              color: AppColors.labelAlternative,
            ),
          ),
        ],
      ),
    );
  }
}

/// 기기 알림 권한이 꺼져 있을 때 — 설정으로 보낸다
class _PermissionOff extends StatelessWidget {
  const _PermissionOff();

  /// 이 앱의 설정 화면을 연다.
  ///
  /// **앱 안에서 다시 물을 수 없다.** iOS는 한 번 거부한 사용자에게 권한
  /// 팝업을 두 번 띄우지 않는다 — 켜려면 설정으로 가는 수밖에 없다.
  ///
  /// `app-settings:`는 iOS가 앱별 설정 화면에 붙여 둔 주소다.
  Future<void> _openSettings(BuildContext context) async {
    // false를 돌려주기도, PlatformException을 던지기도 한다 —
    // 둘 다 '못 열었다'이고 사용자에게는 같은 안내가 필요하다
    var opened = false;
    try {
      opened = await launchUrl(Uri.parse('app-settings:'));
    } on Object catch (e) {
      logDebug('설정 화면을 열지 못했다: $e');
    }
    if (opened || !context.mounted) return;
    // 열지 못하면 손으로 찾아가야 한다 — 어디로 갈지 알려준다
    showAppToast(context, '설정 > Offway > 알림에서 켤 수 있어요');
  }

  @override
  Widget build(BuildContext context) {
    return _EmptyStateSlot(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SvgPicture.asset(
            'assets/icons/ic_empty_bell.svg',
            width: 48,
            height: 48,
          ),
          const SizedBox(height: 14),
          Text(
            '알림이 꺼져있어요',
            style: AppTypography.heading2Bold.copyWith(
              color: AppColors.labelStrong,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '알림을 받기 위해 권한 허용이 필요해요',
            style: AppTypography.body1NormalMedium.copyWith(
              color: AppColors.labelAlternative,
            ),
          ),
          const SizedBox(height: 28),
          GestureDetector(
            onTap: () => _openSettings(context),
            behavior: HitTestBehavior.opaque,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: AppPalette.coolNeutral20,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '알림 켜기',
                style: AppTypography.body2NormalMedium.copyWith(
                  color: AppColors.inverseLabel,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
