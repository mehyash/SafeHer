import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:safeher/auth/firebase_auth_manager.dart';
import 'package:safeher/nav.dart';
import 'package:safeher/theme.dart';
import 'package:safeher/services/sms_service.dart';
import 'package:safeher/services/guardian_service.dart';
import 'package:safeher/services/places_service.dart';
import 'package:safeher/services/notification_service.dart';
import 'package:safeher/services/fake_call_service.dart';
import 'package:safeher/pages/fake_call_screen.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dashboard with Material 3 top bar, central SOS button, and bottom navigation.
class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> with SingleTickerProviderStateMixin {
  int _index = 0;
  bool _sosPressed = false;
  bool _didPromptSmsPermission = false;
  // Deprecated: Previously used a single default guardian phone.

  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userSub;
  String? _userName;

  @override
  void initState() {
    super.initState();
    _startUserProfileListener();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _maybePromptSmsPermission();
      _updateLocationInBackground();
      FakeCallService.instance.warmUp();
    });
  }

  Future<void> _updateLocationInBackground() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.whileInUse || perm == LocationPermission.always) {
        final pos = await Geolocator.getCurrentPosition();
        if (FirebaseAuth.instance.currentUser != null) {
          GuardianService.instance.updateUserLocation(
            FirebaseAuth.instance.currentUser!.uid,
            pos.latitude,
            pos.longitude
          );
        }
      }
    } catch (_) {}
  }

  Future<void> _maybePromptSmsPermission() async {
    if (!mounted || _didPromptSmsPermission) return;
    _didPromptSmsPermission = true;

    final granted = await SmsService.hasSmsPermission();
    if (!mounted || granted) return;

    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => const _SmsPermissionSheet(),
    );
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
        debugPrint('Failed to listen to user profile: $e');
      });
    } catch (e) {
      debugPrint('Failed to start user profile listener: $e');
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
    final greetingName = (_userName?.isNotEmpty == true) ? _userName! : 'there';

    return Scaffold(
      extendBody: true,
      appBar: AppBar(
        toolbarHeight: 104,
        titleSpacing: 20,
        centerTitle: false,
        backgroundColor: cs.primary,
        title: Text('Hello, $greetingName', style: theme.textTheme.headlineLarge?.semiBold.withColor(cs.onPrimary)),
        actions: [
          // Fake Police Call Button
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: IconButton(
              tooltip: 'Fake Call',
              onPressed: () {
                Navigator.of(context).push(MaterialPageRoute(
                  builder: (context) => FakeCallScreen(userName: greetingName),
                ));
              },
              icon: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: cs.onPrimary.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(Icons.phone, color: cs.onPrimary, size: 20),
              ),
            ),
          ),
          if (FirebaseAuth.instance.currentUser != null)
            StreamBuilder<List<GuardianRequest>>(
              stream: GuardianService.instance.requestsForGirlStream(girlUid: FirebaseAuth.instance.currentUser!.uid),
              builder: (context, snap) {
                final pendingCount = snap.data?.length ?? 0;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      IconButton(
                        tooltip: 'Requests',
                        onPressed: () => context.push(AppRoutes.girlRequests),
                        icon: Icon(Icons.inbox_outlined, color: cs.onPrimary),
                      ),
                      if (pendingCount > 0)
                        Positioned(
                          right: 8,
                          top: 8,
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(color: cs.tertiary, shape: BoxShape.circle),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: CircleAvatar(
              radius: 18,
              backgroundColor: cs.onPrimary,
              child: Icon(Icons.person, color: cs.primary, size: 20),
            ),
          )
        ],
      ),
      body: Stack(
        children: [
          // Bright gradient background
          Container(decoration: BoxDecoration(gradient: context.heroGradient)),
          SafeArea(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 250),
              switchInCurve: Curves.easeOut,
              switchOutCurve: Curves.easeIn,
              child: _buildTab(context),
            ),
          ),
        ],
      ),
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
              NavigationDestination(icon: Icon(Icons.place_outlined), selectedIcon: Icon(Icons.place_rounded), label: 'Safe Places'),
              NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'Safe2Home'),
              NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: 'Settings'),
            ],
          ),
        ),
      ),
      // SOS button moved to the center of Dashboard tab content
      // floatingActionButtonLocation: FloatingActionButtonLocation.centerDocked,
      // floatingActionButton: _index == 0 ? _SosButton(pressed: _sosPressed, onPressed: _onSosTap) : null,
    );
  }

  Widget _buildTab(BuildContext context) {
    switch (_index) {
      case 0:
        return _DashboardTab(pressed: _sosPressed, onSosPressed: _onSosTap);
      case 1:
        return const _SafePlacesTab();
      case 2:
        return const _Safe2HomeTab();
      case 3:
        return const _SettingsTab();
      default:
        return const SizedBox.shrink();
    }
  }

  Future<void> _onSosTap() async {
    setState(() => _sosPressed = true);
    Future.delayed(const Duration(milliseconds: 180), () => setState(() => _sosPressed = false));
    // Send SOS SMS to all guardians linked to this girl
    final nameForSms = (_userName?.isNotEmpty == true) ? _userName! : 'SafeHer User';
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    try {
      final phones = await GuardianService.instance.guardianPhonesForGirlOnce(girlUid: user.uid);
      debugPrint('SOS: Found ${phones.length} guardian phone(s)');
      if (phones.isEmpty) {
        if (!mounted) return;
        await showModalBottomSheet<void>(
          context: context,
          useRootNavigator: true,
          showDragHandle: true,
          backgroundColor: Theme.of(context).colorScheme.surface,
          builder: (context) => const _NoGuardianPhonesSheet(),
        );
        return;
      }
      await SmsService.sendSosBulk(context: context, phones: phones, userName: nameForSms);
      // Also send push notifications to guardians via Firestore trigger
      final guardianUids = await GuardianService.instance.guardianUidsForGirlOnce(girlUid: user.uid);
      double? lat;
      double? lng;
      try {
        final pos = await Geolocator.getCurrentPosition();
        lat = pos.latitude;
        lng = pos.longitude;
      } catch (_) {}
      await NotificationService.instance.sendSosPushToGuardians(
        girlUid: user.uid,
        girlName: nameForSms,
        guardianUids: guardianUids,
        lat: lat,
        lng: lng,
      );
    } catch (e) {
      debugPrint('SOS bulk send failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Failed to send SOS. Please try again.')));
      }
    }
  }
}

class _SmsPermissionSheet extends StatelessWidget {
  const _SmsPermissionSheet();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 8,
        bottom: 20 + MediaQuery.of(context).padding.bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: cs.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.sms_outlined, color: cs.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text('Enable SMS permission', style: theme.textTheme.titleLarge?.semiBold),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'SafeHer needs SMS and Phone permissions to send emergency alerts to your guardian when you press the SOS button.',
            style: theme.textTheme.bodyMedium?.withColor(cs.onSurface.withValues(alpha: 0.85)),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () async {
              // Close the sheet first so system prompt doesn't conflict with the modal.
              if (context.mounted) Navigator.of(context).pop();
              await SmsService.ensureSmsPermission(context);
            },
            icon: Icon(Icons.check_circle_outline, color: cs.onPrimary),
            label: Text('Allow SMS', style: theme.textTheme.titleMedium?.semiBold.withColor(cs.onPrimary)),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text('Not now', style: theme.textTheme.titleMedium?.semiBold.withColor(cs.primary)),
          ),
        ],
      ),
    );
  }
}

class _NoGuardianPhonesSheet extends StatelessWidget {
  const _NoGuardianPhonesSheet();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.only(left: 20, right: 20, top: 8, bottom: 20 + MediaQuery.of(context).padding.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: cs.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
              child: Icon(Icons.group_off_outlined, color: cs.primary),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text('No guardian numbers found', style: theme.textTheme.titleLarge?.semiBold)),
          ]),
          const SizedBox(height: 12),
          Text(
            'We could not find any phone numbers for your guardians. Make sure: \n\n• At least one guardian has linked you and the request is accepted.\n• Each guardian has added their phone number in their Profile.',
            style: theme.textTheme.bodyMedium?.withColor(cs.onSurface.withValues(alpha: 0.85)),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              context.push(AppRoutes.girlGuardians);
            },
            icon: Icon(Icons.shield_outlined, color: cs.onPrimary),
            label: Text('Manage Guardians', style: theme.textTheme.titleMedium?.semiBold.withColor(cs.onPrimary)),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              context.push(AppRoutes.profile);
            },
            icon: Icon(Icons.person_outline, color: cs.primary),
            label: Text('Edit My Profile', style: theme.textTheme.titleMedium?.semiBold.withColor(cs.primary)),
          ),
        ],
      ),
    );
  }
}

/// Dashboard content with centered SOS label guidance
class _DashboardTab extends StatelessWidget {
  final bool pressed;
  final VoidCallback onSosPressed;
  const _DashboardTab({required this.pressed, required this.onSosPressed});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: AppSpacing.paddingLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 24),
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
                  child: Text('Tap the SOS button to trigger an emergency action.', style: theme.textTheme.bodyMedium),
                ),
              ],
            ),
          ),
          const Spacer(),
          Center(child: _SosButton(pressed: pressed, onPressed: onSosPressed)),
          const Spacer(),
        ],
      ),
    );
  }
}

class _Safe2HomeTab extends StatefulWidget {
  const _Safe2HomeTab();

  @override
  State<_Safe2HomeTab> createState() => _Safe2HomeTabState();
}

class _Safe2HomeTabState extends State<_Safe2HomeTab> {
  GoogleMapController? _mapController;
  Position? _position;
  LatLng? _home;
  bool _loading = true;
  String? _error;
  double? _distanceToHome;
  Set<Polyline> _polylines = {};
  Set<Marker> _markers = {};

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() => _error = 'Location services are disabled.');
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) {
        setState(() => _error = 'Location permission denied.');
        return;
      }

      final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      if (!mounted) return;
      setState(() => _position = pos);

      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        setState(() => _error = 'Please sign in to use this feature.');
        return;
      }

      final snap = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
      final data = snap.data();
      final home = data?['homeLocation'];
      if (home is GeoPoint) {
        final homeLatLng = LatLng(home.latitude, home.longitude);
        final distance = Geolocator.distanceBetween(
          pos.latitude, pos.longitude, home.latitude, home.longitude,
        );
        if (!mounted) return;
        setState(() {
          _home = homeLatLng;
          _distanceToHome = distance;
        });
        _buildMarkersAndRoute();
      } else {
        setState(() => _error = 'Home location not set. Please set your home address in Profile.');
      }
    } catch (e) {
      debugPrint('Safe2Home init error: $e');
      if (mounted) setState(() => _error = 'Failed to load location.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _buildMarkersAndRoute() {
    if (_position == null) return;
    final myPos = LatLng(_position!.latitude, _position!.longitude);

    final newMarkers = <Marker>{
      Marker(
        markerId: const MarkerId('me'),
        position: myPos,
        infoWindow: const InfoWindow(title: 'You'),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
      ),
    };

    if (_home != null) {
      newMarkers.add(Marker(
        markerId: const MarkerId('home'),
        position: _home!,
        infoWindow: const InfoWindow(title: 'Home'),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
      ));

      final poly = Polyline(
        polylineId: const PolylineId('home_route'),
        color: Colors.green,
        width: 6,
        points: [myPos, _home!],
      );
      setState(() {
        _markers = newMarkers;
        _polylines = {poly};
      });
    } else {
      setState(() {
        _markers = newMarkers;
        _polylines = {};
      });
    }
  }

  void _animateToRoute() {
    if (_position == null || _home == null || _mapController == null) return;
    final myPos = LatLng(_position!.latitude, _position!.longitude);
    final southWest = LatLng(
      myPos.latitude < _home!.latitude ? myPos.latitude : _home!.latitude,
      myPos.longitude < _home!.longitude ? myPos.longitude : _home!.longitude,
    );
    final northEast = LatLng(
      myPos.latitude > _home!.latitude ? myPos.latitude : _home!.latitude,
      myPos.longitude > _home!.longitude ? myPos.longitude : _home!.longitude,
    );
    _mapController!.animateCamera(
      CameraUpdate.newLatLngBounds(LatLngBounds(southwest: southWest, northeast: northEast), 80),
    );
  }

  Future<void> _openMapsNavigation() async {
    if (_home == null || _position == null) return;
    final url = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&origin=${_position!.latitude},${_position!.longitude}&destination=${_home!.latitude},${_home!.longitude}&travelmode=walking',
    );
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  CameraPosition get _initialCamera => CameraPosition(
    target: _position != null
        ? LatLng(_position!.latitude, _position!.longitude)
        : const LatLng(28.6139, 77.2090),
    zoom: 14,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final distLabel = _distanceToHome != null
        ? (_distanceToHome! >= 1000
            ? '${(_distanceToHome! / 1000).toStringAsFixed(1)} km'
            : '${_distanceToHome!.toStringAsFixed(0)} m')
        : null;

    return Padding(
      padding: AppSpacing.paddingLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text('Safe2Home', style: theme.textTheme.headlineSmall?.semiBold.withColor(cs.onSurface)),
              ),
              if (distLabel != null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: cs.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.home, size: 16, color: cs.primary),
                      const SizedBox(width: 4),
                      Text(distLabel, style: theme.textTheme.labelLarge?.semiBold.withColor(cs.primary)),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(
                decoration: BoxDecoration(
                  color: cs.surface.withValues(alpha: 0.9),
                  border: Border.all(color: cs.outline.withValues(alpha: 0.12)),
                ),
                child: Stack(
                  children: [
                    if (_loading)
                      Center(child: CircularProgressIndicator(color: cs.primary))
                    else if (_error != null)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.error_outline, size: 48, color: cs.error),
                              const SizedBox(height: 12),
                              Text(_error!, textAlign: TextAlign.center, style: theme.textTheme.bodyMedium),
                              const SizedBox(height: 16),
                              FilledButton(onPressed: _init, child: const Text('Retry')),
                            ],
                          ),
                        ),
                      )
                    else
                      GoogleMap(
                        initialCameraPosition: _initialCamera,
                        myLocationEnabled: true,
                        myLocationButtonEnabled: true,
                        markers: _markers,
                        polylines: _polylines,
                        onMapCreated: (controller) {
                          _mapController = controller;
                          Future.delayed(const Duration(milliseconds: 300), _animateToRoute);
                        },
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _home != null ? _openMapsNavigation : null,
            icon: const Icon(Icons.navigation),
            label: const Text('Navigate to Home'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              backgroundColor: Colors.green,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _SafePlacesTab extends StatefulWidget {
  const _SafePlacesTab();

  @override
  State<_SafePlacesTab> createState() => _SafePlacesTabState();
}

class _SafePlacesTabState extends State<_SafePlacesTab> {
  GoogleMapController? _mapController;
  Position? _position;
  bool _loading = true;
  String? _error;
  LatLng? _home;
    bool _nearHome = false;
  Set<Marker> _poiMarkers = {};
    Set<Polyline> _polylines = {};
    List<Place> _poiList = [];
  Place? _selectedPlace;

  @override
  void initState() {
    super.initState();
    _initLocation();
  }

  Future<void> _initLocation() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        setState(() => _error = 'Location services are disabled. Please enable GPS.');
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied) {
        setState(() => _error = 'Location permission denied. Tap Enable to grant access.');
        return;
      }

      if (permission == LocationPermission.deniedForever) {
        setState(() => _error = 'Location permission permanently denied. Open Settings to enable.');
        return;
      }

      final pos = await Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);
      
      // Update location in Firestore for guardians to see
      if (FirebaseAuth.instance.currentUser != null) {
        GuardianService.instance.updateUserLocation(
          FirebaseAuth.instance.currentUser!.uid, 
          pos.latitude, 
          pos.longitude
        );
      }

      if (!mounted) return;
      setState(() => _position = pos);
      await _loadHomeAndMaybePois();
    } catch (e) {
      debugPrint('Safe2Home: location init failed: $e');
      if (!mounted) return;
      setState(() => _error = 'Failed to get location. Please try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadHomeAndMaybePois() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null || _position == null) return;
      final snap = await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
      final data = snap.data();
      final home = data?['homeLocation'];
      if (home is GeoPoint) {
        final homeLatLng = LatLng(home.latitude, home.longitude);
        final d = Geolocator.distanceBetween(
          home.latitude,
          home.longitude,
          _position!.latitude,
          _position!.longitude,
        );
        // Testing: ignore 50m constraint, always treat as away from home so POIs show
        final near = false; // d <= 50.0;
        if (!mounted) return;
        setState(() {
          _home = homeLatLng;
          _nearHome = near;
        });
        // Always load nearby POIs for testing
        await _loadNearbyPois();
      } else {
        debugPrint('Safe2Home: No homeLocation set for user');
        if (mounted) setState(() => _nearHome = false);
        await _loadNearbyPois();
      }
    } catch (e) {
      debugPrint('Safe2Home: failed loading home location / POIs: $e');
    }
  }

  Future<void> _loadNearbyPois() async {
    try {
      if (_position == null) return;
      final lat = _position!.latitude;
      final lng = _position!.longitude;
      final results = await Future.wait<List<Place>>([
        PlacesService.nearby(lat: lat, lng: lng, type: 'bus_station', radius: 1500),
        PlacesService.nearby(lat: lat, lng: lng, type: 'gas_station', radius: 1500),
        PlacesService.nearby(lat: lat, lng: lng, type: 'police', radius: 2000),
      ]);
      final all = <Place>[];
      for (final r in results) {
        all.addAll(r.take(6));
      }
      // Sort by distance ascending
      all.sort((a, b) {
        final da = Geolocator.distanceBetween(lat, lng, a.latitude, a.longitude);
        final db = Geolocator.distanceBetween(lat, lng, b.latitude, b.longitude);
        return da.compareTo(db);
      });
      final markers = <Marker>{};
      int i = 0;
      for (final p in all.take(18)) {
        final hue = p.type == 'bus_station'
            ? BitmapDescriptor.hueAzure
            : p.type == 'gas_station'
                ? BitmapDescriptor.hueOrange
                : BitmapDescriptor.hueRed;
        markers.add(Marker(
          markerId: MarkerId('poi_${p.type}_$i'),
          position: LatLng(p.latitude, p.longitude),
          infoWindow: InfoWindow(title: p.name, snippet: p.vicinity.isNotEmpty ? p.vicinity : null),
          icon: BitmapDescriptor.defaultMarkerWithHue(hue),
        ));
        i++;
      }
      if (mounted) setState(() { _poiMarkers = markers; _poiList = all; });
    } catch (e) {
      debugPrint('Safe2Home: failed loading POIs: $e');
      if (mounted) setState(() { _poiMarkers = {}; _poiList = []; });
    }
  }

  CameraPosition get _initialCamera => CameraPosition(
        target: _position != null ? LatLng(_position!.latitude, _position!.longitude) : const LatLng(28.6139, 77.2090),
        zoom: _position != null ? 16 : 12,
      );

  Set<Marker> get _markers {
    if (_position == null) return {};
    final base = <Marker>{
      Marker(
        markerId: const MarkerId('me'),
        position: LatLng(_position!.latitude, _position!.longitude),
        infoWindow: const InfoWindow(title: 'You'),
      ),
    };
    // Testing: always show POIs
    base.addAll(_poiMarkers);
    return base;
  }

  void _showRouteTo(Place p) {
    if (_position == null) return;
    final me = LatLng(_position!.latitude, _position!.longitude);
    final dest = LatLng(p.latitude, p.longitude);
    final poly = Polyline(
      polylineId: const PolylineId('route'),
      color: Theme.of(context).colorScheme.primary,
      width: 5,
      points: [me, dest],
    );
    setState(() {
      _polylines = {poly};
      _selectedPlace = p;
    });
    // Fit bounds to both points
    final southWest = LatLng(
      me.latitude < dest.latitude ? me.latitude : dest.latitude,
      me.longitude < dest.longitude ? me.longitude : dest.longitude,
    );
    final northEast = LatLng(
      me.latitude > dest.latitude ? me.latitude : dest.latitude,
      me.longitude > dest.longitude ? me.longitude : dest.longitude,
    );
    Future.delayed(const Duration(milliseconds: 100), () {
      _mapController?.animateCamera(
        CameraUpdate.newLatLngBounds(LatLngBounds(southwest: southWest, northeast: northEast), 80),
      );
    });
  }

  Future<void> _openGoogleMapsRoute() async {
    if (_selectedPlace == null || _position == null) return;
    final dest = _selectedPlace!;
    final url = Uri.parse(
      'https://www.google.com/maps/dir/?api=1&origin=${_position!.latitude},${_position!.longitude}&destination=${dest.latitude},${dest.longitude}&travelmode=walking',
    );
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } else {
      debugPrint('Could not launch Google Maps');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: AppSpacing.paddingLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          Text('Safe Places', style: theme.textTheme.headlineSmall?.semiBold.withColor(cs.onSurface)),
          const SizedBox(height: 12),
          SizedBox(
            height: 220,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(
                decoration: BoxDecoration(
                  color: cs.surface.withValues(alpha: 0.9),
                  border: Border.all(color: cs.outline.withValues(alpha: 0.12)),
                ),
                child: Stack(
                  children: [
                    if (kIsWeb)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            'Google Maps requires API setup on web. Please test on Android/iOS or add your Maps API key.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      )
                    else if (_loading)
                      Center(child: CircularProgressIndicator(color: cs.primary))
                    else if (_error != null)
                      _ErrorCard(
                        message: _error!,
                        onEnable: () async {
                          final perm = await Geolocator.checkPermission();
                          if (perm == LocationPermission.deniedForever) {
                            await Geolocator.openAppSettings();
                          } else {
                            await _initLocation();
                          }
                        },
                        onOpenLocationSettings: () => Geolocator.openLocationSettings(),
                      )
                    else
                      GoogleMap(
                        initialCameraPosition: _initialCamera,
                        myLocationEnabled: true,
                        myLocationButtonEnabled: true,
                        markers: _markers,
                        polylines: _polylines,
                        onMapCreated: (c) => _mapController = c,
                      ),
                    Positioned(
                      right: 12,
                      top: 12,
                      child: Material(
                        color: cs.surface,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          onTap: () async {
                            await _initLocation();
                            if (_position != null && _mapController != null) {
                              _mapController!.animateCamera(
                                CameraUpdate.newCameraPosition(_initialCamera),
                              );
                            }
                          },
                          borderRadius: BorderRadius.circular(12),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Icon(Icons.my_location, color: cs.primary),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Nearby places list (scrollable, takes remaining space)
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: cs.surface.withValues(alpha: 0.9),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: cs.outline.withValues(alpha: 0.12)),
              ),
              child: _poiList.isEmpty
                  ? Center(
                      child: Text('No nearby places found.', style: theme.textTheme.bodyMedium),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.zero,
                      itemCount: _poiList.length,
                      separatorBuilder: (_, __) => Divider(height: 1, color: cs.outline.withValues(alpha: 0.08)),
                      itemBuilder: (context, index) {
                        final p = _poiList[index];
                        final isSelected = _selectedPlace != null &&
                            _selectedPlace!.latitude == p.latitude &&
                            _selectedPlace!.longitude == p.longitude;
                        final dist = (_position != null)
                            ? Geolocator.distanceBetween(_position!.latitude, _position!.longitude, p.latitude, p.longitude)
                            : 0.0;
                        final distLabel = dist >= 1000 ? '${(dist / 1000).toStringAsFixed(1)} km' : '${dist.toStringAsFixed(0)} m';
                        final icon = p.type == 'bus_station'
                            ? Icons.directions_bus
                            : p.type == 'gas_station'
                                ? Icons.local_gas_station
                                : Icons.local_police;
                        return Container(
                          color: isSelected ? cs.primary.withValues(alpha: 0.12) : null,
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor: isSelected ? cs.primary : cs.primary.withValues(alpha: 0.12),
                              child: Icon(icon, color: isSelected ? cs.onPrimary : cs.primary),
                            ),
                            title: Text(p.name, style: theme.textTheme.titleMedium?.medium),
                            subtitle: Text(p.vicinity.isNotEmpty ? p.vicinity : p.type.replaceAll('_', ' '), maxLines: 1, overflow: TextOverflow.ellipsis),
                            trailing: Text(distLabel, style: theme.textTheme.labelLarge?.semiBold.withColor(cs.onSurface)),
                            onTap: () => _showRouteTo(p),
                          ),
                        );
                      },
                    ),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _selectedPlace != null ? _openGoogleMapsRoute : null,
            icon: const Icon(Icons.navigation),
            label: Text(_selectedPlace != null ? 'Start Route to ${_selectedPlace!.name}' : 'Select a place to start route'),
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 16),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  final String message;
  final VoidCallback onEnable;
  final Future<void> Function() onOpenLocationSettings;
  const _ErrorCard({required this.message, required this.onEnable, required this.onOpenLocationSettings});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Center(
      child: Container(
        margin: const EdgeInsets.all(16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cs.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: cs.outline.withValues(alpha: 0.12)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.location_off, color: cs.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('Location needed', style: theme.textTheme.titleMedium?.semiBold),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(message, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: onEnable,
                    child: const Text('Enable'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => onOpenLocationSettings(),
                    child: const Text('Open Settings'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SettingsTab extends StatelessWidget {
  const _SettingsTab();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: AppSpacing.paddingLg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          Text('Settings', style: theme.textTheme.headlineSmall?.semiBold.withColor(cs.onSurface)),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cs.surface.withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: cs.outline.withValues(alpha: 0.12)),
            ),
            child: Column(
              children: [
                const _SmsPermissionSettingRow(),
                const SizedBox(height: 12),
                _SettingRow(
                  icon: Icons.person_outline,
                  title: 'Profile',
                  subtitle: 'Edit your information',
                  onTap: () => context.push(AppRoutes.profile),
                ),
                const SizedBox(height: 12),
                _SettingRow(
                  icon: Icons.shield_outlined,
                  title: 'Guardians',
                  subtitle: 'Manage trusted contacts',
                  onTap: () => context.push(AppRoutes.girlGuardians),
                ),
                const SizedBox(height: 12),
                _SettingRow(icon: Icons.notifications_outlined, title: 'Notifications', subtitle: 'Alerts and reminders'),
              ],
            ),
          ),
          const Spacer(),
          ElevatedButton.icon(
            onPressed: () async {
              await context.read<FirebaseAuthManager>().signOut();
              if (context.mounted) {
                context.goNamed('login');
              }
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
        ],
      ),
    );
  }
}

class _SmsPermissionSettingRow extends StatefulWidget {
  const _SmsPermissionSettingRow();

  @override
  State<_SmsPermissionSettingRow> createState() => _SmsPermissionSettingRowState();
}

class _SmsPermissionSettingRowState extends State<_SmsPermissionSettingRow> {
  bool _loading = false;
  bool? _granted;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final v = await SmsService.hasSmsPermission();
      if (!mounted) return;
      setState(() => _granted = v);
    } catch (_) {
      if (!mounted) return;
      setState(() => _granted = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final granted = _granted == true;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
      decoration: BoxDecoration(
        color: cs.surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cs.outline.withValues(alpha: 0.08)),
      ),
      child: Row(
        children: [
          Icon(Icons.sms_outlined, color: cs.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('SMS Permission', style: theme.textTheme.titleMedium?.medium),
                const SizedBox(height: 2),
                Text(
                  granted ? 'Allowed' : 'Not allowed',
                  style: theme.textTheme.bodySmall?.withColor(cs.onSurface.withValues(alpha: 0.7)),
                ),
              ],
            ),
          ),
          if (_loading)
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2, color: cs.primary),
            )
          else if (granted)
            Icon(Icons.check_circle, color: cs.tertiary)
          else
            TextButton(
              onPressed: () async {
                setState(() => _loading = true);
                try {
                  await SmsService.ensureSmsPermission(context);
                } finally {
                  if (mounted) setState(() => _loading = false);
                }
                await _refresh();
              },
              child: Text('Enable', style: theme.textTheme.labelLarge?.semiBold.withColor(cs.primary)),
            ),
        ],
      ),
    );
  }
}



class _SettingRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  const _SettingRow({required this.icon, required this.title, required this.subtitle, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
          decoration: BoxDecoration(
            color: cs.surface.withValues(alpha: 0.9),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: cs.outline.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              Icon(icon, color: cs.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium?.medium),
                    const SizedBox(height: 2),
                    Text(subtitle, style: theme.textTheme.bodySmall?.withColor(cs.onSurface.withValues(alpha: 0.7))),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: cs.onSurface.withValues(alpha: 0.5)),
            ],
          ),
        ),
      ),
    );
  }
}

class _SosButton extends StatefulWidget {
  final bool pressed;
  final VoidCallback onPressed;
  const _SosButton({required this.pressed, required this.onPressed});

  @override
  State<_SosButton> createState() => _SosButtonState();
}

class _SosButtonState extends State<_SosButton> with SingleTickerProviderStateMixin {
  double _scale = 1.0;

  @override
  void didUpdateWidget(covariant _SosButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pressed) {
      setState(() => _scale = 0.94);
      Future.delayed(const Duration(milliseconds: 120), () => setState(() => _scale = 1.0));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return GestureDetector(
      onTap: widget.onPressed,
      child: AnimatedScale(
        scale: _scale,
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        child: Container(
          width: 200,
          height: 200,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              colors: [cs.error, cs.tertiary],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            boxShadow: [
              BoxShadow(color: cs.error.withValues(alpha: 0.3), blurRadius: 18, spreadRadius: 2, offset: const Offset(0, 8)),
            ],
          ),
          child: Center(
            child: Text('SOS', style: theme.textTheme.displaySmall?.semiBold.withColor(Colors.white)),
          ),
        ),
      ),
    );
  }
}
