import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:safeher/services/guardian_service.dart';
import 'package:safeher/theme.dart';
import 'package:flutter/foundation.dart';

/// Page for girl users to see and respond to guardian requests
class GirlRequestsPage extends StatelessWidget {
  const GirlRequestsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Guardian Requests'),
        backgroundColor: cs.primary,
        foregroundColor: cs.onPrimary,
      ),
      body: Stack(children: [
        Container(decoration: BoxDecoration(gradient: context.heroGradient)),
        if (uid == null)
          const Center(child: Text('Not signed in'))
        else
          SafeArea(
            child: Padding(
              padding: AppSpacing.paddingLg,
              child: StreamBuilder<List<GuardianRequest>>(
                stream: GuardianService.instance.requestsForGirlStream(girlUid: uid, onlyPending: false),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return Center(child: CircularProgressIndicator(color: cs.primary));
                  }
                  final requests = snapshot.data ?? const <GuardianRequest>[];
                  if (requests.isEmpty) {
                    return _EmptyState();
                  }
                  return ListView.separated(
                    itemCount: requests.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, i) => _RequestCard(girlUid: uid, request: requests[i]),
                  );
                },
              ),
            ),
          ),
      ]),
    );
  }
}

class _EmptyState extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.inbox_outlined, size: 56, color: cs.onSurface.withValues(alpha: 0.5)),
        const SizedBox(height: 8),
        Text('No requests yet', style: theme.textTheme.titleMedium?.semiBold),
        const SizedBox(height: 4),
        Text('Guardians can request to link with you. Approve them here.', style: theme.textTheme.bodyMedium?.withColor(cs.onSurface.withValues(alpha: 0.7))),
      ]),
    );
  }
}

class _RequestCard extends StatelessWidget {
  final GuardianRequest request;
  final String girlUid;
  const _RequestCard({required this.request, required this.girlUid});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final status = request.status;
    final isPending = status == 'pending';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outline.withValues(alpha: 0.1)),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
          child: Icon(Icons.shield, color: cs.primary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(request.guardianName ?? 'Guardian', style: theme.textTheme.titleMedium?.medium),
            const SizedBox(height: 2),
            Row(children: [
              Icon(Icons.email_outlined, size: 16, color: cs.onSurface.withValues(alpha: 0.6)),
              const SizedBox(width: 6),
              Expanded(child: Text(request.guardianEmail ?? '-', style: theme.textTheme.bodySmall, softWrap: true, overflow: TextOverflow.ellipsis)),
            ]),
            const SizedBox(height: 2),
            Row(children: [
              Icon(Icons.phone_outlined, size: 16, color: cs.onSurface.withValues(alpha: 0.6)),
              const SizedBox(width: 6),
              Text(request.guardianPhone ?? '-', style: theme.textTheme.bodySmall),
            ]),
          ]),
        ),
        const SizedBox(width: 8),
        if (isPending)
          Row(children: [
            IconButton(
              tooltip: 'Reject',
              onPressed: () async {
                try {
                  await GuardianService.instance.rejectRequest(girlUid: girlUid, requestId: request.id);
                } catch (e) {
                  debugPrint('Reject failed: $e');
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Failed to reject')));
                }
              },
              icon: Icon(Icons.close_rounded, color: cs.error),
            ),
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Accept',
              onPressed: () async {
                try {
                  await GuardianService.instance.acceptRequest(girlUid: girlUid, requestId: request.id);
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Guardian added')));
                  }
                } catch (e) {
                  debugPrint('Accept failed: $e');
                  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Failed to accept')));
                }
              },
              icon: Icon(Icons.check_circle_rounded, color: cs.tertiary),
            ),
          ])
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: status == 'accepted' ? cs.tertiary.withValues(alpha: 0.15) : cs.error.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: (status == 'accepted' ? cs.tertiary : cs.error).withValues(alpha: 0.3)),
            ),
            child: Row(children: [
              Icon(status == 'accepted' ? Icons.check_circle : Icons.cancel, size: 18, color: status == 'accepted' ? cs.tertiary : cs.error),
              const SizedBox(width: 6),
              Text(status == 'accepted' ? 'Accepted' : 'Rejected', style: TextStyle(color: status == 'accepted' ? cs.tertiary : cs.error, fontWeight: FontWeight.w600)),
            ]),
          ),
      ]),
    );
  }
}
