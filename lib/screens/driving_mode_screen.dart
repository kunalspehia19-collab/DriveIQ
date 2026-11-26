import 'package:flutter/material.dart';
import '../services/trip_export_service.dart';

// Model definition with JSON persistence support and AI eco telemetry
class TripLog {
  final String id;
  final String date;
  final String duration;
  final String distance;
  final String avgSpeed;
  final int? overallScore;
  final int? accelerationScore;
  final int? brakingScore;
  final int? corneringScore;
  final int? speedScore;
  final int? harshBrakingCount;
  final int? hardAccelerationCount;
  final int? sharpTurnCount;
  final int? overspeedSeconds;
  final String? safetyLevel;
  final double? fuelSavedLiters;
  final double? co2SavedKg;

  TripLog({
    required this.id,
    required this.date,
    required this.duration,
    required this.distance,
    required this.avgSpeed,
    this.overallScore,
    this.accelerationScore,
    this.brakingScore,
    this.corneringScore,
    this.speedScore,
    this.harshBrakingCount,
    this.hardAccelerationCount,
    this.sharpTurnCount,
    this.overspeedSeconds,
    this.safetyLevel,
    this.fuelSavedLiters,
    this.co2SavedKg,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'duration': duration,
        'distance': distance,
        'avgSpeed': avgSpeed,
        'overallScore': overallScore,
        'accelerationScore': accelerationScore,
        'brakingScore': brakingScore,
        'corneringScore': corneringScore,
        'speedScore': speedScore,
        'harshBrakingCount': harshBrakingCount,
        'hardAccelerationCount': hardAccelerationCount,
        'sharpTurnCount': sharpTurnCount,
        'overspeedSeconds': overspeedSeconds,
        'safetyLevel': safetyLevel,
        'fuelSavedLiters': fuelSavedLiters,
        'co2SavedKg': co2SavedKg,
      };

  factory TripLog.fromJson(Map<String, dynamic> json) => TripLog(
        id: json['id'] ?? '',
        date: json['date'] ?? '',
        duration: json['duration'] ?? '',
        distance: json['distance'] ?? '',
        avgSpeed: json['avgSpeed'] ?? '',
        overallScore: json['overallScore'] as int?,
        accelerationScore: json['accelerationScore'] as int?,
        brakingScore: json['brakingScore'] as int?,
        corneringScore: json['corneringScore'] as int?,
        speedScore: json['speedScore'] as int?,
        harshBrakingCount: json['harshBrakingCount'] as int?,
        hardAccelerationCount: json['hardAccelerationCount'] as int?,
        sharpTurnCount: json['sharpTurnCount'] as int?,
        overspeedSeconds: json['overspeedSeconds'] as int?,
        safetyLevel: json['safetyLevel'] as String?,
        fuelSavedLiters: (json['fuelSavedLiters'] as num?)?.toDouble(),
        co2SavedKg: (json['co2SavedKg'] as num?)?.toDouble(),
      );
}

class DrivingModeScreen extends StatefulWidget {
  final List<TripLog> tripLogs;
  final List<TripLog> trashedTrips;
  final Function(List<String>) onMoveToTrash;
  final Function(List<String>) onRestoreFromTrash;
  final Function(List<String>) onPermanentDelete;
  final String userName;

  const DrivingModeScreen({
    super.key,
    required this.tripLogs,
    required this.trashedTrips,
    required this.onMoveToTrash,
    required this.onRestoreFromTrash,
    required this.onPermanentDelete,
    this.userName = 'Driver',
  });

  @override
  State<DrivingModeScreen> createState() => _DrivingModeScreenState();
}

class _DrivingModeScreenState extends State<DrivingModeScreen> {
  final Set<String> _selectedTripIds = {};
  bool _isSelectionMode = false;

  void _toggleSelection(String id) {
    setState(() {
      if (_selectedTripIds.contains(id)) {
        _selectedTripIds.remove(id);
        if (_selectedTripIds.isEmpty) {
          _isSelectionMode = false;
        }
      } else {
        _selectedTripIds.add(id);
        _isSelectionMode = true;
      }
    });
  }

  void _moveToTrashSelected() {
    if (_selectedTripIds.isNotEmpty) {
      final count = _selectedTripIds.length;
      widget.onMoveToTrash(_selectedTripIds.toList());
      
      // Clear pending alerts and show floating 2-second alert
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$count trip log(s) moved to Trash.',
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          backgroundColor: const Color(0xFFFF9800),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          duration: const Duration(seconds: 2),
          action: SnackBarAction(
            label: 'View Trash',
            textColor: Colors.black,
            onPressed: _openTrashModal,
          ),
        ),
      );

      setState(() {
        _selectedTripIds.clear();
        _isSelectionMode = false;
      });
    }
  }

  void _exitSelectionMode() {
    setState(() {
      _selectedTripIds.clear();
      _isSelectionMode = false;
    });
  }

  void _openTrashModal() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0D1322),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return DraggableScrollableSheet(
              initialChildSize: 0.75,
              minChildSize: 0.4,
              maxChildSize: 0.95,
              expand: false,
              builder: (_, scrollController) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.shade700,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.delete_outline, color: Color(0xFFFF9800), size: 24),
                              const SizedBox(width: 8),
                              const Text(
                                'Trash Bin',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFF9800).withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${widget.trashedTrips.length}',
                                  style: const TextStyle(
                                    color: Color(0xFFFF9800),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                  ),
                                ),
                              )
                            ],
                          ),
                          if (widget.trashedTrips.isNotEmpty)
                            TextButton(
                              onPressed: () {
                                final allIds = widget.trashedTrips.map((e) => e.id).toList();
                                widget.onPermanentDelete(allIds);
                                setModalState(() {});
                                Navigator.pop(modalContext);
                                ScaffoldMessenger.of(context).clearSnackBars();
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: const Text('Trash emptied permanently.'),
                                    backgroundColor: Colors.redAccent,
                                    behavior: SnackBarBehavior.floating,
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                    margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                    duration: const Duration(seconds: 2),
                                  ),
                                );
                              },
                              child: const Text('Empty All', style: TextStyle(color: Colors.redAccent)),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Items here can be restored back to your logs or deleted forever.',
                        style: TextStyle(color: Colors.grey, fontSize: 12),
                      ),
                      const Divider(height: 24, color: Colors.white12),
                      Expanded(
                        child: widget.trashedTrips.isEmpty
                            ? const Center(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.delete_sweep_outlined, size: 50, color: Colors.grey),
                                    SizedBox(height: 12),
                                    Text(
                                      'Trash is Empty',
                                      style: TextStyle(color: Colors.grey, fontSize: 16, fontWeight: FontWeight.bold),
                                    ),
                                  ],
                                ),
                              )
                            : ListView.builder(
                                controller: scrollController,
                                itemCount: widget.trashedTrips.length,
                                itemBuilder: (context, index) {
                                  final trip = widget.trashedTrips[index];
                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 12),
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF17212B),
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                                    ),
                                    child: Row(
                                      children: [
                                        CircleAvatar(
                                          backgroundColor: const Color(0xFFFF9800).withValues(alpha: 0.15),
                                          child: const Icon(Icons.history, color: Color(0xFFFF9800), size: 20),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                trip.date,
                                                style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                '${trip.distance} • ${trip.duration} • ${trip.avgSpeed}',
                                                style: const TextStyle(color: Colors.grey, fontSize: 11),
                                              ),
                                            ],
                                          ),
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.restore, color: Color(0xFF00E5FF)),
                                          tooltip: 'Restore Trip',
                                          onPressed: () {
                                            widget.onRestoreFromTrash([trip.id]);
                                            setModalState(() {});
                                            ScaffoldMessenger.of(context).clearSnackBars();
                                            ScaffoldMessenger.of(context).showSnackBar(
                                              SnackBar(
                                                content: const Text('Trip restored successfully!'),
                                                backgroundColor: const Color(0xFF00E5FF),
                                                behavior: SnackBarBehavior.floating,
                                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                                duration: const Duration(seconds: 2),
                                              ),
                                            );
                                          },
                                        ),
                                        IconButton(
                                          icon: const Icon(Icons.delete_forever, color: Colors.redAccent),
                                          tooltip: 'Delete Permanently',
                                          onPressed: () {
                                            widget.onPermanentDelete([trip.id]);
                                            setModalState(() {});
                                          },
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  void _showExportBottomSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF101726),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (bottomSheetContext) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 24.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Export Trip Logs',
              style: TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              tileColor: const Color(0xFF17212B),
              leading: const Icon(Icons.table_chart_outlined, color: Color(0xFF00E5FF)),
              title: const Text('Export as CSV (Excel)', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              subtitle: const Text('Share or save spreadsheet file', style: TextStyle(color: Colors.grey, fontSize: 12)),
              onTap: () {
                Navigator.pop(bottomSheetContext);
                TripExportService.exportToCsv(widget.tripLogs);
              },
            ),
            const SizedBox(height: 12),
            ListTile(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              tileColor: const Color(0xFF17212B),
              leading: const Icon(Icons.picture_as_pdf_outlined, color: Colors.redAccent),
              title: const Text('Export as PDF Document', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
              subtitle: const Text('Generate clean printable trip report', style: TextStyle(color: Colors.grey, fontSize: 12)),
              onTap: () {
                Navigator.pop(bottomSheetContext);
                TripExportService.exportToPdf(widget.tripLogs, widget.userName);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isSelectionMode
              ? '${_selectedTripIds.length} Selected'
              : 'Driving Mode & Trip History',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        backgroundColor: const Color(0xFF080C16),
        centerTitle: true,
        leading: _isSelectionMode
            ? IconButton(
                icon: const Icon(Icons.close),
                onPressed: _exitSelectionMode,
                tooltip: 'Cancel Selection',
              )
            : null,
        actions: [
          // Trash Button
          if (!_isSelectionMode)
            Stack(
              alignment: Alignment.center,
              children: [
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: Color(0xFFFF9800)),
                  tooltip: 'View Trash',
                  onPressed: _openTrashModal,
                ),
                if (widget.trashedTrips.isNotEmpty)
                  Positioned(
                    right: 8,
                    top: 10,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: const BoxDecoration(
                        color: Color(0xFFFF9800),
                        shape: BoxShape.circle,
                      ),
                      constraints: const BoxConstraints(minWidth: 14, minHeight: 14),
                      child: Text(
                        '${widget.trashedTrips.length}',
                        style: const TextStyle(color: Colors.black, fontSize: 9, fontWeight: FontWeight.bold),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
              ],
            ),

          // Export Button
          if (!_isSelectionMode && widget.tripLogs.isNotEmpty)
            IconButton(
              icon: const Icon(Icons.file_download_outlined, color: Color(0xFF00E5FF)),
              tooltip: 'Export Trips',
              onPressed: _showExportBottomSheet,
            ),

          // Move to Trash Action
          if (_isSelectionMode)
            IconButton(
              icon: const Icon(Icons.delete, color: Color(0xFFFF9800)),
              onPressed: _moveToTrashSelected,
              tooltip: 'Move to Trash',
            ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Recorded Driving Logs',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                  ),
                ),
                if (widget.tripLogs.isNotEmpty && !_isSelectionMode)
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _isSelectionMode = true;
                      });
                    },
                    icon: const Icon(Icons.select_all, size: 18, color: Color(0xFF00E5FF)),
                    label: const Text(
                      'Select',
                      style: TextStyle(color: Color(0xFF00E5FF)),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 15),
            Expanded(
              child: widget.tripLogs.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24.0),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Container(
                              height: 80,
                              width: 80,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF101726),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.08),
                                ),
                              ),
                              child: const Icon(
                                Icons.route_outlined,
                                size: 40,
                                color: Colors.grey,
                              ),
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'No Trips Recorded Yet',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Start and complete a trip from the Home dashboard to view your logged speed, distance, and duration here.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: Colors.grey,
                                fontSize: 13,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  : ListView.builder(
                      itemCount: widget.tripLogs.length,
                      itemBuilder: (context, index) {
                        final trip = widget.tripLogs[index];
                        final isSelected = _selectedTripIds.contains(trip.id);

                        return GestureDetector(
                          onLongPress: () => _toggleSelection(trip.id),
                          onTap: () {
                            if (_isSelectionMode) {
                              _toggleSelection(trip.id);
                            }
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? const Color(0xFF1E2B45)
                                  : const Color(0xFF101726),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: isSelected
                                    ? const Color(0xFF00E5FF)
                                    : Colors.white.withValues(alpha: 0.08),
                                width: isSelected ? 1.5 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                if (_isSelectionMode)
                                  Checkbox(
                                    value: isSelected,
                                    activeColor: const Color(0xFF00E5FF),
                                    checkColor: Colors.black,
                                    onChanged: (_) => _toggleSelection(trip.id),
                                  )
                                else
                                  CircleAvatar(
                                    backgroundColor:
                                        const Color(0xFF00E5FF).withValues(alpha: 0.15),
                                    child: const Icon(
                                      Icons.directions_car,
                                      color: Color(0xFF00E5FF),
                                    ),
                                  ),
                                const SizedBox(width: 15),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        trip.date,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: Colors.white,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Duration: ${trip.duration}  •  Avg: ${trip.avgSpeed}',
                                        style: const TextStyle(
                                          color: Colors.grey,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(
                                      trip.distance,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 16,
                                        color: Color(0xFF00E5FF),
                                      ),
                                    ),
                                    if (trip.overallScore != null) ...[
                                      const SizedBox(height: 4),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: (trip.overallScore! >= 80
                                                  ? const Color(0xFF00E676)
                                                  : Colors.orangeAccent)
                                              .withValues(alpha: 0.15),
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(
                                            color: (trip.overallScore! >= 80
                                                    ? const Color(0xFF00E676)
                                                    : Colors.orangeAccent)
                                                .withValues(alpha: 0.4),
                                          ),
                                        ),
                                        child: Text(
                                          'Score: ${trip.overallScore}',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                            color: trip.overallScore! >= 80
                                                ? const Color(0xFF00E676)
                                                : Colors.orangeAccent,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}