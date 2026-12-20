import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import 'notifications.dart';

/// Persistent in-app inbox for platform announcements.
/// Reading changes only the per-user receipt; the announcement is never removed.
class BarberlyAnnouncementAction extends StatefulWidget {
  const BarberlyAnnouncementAction({
    super.key,
    required this.uid,
    required this.audience,
  });

  final String uid;
  final String audience;

  @override
  State<BarberlyAnnouncementAction> createState() =>
      _BarberlyAnnouncementActionState();
}

class _BarberlyAnnouncementActionState
    extends State<BarberlyAnnouncementAction> {
  Query<Map<String, dynamic>> get _announcements => FirebaseFirestore.instance
      .collection('platformAnnouncements')
      .where('audience', whereIn: [widget.audience, 'all']);

  CollectionReference<Map<String, dynamic>> get _reads => FirebaseFirestore
      .instance
      .collection('announcementInbox')
      .doc(widget.uid)
      .collection('items');

  int? _notificationHandlerId;

  @override
  void initState() {
    super.initState();
    _registerNotificationHandler();
  }

  @override
  void didUpdateWidget(covariant BarberlyAnnouncementAction oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid ||
        oldWidget.audience != widget.audience) {
      _unregisterNotificationHandler();
      _registerNotificationHandler();
    }
  }

  void _registerNotificationHandler() {
    _notificationHandlerId =
        BarberlyNotificationService.instance.registerAnnouncementOpenedHandler(
      _openFromNotification,
    );
  }

  void _unregisterNotificationHandler() {
    final id = _notificationHandlerId;
    if (id != null) {
      BarberlyNotificationService.instance
          .unregisterAnnouncementOpenedHandler(id);
      _notificationHandlerId = null;
    }
  }

  Future<void> _openFromNotification(
    String announcementId,
    String audience,
  ) async {
    if (!mounted || audience != widget.audience) return;
    final announcement = await FirebaseFirestore.instance
        .collection('platformAnnouncements')
        .doc(announcementId)
        .get();
    final data = announcement.data();
    if (!mounted || !announcement.exists || data?['active'] != true) return;

    try {
      await _reads.doc(announcementId).set({
        'announcementId': announcementId,
        'readAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // The detail remains readable even when the read receipt cannot sync.
    }
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BarberlyAnnouncementDetailPage(data: data!),
      ),
    );
  }

  @override
  void dispose() {
    _unregisterNotificationHandler();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _announcements.snapshots(),
      builder: (context, announcementsSnapshot) {
        return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
          stream: _reads.snapshots(),
          builder: (context, readsSnapshot) {
            final readIds = readsSnapshot.data?.docs
                    .map((doc) => doc.id)
                    .toSet() ??
                <String>{};
            final unreadCount = (announcementsSnapshot.data?.docs ?? [])
                .where((doc) => doc.data()['active'] == true)
                .where((doc) => !readIds.contains(doc.id))
                .length;

            return IconButton(
              tooltip: unreadCount == 0
                  ? 'إعلانات BARBERLY'
                  : '$unreadCount إعلانات غير مقروءة',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BarberlyAnnouncementCenterPage(
                    uid: widget.uid,
                    audience: widget.audience,
                  ),
                ),
              ),
              icon: Badge(
                isLabelVisible: unreadCount > 0,
                label: Text(unreadCount > 99 ? '99+' : '$unreadCount'),
                child: const Icon(Icons.notifications_active_outlined),
              ),
            );
          },
        );
      },
    );
  }
}

class BarberlyAnnouncementCenterPage extends StatelessWidget {
  const BarberlyAnnouncementCenterPage({
    super.key,
    required this.uid,
    required this.audience,
  });

  final String uid;
  final String audience;

  Query<Map<String, dynamic>> get _announcements => FirebaseFirestore.instance
      .collection('platformAnnouncements')
      .where('audience', whereIn: [audience, 'all']);

  CollectionReference<Map<String, dynamic>> get _reads => FirebaseFirestore
      .instance
      .collection('announcementInbox')
      .doc(uid)
      .collection('items');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('إعلانات BARBERLY')),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: _announcements.snapshots(),
        builder: (context, announcementsSnapshot) {
          if (announcementsSnapshot.hasError) {
            return const _AnnouncementMessage(
              icon: Icons.cloud_off_outlined,
              title: 'تعذر تحميل الإعلانات',
              message: 'تحقق من اتصال الإنترنت ثم أعد فتح هذه الصفحة.',
            );
          }
          if (!announcementsSnapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }

          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: _reads.snapshots(),
            builder: (context, readsSnapshot) {
              if (readsSnapshot.hasError) {
                return const _AnnouncementMessage(
                  icon: Icons.sync_problem_rounded,
                  title: 'تعذر تحميل حالة القراءة',
                  message: 'يمكنك قراءة الإعلان، لكن لم نتمكن من مزامنة حالته.',
                );
              }
              if (!readsSnapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }

              final readIds =
                  readsSnapshot.data!.docs.map((doc) => doc.id).toSet();
              final announcements = announcementsSnapshot.data!.docs
                  .where((doc) => doc.data()['active'] == true)
                  .toList()
                ..sort((a, b) =>
                    _createdAt(b.data()).compareTo(_createdAt(a.data())));

              if (announcements.isEmpty) {
                return const _AnnouncementMessage(
                  icon: Icons.mark_email_read_outlined,
                  title: 'لا توجد إعلانات حالياً',
                  message:
                      'ستظهر هنا إعلانات المنصة الجديدة ويمكنك الرجوع إليها لاحقاً.',
                );
              }

              final unreadCount = announcements
                  .where((doc) => !readIds.contains(doc.id))
                  .length;

              return ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          const Icon(Icons.campaign_rounded, size: 30),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'صندوق إعلاناتك',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w900,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  unreadCount == 0
                                      ? 'كل الإعلانات مقروءة. يمكنك فتحها مرة أخرى في أي وقت.'
                                      : 'لديك $unreadCount إعلان غير مقروء.',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  for (final announcement in announcements)
                    _AnnouncementTile(
                      data: announcement.data(),
                      isRead: readIds.contains(announcement.id),
                      onTap: () => _openAnnouncement(
                        context,
                        announcement.id,
                        announcement.data(),
                        readIds.contains(announcement.id),
                      ),
                    ),
                  const SizedBox(height: 12),
                  const Text(
                    'الإعلان لا يُحذف عند فتحه. ستجده هنا دائماً ما دام منشوراً من إدارة المنصة.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: Colors.blueGrey),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _openAnnouncement(
    BuildContext context,
    String announcementId,
    Map<String, dynamic> data,
    bool isRead,
  ) async {
    if (!isRead) {
      try {
        await _reads.doc(announcementId).set({
          'announcementId': announcementId,
          'readAt': FieldValue.serverTimestamp(),
        });
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('تعذر حفظ حالة القراءة. سيبقى الإعلان متاحاً.'),
            ),
          );
        }
      }
    }

    if (!context.mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => BarberlyAnnouncementDetailPage(data: data),
      ),
    );
  }
}

class _AnnouncementTile extends StatelessWidget {
  const _AnnouncementTile({
    required this.data,
    required this.isRead,
    required this.onTap,
  });

  final Map<String, dynamic> data;
  final bool isRead;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final title = (data['title'] as String? ?? 'إعلان من BARBERLY').trim();
    final body = (data['body'] as String? ?? '').trim();
    final date = _formatAnnouncementDate(_createdAt(data));

    return Card(
      margin: const EdgeInsets.only(bottom: 9),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        leading: CircleAvatar(
          backgroundColor: isRead
              ? Theme.of(context).colorScheme.surfaceContainerHighest
              : Theme.of(context).colorScheme.primaryContainer,
          child: Icon(
            isRead ? Icons.mark_email_read_outlined : Icons.mark_email_unread,
            color: isRead
                ? Theme.of(context).colorScheme.onSurfaceVariant
                : Theme.of(context).colorScheme.onPrimaryContainer,
          ),
        ),
        title: Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontWeight: isRead ? FontWeight.w700 : FontWeight.w900,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(body, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 5),
              Text(
                '$date · ${isRead ? 'مقروء' : 'جديد'}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: isRead
                      ? Theme.of(context).colorScheme.onSurfaceVariant
                      : Theme.of(context).colorScheme.primary,
                ),
              ),
            ],
          ),
        ),
        trailing: const Icon(Icons.chevron_left_rounded),
      ),
    );
  }
}

class BarberlyAnnouncementDetailPage extends StatelessWidget {
  const BarberlyAnnouncementDetailPage({
    super.key,
    required this.data,
  });

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final title = (data['title'] as String? ?? 'إعلان من BARBERLY').trim();
    final body = (data['body'] as String? ?? '').trim();

    return Scaffold(
      appBar: AppBar(title: const Text('تفاصيل الإعلان')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Icon(Icons.campaign_rounded, size: 52),
          const SizedBox(height: 18),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
          ),
          const SizedBox(height: 10),
          Text(
            _formatAnnouncementDate(_createdAt(data)),
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 22),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: SelectableText(
                body,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      height: 1.9,
                    ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'تم فتح هذا الإعلان. يمكنك العودة إلى صندوق الإعلانات وقراءته مجدداً في أي وقت.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.blueGrey, height: 1.6),
          ),
          const SizedBox(height: 22),
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_forward_rounded),
            label: const Text('العودة إلى الإعلانات'),
          ),
        ],
      ),
    );
  }
}

class _AnnouncementMessage extends StatelessWidget {
  const _AnnouncementMessage({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17),
              ),
              const SizedBox(height: 8),
              Text(message, textAlign: TextAlign.center),
            ],
          ),
        ),
      );
}

DateTime _createdAt(Map<String, dynamic> data) {
  final value = data['createdAt'];
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  return DateTime.fromMillisecondsSinceEpoch(0);
}

String _formatAnnouncementDate(DateTime date) {
  if (date.millisecondsSinceEpoch == 0) return 'تاريخ النشر غير متاح';
  final local = date.toLocal();
  final day = local.day.toString().padLeft(2, '0');
  final month = local.month.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$day/$month/${local.year}  $hour:$minute';
}
