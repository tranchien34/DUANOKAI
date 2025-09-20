import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;

class SearchScreen extends StatefulWidget {
  final String googleApiKey;
  final String initialQuery;

  const SearchScreen({Key? key, required this.googleApiKey, this.initialQuery = ''}) : super(key: key);
  @override
  _SearchScreenState createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _searchController = TextEditingController();
  List<Map<String, dynamic>> _suggestions = [];
  Timer? _debounce;
  bool _isProcessing = false;

  @override
  void initState() {
    super.initState();
    // Gán nội dung ban đầu vào controller và gọi tìm kiếm ngay
    _searchController.addListener(_onSearchChanged);
    _searchController.text = widget.initialQuery;
    _onSearchChanged();
    // Tự động bật bàn phím khi màn hình được mở
    WidgetsBinding.instance.addPostFrameCallback((_) {
      FocusScope.of(context).requestFocus(_searchController as FocusNode?);///
    });
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _onSearchChanged() {
    if (_debounce?.isActive ?? false) _debounce!.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      if (_searchController.text.isNotEmpty) {
        final results = await _getPlaceSuggestions(_searchController.text);
        if (mounted) {
          setState(() {
            _suggestions = results;
          });
        }
      } else {
        if (mounted) {
          setState(() {
            _suggestions = [];
          });
        }
      }
    });
  }

  Future<List<Map<String, dynamic>>> _getPlaceSuggestions(String input) async {
    if (input.isEmpty) return [];
    final url =
        'https://maps.googleapis.com/maps/api/place/autocomplete/json?input=${Uri.encodeComponent(input)}&key=${widget.googleApiKey}&language=vi&components=country:vn';
    try {
      final res = await http.get(Uri.parse(url));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['status'] == 'OK') {
          return (data['predictions'] as List)
              .map((p) => {
            'description': p['description'],
            'place_id': p['place_id'],
          })
              .toList();
        }
      }
    } catch (e) {
      debugPrint("Lỗi Autocomplete: $e");
    }
    return [];
  }


  Future<void> _getPlaceDetails(String placeId, String description) async {
    final url =
        'https://maps.googleapis.com/maps/api/place/details/json?place_id=$placeId&key=${widget.googleApiKey}';
    try {
      final res = await http.get(Uri.parse(url));
      if (res.statusCode != 200) return;
      final data = jsonDecode(res.body);

      if (data['status'] == 'OK') {
        final place = data['result'];
        final lat = place['geometry']['location']['lat'];
        final lng = place['geometry']['location']['lng'];
        final name = place['name'];
        final formattedAddress = place['formatted_address'];

        // Đóng màn hình này và trả kết quả về màn hình bản đồ
        Navigator.of(context).pop({
          'name': name,
          'location': LatLng(lat, lng),
          'address':formattedAddress,
          'description': description,
        });
      }
    } catch (e) {
      debugPrint('Lỗi khi lấy chi tiết địa điểm: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        // bọc textfield trong 1 container để trang trí
        toolbarHeight: 75,
        automaticallyImplyLeading: false,
        elevation: 0, // Bỏ bóng đổ cho phẳng
        backgroundColor: Colors.white,
        title: Container( //  tự động căn giữa
          height: 45,
          decoration: BoxDecoration(
            color: Colors.grey[200],
            borderRadius: BorderRadius.circular(25),
          ),
        child: TextField(
          controller: _searchController,
          autofocus: true,
          decoration: InputDecoration(
            prefixIcon: IconButton(
              icon: Icon(Icons.arrow_back, color: Colors.grey[700]),
              onPressed: () {
                Navigator.of(context).pop();
              },
            ),
            hintText: 'Tìm kiếm địa điểm...',
            border: InputBorder.none,
            hintStyle: TextStyle(color: Colors.black.withOpacity(0.8)),
            suffixIcon: _searchController.text.isNotEmpty
                ? IconButton(
              icon: const Icon(Icons.clear, color: Colors.grey),
              onPressed: () {
                _searchController.clear();
              },
            )
                : null,
          ),
          style: const TextStyle(color: Colors.black, fontSize: 18),

          // Xử lý sự kiện nhấn Enter trên bàn phím
          onSubmitted: (String value) {
            if (_isProcessing) return;
            // Kiểm tra xem có gợi ý nào không
            if (_suggestions.isNotEmpty) {
              // Lấy gợi ý đầu tiên
              final suggestion = _suggestions.first;
              final placeId = suggestion['place_id'];
              final description = suggestion['description'];

              if (placeId != null && description != null) {
                setState(() {
                  _isProcessing = true; // <-- ĐẶT CỜ
                });
                FocusScope.of(context).unfocus(); // Ẩn bàn phím
                _getPlaceDetails(placeId, description); // Lấy chi tiết và quay về
              }
            }
          },
        ),
      ),
      ),

      body: ListView.builder(
        itemCount: _suggestions.length,
        itemBuilder: (context, index) {
          final suggestion = _suggestions[index];
          return ListTile(
            leading: const Icon(Icons.location_on),
            title: Text(suggestion['description'] ?? ''),
            onTap: () {
              final placeId = suggestion['place_id'];
              final description = suggestion['description'];
              if (placeId != null && description != null) {
                FocusScope.of(context).unfocus();
                _getPlaceDetails(placeId, description);
              }
            },
          );
        },
      ),
    );
  }
}


