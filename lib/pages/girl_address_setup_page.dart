import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:go_router/go_router.dart';
import 'package:safeher/theme.dart';
import 'package:safeher/config/app_config.dart';

/// First-time setup: Girl adds her home address and pins it on a map.
class GirlAddressSetupPage extends StatefulWidget {
  const GirlAddressSetupPage({super.key});

  @override
  State<GirlAddressSetupPage> createState() => _GirlAddressSetupPageState();
}

class _GirlAddressSetupPageState extends State<GirlAddressSetupPage> {
  final _formKey = GlobalKey<FormState>();
  final _houseNo = TextEditingController();
  final _street = TextEditingController();
  final _city = TextEditingController();
  final _pin = TextEditingController();
  final _landmark = TextEditingController();
  final _searchCtrl = TextEditingController();

  GoogleMapController? _map;
  LatLng? _selected;
  CameraPosition _initial = const CameraPosition(target: LatLng(20.5937, 78.9629), zoom: 4); // India fallback
  bool _loading = false;
  bool _locating = true;

  String _apiKey = '';

  @override
  void initState() {
    super.initState();
    _initLocation();
    _loadApiKey();
  }
  Future<void> _loadApiKey() async {
    try {
      final key = await AppConfig.getMapsApiKey();
      if (!mounted) return;
      setState(() => _apiKey = key);
    } catch (e) {
      debugPrint('GirlAddressSetup: failed to load API key: $e');
    }
  }


  @override
  void dispose() {
    _houseNo.dispose();
    _street.dispose();
    _city.dispose();
    _pin.dispose();
    _landmark.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _initLocation() async {
    try {
      final perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        await Geolocator.requestPermission();
      }
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        setState(() => _locating = false);
        return;
      }
      final pos = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      setState(() {
        _initial = CameraPosition(target: LatLng(pos.latitude, pos.longitude), zoom: 15);
        _locating = false;
      });
    } catch (e) {
      debugPrint('GirlAddressSetup: failed to get location: $e');
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _onSearch() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    if (_apiKey.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Search unavailable: set GOOGLE_MAPS_API_KEY')));
      }
      return;
    }
    try {
      final uri = Uri.https('maps.googleapis.com', '/maps/api/geocode/json', {
        'address': q,
        'key': _apiKey,
      });
      final res = await http.get(uri);
      if (res.statusCode == 200) {
        final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final results = (json['results'] as List?) ?? const [];
        if (results.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No results found for that query')));
          }
          return;
        }
        final loc = results.first['geometry']?['location'] as Map<String, dynamic>?;
        final lat = (loc?['lat'] as num?)?.toDouble();
        final lng = (loc?['lng'] as num?)?.toDouble();
        if (lat == null || lng == null) return;
        final target = LatLng(lat, lng);
        setState(() => _selected = target);
        await _map?.animateCamera(CameraUpdate.newCameraPosition(CameraPosition(target: target, zoom: 16)));
      } else {
        debugPrint('Geocode failed: ${res.statusCode} ${res.body}');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Search failed: ${res.statusCode}')));
        }
      }
    } catch (e) {
      debugPrint('Geocode error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Unable to search location')));
      }
    }
  }

  String? _validateNonEmpty(String? v, String field) {
    if (v == null || v.trim().isEmpty) return '$field is required';
    return null;
  }

  String? _validatePin(String? v) {
    if (v == null || v.trim().isEmpty) return 'Pin Code is required';
    if (v.trim().length < 4) return 'Enter a valid Pin Code';
    return null;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selected == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please pin your home on the map')));
      return;
    }
    setState(() => _loading = true);
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No user. Please login again.')));
        return;
      }
      final uid = user.uid;
      final addr = {
        'houseNo': _houseNo.text.trim(),
        'streetLocality': _street.text.trim(),
        'city': _city.text.trim(),
        'pinCode': _pin.text.trim(),
        'landmark': _landmark.text.trim().isEmpty ? null : _landmark.text.trim(),
      };
      final point = GeoPoint(_selected!.latitude, _selected!.longitude);
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'homeAddress': addr,
        'homeLocation': point,
        // Also set main location initially so guardian map works immediately
        'location': point,
        'lastLocationUpdate': FieldValue.serverTimestamp(),
        'addressCompleted': true,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Home address saved')));
      context.go('/dashboard');
    } catch (e) {
      debugPrint('Failed saving address: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed to save: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Scaffold(
      body: Stack(children: [
        Container(decoration: BoxDecoration(gradient: context.heroGradient)),
        SafeArea(
          child: SingleChildScrollView(
            padding: AppSpacing.paddingLg,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: cs.primaryContainer, borderRadius: BorderRadius.circular(14)),
                  child: Icon(Icons.home_outlined, color: cs.onPrimaryContainer),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Set Your Home', style: theme.textTheme.headlineSmall?.semiBold),
                    Text('Add address and pin your exact location', style: theme.textTheme.bodyMedium),
                  ]),
                ),
              ]),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: cs.surface.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: cs.outline.withValues(alpha: 0.1)),
                ),
                child: Form(
                  key: _formKey,
                  child: Column(children: [
                    TextFormField(
                      controller: _houseNo,
                      decoration: InputDecoration(labelText: 'House No', prefixIcon: Icon(Icons.confirmation_number_outlined, color: cs.primary)),
                      validator: (v) => _validateNonEmpty(v, 'House No'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _street,
                      decoration: InputDecoration(labelText: 'Street Locality', prefixIcon: Icon(Icons.location_on_outlined, color: cs.primary)),
                      validator: (v) => _validateNonEmpty(v, 'Street Locality'),
                    ),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(
                        child: TextFormField(
                          controller: _city,
                          decoration: InputDecoration(labelText: 'City', prefixIcon: Icon(Icons.location_city_outlined, color: cs.primary)),
                          validator: (v) => _validateNonEmpty(v, 'City'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _pin,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(labelText: 'Pin Code', prefixIcon: Icon(Icons.pin_outlined, color: cs.primary)),
                          validator: _validatePin,
                        ),
                      ),
                    ]),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _landmark,
                      decoration: InputDecoration(labelText: 'Landmark (Optional)', prefixIcon: Icon(Icons.flag_outlined, color: cs.primary)),
                    ),
                  ]),
                ),
              ),
              const SizedBox(height: 16),
              Container(
                height: 380,
                decoration: BoxDecoration(
                  color: cs.surface.withValues(alpha: 0.95),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: cs.outline.withValues(alpha: 0.1)),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(children: [
                  if (_locating)
                    const Center(child: CircularProgressIndicator())
                  else
                    GoogleMap(
                      initialCameraPosition: _initial,
                      myLocationEnabled: true,
                      myLocationButtonEnabled: true,
                      onMapCreated: (c) => _map = c,
                      markers: {
                        if (_selected != null)
                          Marker(markerId: const MarkerId('home'), position: _selected!, infoWindow: const InfoWindow(title: 'Home')),
                      },
                      onLongPress: (p) => setState(() => _selected = p),
                      onTap: (p) => setState(() => _selected = p),
                    ),
                  Positioned(
                    top: 12,
                    left: 12,
                    right: 12,
                    child: Material(
                      color: cs.surface,
                      borderRadius: BorderRadius.circular(12),
                      child: Row(children: [
                        const SizedBox(width: 8),
                        Icon(Icons.search, color: cs.primary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: TextField(
                            controller: _searchCtrl,
                            decoration: const InputDecoration(
                              hintText: 'Search address/place',
                              border: InputBorder.none,
                            ),
                            onSubmitted: (_) => _onSearch(),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Search',
                          onPressed: _onSearch,
                          icon: Icon(Icons.arrow_forward, color: cs.primary),
                        ),
                      ]),
                    ),
                  ),
                  Positioned(
                    bottom: 12,
                    left: 12,
                    right: 12,
                    child: Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(color: cs.surface.withValues(alpha: 0.95), borderRadius: BorderRadius.circular(12)),
                      child: Row(children: [
                        Icon(Icons.touch_app, color: cs.primary),
                        const SizedBox(width: 8),
                        Expanded(child: Text('Long-press anywhere to drop a Home pin', style: theme.textTheme.bodySmall)),
                      ]),
                    ),
                  )
                ]),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _loading ? null : _save,
                  icon: Icon(Icons.check_circle, color: cs.onPrimary),
                  label: Text(_loading ? 'Saving…' : 'Save & Continue', style: theme.textTheme.labelLarge?.withColor(cs.onPrimary)),
                  style: ElevatedButton.styleFrom(backgroundColor: cs.primary, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                ),
              )
            ]),
          ),
        )
      ]),
    );
  }
}
