// lib/vehicle_model.dart
import 'package:flutter/material.dart';

class InforScreen extends StatelessWidget {
  const InforScreen({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Thông tin hoạt động'),
        automaticallyImplyLeading: false, // Ẩn nút quay lại
      ),
      body: const Center(
        child: Text(
          'Thông tin .',
          style: TextStyle(fontSize: 20),
        ),
      ),
    );
  }
}