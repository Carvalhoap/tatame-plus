import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

class AnnualAttendanceFlag extends StatefulWidget {
  final String academyId;
  final String studentId;

  const AnnualAttendanceFlag({
    super.key,
    required this.academyId,
    required this.studentId,
  });

  @override
  State<AnnualAttendanceFlag> createState() => _AnnualAttendanceFlagState();
}

class _AnnualAttendanceFlagState extends State<AnnualAttendanceFlag>
    with WidgetsBindingObserver {
  Timer? _timer;
  int? _position;
  int? _year;
  int _request = 0;

  int get _currentYear =>
      DateTime.now().toUtc().subtract(const Duration(hours: 3)).year;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_year != null && _year != _currentYear && mounted) {
        setState(() => _position = null);
      }
      _load();
    });
  }

  @override
  void didUpdateWidget(covariant AnnualAttendanceFlag oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.studentId != widget.studentId ||
        oldWidget.academyId != widget.academyId) {
      _position = null;
      _year = null;
      _load();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_year != _currentYear && mounted) {
        setState(() => _position = null);
      }
      _load();
    }
  }

  Future<void> _load() async {
    if (WidgetsBinding.instance.lifecycleState != null &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    final request = ++_request;
    try {
      final response =
          await FirebaseFunctions.instanceFor(
            region: 'southamerica-east1',
          ).httpsCallable('getAnnualAttendanceRank').call({
            'academyId': widget.academyId,
            'studentId': widget.studentId,
          });
      final data = Map<String, dynamic>.from(response.data as Map);
      final position = data['position'];
      final year = data['year'];
      if (!mounted || request != _request) {
        return;
      }
      setState(() {
        _year = year is num ? year.toInt() : null;
        _position = position is num && position > 0 && _year == _currentYear
            ? position.toInt()
            : null;
      });
    } catch (error) {
      debugPrint('Falha ao consultar posição anual: $error');
      if (mounted && request == _request) {
        setState(() => _position = null);
      }
    }
  }

  @override
  void dispose() {
    _request++;
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_position == null || _year != _currentYear) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Center(
        child: Semantics(
          label: '$_positionº lugar',
          excludeSemantics: true,
          child: ClipPath(
            clipper: _FlagClipper(),
            child: Container(
              width: 220,
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 34),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [Color(0xFFB71C1C), Color(0xFF720E0E)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                border: Border(
                  top: BorderSide(color: Color(0xFFE9BE64), width: 5),
                  left: BorderSide(color: Color(0xFFE9BE64), width: 3),
                  right: BorderSide(color: Color(0xFFE9BE64), width: 3),
                ),
              ),
              child: Text(
                '$_positionº lugar',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFFFFDE94),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FlagClipper extends CustomClipper<Path> {
  @override
  Path getClip(Size size) => Path()
    ..moveTo(0, 0)
    ..lineTo(size.width, 0)
    ..lineTo(size.width, size.height)
    ..lineTo(size.width / 2, size.height - 16)
    ..lineTo(0, size.height)
    ..close();

  @override
  bool shouldReclip(covariant _FlagClipper oldClipper) => false;
}
