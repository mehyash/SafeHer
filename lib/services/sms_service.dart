import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

/// Android-only SMS sending service using a platform channel.
/// It requests runtime permission and then calls native code.
class SmsService {
  static const MethodChannel _channel = MethodChannel('com.safeher/sms');

  static bool get _isAndroid => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Returns true if SMS permission is already granted (Android only).
  static Future<bool> hasSmsPermission() async {
    if (!_isAndroid) return false;
    try {
      final smsStatus = await Permission.sms.status;
      return smsStatus.isGranted;
    } catch (e) {
      debugPrint('hasSmsPermission error: $e');
      return false;
    }
  }

  /// Ensure SMS permission is granted (Android only). Returns true if granted.
  static Future<bool> ensureSmsPermission(BuildContext context) async {
    if (!_isAndroid) return false;
    try {
      var status = await Permission.sms.status;
      debugPrint('SMS Permission status: $status');

      if (status.isGranted) return true;

      if (status.isPermanentlyDenied) {
        if (context.mounted) {
          _showSnack(context, 'SMS permission is permanently denied. Please enable it in Settings.');
        }
        await openSystemSettings();
        return false;
      }

      // Request permission
      final req = await Permission.sms.request();
      debugPrint('SMS Permission request result: $req');

      if (req.isGranted) return true;

      if (req.isPermanentlyDenied) {
        if (context.mounted) {
          _showSnack(context, 'SMS permission is denied. Please enable it in App Info > Permissions.');
        }
        await openSystemSettings();
      } else {
        if (context.mounted) {
          _showSnack(context, 'SMS permission is required to send emergency alerts.');
        }
      }
      return false;
    } catch (e) {
      debugPrint('ensureSmsPermission error: $e');
      if (context.mounted) {
        _showSnack(context, 'Could not request SMS permission.');
      }
      return false;
    }
  }

  /// Opens the system app settings page for this app (Android only).
  static Future<void> openSystemSettings() async {
    if (!_isAndroid) return;
    try {
      await openAppSettings();
    } catch (e) {
      debugPrint('openSystemSettings error: $e');
    }
  }

  static String sanitizePhone(String raw) {
    final trimmed = raw.trim();
    // Keep digits and a leading + only.
    final buf = StringBuffer();
    for (var i = 0; i < trimmed.length; i++) {
      final ch = trimmed[i];
      if (i == 0 && ch == '+') {
        buf.write(ch);
        continue;
      }
      if (ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57) buf.write(ch);
    }
    return buf.toString();
  }

  /// Sends an SOS SMS to the [phone] with a message that includes the [userName].
  /// Returns true when the message dispatch succeeds on the device.
  static Future<bool> sendSos({
    required BuildContext context,
    required String phone,
    required String userName,
    bool showFeedback = true,
    bool checkPermission = true,
  }) async {
    final cleanPhone = sanitizePhone(phone);
    final message = 'EMERGENCY: $userName needs help! She has activated the SafeHer SOS alert. Please check on her immediately.';

    if (!_isAndroid) {
      debugPrint('sendSos: Skipped - Platform is not Android.');
      if (showFeedback && context.mounted) {
        _showSnack(context, 'SOS works on Android devices only.');
      }
      return false;
    }

    try {
      debugPrint('Attempting to send SOS to $cleanPhone...');
      // Ensure permission before attempting to send
      final permitted = checkPermission ? await ensureSmsPermission(context) : true;
      if (permitted) {
        try {
          final dynamic result = await _channel.invokeMethod('sendSms', {
            'phone': cleanPhone,
            'message': message,
          });
          final bool ok = result == true;
          if (ok) {
            debugPrint('SOS message successfully sent to $cleanPhone');
            if (showFeedback && context.mounted) _showSnack(context, 'SOS alert sent.');
            return true;
          }
          debugPrint('sendSms returned false, will try composer fallback');
        } on PlatformException catch (e) {
          debugPrint('sendSos native send failed: ${e.code} - ${e.message}');
        } catch (e) {
          debugPrint('sendSos native send error: $e');
        }
      } else {
        debugPrint('SMS permission not granted, trying composer fallback');
      }

      // Fallback 1: Native SMS composer (no permission needed)
      try {
        final dynamic composed = await _channel.invokeMethod('composeSms', {
          'phone': cleanPhone,
          'message': message,
        });
        if (composed == true) return true;
      } on MissingPluginException {
        debugPrint('sendSos: Native channel missing, trying url_launcher fallback');
      } catch (e) {
        debugPrint('sendSos compose fallback error: $e');
      }

      // Fallback 2: open SMS composer via URL launcher (universal fallback)
      try {
        final uri = Uri.parse('sms:$cleanPhone?body=${Uri.encodeComponent(message)}');
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri);
          debugPrint('SOS opened in SMS composer via url_launcher');
          return true;
        }
      } catch (e) {
        debugPrint('sendSos url_launcher fallback error: $e');
      }

      if (showFeedback && context.mounted) {
        _showSnack(context, 'Could not send SOS. Please try calling your guardian.');
      }
      return false;
    } catch (e) {
      debugPrint('sendSos error: $e');
      return false;
    }
  }

  /// Sends a cancellation SMS to the [phone] notifying that [userName] is safe.
  static Future<bool> sendCancellation({
    required BuildContext context,
    required String phone,
    required String userName,
  }) async {
    final cleanPhone = sanitizePhone(phone);
    final message = 'STATUS UPDATE: $userName is safe. The SOS alert has been cancelled.';

    if (!_isAndroid) {
      if (context.mounted) _showSnack(context, 'Cancellation works on Android devices only.');
      return false;
    }

    try {
      final permitted = await ensureSmsPermission(context);
      if (permitted) {
        try {
          final dynamic result = await _channel.invokeMethod('sendSms', {
            'phone': cleanPhone,
            'message': message,
          });
          if (result == true) {
            if (context.mounted) _showSnack(context, 'Cancellation sent.');
            return true;
          }
        } catch (e) {
          debugPrint('sendCancellation native send error: $e');
        }
      }

      // Fallback 1: Native SMS composer
      try {
        final dynamic composed = await _channel.invokeMethod('composeSms', {
          'phone': cleanPhone,
          'message': message,
        });
        if (composed == true) return true;
      } catch (e) {
        debugPrint('sendCancellation compose fallback error: $e');
      }

      // Fallback 2: url_launcher
      try {
        final uri = Uri.parse('sms:$cleanPhone?body=${Uri.encodeComponent(message)}');
        if (await canLaunchUrl(uri)) {
          await launchUrl(uri);
          return true;
        }
      } catch (e) {
        debugPrint('sendCancellation url_launcher fallback error: $e');
      }

      if (context.mounted) _showSnack(context, 'Could not send cancellation.');
      return false;
    } catch (e) {
      debugPrint('sendCancellation error: $e');
      return false;
    }
  }

  /// Sends one SOS message to each phone in [phones]. Ensures permission once,
  /// then dispatches messages silently (no per-number snackbars). Shows a
  /// final summary snackbar when done.
  static Future<void> sendSosBulk({
    required BuildContext context,
    required List<String> phones,
    required String userName,
  }) async {
    if (phones.isEmpty) {
      if (context.mounted) _showSnack(context, 'No guardian phone numbers found.');
      return;
    }

    // Prioritize automatic silent sending on Android.
    // 1) Try to ensure permission and send silently to all numbers.
    // 2) If permission is not granted or all silent sends fail, fall back to composer.
    final permitted = await ensureSmsPermission(context);
    int success = 0;

    if (permitted) {
      for (final p in phones) {
        final ok = await sendSos(
          context: context,
          phone: p,
          userName: userName,
          showFeedback: false,
          checkPermission: false,
        );
        if (ok) success++;
      }

      if (success > 0) {
        if (context.mounted) {
          _showSnack(context, 'SOS sent to $success guardian${success == 1 ? '' : 's'} automatically.');
        }
        return;
      }
    }

    // Fall back to opening the SMS composer with recipients prefilled.
    final composed = await _composeMany(context: context, phones: phones, userName: userName);
    if (composed) return;

    if (context.mounted) {
      _showSnack(context, 'Failed to initiate SOS.');
    }
  }

  /// final summary snackbar when done.
  static Future<void> sendCancellationBulk({
    required BuildContext context,
    required List<String> phones,
    required String userName,
  }) async {
    if (phones.isEmpty) {
      if (context.mounted) _showSnack(context, 'No guardian phone numbers found.');
      return;
    }

    final permitted = await ensureSmsPermission(context);
    int success = 0;

    if (permitted) {
      for (final p in phones) {
        final ok = await sendCancellation(
          context: context,
          phone: p,
          userName: userName,
        );
        if (ok) success++;
      }
    }

    if (success > 0) {
      if (context.mounted) {
        _showSnack(context, 'Safe notification sent to $success guardian${success == 1 ? '' : 's'}.');
      }
      return;
    }
    
    if (context.mounted) {
      _showSnack(context, 'Failed to send safe notification.');
    }
  }

  /// Tries to open a single SMS composer addressed to multiple recipients.
  /// Returns true if the composer could be opened.
  static Future<bool> _composeMany({
    required BuildContext context,
    required List<String> phones,
    required String userName,
  }) async {
    if (!_isAndroid) return false;
    try {
      final cleaned = phones.map(sanitizePhone).where((p) => p.isNotEmpty).toList();
      if (cleaned.isEmpty) return false;
      final recipients = cleaned.join(';'); // Android accepts semicolon-separated recipients
      final message = 'EMERGENCY: $userName needs help! She has activated the SafeHer SOS alert. Please check on her immediately.';
      // Try native compose first (single recipient). If multiple, use url_launcher smsto
      if (cleaned.length == 1) {
        try {
          final dynamic r = await _channel.invokeMethod('composeSms', {
            'phone': cleaned.first,
            'message': message,
          });
          if (r == true) return true;
        } catch (_) {}
      }
      final uri = Uri.parse('smsto:$recipients?body=${Uri.encodeComponent(message)}');
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
        return true;
      }
    } catch (e) {
      debugPrint('_composeMany error: $e');
    }
    return false;
  }

  static void _showSnack(BuildContext context, String msg) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}
