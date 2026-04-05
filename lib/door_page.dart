// Copyright (C) 2026 Toit contributors.

import 'package:flutter/material.dart';

import 'aptus_client.dart';

class DoorPage extends StatefulWidget {
  final AptusClient client;
  final VoidCallback onLogout;
  final List<Door> initialDoors;
  final Future<void> Function(List<Door>)? onDoorsLoaded;

  const DoorPage({
    super.key,
    required this.client,
    required this.onLogout,
    this.initialDoors = const [],
    this.onDoorsLoaded,
  });

  @override
  State<DoorPage> createState() => _DoorPageState();
}

class _DoorPageState extends State<DoorPage> {
  List<Door>? _doors;
  String? _error;
  bool _loading = false;
  final _unlocking = <String>{};

  @override
  void initState() {
    super.initState();
    if (widget.initialDoors.isNotEmpty) {
      _doors = widget.initialDoors;
      _refreshInBackground();
    } else {
      _loadDoors();
    }
  }

  /// Merges a fresh door list from the server with the current local order.
  /// Doors that still exist keep their position; new doors are appended.
  List<Door> _mergeWithLocalOrder(List<Door> fresh) {
    final current = _doors ?? const <Door>[];
    final byKey = {for (final d in fresh) _doorKey(d): d};
    final merged = <Door>[];
    for (final d in current) {
      final key = _doorKey(d);
      final match = byKey.remove(key);
      if (match != null) merged.add(match);
    }
    merged.addAll(byKey.values);
    return merged;
  }

  Future<void> _refreshInBackground() async {
    try {
      final fresh = await widget.client.getDoors();
      if (!mounted) return;
      final merged = _mergeWithLocalOrder(fresh);
      setState(() => _doors = merged);
      await widget.onDoorsLoaded?.call(merged);
    } catch (_) {
      // Ignore — cached doors are still shown.
    }
  }

  Future<void> _loadDoors() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final fresh = await widget.client.getDoors();
      final merged = _mergeWithLocalOrder(fresh);
      setState(() {
        _doors = merged;
        _loading = false;
      });
      await widget.onDoorsLoaded?.call(merged);
    } catch (e) {
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _onReorder(int oldIndex, int newIndex) async {
    final doors = List<Door>.from(_doors ?? const []);
    if (newIndex > oldIndex) newIndex -= 1;
    final item = doors.removeAt(oldIndex);
    doors.insert(newIndex, item);
    setState(() => _doors = doors);
    await widget.onDoorsLoaded?.call(doors);
  }

  Future<void> _unlockEntrance(Door door) async {
    setState(() => _unlocking.add(door.id));
    try {
      final status = await widget.client.unlockEntranceDoor(door.id);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(status),
            backgroundColor: Colors.green.shade700,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error: $e'),
            backgroundColor: Colors.red.shade700,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _unlocking.remove(door.id));
    }
  }

  Future<void> _unlockDoorman() async {
    setState(() => _unlocking.add('doorman'));
    try {
      final result =
          await widget.client.unlockDoormanLock(widget.client.password);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result),
            backgroundColor: Colors.green.shade700,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text('Error: $e'),
              backgroundColor: Colors.red.shade700),
        );
      }
    } finally {
      if (mounted) setState(() => _unlocking.remove('doorman'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Aptus Door'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _loadDoors,
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: widget.onLogout,
          ),
        ],
      ),
      body: _buildBody(),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget? _buildBottomBar() {
    final doors = _doors ?? const [];
    if (doors.isEmpty) return null;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            for (final door in doors) ...[
              _buildQuickButton(door),
              const SizedBox(width: 8),
            ],
          ]..removeLast(),
        ),
      ),
    );
  }

  Widget _buildQuickButton(Door door) {
    final isUnlocking = _unlocking.contains(door.id);
    final color = _colorFor(door);
    final onColor = _onColorFor(color);
    final isDoorman = door.type == DoorType.doorman;
    final icon = isDoorman ? Icons.home_outlined : Icons.door_front_door_outlined;

    return SizedBox(
      width: 64,
      height: 64,
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: color,
          foregroundColor: onColor,
          padding: EdgeInsets.zero,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        onPressed: isUnlocking
            ? null
            : (isDoorman ? _unlockDoorman : () => _unlockEntrance(door)),
        child: isUnlocking
            ? SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2, color: onColor),
              )
            : Icon(icon, size: 32),
      ),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline,
                size: 48, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: 16),
            Text(_error!, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: _loadDoors, child: const Text('Retry')),
          ],
        ),
      );
    }

    final doors = _doors ?? const [];
    if (doors.isEmpty) {
      return const Center(child: Text('No doors found'));
    }

    return ReorderableListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: doors.length,
      onReorder: _onReorder,
      buildDefaultDragHandles: false,
      itemBuilder: (context, index) {
        final door = doors[index];
        return Padding(
          key: ValueKey(_doorKey(door)),
          padding: const EdgeInsets.only(bottom: 16),
          child: _buildDoorCard(door, index),
        );
      },
    );
  }

  Widget _buildDoorCard(Door door, int index) {
    final isUnlocking = _unlocking.contains(door.id);
    final color = _colorFor(door);
    final onColor = _onColorFor(color);
    final isDoorman = door.type == DoorType.doorman;
    final icon = isDoorman ? Icons.home_outlined : Icons.door_front_door_outlined;

    return Card(
      color: color,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 32, color: onColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    door.name,
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(color: onColor),
                  ),
                ),
                ReorderableDragStartListener(
                  index: index,
                  child: Icon(Icons.drag_handle, color: onColor),
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              height: 48,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: onColor,
                  foregroundColor: color,
                ),
                onPressed: isUnlocking
                    ? null
                    : (isDoorman ? _unlockDoorman : () => _unlockEntrance(door)),
                icon: isUnlocking
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: color),
                      )
                    : const Icon(Icons.lock_open),
                label: const Text('Unlock door'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // A stable key for a door across fetches.
  String _doorKey(Door door) => '${door.type.name}_${door.id}';

  /// Deterministic background color derived from the door key.
  Color _colorFor(Door door) {
    final hash = _doorKey(door).hashCode;
    return _palette[hash.abs() % _palette.length];
  }

  /// Pick a readable foreground color for a given background.
  Color _onColorFor(Color background) {
    return background.computeLuminance() > 0.5 ? Colors.black : Colors.white;
  }

  static const _palette = <Color>[
    Color(0xFF1E88E5), // blue
    Color(0xFF43A047), // green
    Color(0xFFE53935), // red
    Color(0xFFFB8C00), // orange
    Color(0xFF8E24AA), // purple
    Color(0xFF00ACC1), // cyan
    Color(0xFFFDD835), // yellow
    Color(0xFF6D4C41), // brown
  ];
}
