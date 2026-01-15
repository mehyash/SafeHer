import 'dart:async';
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:geolocator/geolocator.dart';
import 'package:safeher/services/guardian_service.dart';
import 'package:safeher/theme.dart';
import 'package:safeher/auth/firebase_auth_manager.dart';
import 'package:safeher/services/notification_service.dart';

class GuardianDashboardPage extends StatefulWidget {
  const GuardianDashboardPage({super.key});

  @override
  State<GuardianDashboardPage> createState() => _GuardianDashboardPageState();
}

class _GuardianDashboardPageState extends State<GuardianDashboardPage> {
  int _index = 0;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userSub;
  String? _userName;

  @override
  void initState() {
    super.initState();
    _startUserProfileListener();
    // Save FCM token so this guardian can receive SOS alerts
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      NotificationService.instance.saveToken(user.uid);
    }
  }

  void _startUserProfileListener() {
    try {
      final firebaseUser = FirebaseAuth.instance.currentUser;
      if (firebaseUser == null) return;

      _userSub = FirebaseFirestore.instance
          .collection('users')
          .doc(firebaseUser.uid)
          .snapshots()
          .listen((snap) {
        final data = snap.data();
        final nameFromProfile = (data?['name'] as String?)?.trim();
        final resolved = (nameFromProfile != null && nameFromProfile.isNotEmpty)
            ? nameFromProfile
            : (firebaseUser.displayName?.trim().isNotEmpty == true ? firebaseUser.displayName!.trim() : null);
        if (!mounted) return;
        if (resolved != _userName) setState(() => _userName = resolved);
      }, onError: (e) {
        debugPrint('Guardian: Failed to listen to user profile: $e');
      });
    } catch (e) {
      debugPrint('Guardian: Failed to start user profile listener: $e');
    }
  }

  @override
  void dispose() {
    _userSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final greetingName = (_userName?.isNotEmpty == true) ? _userName! : 'Guardian';

    return Scaffold(
      extendBody: true,
      appBar: AppBar(
        toolbarHeight: 104,
        titleSpacing: 20,
        centerTitle: false,
        backgroundColor: cs.primary,
        title: Text('Hello, $greetingName', style: theme.textTheme.headlineLarge?.semiBold.withColor(cs.onPrimary)),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: CircleAvatar(
              radius: 18,
              backgroundColor: cs.onPrimary,
              child: Icon(Icons.family_restroom, color: cs.primary, size: 20),
            ),
          )
        ],
      ),
      body: Stack(children: [
        Container(decoration: BoxDecoration(gradient: context.heroGradient)),
        SafeArea(
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: _buildTab(context),
          ),
        ),
      ]),
      bottomNavigationBar: Padding(
        padding: const EdgeInsets.only(bottom: 12, left: 12, right: 12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            backgroundColor: cs.surface.withValues(alpha: 0.9),
            indicatorColor: cs.primary.withValues(alpha: 0.12),
            destinations: const [
              NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard_rounded), label: 'Dashboard'),
              NavigationDestination(icon: Icon(Icons.map_outlined), selectedIcon: Icon(Icons.map_rounded), label: 'Location'),
              NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: 'Settings'),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTab(BuildContext context) {
    switch (_index) {
      case 0:
        return const _GuardianOverviewTab();
      case 1:
        return const _GuardianMapTab();
      case 2:
        return const _GuardianSettingsTab();
      default:
        return const SizedBox.shrink();
    }
  }

  Future<void> _openAddGirlSheet(BuildContext context, String guardianUid) async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      showDragHandle: true,
      builder: (_) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: AddGirlSheet(guardianUid: guardianUid),
      ),
    );
  }
}

class _GuardianOverviewTab extends StatelessWidget {
  const _GuardianOverviewTab();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    return Padding(
      padding: AppSpacing.paddingLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cs.surface.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: cs.outline.withValues(alpha: 0.12)),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline, color: cs.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Text('Add your girl by email and phone. We will send her a request to approve.',
                      style: theme.textTheme.bodyMedium),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: uid == null ? null : () => _open(context, uid),
                  icon: Icon(Icons.person_add_alt_1, color: cs.onPrimary),
                   label: Text('Request Access', style: theme.textTheme.titleMedium?.semiBold.withColor(cs.onPrimary)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Expanded(child: uid == null ? const SizedBox.shrink() : _GirlsList(guardianUid: uid)),
        ],
      ),
    );
  }

  void _open(BuildContext context, String uid) =>
      (context.findAncestorStateOfType<_GuardianDashboardPageState>())?._openAddGirlSheet(context, uid);
}

class _GuardianMapTab extends StatefulWidget {
  const _GuardianMapTab();

  @override
  State<_GuardianMapTab> createState() => _GuardianMapTabState();
}

class _GuardianMapTabState extends State<_GuardianMapTab> {
  GoogleMapController? _controller;
  final Map<String, Marker> _markers = {};
  final Map<String, BitmapDescriptor> _customIcons = {};
  StreamSubscription? _girlsSub;
  final Map<String, StreamSubscription> _locationSubs = {};

  @override
  void initState() {
    super.initState();
    _startListening();
  }

  @override
  void dispose() {
    _girlsSub?.cancel();
    for (var sub in _locationSubs.values) sub.cancel();
    super.dispose();
  }

  void _startListening() {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    // Listen to list of girls
    _girlsSub = GuardianService.instance.girlsStream(guardianUid: uid).listen((girls) {
      _updateLocationSubscriptions(girls);
    });
  }

  void _updateLocationSubscriptions(List<GirlRecord> girls) {
    final currentIds = girls.map((g) => g.girlUid).whereType<String>().toSet();
    
    // Remove stale subscriptions
    _locationSubs.removeWhere((uid, sub) {
      if (!currentIds.contains(uid)) {
        sub.cancel();
        setState(() {
          _markers.remove(uid);
        });
        return true;
      }
      return false;
    });

    // Add new subscriptions
    for (final g in girls) {
      if (g.girlUid == null) continue;
      if (!_locationSubs.containsKey(g.girlUid!)) {
        _locationSubs[g.girlUid!] = FirebaseFirestore.instance
            .collection('users')
            .doc(g.girlUid)
            .snapshots()
            .listen((doc) => _onGirlUpdate(g.girlUid!, doc));
      }
    }
  }

  Future<void> _onGirlUpdate(String uid, DocumentSnapshot<Map<String, dynamic>> doc) async {
    if (!doc.exists) return;
    final data = doc.data();
    final loc = data?['location']; // GeoPoint
    final name = (data?['name'] as String?) ?? (data?['displayName'] as String?) ?? 'Girl';
    
    if (loc is GeoPoint) {
      final icon = await _getMarkerIcon(uid, name);
      if (!mounted) return;
      
      setState(() {
        _markers[uid] = Marker(
          markerId: MarkerId(uid),
          position: LatLng(loc.latitude, loc.longitude),
          icon: icon,
          infoWindow: InfoWindow(title: name, snippet: 'Last seen: now'),
        );
      });
    }
  }

  Future<BitmapDescriptor> _getMarkerIcon(String uid, String name) async {
    if (_customIcons.containsKey(uid)) return _customIcons[uid]!;
    
    final initials = name.trim().isEmpty ? '?' : name.trim().substring(0, 1).toUpperCase();
    final icon = await _createCustomMarkerBitmap(initials);
    _customIcons[uid] = icon;
    return icon;
  }

  Future<BitmapDescriptor> _createCustomMarkerBitmap(String text) async {
    final pictureRecorder = ui.PictureRecorder();
    final canvas = Canvas(pictureRecorder);
    final paint = Paint()..color = const Color(0xFFE91E63); // Pink color
    final textPainter = TextPainter(textDirection: TextDirection.ltr);

    // Draw Pin shape
    const double size = 100;
    const double radius = 30;
    
    final path = Path();
    path.moveTo(size / 2, size);
    path.quadraticBezierTo(size / 2, size * 0.7, size / 2 - radius, size * 0.4);
    path.arcToPoint(Offset(size / 2 + radius, size * 0.4), radius: const Radius.circular(radius), clockwise: true);
    path.quadraticBezierTo(size / 2, size * 0.7, size / 2, size);
    path.close();
    
    canvas.drawPath(path, paint);
    
    // Draw white circle inside
    final whitePaint = Paint()..color = Colors.white;
    canvas.drawCircle(const Offset(size / 2, size * 0.4), radius - 5, whitePaint);

    // Draw text
    textPainter.text = TextSpan(
      text: text,
      style: const TextStyle(fontSize: 30, color: Color(0xFFE91E63), fontWeight: FontWeight.bold),
    );
    textPainter.layout();
    textPainter.paint(
      canvas,
      Offset(size / 2 - textPainter.width / 2, size * 0.4 - textPainter.height / 2),
    );

    final picture = pictureRecorder.endRecording();
    final image = await picture.toImage(size.toInt(), size.toInt());
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    
    return BitmapDescriptor.fromBytes(bytes!.buffer.asUint8List());
  }

  @override
  Widget build(BuildContext context) {
    if (_markers.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text('Locating girls...', style: Theme.of(context).textTheme.bodyMedium),
          ],
        ),
      );
    }
    
    return GoogleMap(
      initialCameraPosition: const CameraPosition(target: LatLng(20.5937, 78.9629), zoom: 4), // India center fallback
      markers: Set<Marker>.of(_markers.values),
      onMapCreated: (c) {
        _controller = c;
        if (_markers.isNotEmpty) {
          _fitBounds();
        }
      },
    );
  }

  void _fitBounds() {
    if (_controller == null || _markers.isEmpty) return;
    
    double minLat = 90, maxLat = -90, minLng = 180, maxLng = -180;
    
    for (final m in _markers.values) {
      if (m.position.latitude < minLat) minLat = m.position.latitude;
      if (m.position.latitude > maxLat) maxLat = m.position.latitude;
      if (m.position.longitude < minLng) minLng = m.position.longitude;
      if (m.position.longitude > maxLng) maxLng = m.position.longitude;
    }

    _controller!.animateCamera(CameraUpdate.newLatLngBounds(
      LatLngBounds(
        southwest: LatLng(minLat, minLng),
        northeast: LatLng(maxLat, maxLng),
      ),
      100, // padding
    ));
  }
}

class _GuardianSettingsTab extends StatelessWidget {
  const _GuardianSettingsTab();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: AppSpacing.paddingLg,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Settings', style: theme.textTheme.headlineSmall?.semiBold.withColor(cs.onSurface)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cs.surface.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: cs.outline.withValues(alpha: 0.12)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _SettingRow(icon: Icons.person_outline, title: 'Profile', subtitle: 'Edit your information'),
            const SizedBox(height: 12),
            _SettingRow(icon: Icons.group_outlined, title: 'Linked Girls', subtitle: 'Manage invitations'),
            const SizedBox(height: 12),
            _SettingRow(icon: Icons.notifications_outlined, title: 'Notifications', subtitle: 'Alerts and reminders'),
          ]),
        ),
        const Spacer(),
        ElevatedButton.icon(
          onPressed: () async {
            await context.read<FirebaseAuthManager>().signOut();
            if (context.mounted) context.goNamed('login');
          },
          icon: const Icon(Icons.logout, color: Colors.white),
          label: const Text('Logout', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.redAccent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 16),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            elevation: 0,
          ),
        ),
        const SizedBox(height: 20),
      ]),
    );
  }
}

class _SettingRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  const _SettingRow({required this.icon, required this.title, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      decoration: BoxDecoration(
        color: cs.surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outline.withValues(alpha: 0.08)),
      ),
      child: Row(children: [
        Icon(icon, color: cs.primary),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: theme.textTheme.titleMedium?.medium),
            const SizedBox(height: 2),
            Text(subtitle, style: theme.textTheme.bodySmall?.withColor(cs.onSurface.withValues(alpha: 0.7))),
          ]),
        ),
        Icon(Icons.chevron_right, color: cs.onSurface.withValues(alpha: 0.5)),
      ]),
    );
  }
}

class _GirlsList extends StatelessWidget {
  final String guardianUid;
  const _GirlsList({required this.guardianUid});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return StreamBuilder<List<GirlRecord>>(
      stream: GuardianService.instance.girlsStream(guardianUid: guardianUid),
      builder: (context, snapshot) {
        final girls = snapshot.data ?? const <GirlRecord>[];
        if (girls.isEmpty) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.group_off, size: 56, color: cs.onSurface.withValues(alpha: 0.5)),
                const SizedBox(height: 8),
                Text('No girls added yet', style: theme.textTheme.titleMedium?.semiBold),
                const SizedBox(height: 4),
                Text('Tap "Request Access" to send a guardian request.', style: theme.textTheme.bodyMedium?.withColor(cs.onSurface.withValues(alpha: 0.7))),
              ],
            ),
          );
        }
        return ListView.separated(
          itemCount: girls.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, index) {
            final g = girls[index];
            return _GirlListItem(girl: g);
          },
        );
      },
    );
  }
}

class _GirlListItem extends StatelessWidget {
  final GirlRecord girl;
  const _GirlListItem({required this.girl});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outline.withValues(alpha: 0.1)),
      ),
      child: Row(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: cs.primary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.person, color: cs.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
              stream: (girl.girlUid != null) 
                ? FirebaseFirestore.instance.collection('users').doc(girl.girlUid).snapshots()
                : null,
              builder: (context, snapshot) {
                final userData = snapshot.data?.data();
                final name = (userData?['name'] as String?) ?? (userData?['displayName'] as String?);
                final displayName = (name != null && name.trim().isNotEmpty) ? name : (girl.email ?? 'Unknown');
                final subtitle = (name != null && name.trim().isNotEmpty) ? girl.email : girl.phone;

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(displayName ?? 'Unknown', style: theme.textTheme.titleMedium?.medium),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(subtitle, style: theme.textTheme.bodySmall?.withColor(cs.onSurface.withValues(alpha: 0.7))),
                    ]
                  ],
                );
              }
            ),
          ),
          const SizedBox(width: 8),
          _StatusChip(status: girl.status),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String status;
  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isVerified = status == 'verified';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: isVerified ? cs.tertiary.withValues(alpha: 0.15) : cs.error.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: (isVerified ? cs.tertiary : cs.error).withValues(alpha: 0.3)),
      ),
      child: Row(children: [
        Icon(isVerified ? Icons.check_circle : Icons.pending, size: 18, color: isVerified ? cs.tertiary : cs.error),
        const SizedBox(width: 6),
        Text(isVerified ? 'Verified' : 'Pending', style: TextStyle(color: isVerified ? cs.tertiary : cs.error, fontWeight: FontWeight.w600)),
      ]),
    );
  }
}

class AddGirlSheet extends StatefulWidget {
  final String guardianUid;
  const AddGirlSheet({super.key, required this.guardianUid});

  @override
  State<AddGirlSheet> createState() => _AddGirlSheetState();
}

class _AddGirlSheetState extends State<AddGirlSheet> {
  final _emailController = TextEditingController();
  final _phoneController = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _emailController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                  child: Icon(Icons.person_add_alt_1, color: cs.primary),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text('Request Guardian Access', style: theme.textTheme.titleLarge?.semiBold)),
              ],
            ),
            const SizedBox(height: 16),
            _buildRequestForm(context)
          ],
        ),
      ),
    );
  }

  Widget _buildRequestForm(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _emailController,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(labelText: 'Girl\'s Email', hintText: 'name@example.com', prefixIcon: Icon(Icons.email_outlined)),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _phoneController,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Girl\'s Phone', hintText: '10-digit mobile number', prefixIcon: Icon(Icons.phone_outlined)),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _sending ? null : _onSendRequest,
          icon: Icon(Icons.send, color: cs.onPrimary),
          label: _sending
              ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: cs.onPrimary)),
                  const SizedBox(width: 8),
                  Text('Requesting...', style: theme.textTheme.titleMedium?.semiBold.withColor(cs.onPrimary)),
                ])
              : Text('Send Request', style: theme.textTheme.titleMedium?.semiBold.withColor(cs.onPrimary)),
        ),
        const SizedBox(height: 8),
        Text('We will notify the girl. Once she accepts, she\'ll be linked to your account.', style: theme.textTheme.bodySmall?.withColor(cs.onSurface.withValues(alpha: 0.7))),
      ],
    );
  }

  Future<void> _onSendRequest() async {
    final email = _emailController.text.trim();
    final phone = _phoneController.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid email')));
      return;
    }
    if (phone.length < 10) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter a valid phone number')));
      return;
    }
    setState(() => _sending = true);
    try {
      await GuardianService.instance.requestGuardianAccess(guardianUid: widget.guardianUid, girlEmail: email, girlPhone: phone);
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Request sent. She can accept from her app.')));
    } catch (e) {
      debugPrint('AddGirl: request failed: $e');
      if (mounted) {
        final msg = e.toString().contains('not found')
            ? 'No matching girl account. Ask her to sign up first.'
            : e.toString().contains('already linked')
                ? 'This girl is already linked to your account.'
                : e.toString().contains('pending request')
                    ? 'A pending request already exists.'
                    : 'Failed to send request';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
    }
  }
}
    
