import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:safeher/services/fake_call_service.dart';

/// Fake police call screen that mimics a real Android phone call UI.
class FakeCallScreen extends StatefulWidget {
  final String userName;
  
  const FakeCallScreen({super.key, required this.userName});

  @override
  State<FakeCallScreen> createState() => _FakeCallScreenState();
}

class _FakeCallScreenState extends State<FakeCallScreen> with TickerProviderStateMixin {
  bool _isRinging = true;
  bool _isConnected = false;
  int _callDuration = 0;
  Timer? _ringTimer;
  Timer? _durationTimer;
  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1000),
    )..repeat(reverse: true);

    _startRinging();
  }

  void _startRinging() {
    _ringTimer = Timer(const Duration(seconds: 3), () {
      // Auto-answer after 3 seconds for demo, or wait for user to pick up
    });
  }

  void _answerCall() {
    _ringTimer?.cancel();
    setState(() {
      _isRinging = false;
      _isConnected = true;
    });

    _durationTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        setState(() => _callDuration++);
      }
    });

    FakeCallService.instance.setCompletionHandler(() {
      // Speech completed
    });
    FakeCallService.instance.speak(widget.userName);
  }

  void _endCall() {
    FakeCallService.instance.stop();
    _ringTimer?.cancel();
    _durationTimer?.cancel();
    Navigator.of(context).pop();
  }

  String _formatDuration(int seconds) {
    final minutes = seconds ~/ 60;
    final secs = seconds % 60;
    return '${minutes.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _ringTimer?.cancel();
    _durationTimer?.cancel();
    _pulseController.dispose();
    FakeCallService.instance.stop();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1A1A2E),
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 60),
            // Police badge icon
            Container(
              width: 120,
              height: 120,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.blue.shade800,
                boxShadow: [
                  BoxShadow(
                    color: Colors.blue.withValues(alpha: 0.3),
                    blurRadius: 30,
                    spreadRadius: 10,
                  ),
                ],
              ),
              child: const Icon(
                Icons.local_police,
                size: 60,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 30),
            // Caller name
            const Text(
              '100',
              style: TextStyle(
                fontSize: 48,
                fontWeight: FontWeight.bold,
                color: Colors.white,
                letterSpacing: 8,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Police Emergency',
              style: TextStyle(
                fontSize: 18,
                color: Colors.white70,
              ),
            ),
            const SizedBox(height: 20),
            // Call status
            AnimatedBuilder(
              animation: _pulseController,
              builder: (context, child) {
                return Text(
                  _isRinging
                      ? 'Incoming call...'
                      : _isConnected
                          ? _formatDuration(_callDuration)
                          : 'Connecting...',
                  style: TextStyle(
                    fontSize: 16,
                    color: _isRinging
                        ? Colors.green.withValues(alpha: 0.5 + _pulseController.value * 0.5)
                        : Colors.white60,
                  ),
                );
              },
            ),
            const Spacer(),
            // Call actions
            if (_isRinging) ...[
              // Incoming call UI
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  // Decline
                  _CallActionButton(
                    icon: Icons.call_end,
                    color: Colors.red,
                    label: 'Decline',
                    onTap: _endCall,
                  ),
                  // Answer
                  _CallActionButton(
                    icon: Icons.call,
                    color: Colors.green,
                    label: 'Answer',
                    onTap: _answerCall,
                    isPulsing: true,
                    pulseController: _pulseController,
                  ),
                ],
              ),
            ] else ...[
              // Connected call UI
              Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _SmallActionButton(
                        icon: Icons.mic_off,
                        label: 'Mute',
                        onTap: () {},
                      ),
                      _SmallActionButton(
                        icon: Icons.dialpad,
                        label: 'Keypad',
                        onTap: () {},
                      ),
                      _SmallActionButton(
                        icon: Icons.volume_up,
                        label: 'Speaker',
                        onTap: () {},
                        isActive: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 40),
                  // End call button
                  _CallActionButton(
                    icon: Icons.call_end,
                    color: Colors.red,
                    label: 'End Call',
                    onTap: _endCall,
                    size: 70,
                  ),
                ],
              ),
            ],
            const SizedBox(height: 60),
          ],
        ),
      ),
    );
  }
}

class _CallActionButton extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;
  final double size;
  final bool isPulsing;
  final AnimationController? pulseController;

  const _CallActionButton({
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
    this.size = 65,
    this.isPulsing = false,
    this.pulseController,
  });

  @override
  Widget build(BuildContext context) {
    Widget button = GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color,
              boxShadow: [
                BoxShadow(
                  color: color.withValues(alpha: 0.4),
                  blurRadius: 15,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Icon(icon, color: Colors.white, size: size * 0.5),
          ),
          const SizedBox(height: 10),
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 14),
          ),
        ],
      ),
    );

    if (isPulsing && pulseController != null) {
      return AnimatedBuilder(
        animation: pulseController!,
        builder: (context, child) {
          return Transform.scale(
            scale: 1.0 + pulseController!.value * 0.1,
            child: button,
          );
        },
      );
    }

    return button;
  }
}

class _SmallActionButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool isActive;

  const _SmallActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.isActive = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 55,
            height: 55,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isActive ? Colors.white24 : Colors.white12,
            ),
            child: Icon(
              icon,
              color: isActive ? Colors.blue : Colors.white70,
              size: 26,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            label,
            style: TextStyle(
              color: isActive ? Colors.blue : Colors.white60,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}
