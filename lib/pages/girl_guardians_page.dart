import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:safeher/services/guardian_service.dart';
import 'package:go_router/go_router.dart';
import 'package:safeher/theme.dart';

/// Page for girl users to view the list of guardians who have linked them
class GirlGuardiansPage extends StatelessWidget {
  const GirlGuardiansPage({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final uid = FirebaseAuth.instance.currentUser?.uid;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 88,
        backgroundColor: cs.primary,
        centerTitle: false,
        titleSpacing: 20,
        title: Text('My Guardians', style: Theme.of(context).textTheme.headlineMedium?.semiBold.withColor(cs.onPrimary)),
        leading: IconButton(icon: Icon(Icons.arrow_back, color: cs.onPrimary), onPressed: () => context.pop()),
      ),
      body: Stack(
        children: [
          Container(decoration: BoxDecoration(gradient: context.heroGradient)),
          if (uid == null)
            Center(child: Text('Not signed in', style: Theme.of(context).textTheme.bodyMedium))
          else
            SafeArea(
              child: Padding(
                padding: AppSpacing.paddingLg,
                child: StreamBuilder<List<GuardianLinkRecord>>(
                  stream: GuardianService.instance.acceptedGuardiansForGirlStream(girlUid: uid),
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return Center(child: CircularProgressIndicator(color: cs.primary));
                    }
                    if (snapshot.hasError) {
                      return _ErrorView(message: 'Failed to load guardians. Please try again.');
                    }
                    final guardians = snapshot.data ?? const [];
                    if (guardians.isEmpty) {
                      return _EmptyState();
                    }
                    return ListView.separated(
                      itemCount: guardians.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) => _GuardianTile(record: guardians[index]),
                    );
                  },
                ),
              ),
            )
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Center(
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: cs.surface.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: cs.outline.withValues(alpha: 0.12)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.group_outlined, color: cs.primary, size: 40),
            const SizedBox(height: 10),
            Text('No guardians yet', style: theme.textTheme.titleLarge?.semiBold),
            const SizedBox(height: 6),
            Text('Ask your guardian to link you from their app.', style: theme.textTheme.bodyMedium),
          ],
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  const _ErrorView({required this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Center(
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: cs.outline.withValues(alpha: 0.12)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline, color: cs.error),
            const SizedBox(width: 8),
            Flexible(child: Text(message, style: theme.textTheme.bodyMedium)),
          ],
        ),
      ),
    );
  }
}

class _GuardianTile extends StatelessWidget {
  final GuardianLinkRecord record;
  const _GuardianTile({required this.record});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surface.withValues(alpha: 0.93),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outline.withValues(alpha: 0.12)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _AvatarBadge(guardianUid: record.guardianUid),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _GuardianName(guardianUid: record.guardianUid),
                const SizedBox(height: 4),
                if ((record.email ?? '').isNotEmpty)
                  Row(children: [Icon(Icons.mail_outline, size: 16, color: cs.primary), const SizedBox(width: 6), Flexible(child: Text(record.email!, style: theme.textTheme.bodySmall))]),
                if ((record.phone ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(children: [Icon(Icons.call, size: 16, color: cs.primary), const SizedBox(width: 6), Flexible(child: Text(record.phone!, style: theme.textTheme.bodySmall))]),
                  ),
                const SizedBox(height: 8),
                _StatusChip(status: record.status),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GuardianName extends StatelessWidget {
  final String guardianUid;
  const _GuardianName({required this.guardianUid});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: FirebaseFirestore.instance.collection('users').doc(guardianUid).get(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        final name = (data?['name'] as String?)?.trim();
        final emailFallback = (data?['email'] as String?)?.trim();
        final title = (name != null && name.isNotEmpty) ? name : (emailFallback ?? 'Guardian');
        return Text(title, style: theme.textTheme.titleMedium?.semiBold);
      },
    );
  }
}

class _AvatarBadge extends StatelessWidget {
  final String guardianUid;
  const _AvatarBadge({required this.guardianUid});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      future: FirebaseFirestore.instance.collection('users').doc(guardianUid).get(),
      builder: (context, snapshot) {
        final name = (snapshot.data?.data()?['name'] as String?) ?? '';
        final initial = name.isNotEmpty ? name[0].toUpperCase() : 'G';
        return CircleAvatar(radius: 22, backgroundColor: cs.primary, child: Text(initial, style: TextStyle(color: cs.onPrimary, fontWeight: FontWeight.bold)));
      },
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String status;
  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final normalized = status.toLowerCase();
    Color bg;
    Color fg;
    IconData icon;
    switch (normalized) {
      case 'verified':
        bg = cs.tertiary.withValues(alpha: 0.15);
        fg = cs.tertiary;
        icon = Icons.verified_rounded;
        break;
      case 'pending':
        bg = cs.primary.withValues(alpha: 0.12);
        fg = cs.primary;
        icon = Icons.hourglass_bottom_rounded;
        break;
      default:
        bg = cs.outline.withValues(alpha: 0.12);
        fg = cs.onSurface;
        icon = Icons.info_outline;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20), border: Border.all(color: fg.withValues(alpha: 0.3))),
      child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 16, color: fg), const SizedBox(width: 6), Text(status, style: TextStyle(color: fg, fontWeight: FontWeight.w600))]),
    );
  }
}
