import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:table_calendar/table_calendar.dart';

import '../views/report_screen.dart';

// Class DailyTripData và PairedTrip không đổi
class DailyTripData {
  final DateTime date;
  final List<PairedTrip> pairedTrips;
  final int totalDistanceMeters;

  DailyTripData({
    required this.date,
    required this.pairedTrips,
    required this.totalDistanceMeters,
  });

  String get totalDistanceKm => (totalDistanceMeters / 1000).toStringAsFixed(1);
}

class PairedTrip {
  final Map<String, dynamic> toTrip;
  final Map<String, dynamic>? returnTrip;

  PairedTrip({required this.toTrip, this.returnTrip});
}


class TripHistoryScreen extends StatefulWidget {
  final String vehicleId;
  final String vehicleName;
  final DateTime? initialDate; // Nhận ngày ban đầu để ghi nhớ trạng thái

  const TripHistoryScreen({
    super.key,
    required this.vehicleId,
    required this.vehicleName,
    this.initialDate,
  });

  @override
  State<TripHistoryScreen> createState() => _TripHistoryScreenState();
}

class _TripHistoryScreenState extends State<TripHistoryScreen> {
  List<DailyTripData> _allTripsInMonth = [];
  bool _isLoading = true;
  late DateTime _focusedDay;
  // Sử dụng Set để lưu nhiều ngày được chọn
  final Set<DateTime> _selectedDays = {};

  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    // Sử dụng ngày được truyền vào hoặc ngày hiện tại
    _focusedDay = widget.initialDate ?? DateTime.now();

    // Thêm ngày ban đầu vào danh sách chọn
    if (widget.initialDate != null) {
      _selectedDays.add(DateUtils.dateOnly(widget.initialDate!));
    } else {
      _selectedDays.add(DateUtils.dateOnly(DateTime.now()));
    }

    initializeDateFormatting('vi_VN', null).then((_) {
      _fetchDataForMonth(_focusedDay);
    });
    _searchController.addListener(() {
      setState(() {});
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _fetchDataForMonth(DateTime month) async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
    });

    final startOfMonth = DateTime(month.year, month.month, 1);
    final endOfMonth = DateTime(month.year, month.month + 1, 0, 23, 59, 59);

    // Thay đổi truy vấn Firestore để sắp xếp theo startTime giảm dần trước
    final snapshot = await FirebaseFirestore.instance
        .collection('trip_history')
        .where('vehicleId', isEqualTo: widget.vehicleId)
        .where('startTime', isGreaterThanOrEqualTo: startOfMonth)
        .where('startTime', isLessThanOrEqualTo: endOfMonth)
        .orderBy('startTime', descending: true)
        .get();

    final allTripDocs = snapshot.docs;
    final Map<DateTime, List<Map<String, dynamic>>> tripsGroupedByDay = {};
    for (final doc in allTripDocs) {
      final tripData = doc.data();
      final startTime = (tripData['startTime'] as Timestamp).toDate();
      final dayKey = DateUtils.dateOnly(startTime); // Chuẩn hóa ngày
      tripsGroupedByDay.putIfAbsent(dayKey, () => []);
      tripsGroupedByDay[dayKey]!.add({...tripData, 'docId': doc.id});
    }

    final List<DailyTripData> dailyDataList = [];
    tripsGroupedByDay.forEach((date, tripsInDay) {
      int dailyTotalDistance = 0;
      final List<PairedTrip> pairedTrips = [];
      final Set<String> processedDocIds = {};

      for (var tripData in tripsInDay) {
        dailyTotalDistance += (tripData['distanceValue'] as int? ?? 0);
        final docId = tripData['docId'];

        if (processedDocIds.contains(docId)) continue;

        final isReturn = tripData['isReturnJourney'] ?? false;
        if (!isReturn) {
          final toTripStartTime = (tripData['startTime'] as Timestamp).toDate();

          final returnTripIndex = tripsInDay.indexWhere((rt) {
            if (processedDocIds.contains(rt['docId'])) return false;
            final isReturnTrip = rt['isReturnJourney'] ?? false;
            if (!isReturnTrip) return false;

            final returnTripStartTime = (rt['startTime'] as Timestamp).toDate();
            // Điều kiện ghép cặp: chuyến về phải sau chuyến đi và trong một khoảng thời gian hợp lý (vd: 12 tiếng)
            return returnTripStartTime.isAfter(toTripStartTime) &&
                returnTripStartTime.difference(toTripStartTime).inHours < 12;
          });

          if (returnTripIndex != -1) {
            final returnTripData = tripsInDay[returnTripIndex];
            pairedTrips.add(PairedTrip(toTrip: tripData, returnTrip: returnTripData));
            processedDocIds.add(docId);
            processedDocIds.add(returnTripData['docId']);
          } else {
            pairedTrips.add(PairedTrip(toTrip: tripData, returnTrip: null));
            processedDocIds.add(docId);
          }
        }
      }

      pairedTrips.sort((a, b) => (b.toTrip['startTime'] as Timestamp).compareTo(a.toTrip['startTime'] as Timestamp));

      dailyDataList.add(DailyTripData(
        date: date,
        pairedTrips: pairedTrips,
        totalDistanceMeters: dailyTotalDistance,
      ));
    });

    dailyDataList.sort((a, b) => b.date.compareTo(a.date));

    if (mounted) {
      setState(() {
        _allTripsInMonth = dailyDataList;
        _isLoading = false;
      });
    }
  }

  Future<void> _showMonthYearPicker() async {
    final DateTime? picked = await showDialog<DateTime>(
      context: context,
      builder: (BuildContext context) {
        return _MonthPickerDialog(initialDate: _focusedDay);
      },
    );

    if (picked != null && (picked.month != _focusedDay.month || picked.year != _focusedDay.year)) {
      setState(() {
        _focusedDay = picked;
        _selectedDays.clear();
      });
      _fetchDataForMonth(picked);
    }
  }

  List<LatLng> _convertGeoPointsToLatLng(List<dynamic> geoPoints) {
    return geoPoints.map((gp) => LatLng(gp.latitude, gp.longitude)).toList();
  }

  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchController.clear();
      }
    });
  }

  Widget _buildTripDetailRow({
    required IconData icon,
    required Color color,
    required String label,
    String? distance,
    String? duration,
    Map<String, dynamic>? tripData,
    required DateTime selectedDateForCallback,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: tripData == null ? null : () {
          final routePoints = _convertGeoPointsToLatLng(tripData['routePoints']);
          Navigator.of(context).pop({
            'route': routePoints,
            'date': selectedDateForCallback,
          });
        },
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4.0),
          child: Row(
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 8),
              Text(
                '$label:',
                style: TextStyle(fontWeight: FontWeight.bold, color: color),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '${distance ?? "N/A"} - ${duration ?? "N/A"}',
                  style: TextStyle(color: tripData != null ? Colors.black87 : Colors.grey.shade600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (tripData != null)
                Icon(Icons.chevron_right, color: Colors.grey.shade400),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<DailyTripData> selectedDaysData = _allTripsInMonth
        .where((dayData) => _selectedDays.contains(DateUtils.dateOnly(dayData.date)))
        .toList()
      ..sort((a, b) => b.date.compareTo(a.date));

    return Scaffold(
      appBar: AppBar(
        backgroundColor: _isSearching ? Colors.white : Colors.orange,
        iconTheme: IconThemeData(
          color: _isSearching ? Colors.black : Colors.white,
        ),
        titleTextStyle: TextStyle(
          color: _isSearching ? Colors.black : Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w500,
        ),
        title: _isSearching
            ? TextField(
          controller: _searchController,
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Tìm kiếm địa chỉ...',
            border: InputBorder.none,
            hintStyle: TextStyle(color: Colors.black54),
          ),
          style: const TextStyle(color: Colors.black, fontSize: 18),
          cursorColor: Colors.orange,
        )
            : Text('Lịch sử: ${widget.vehicleName}'),
        elevation: 1,
        actions: [
          if (!_isSearching)
            IconButton(
              icon: const Icon(Icons.assessment_outlined, color: Colors.white),
              tooltip: 'Xem báo cáo',
              onPressed: () {
                if (selectedDaysData.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Vui lòng chọn ít nhất một ngày có hành trình để xem báo cáo.'),
                      backgroundColor: Colors.redAccent,
                    ),
                  );
                  return;
                }
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => ReportScreen(
                      vehicleName: widget.vehicleName,
                      reportData: selectedDaysData,
                    ),
                  ),
                );
              },
            ),
          IconButton(
            icon: Icon(
              _isSearching ? Icons.close : Icons.search,
              color: _isSearching ? Colors.black : Colors.white,
            ),
            onPressed: _toggleSearch,
          ),
        ],
      ),
      body: Column(
        children: [
          Card(
            elevation: 2,
            margin: const EdgeInsets.all(8.0),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            child: TableCalendar(
              locale: 'vi_VN',
              firstDay: DateTime.utc(2020, 1, 1),
              lastDay: DateTime.now().add(const Duration(days: 365)),
              focusedDay: _focusedDay,
              calendarFormat: CalendarFormat.week,
              selectedDayPredicate: (day) => _selectedDays.contains(DateUtils.dateOnly(day)),
              onDaySelected: (selectedDay, focusedDay) {
                setState(() {
                  _focusedDay = focusedDay;
                  final dayOnly = DateUtils.dateOnly(selectedDay);
                  if (_selectedDays.contains(dayOnly)) {
                    _selectedDays.remove(dayOnly);
                  } else {
                    _selectedDays.add(dayOnly);
                  }
                });
              },
              onPageChanged: (focusedDay) {
                if (focusedDay.month != _focusedDay.month) {
                  _fetchDataForMonth(focusedDay);
                }
                _focusedDay = focusedDay;
                setState(() {});
              },
              headerStyle: const HeaderStyle(
                titleCentered: true,
                formatButtonVisible: false,
                titleTextStyle: TextStyle(fontSize: 16.0, fontWeight: FontWeight.bold),
              ),
              calendarBuilders: CalendarBuilders(
                headerTitleBuilder: (context, date) {
                  return GestureDetector(
                    onTap: _showMonthYearPicker,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 8.0),
                      color: Colors.transparent,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            'Tháng ${DateFormat.M('vi_VN').format(date)}/${DateFormat.y('vi_VN').format(date)}',
                            style: const TextStyle(fontSize: 16.0, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.arrow_drop_down, size: 24),
                        ],
                      ),
                    ),
                  );
                },
              ),
              calendarStyle: CalendarStyle(
                selectedDecoration: BoxDecoration(
                  color: Colors.orange,
                  shape: BoxShape.circle,
                ),
                todayDecoration: BoxDecoration(
                  color: Colors.orange.withOpacity(0.5),
                  shape: BoxShape.circle,
                ),
                selectedTextStyle: const TextStyle(color: Colors.white),
                todayTextStyle: const TextStyle(color: Colors.white),
              ),
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _buildTripListForSelectedDays(selectedDaysData),
          ),
        ],
      ),
    );
  }

  Widget _buildTripListForSelectedDays(List<DailyTripData> daysData) {
    if (daysData.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16.0),
          child: Text(
            _selectedDays.isEmpty
                ? 'Chọn một hoặc nhiều ngày trên lịch để xem lịch sử.'
                : 'Không có hành trình cho các ngày đã chọn.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 16, color: Colors.grey.shade600),
          ),
        ),
      );
    }

    final List<Widget> listItems = [];
    for (var dayData in daysData) {
      final query = _searchController.text.toLowerCase().trim();
      final tripsToShow = dayData.pairedTrips.where((trip) {
        if (query.isEmpty) return true;
        final destination = (trip.toTrip['endLocationAddress'] ?? trip.toTrip['destinationName'] ?? '').toString().toLowerCase();
        return destination.contains(query);
      }).toList();

      if (tripsToShow.isNotEmpty) {
        listItems.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  DateFormat('EEEE, dd/MM/yyyy', 'vi_VN').format(dayData.date),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
                ),
                Text(
                  'Tổng: ${dayData.totalDistanceKm} km',
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.blueAccent),
                ),
              ],
            ),
          ),
        );
        listItems.addAll(tripsToShow.map((pairedTrip) {
          final toTrip = pairedTrip.toTrip;
          final returnTrip = pairedTrip.returnTrip;
          final destination = toTrip['endLocationAddress'] ?? toTrip['destinationName'] ?? 'Không rõ';
          final startTime = (toTrip['startTime'] as Timestamp).toDate();
          final formattedTime = DateFormat('HH:mm').format(startTime);

          return Card(
            margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            elevation: 2,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            child: Padding(
              padding: const EdgeInsets.all(12.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          destination,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        formattedTime,
                        style: TextStyle(color: Colors.grey.shade600, fontSize: 12),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  _buildTripDetailRow(
                    icon: Icons.flag_rounded,
                    color: Colors.green,
                    label: 'Tới',
                    distance: toTrip['distanceText'],
                    duration: toTrip['durationText'],
                    tripData: toTrip,
                    selectedDateForCallback: dayData.date,
                  ),
                  const SizedBox(height: 8),
                  if (returnTrip != null)
                    _buildTripDetailRow(
                      icon: Icons.home_work_rounded,
                      color: Colors.purple,
                      label: 'Về',
                      distance: returnTrip['distanceText'],
                      duration: returnTrip['durationText'],
                      tripData: returnTrip,
                      selectedDateForCallback: dayData.date,
                    )
                  else
                    _buildTripDetailRow(
                      icon: Icons.home_work_rounded,
                      color: Colors.grey,
                      label: 'Về',
                      distance: 'Chưa có',
                      duration: '',
                      tripData: null,
                      selectedDateForCallback: dayData.date,
                    ),
                ],
              ),
            ),
          );
        }));
      }
    }

    if (listItems.isEmpty && _searchController.text.isNotEmpty) {
      return Center(
        child: Text('Không tìm thấy kết quả nào cho "${_searchController.text}".'),
      );
    }

    return ListView(
      padding: const EdgeInsets.only(bottom: 20),
      children: listItems,
    );
  }
}

class _MonthPickerDialog extends StatefulWidget {
  final DateTime initialDate;
  const _MonthPickerDialog({required this.initialDate});

  @override
  _MonthPickerDialogState createState() => _MonthPickerDialogState();
}

class _MonthPickerDialogState extends State<_MonthPickerDialog> {
  late DateTime _selectedDate;

  @override
  void initState() {
    super.initState();
    _selectedDate = widget.initialDate;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Column(
        children: [
          Text("Chọn tháng", style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.chevron_left),
                onPressed: () {
                  setState(() {
                    _selectedDate = DateTime(_selectedDate.year - 1, _selectedDate.month);
                  });
                },
              ),
              Text(
                DateFormat.y('vi_VN').format(_selectedDate),
                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right),
                onPressed: () {
                  if (_selectedDate.year < DateTime.now().year) {
                    setState(() {
                      _selectedDate = DateTime(_selectedDate.year + 1, _selectedDate.month);
                    });
                  }
                },
              ),
            ],
          ),
        ],
      ),
      content: SizedBox(
        width: 300,
        height: 300,
        child: GridView.builder(
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 4,
            childAspectRatio: 1.5,
          ),
          itemCount: 12,
          itemBuilder: (context, index) {
            final month = index + 1;
            final isSelected = month == _selectedDate.month;
            final isEnabled = _selectedDate.year < DateTime.now().year || month <= DateTime.now().month;

            return InkWell(
              onTap: isEnabled ? () {
                setState(() {
                  _selectedDate = DateTime(_selectedDate.year, month);
                });
              } : null,
              child: Container(
                margin: const EdgeInsets.all(4),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: isSelected ? Colors.orange : (isEnabled ? null : Colors.grey.shade200),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  'Thg $month',
                  style: TextStyle(
                    color: isSelected ? Colors.white : (isEnabled ? Colors.black : Colors.grey.shade500),
                    fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  ),
                ),
              ),
            );
          },
        ),
      ),
      actions: <Widget>[
        TextButton(
          child: const Text('Hủy'),
          onPressed: () => Navigator.of(context).pop(),
        ),
        TextButton(
          child: const Text('OK'),
          onPressed: () => Navigator.of(context).pop(_selectedDate),
        ),
      ],
    );
  }
}